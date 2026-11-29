-- =====================================================================
-- WLF Electrical Solution v2.8.0
--   * Technical Support: R&I can return a request to the requester (before or after Received); the requester corrects it and resubmits.
--   * Damage Demand: the catalogue price of every catalogue item is kept and shown.
--   * QMS: separate permission "See saved lift data" (QMS Data) from "Input new lift records".
--   * QMS: extra input fields added by the Super Admin; AVR / Paid feature "N/A" are saved with the lift.
--   * "Hardware Catalogue" is now "Hardware Database" in the permission list; the legacy "Dashboard" tick is removed.
-- Needs UPDATE_V277.sql (v2.7.7). UPDATE_V278.sql should be applied too. Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v277(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V277.sql (v2.7.7) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- 1. permission list
do $c$ begin
  if to_regprocedure('wlf_private.catalog_before_v280()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v280;
  end if;
end $c$;
create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce((select jsonb_agg(
      case when x->>'key'='qms:components' then x||jsonb_build_object('label','QMS / Input new lift records')
           else x||jsonb_build_object('label',replace(coalesce(x->>'label',''),'Hardware Catalogue','Hardware Database'))
                ||case when x ? 'group' then jsonb_build_object('group',replace(x->>'group','Hardware Catalogue','Hardware Database')) else '{}'::jsonb end
      end order by o)
    from jsonb_array_elements(wlf_private.catalog_before_v280()) with ordinality t(x,o)
    where x->>'key' not in ('dashboard','qms:view')),'[]'::jsonb)
  || jsonb_build_array(jsonb_build_object('key','qms:view','label','QMS / See saved lift data (QMS Data)','group','QMS'))
$$;
revoke all on function wlf_private.catalog_before_v280() from public, anon, authenticated;

-- everybody who could use QMS keeps seeing the saved lifts; the legacy Dashboard tick goes away
update public.wlf_profiles set permissions = array_append(permissions,'qms:view')
 where 'qms:components' = any(permissions) and not ('qms:view' = any(permissions));
update public.wlf_profiles set permissions = array_remove(permissions,'dashboard') where 'dashboard' = any(permissions);

-- a person who may only see saved lifts passes the catalogue read check only while one of the two QMS read calls runs
create or replace function wlf_private.hw_has(key text) returns boolean
language sql stable security definer set search_path='' as $$
  select coalesce((select status='Approved' and (role='Super Admin' or key=any(permissions)
      or (key='qms:components' and coalesce(current_setting('wlf.qms_view',true),'')='1'))
    from public.wlf_profiles where id=auth.uid()),false)
$$;

-- ---------------------------------------------------------------- 2. QMS extra fields
create table if not exists wlf_private.qms_fields(
  id uuid primary key default gen_random_uuid(),
  label text not null check (length(btrim(label)) between 1 and 80),
  kind text not null check (kind in ('text','select','date')),
  options text[] not null default '{}',
  required boolean not null default false,
  sort integer not null default 0,
  created_at timestamptz not null default now(),
  deleted_at timestamptz
);
alter table wlf_private.qms_fields enable row level security;
revoke all on wlf_private.qms_fields from public, anon, authenticated;

create table if not exists wlf_private.qms_lift_extra(
  lift_id uuid primary key,
  fields jsonb not null default '{}'::jsonb,
  avr_na boolean not null default false,
  paid_na boolean not null default false,
  updated_at timestamptz not null default now()
);
alter table wlf_private.qms_lift_extra enable row level security;
revoke all on wlf_private.qms_lift_extra from public, anon, authenticated;

create or replace function wlf_private.qms_fields_list() returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id',f.id,'label',f.label,'kind',f.kind,'options',to_jsonb(f.options),'required',f.required)
    order by f.sort,f.created_at),'[]'::jsonb) from wlf_private.qms_fields f where f.deleted_at is null
$$;

create or replace function wlf_private.qms_fields_api(a text, p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  u public.wlf_profiles = wlf_private.me(); lbl text; k text; opts text[]; fid uuid;
begin
  if u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED'; end if;
  if a='getQmsFields' then
    if not (wlf_private.hw_has('qms:components') or wlf_private.hw_has('qms:view')) then raise exception 'QMS access required.'; end if;
    return wlf_private.qms_fields_list();
  end if;
  if u.role<>'Super Admin' then raise exception 'Only the Super Admin can change the extra input fields.'; end if;
  if a='deleteQmsField' then
    update wlf_private.qms_fields set deleted_at=now() where id=(p->>'id')::uuid and deleted_at is null;
    return wlf_private.qms_fields_list();
  end if;
  lbl := left(btrim(coalesce(p->>'label','')),80);
  k := coalesce(p->>'kind','text');
  if lbl='' then raise exception 'Enter the field name.'; end if;
  if k not in ('text','select','date') then raise exception 'Invalid field type.'; end if;
  if jsonb_typeof(coalesce(p->'options','[]'))<>'array' then raise exception 'Invalid list items.'; end if;
  select coalesce(array_agg(left(btrim(x),120)) filter (where btrim(x)<>''),'{}') into opts
    from (select distinct x from jsonb_array_elements_text(coalesce(p->'options','[]')) x) q;
  if k='select' and coalesce(array_length(opts,1),0)=0 then raise exception 'Add at least one list item.'; end if;
  if coalesce(array_length(opts,1),0)>50 then raise exception 'A list can have at most 50 items.'; end if;
  if k<>'select' then opts := '{}'; end if;
  if nullif(p->>'id','') is null then
    if (select count(*) from wlf_private.qms_fields where deleted_at is null)>=30 then raise exception 'At most 30 extra fields.'; end if;
    insert into wlf_private.qms_fields(label,kind,options,required,sort)
      values(lbl,k,opts,coalesce((p->>'required')::boolean,false),coalesce((select max(sort)+1 from wlf_private.qms_fields),1));
  else
    fid := (p->>'id')::uuid;
    update wlf_private.qms_fields set label=lbl,kind=k,options=opts,required=coalesce((p->>'required')::boolean,false)
      where id=fid and deleted_at is null;
    if not found then raise exception 'This field no longer exists. Reopen the list.'; end if;
  end if;
  return wlf_private.qms_fields_list();
end
$$;

create or replace function wlf_private.qms_extra_view(lift uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_build_object('fields',coalesce(e.fields,'{}'::jsonb),'avrNa',coalesce(e.avr_na,false),'paidNa',coalesce(e.paid_na,false),
    'rows',coalesce((select jsonb_agg(jsonb_build_object('id',f.id,'label',f.label,'value',e.fields->>(f.id::text)) order by f.sort,f.created_at)
      from wlf_private.qms_fields f where e.fields ? (f.id::text) and btrim(coalesce(e.fields->>(f.id::text),''))<>''),'[]'::jsonb))
  from (select 1) one left join wlf_private.qms_lift_extra e on e.lift_id=lift
$$;

-- ---------------------------------------------------------------- 3. Damage Demand: catalogue price
alter table wlf_private.damage_demands add column if not exists item_price numeric(14,2);
update wlf_private.damage_demands d set item_price=c.value
  from wlf_private.hw_catalogue c where d.catalog_id=c.id and d.item_price is null and c.value is not null;

create or replace function wlf_private.hw_demand_prepare(p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c wlf_private.hw_catalogue; spec text;
begin
  if nullif(p->>'catalogId','') is null then
    if coalesce(p->>'manual','')<>'true' then
      raise exception 'Select the component from the Hardware Database, or choose "Not in the database" and type it.';
    end if;
    if nullif(btrim(coalesce(p->>'supplierName','')),'') is null then raise exception 'Select or type the supplier name.'; end if;
    return (p - 'catalogId') || jsonb_build_object('supplierName',left(btrim(p->>'supplierName'),120));
  end if;
  select * into c from wlf_private.hw_catalogue where id=(p->>'catalogId')::uuid and deleted_at is null;
  if not found then raise exception 'This component is no longer in the Hardware Database. Reopen the form.'; end if;
  if coalesce(nullif(c.item_name,''),nullif(c.hardware,'')) is null then raise exception 'This Hardware Database row is empty.'; end if;
  spec := concat_ws(' | ',nullif(c.spec,''),'Model: '||c.model,nullif('Brand: '||c.brand,'Brand: '),nullif('Supplier: '||c.supplier,'Supplier: '));
  return p||jsonb_build_object('itemName',left(coalesce(nullif(c.item_name,''),c.hardware),180),
    'itemCode',c.item_code,'itemSpec',left(spec,240));
end
$$;

create or replace function wlf_private.hw_demand_after(p jsonb) returns void
language plpgsql security definer set search_path='' as $$
begin
  if nullif(p->>'catalogId','') is null then
    if nullif(p->>'supplierName','') is not null then
      update wlf_private.damage_demands d set supplier=p->>'supplierName',item_price=null where d.request_id=(p->>'id')::uuid;
    end if;
    return;
  end if;
  update wlf_private.damage_demands d set component_model=c.model,supplier=c.supplier,brand=c.brand,catalog_id=c.id,item_price=c.value
    from wlf_private.hw_catalogue c
    where c.id=(p->>'catalogId')::uuid and d.request_id=(p->>'id')::uuid;
end
$$;

create or replace function wlf_private.damage_demand_row(d wlf_private.damage_demands)
returns jsonb language sql stable set search_path='' as $$
  select jsonb_build_object(
    'id',d.request_id,'number',d.demand_no,'reference','DD-'||d.demand_no,
    'category',d.category,'requestReference',d.request_reference,'requesterName',d.requester_name,
    'project',d.project,'lift',d.lift_id,'controllers',d.controllers,'problemCategories',d.problem_categories,
    'itemName',d.item_name,'itemCode',d.item_code,'itemSpec',d.item_spec,'quantity',d.quantity,
    'itemPrice',d.item_price,
    'status',case when d.received_at is null then 'Pending' else 'Received' end,
    'createdAt',d.created_at,'receivedAt',d.received_at,'receivedBy',d.received_name,
    'confirmedBy',d.confirmed_name,'durationMinutes',d.duration_minutes,
    'demandSupplier',coalesce(d.supplier,''),
    'supplierClaim',d.claim_at is not null,
    'supplierConfirmed',d.confirm_at is not null,
    'supplier',jsonb_build_object('name',coalesce(d.claim_supplier,''),'date',d.claim_date,'note',coalesce(d.claim_note,''),
      'reference',coalesce(d.claim_ref,''),
      'claimAt',d.claim_at,'claimBy',d.claim_name,'confirmAt',d.confirm_at,'confirmBy',d.confirm_name,
      'receivedAt',d.sc_received_at,'receivedBy',d.sc_received_name,
      'undoAt',d.sc_undo_at,'undoBy',d.sc_undo_name,
      'status',case when d.confirm_at is null then null when d.sc_received_at is null then 'Pending' else 'Received' end)
  )
$$;

-- ---------------------------------------------------------------- 4. Technical Support: return to requester and resubmit
create or replace function wlf_private.support_return(a text, p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  u public.wlf_profiles = wlf_private.me(); r public.wlf_requests; receipt public.wlf_operations;
  op text = p->>'mutationId'; cmt text; vals jsonb; ev text;
begin
  if u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED'; end if;
  if coalesce(op,'') !~ '^[-a-zA-Z0-9]{12,100}$' then raise exception 'Invalid operation ID'; end if;
  perform pg_advisory_xact_lock(hashtextextended(u.id::text||op,0));
  select * into receipt from public.wlf_operations where actor=u.id and mutation_id=op;
  if found then
    if receipt.action<>a or receipt.payload<>p then raise exception 'Operation ID reused with different data'; end if;
    select * into r from public.wlf_requests where id=receipt.request_id and deleted_at is null and wlf_private.visible(category,created_by);
    if not found then raise exception 'Request no longer available'; end if;
    return jsonb_build_object('id',r.id,'revision',r.revision,'status',r.status,'duplicate',true,'ticket',wlf_private.ticket(r),'summary',wlf_private.summary());
  end if;
  select * into r from public.wlf_requests where id=nullif(p->>'id','')::uuid and deleted_at is null for update;
  if not found or not wlf_private.visible(r.category,r.created_by) then raise exception 'Request not found'; end if;
  if r.revision is distinct from (p->>'revision')::integer then raise exception 'CONFLICT: Request changed. Refresh and review.'; end if;
  if a='returnSupportRequest' then
    if u.role<>'R&I' then raise exception 'Only an R&I user can return a request.'; end if;
    cmt := btrim(coalesce(p->>'comment',''));
    if cmt='' then raise exception 'Write what the requester should correct or add.'; end if;
    if r.created_by=u.id then raise exception 'You cannot return your own request.'; end if;
    if not ((r.status='Pending' and (r.assigned_to is null or r.assigned_to=u.id)) or (r.status='Received' and r.assigned_to=u.id)) then
      raise exception 'Only a Pending request, or one you have Received, can be returned.';
    end if;
    update public.wlf_requests set status='Forwarded',assigned_to=r.created_by,revision=revision+1,updated_at=now() where id=r.id returning * into r;
    ev := 'return';
  else
    if u.id is distinct from r.created_by then raise exception 'Only the person who submitted this request can resubmit it.'; end if;
    if not (r.status='Forwarded' and r.assigned_to=r.created_by
        and (select h.action from public.wlf_history h where h.request_id=r.id order by h.at desc,h.id desc limit 1)='return') then
      raise exception 'This request has not been returned to you.';
    end if;
    vals := wlf_private.form_values(r.form_schema,p->'values',wlf_private.person_tag(r.created_by),(r.created_at at time zone 'Asia/Dhaka')::date,r.values);
    update public.wlf_requests set values=vals,search_text=vals::text,status='Pending',assigned_to=null,revision=revision+1,updated_at=now()
      where id=r.id returning * into r;
    cmt := 'Corrected and sent back to R&I';
    ev := 'resubmit';
  end if;
  insert into public.wlf_history(request_id,actor,action,comment,to_user) values(r.id,u.id,ev,cmt,r.assigned_to);
  insert into public.wlf_operations(actor,mutation_id,action,request_id,payload) values(u.id,op,a,r.id,p);
  if ev='return' then
    perform wlf_private.push_enqueue(r.created_by,'Support request returned to you',
      r.reference||' · '||initcap(replace(r.category,'-',' '))||' · '||left(cmt,120),'./#technical');
  end if;
  return jsonb_build_object('id',r.id,'revision',r.revision,'status',r.status,'ticket',wlf_private.ticket(r),'summary',wlf_private.summary());
end
$$;

-- ---------------------------------------------------------------- 5. API wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v280(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v280;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  result jsonb; p jsonb := coalesce(args->0,'{}'::jsonb); f record; v text;
begin
  if a in ('getQmsFields','saveQmsField','deleteQmsField','returnSupportRequest','resubmitSupportRequest','getQmsLifts','getQmsLift','saveQmsLift','getCatalogue')
     and not wlf_private.approved() then
    raise exception 'SESSION_EXPIRED: Account is pending approval or inactive';
  end if;
  if a in ('getQmsFields','saveQmsField','deleteQmsField') then
    return wlf_private.qms_fields_api(a,p);
  elsif a in ('returnSupportRequest','resubmitSupportRequest') then
    return wlf_private.support_return(a,p);
  elsif a in ('getQmsLifts','getQmsLift') then
    if not wlf_private.hw_has('qms:view') then raise exception 'QMS data view permission required.'; end if;
    perform set_config('wlf.qms_view','1',true);
  elsif a='getCatalogue' then
    if not wlf_private.hw_has('qms:components') and wlf_private.hw_has('qms:view') then perform set_config('wlf.qms_view','1',true); end if;
  elsif a='saveQmsLift' and p ? 'extra' then
    if jsonb_typeof(p->'extra')<>'object' then raise exception 'Invalid additional information.'; end if;
    if not coalesce((p->'extra'->>'avrNa')::boolean,false)
       and not exists(select 1 from jsonb_array_elements(coalesce(p->'items','[]')) i where i->>'section'='avr') then
      raise exception 'Select the AVR model, or N/A if this project has no AVR.';
    end if;
    if not coalesce((p->'extra'->>'paidNa')::boolean,false)
       and not exists(select 1 from jsonb_array_elements(coalesce(p->'items','[]')) i where i->>'section'='paid') then
      raise exception 'Select at least one paid feature, or N/A.';
    end if;
    for f in select * from wlf_private.qms_fields where deleted_at is null and required loop
      if btrim(coalesce(p->'extra'->'fields'->>(f.id::text),''))='' then raise exception 'Enter or select: %.',f.label; end if;
    end loop;
  end if;

  if a ~ '^(get|save|delete|new|rename|import|replace)(Catalogue|QmsComponent)' then
    begin
      result := wlf_private.rpc_before_v280(a,args);
    exception when others then
      raise exception '%',replace(sqlerrm,'Hardware Catalogue','Hardware Database') using errcode=sqlstate;
    end;
  else
    result := wlf_private.rpc_before_v280(a,args);
  end if;

  if a in ('getQmsLifts','getQmsLift','getCatalogue') then perform set_config('wlf.qms_view','',true); end if;
  if a='saveQmsLift' and p ? 'extra' and jsonb_typeof(result)='object' and result ? 'id' then
    insert into wlf_private.qms_lift_extra(lift_id,fields,avr_na,paid_na,updated_at)
      values((result->>'id')::uuid,
        coalesce((select jsonb_object_agg(k,left(btrim(val),200)) from jsonb_each_text(coalesce(p->'extra'->'fields','{}'::jsonb)) e(k,val)
                   where btrim(val)<>'' and exists(select 1 from wlf_private.qms_fields q where q.id::text=k and q.deleted_at is null)),'{}'::jsonb)
        ,coalesce((p->'extra'->>'avrNa')::boolean,false) and not exists(select 1 from jsonb_array_elements(coalesce(p->'items','[]')) i where i->>'section'='avr')
        ,coalesce((p->'extra'->>'paidNa')::boolean,false) and not exists(select 1 from jsonb_array_elements(coalesce(p->'items','[]')) i where i->>'section'='paid'),now())
      on conflict(lift_id) do update set fields=excluded.fields,avr_na=excluded.avr_na,paid_na=excluded.paid_na,updated_at=now();
    result := result || jsonb_build_object('extra',wlf_private.qms_extra_view((result->>'id')::uuid));
  elsif a='getQmsLift' and jsonb_typeof(result)='object' and result ? 'id' then
    result := result || jsonb_build_object('extra',wlf_private.qms_extra_view((result->>'id')::uuid));
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.8.0');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v280(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
revoke all on function wlf_private.qms_fields_list(), wlf_private.qms_fields_api(text,jsonb), wlf_private.qms_extra_view(uuid),
  wlf_private.support_return(text,jsonb), wlf_private.hw_demand_prepare(jsonb), wlf_private.hw_demand_after(jsonb) from public, anon, authenticated;

notify pgrst, 'reload schema';

commit;

select to_regprocedure('wlf_private.rpc_before_v280(text,jsonb)') is not null as v280_ready,
  wlf_private.catalog() @> '[{"key":"qms:view"}]'::jsonb as qms_view_permission_ready;
