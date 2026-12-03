-- =====================================================================
-- WLF Electrical Solution v2.9.3
--   * Technical Support: "Not Solved" now counts as finished work, like Solved and Under Observation.
--     The red menu count, the card count and the yellow/red aging warning drop it. Received and Hold stay counted.
--     (A Not Solved request can still be received again; it then counts again.)
--   * Damage Repair and Damage Waste get a red count in the menu (only for people who can see that menu):
--       Damage Repair = items waiting as "Pending"; it drops when the item is Repair Done or Waste.
--       Damage Waste = wasted items waiting for the new "Waste Done" step.
--   * "Repair Receive" is now "Repair Done". New button "Waste Done" (its own access tick) closes the waste process.
--   * Warranty / Non-warranty filter for Damage Demand, the dashboard, the report and Damage Repair / Waste.
--     It reads the Warranty field of the Technical Support form (After Sales, Factory Maintenance, ...).
--   * Raise Damage Demand: manual items get an optional Price (BDT).
--   * Every earlier damage item and demand keeps its data. Re-runnable.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v292(text,jsonb)') is null then
    raise exception 'apply UPDATE_V292.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. Technical Support: Not Solved is finished work
create or replace function wlf_private.support_closed(st text) returns boolean
language sql immutable set search_path='' as $$
  select st in ('Solved','Not Solved','Cancelled','Under Observation')
$$;

-- ---------------------------------------------------------------- 2. waste done: columns and stage
alter table wlf_private.damage_items
  add column if not exists waste_done_at timestamptz,
  add column if not exists waste_done_by uuid,
  add column if not exists waste_done_name text;
alter table wlf_private.damage_items drop constraint if exists damage_items_stage_check;
alter table wlf_private.damage_items add constraint damage_items_stage_check
  check (stage in ('Demand','In Process','Sent to Site','Repair Pending','Repaired','In Warranty Store','Wasted','Waste Done'));

-- ---------------------------------------------------------------- 3. warranty status of a demand (from the support request's form values)
-- The Factory Maintenance form uses the field "warranty_status"; other forms use "project_status" or a field of their own
-- whose value is Warranty / Non-warranty. Anything else is "not specified".
create or replace function wlf_private.damage_warranty(v jsonb) returns text
language plpgsql immutable set search_path='' as $$
declare k text; x text; t text;
begin
  if jsonb_typeof(v) is distinct from 'object' then return ''; end if;
  for k,x in
    select e.key,
           case when jsonb_typeof(e.value)='array' then (select string_agg(z,' ') from jsonb_array_elements_text(e.value) z)
                when jsonb_typeof(e.value)='string' then e.value#>>'{}' end
      from jsonb_each(v) e
     order by case e.key when 'warranty_status' then 0 when 'project_status' then 1 else 2 end, e.key
  loop
    t := lower(btrim(coalesce(x,'')));
    if t='' then continue; end if;
    if k in ('warranty_status','project_status') then
      if t ~ 'non[ _-]?warrant' or t ~ 'out of warrant' or t ~ 'expired' then return 'Non-warranty'; end if;
      if t ~ 'warrant' then return 'Warranty'; end if;
    else
      if t in ('non-warranty','non warranty','nonwarranty','out of warranty') then return 'Non-warranty'; end if;
      if t in ('warranty','in warranty','under warranty') then return 'Warranty'; end if;
    end if;
  end loop;
  return '';
end
$$;

create or replace function wlf_private.damage_warranty_match(v jsonb, f text) returns boolean
language sql immutable set search_path='' as $$
  select coalesce(f,'')=''
      or (f='warranty' and wlf_private.damage_warranty(v)='Warranty')
      or (f='non' and wlf_private.damage_warranty(v)='Non-warranty')
      or (f='missing' and wlf_private.damage_warranty(v)='')
$$;

-- ---------------------------------------------------------------- 4. manual item: optional price
create or replace function wlf_private.hw_demand_prepare(p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c wlf_private.hw_catalogue; spec text; pr text;
begin
  if nullif(p->>'catalogId','') is null then
    if coalesce(p->>'manual','')<>'true' then
      raise exception 'Select the component from the Hardware Database, or choose "Not in the database" and type it.';
    end if;
    if nullif(btrim(coalesce(p->>'supplierName','')),'') is null then raise exception 'Select or type the supplier name.'; end if;
    pr := nullif(btrim(coalesce(p->>'itemPrice','')),'');
    if pr is not null and pr !~ '^[0-9]{1,10}(\.[0-9]{1,2})?$' then raise exception 'Enter the price as a number in BDT (up to 2 decimals).'; end if;
    return (p - 'catalogId') || jsonb_build_object('supplierName',left(btrim(p->>'supplierName'),120),'itemPrice',pr);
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
      update wlf_private.damage_demands d set supplier=p->>'supplierName',item_price=nullif(p->>'itemPrice','')::numeric where d.request_id=(p->>'id')::uuid;
    end if;
    return;
  end if;
  update wlf_private.damage_demands d set component_model=c.model,supplier=c.supplier,brand=c.brand,catalog_id=c.id,item_price=c.value
    from wlf_private.hw_catalogue c
    where c.id=(p->>'catalogId')::uuid and d.request_id=(p->>'id')::uuid;
end
$$;

-- ---------------------------------------------------------------- 5. helpers
create or replace function wlf_private.damage_action_label(a text) returns text
language sql immutable set search_path='' as $$
  select case a when 'send' then 'Send to Site' when 'factory' then 'Receive at Factory' when 'repair' then 'Repair Done'
    when 'store' then 'Send to Warranty Store' when 'waste' then 'Waste' when 'wastedone' then 'Waste Done' when 'undo' then 'Undo'
    when 'undo receive' then 'Undo Receive demand' else a end
$$;

create or replace function wlf_private.damage_item_json(i wlf_private.damage_items) returns jsonb
language sql stable set search_path='' as $$
  select jsonb_build_object(
    'id',i.id,'position',i.position,'itemName',i.item_name,'itemCode',i.item_code,'itemSpec',i.item_spec,
    'quantity',i.quantity,'itemPrice',i.item_price,'supplier',coalesce(i.supplier,''),'stage',i.stage,
    'sentAt',i.sent_at,'sentBy',i.sent_name,'factoryAt',i.factory_at,'factoryBy',i.factory_name,
    'repairedAt',i.repaired_at,'repairedBy',i.repaired_name,'storeAt',i.store_at,'storeBy',i.store_name,
    'wastedAt',i.wasted_at,'wastedBy',i.wasted_name,'wasteDoneAt',i.waste_done_at,'wasteDoneBy',i.waste_done_name,
    'lastStep',(select jsonb_build_object('action',e.action,'label',wlf_private.damage_action_label(e.action),'at',e.at,'by',e.actor_name)
                  from wlf_private.damage_item_events e
                 where e.item_id=i.id and e.undone_at is null and e.action in ('send','factory','repair','store','waste','wastedone')
                 order by e.id desc limit 1))
$$;

create or replace function wlf_private.damage_flow_status(d wlf_private.damage_demands) returns text
language sql stable set search_path='' as $$
  select case
    when d.received_at is null then 'Pending'
    when not exists (select 1 from wlf_private.damage_items i where i.demand_id=d.request_id) then 'In Process'
    when not exists (select 1 from wlf_private.damage_items i where i.demand_id=d.request_id
                      and i.stage not in ('Repair Pending','Repaired','In Warranty Store','Wasted','Waste Done')) then 'Returned to Factory'
    when not exists (select 1 from wlf_private.damage_items i where i.demand_id=d.request_id
                      and i.stage in ('Demand','In Process')) then 'Sent to Site'
    when exists (select 1 from wlf_private.damage_items i where i.demand_id=d.request_id
                  and i.stage not in ('Demand','In Process')) then 'Partly sent'
    else 'In Process' end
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
    'createdAt',d.created_at,'receivedAt',d.received_at,'receivedBy',d.received_name,'receivedComment',coalesce(d.received_comment,''),
    'confirmedBy',d.confirmed_name,'durationMinutes',d.duration_minutes,
    'demandSupplier',coalesce(d.supplier,''),
    'supplierClaim',d.claim_at is not null,
    'supplierConfirmed',d.confirm_at is not null,
    'supplier',jsonb_build_object('name',coalesce(d.claim_supplier,''),'date',d.claim_date,'note',coalesce(d.claim_note,''),
      'reference',coalesce(d.claim_ref,''),
      'claimAt',d.claim_at,'claimBy',d.claim_name,'confirmAt',d.confirm_at,'confirmBy',d.confirm_name,
      'receivedAt',d.sc_received_at,'receivedBy',d.sc_received_name,
      'undoAt',d.sc_undo_at,'undoBy',d.sc_undo_name,
      'status',case when d.confirm_at is null then null when d.sc_received_at is null then 'Pending' else 'Received' end),
    'flow',wlf_private.damage_flow_status(d),'warranty',wlf_private.damage_warranty(d.form_values),
    'items',coalesce((select jsonb_agg(wlf_private.damage_item_json(i) order by i.position)
                        from wlf_private.damage_items i where i.demand_id=d.request_id),
             jsonb_build_array(jsonb_build_object('id',null,'position',1,'itemName',d.item_name,'itemCode',d.item_code,
               'itemSpec',d.item_spec,'quantity',d.quantity,'itemPrice',d.item_price,'supplier',coalesce(d.supplier,''),
               'stage',case when d.received_at is null then 'Demand' else 'In Process' end)))
  )
$$;

create or replace function wlf_private.damage_item_prepare(x jsonb, n integer) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  q text := btrim(coalesce(x->>'quantity',''));
  y jsonb;
  c wlf_private.hw_catalogue;
  nm text;
begin
  if jsonb_typeof(x) is distinct from 'object' then raise exception 'Item %: invalid item.', n; end if;
  if q !~ '^[0-9]{1,6}$' or q::integer<1 then raise exception 'Item %: quantity must be a whole number from 1 to 999999.', n; end if;
  y := wlf_private.hw_demand_prepare(x);
  nm := btrim(coalesce(y->>'itemName',''));
  if length(nm) not between 1 and 180 then raise exception 'Item %: enter an item name of up to 180 characters.', n; end if;
  if length(coalesce(y->>'itemCode',''))>120 or length(coalesce(y->>'itemSpec',''))>240 then
    raise exception 'Item %: item code or model/spec is too long.', n;
  end if;
  if nullif(y->>'catalogId','') is not null then
    select * into c from wlf_private.hw_catalogue where id=(y->>'catalogId')::uuid;
  end if;
  return jsonb_build_object('itemName',nm,'itemCode',btrim(coalesce(y->>'itemCode','')),'itemSpec',btrim(coalesce(y->>'itemSpec','')),
    'quantity',q::integer,'catalogId',c.id,'model',c.model,'supplier',coalesce(c.supplier,y->>'supplierName'),'brand',c.brand,'price',coalesce(c.value,nullif(y->>'itemPrice','')::numeric));
end
$$;

-- ---------------------------------------------------------------- 6. the item steps (now with Waste Done)

create or replace function wlf_private.damage_item_act(p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  u public.wlf_profiles := wlf_private.me();
  act text := coalesce(p->>'action','');
  from_stage text; to_stage text; key text;
  ids uuid[];
  it wlf_private.damage_items;
  d wlf_private.damage_demands;
  n integer := 0;
  demands uuid[] := '{}';
begin
  if u.id is null or u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
  select f,t,k into from_stage,to_stage,key from (values
    ('send','In Process','Sent to Site','damage:send'),
    ('factory','Sent to Site','Repair Pending','damage:factory'),
    ('repair','Repair Pending','Repaired','damage:repair'),
    ('store','Repaired','In Warranty Store','damage:store'),
    ('waste','Repair Pending','Wasted','damage:waste'),
    ('wastedone','Wasted','Waste Done','damage:wastedone')) v(a,f,t,k) where v.a=act;
  if key is null then raise exception 'Unknown damage item step.'; end if;
  if not (u.role='Super Admin' or key=any(u.permissions)) then
    raise exception 'You do not have access to "%". Ask the Super Admin.', wlf_private.damage_action_label(act);
  end if;
  if jsonb_typeof(p->'ids') is distinct from 'array' or jsonb_array_length(p->'ids') not between 1 and 60 then
    raise exception 'Select 1 to 60 items.';
  end if;
  ids := array(select distinct (x)::uuid from jsonb_array_elements_text(p->'ids') x);
  for it in select * from wlf_private.damage_items where id=any(ids) order by demand_id, position for update loop
    n := n+1;
    select * into d from wlf_private.damage_demands where request_id=it.demand_id;
    if not found then raise exception 'Damage demand not found. Refresh the list.'; end if;
    if d.received_at is null then raise exception 'Receive the demand first.'; end if;
    if not (it.demand_id=any(demands)) then demands := demands||it.demand_id; end if;
    if it.stage=to_stage then continue; end if;   -- already done (double click or another user)
    if it.stage<>from_stage then
      raise exception 'Item "%" is now %. Refresh and try again.', it.item_name,
        case it.stage when 'Demand' then 'Pending' when 'Repair Pending' then 'Pending in Damage Repair' else it.stage end;
    end if;
    update wlf_private.damage_items set stage=to_stage,
      sent_at=case when act='send' then now() else sent_at end,
      sent_by=case when act='send' then u.id else sent_by end,
      sent_name=case when act='send' then u.name else sent_name end,
      factory_at=case when act='factory' then now() else factory_at end,
      factory_by=case when act='factory' then u.id else factory_by end,
      factory_name=case when act='factory' then u.name else factory_name end,
      repaired_at=case when act='repair' then now() else repaired_at end,
      repaired_by=case when act='repair' then u.id else repaired_by end,
      repaired_name=case when act='repair' then u.name else repaired_name end,
      store_at=case when act='store' then now() else store_at end,
      store_by=case when act='store' then u.id else store_by end,
      store_name=case when act='store' then u.name else store_name end,
      wasted_at=case when act='waste' then now() else wasted_at end,
      wasted_by=case when act='waste' then u.id else wasted_by end,
      wasted_name=case when act='waste' then u.name else wasted_name end,
      waste_done_at=case when act='wastedone' then now() else waste_done_at end,
      waste_done_by=case when act='wastedone' then u.id else waste_done_by end,
      waste_done_name=case when act='wastedone' then u.name else waste_done_name end
     where id=it.id;
    insert into wlf_private.damage_item_events(item_id,demand_id,action,from_stage,to_stage,actor,actor_name)
      values (it.id,it.demand_id,act,from_stage,to_stage,u.id,u.name);
  end loop;
  if n<>cardinality(ids) then raise exception 'Item not found. Refresh the list.'; end if;
  return jsonb_build_object('done',n,'demands',coalesce((select jsonb_agg(wlf_private.damage_demand_full(x)) from unnest(demands) x),'[]'::jsonb));
end
$$;

-- Super Admin: one step back for an item

create or replace function wlf_private.damage_item_undo(p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  u public.wlf_profiles := wlf_private.me();
  it wlf_private.damage_items;
  e wlf_private.damage_item_events;
begin
  if u.role is distinct from 'Super Admin' or u.status is distinct from 'Approved' then raise exception 'Only the Super Admin can undo a step.'; end if;
  select * into it from wlf_private.damage_items where id=nullif(p->>'id','')::uuid for update;
  if not found then raise exception 'Item not found. Refresh the list.'; end if;
  select * into e from wlf_private.damage_item_events
   where item_id=it.id and undone_at is null and action in ('send','factory','repair','store','waste','wastedone') order by id desc limit 1;
  if not found then raise exception 'Nothing to undo for this item.'; end if;
  if it.stage<>e.to_stage then raise exception 'This item changed. Refresh and try again.'; end if;
  update wlf_private.damage_items set stage=e.from_stage,
    sent_at=case when e.action='send' then null else sent_at end,
    sent_by=case when e.action='send' then null else sent_by end,
    sent_name=case when e.action='send' then null else sent_name end,
    factory_at=case when e.action='factory' then null else factory_at end,
    factory_by=case when e.action='factory' then null else factory_by end,
    factory_name=case when e.action='factory' then null else factory_name end,
    repaired_at=case when e.action='repair' then null else repaired_at end,
    repaired_by=case when e.action='repair' then null else repaired_by end,
    repaired_name=case when e.action='repair' then null else repaired_name end,
    store_at=case when e.action='store' then null else store_at end,
    store_by=case when e.action='store' then null else store_by end,
    store_name=case when e.action='store' then null else store_name end,
    wasted_at=case when e.action='waste' then null else wasted_at end,
    wasted_by=case when e.action='waste' then null else wasted_by end,
    wasted_name=case when e.action='waste' then null else wasted_name end,
    waste_done_at=case when e.action='wastedone' then null else waste_done_at end,
    waste_done_by=case when e.action='wastedone' then null else waste_done_by end,
    waste_done_name=case when e.action='wastedone' then null else waste_done_name end
   where id=it.id;
  update wlf_private.damage_item_events set undone_at=now(),undone_name=u.name where id=e.id;
  insert into wlf_private.damage_item_events(item_id,demand_id,action,from_stage,to_stage,actor,actor_name)
    values (it.id,it.demand_id,'undo',e.to_stage,e.from_stage,u.id,u.name);
  return jsonb_build_object('undone',wlf_private.damage_action_label(e.action),'stage',e.from_stage,
    'demands',jsonb_build_array(wlf_private.damage_demand_full(it.demand_id)));
end
$$;

-- ---------------------------------------------------------------- 7. Damage Repair and Damage Waste lists (warranty filter, waste done)

create or replace function wlf_private.damage_flow(p jsonb, report boolean) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  u public.wlf_profiles := wlf_private.me();
  sup boolean := u.role='Super Admin';
  vw text := coalesce(p->>'view','repair');
  st text := coalesce(p->>'status','');
  f date := nullif(p->>'from','')::date;
  t date := nullif(p->>'to','')::date;
  t_from timestamptz; t_to timestamptz;
  q text := lower(left(btrim(coalesce(p->>'query','')),200));
  cat text := coalesce(p->>'category','');
  wf text := coalesce(p->>'warranty','');
  comp text := lower(btrim(coalesce(p->>'component','')));
  skip integer := greatest(coalesce(nullif(p->>'cursor','')::integer,0),0);
  lim integer := case when report then 2500 else 50 end;
  stages text[];
  result jsonb;
begin
  if u.id is null or u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
  if vw='repair' then
    if not (sup or u.permissions && array['damage:repair:view','damage:repair','damage:store','damage:waste']) then
      raise exception 'Damage Repair access required. Ask the Super Admin.';
    end if;
    stages := case when st in ('Repair Pending','Repaired','In Warranty Store') then array[st] else array['Repair Pending','Repaired','In Warranty Store'] end;
  elsif vw='waste' then
    if not (sup or u.permissions && array['damage:waste:view','damage:waste','damage:wastedone']) then
      raise exception 'Damage Waste access required. Ask the Super Admin.';
    end if;
    stages := case when st in ('Wasted','Waste Done') then array[st] else array['Wasted','Waste Done'] end;
  else
    raise exception 'Unknown list.';
  end if;
  if f>t then raise exception 'From date must be on or before To date.'; end if;
  t_from := coalesce(f::timestamp at time zone 'Asia/Dhaka','-infinity'::timestamptz);
  t_to := coalesce((t+1)::timestamp at time zone 'Asia/Dhaka','infinity'::timestamptz);

  with base as materialized (
    select i.*, d.demand_no, d.category, d.project, d.lift_id, d.request_reference, wlf_private.damage_warranty(d.form_values) warranty
      from wlf_private.damage_items i join wlf_private.damage_demands d on d.request_id=i.demand_id
     where (cat='' or d.category=cat)
       and wlf_private.damage_warranty_match(d.form_values,wf)
       and (comp='' or lower(i.item_name)=comp)
       and (q='' or position(q in lower('dd-'||d.demand_no||' '||d.project||' '||d.lift_id||' '||i.item_name||' '||d.request_reference))>0)
  ), listed as materialized (
    select b.* from base b
     where b.stage=any(stages)
       and (case when vw='waste' then b.wasted_at else b.factory_at end) >= t_from
       and (case when vw='waste' then b.wasted_at else b.factory_at end) < t_to
  ), page as (
    select * from listed order by (case when vw='waste' then wasted_at else factory_at end) desc, demand_no desc, position
     offset skip limit lim
  ), comps as (
    select min(item_name) component,
      coalesce(sum(quantity) filter (where factory_at>=t_from and factory_at<t_to),0) received,
      coalesce(sum(quantity) filter (where stage='Repair Pending' and factory_at>=t_from and factory_at<t_to),0) pending,
      coalesce(sum(quantity) filter (where stage in ('Repaired','In Warranty Store') and repaired_at>=t_from and repaired_at<t_to),0) repaired,
      coalesce(sum(quantity) filter (where stage='In Warranty Store' and store_at>=t_from and store_at<t_to),0) store,
      coalesce(sum(quantity) filter (where stage in ('Wasted','Waste Done') and wasted_at>=t_from and wasted_at<t_to),0) wasted
      from base group by lower(item_name)
  )
  select jsonb_build_object(
    'rows',coalesce((select jsonb_agg(wlf_private.damage_item_json(x) || jsonb_build_object(
          'demandId',z.demand_id,'reference','DD-'||z.demand_no,'category',z.category,'project',z.project,'lift',z.lift_id,
          'requestReference',z.request_reference,'warranty',z.warranty)
        order by (case when vw='waste' then z.wasted_at else z.factory_at end) desc, z.demand_no desc, z.position)
      from page z join wlf_private.damage_items x on x.id=z.id),'[]'::jsonb),
    'total',(select count(*) from listed),
    'units',(select coalesce(sum(quantity),0) from listed),
    'nextCursor',case when (select count(*) from listed)>skip+lim then (skip+lim)::text else '' end,
    'stats',jsonb_build_object(
      'sent',(select coalesce(sum(quantity),0) from base where sent_at>=t_from and sent_at<t_to),
      'received',(select coalesce(sum(quantity),0) from base where factory_at>=t_from and factory_at<t_to),
      'pending',(select coalesce(sum(quantity),0) from base where stage='Repair Pending' and factory_at>=t_from and factory_at<t_to),
      'repaired',(select coalesce(sum(quantity),0) from base where stage in ('Repaired','In Warranty Store') and repaired_at>=t_from and repaired_at<t_to),
      'store',(select coalesce(sum(quantity),0) from base where stage='In Warranty Store' and store_at>=t_from and store_at<t_to),
      'wasted',(select coalesce(sum(quantity),0) from base where stage in ('Wasted','Waste Done') and wasted_at>=t_from and wasted_at<t_to),
      'wastePending',(select coalesce(sum(quantity),0) from base where stage='Wasted' and wasted_at>=t_from and wasted_at<t_to),
      'wasteDone',(select coalesce(sum(quantity),0) from base where stage='Waste Done' and wasted_at>=t_from and wasted_at<t_to),
      'wastedDemands',(select count(distinct demand_id) from base where stage in ('Wasted','Waste Done') and wasted_at>=t_from and wasted_at<t_to)),
    'warrantyUnits',jsonb_build_object(
      'warranty',(select coalesce(sum(quantity),0) from listed where warranty='Warranty'),
      'nonWarranty',(select coalesce(sum(quantity),0) from listed where warranty='Non-warranty'),
      'notSpecified',(select coalesce(sum(quantity),0) from listed where warranty='')),
    'components',coalesce((select jsonb_agg(to_jsonb(c) order by c.received desc, c.wasted desc, lower(c.component)) from comps c
                            where c.received>0 or c.wasted>0 or c.repaired>0),'[]'::jsonb),
    'componentOptions',coalesce((select jsonb_agg(x order by lower(x)) from (select min(i.item_name) x from wlf_private.damage_items i
                            where i.stage in ('Repair Pending','Repaired','In Warranty Store','Wasted') group by lower(i.item_name)) o),'[]'::jsonb),
    'can',jsonb_build_object('repair',sup or 'damage:repair'=any(u.permissions),'store',sup or 'damage:store'=any(u.permissions),
                             'waste',sup or 'damage:waste'=any(u.permissions),
                             'wastedone',sup or 'damage:wastedone'=any(u.permissions),'undo',sup)
  ) into result;
  if report and (result->>'total')::integer>lim then
    raise exception 'More than 2500 items match. Select a shorter date range or more filters.';
  end if;
  return result;
end
$$;

-- Damage Demand dashboard: damaged units and the component chart count every item of a demand

create or replace function wlf_private.damage_item_stats(p jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  from_date date := nullif(p->>'from','')::date;
  to_date date := nullif(p->>'to','')::date;
  result jsonb;
begin
  with dm as materialized (
    select dmd.request_id, wlf_private.damage_warranty(dmd.form_values) warranty from wlf_private.damage_demands dmd
    where (from_date is null or dmd.created_at >= from_date::timestamp at time zone 'Asia/Dhaka')
      and (to_date is null or dmd.created_at < (to_date+1)::timestamp at time zone 'Asia/Dhaka')
      and (coalesce(p->>'category','')='' or dmd.category=p->>'category')
      and (coalesce(p->>'status','')='' or p->>'status'=case when dmd.received_at is null then 'Pending' else 'Received' end)
      and position(lower(left(btrim(coalesce(p->>'lift','')),200)) in lower(dmd.lift_id))>0
      and position(lower(left(btrim(coalesce(p->>'project','')),200)) in lower(dmd.project))>0
      and wlf_private.damage_filter_choice(dmd.controllers,p->>'controller')
      and wlf_private.damage_filter_choice(dmd.problem_categories,p->>'problemCategory')
      and wlf_private.damage_filter_choice(array[dmd.item_name],p->>'component')
      and wlf_private.damage_warranty_match(dmd.form_values,p->>'warranty')
  ), its as (
    select i.item_name, i.quantity, i.demand_id, dm.warranty from wlf_private.damage_items i join dm on dm.request_id=i.demand_id
  ), tot as (select coalesce(sum(quantity),0) units from its),
  comps as (select min(item_name) component, sum(quantity) units, count(distinct demand_id) demands from its group by lower(item_name))
  select jsonb_build_object('units',tot.units,'warrantyUnits',jsonb_build_object(
      'warranty',(select coalesce(sum(quantity),0) from its where warranty='Warranty'),
      'nonWarranty',(select coalesce(sum(quantity),0) from its where warranty='Non-warranty'),
      'notSpecified',(select coalesce(sum(quantity),0) from its where warranty='')),'components',coalesce((select jsonb_agg(jsonb_build_object(
      'label',c.component,'units',c.units,'demands',c.demands,'percentage',round(c.units*100.0/nullif(tot.units,0),2))
      order by c.units desc, lower(c.component)) from comps c),'[]'::jsonb))
  into result from tot;
  return result;
end
$$;

-- ---------------------------------------------------------------- 8. Damage Demand list, dashboard and report: warranty filter

create or replace function wlf_private.damage_demands_api(a text,p jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare
  u public.wlf_profiles := wlf_private.me();
  demand_access boolean := u.role='Super Admin' or 'damage:demand'=any(u.permissions);
  report_access boolean := u.role='Super Admin' or 'damage:dashboard'=any(u.permissions);
  receive_access boolean := demand_access and 'damage:receive'=any(u.permissions);
  d wlf_private.damage_demands;
  from_date date;
  to_date date;
  cursor_no bigint;
  page_size integer := case when a='getDamageReport' then 2500 else 25 end;
  include_stats boolean := a in ('getDamageDashboard','getDamageReport');
  result jsonb;
begin
  if a='receiveDamageDemand' then
    if not receive_access then raise exception 'Demand and Dispatch Receive permissions are required.'; end if;
    update wlf_private.damage_demands set received_at=now(),received_by=u.id,received_name=u.name
      where request_id=(p->>'id')::uuid and received_at is null returning * into d;
    if not found then
      select * into d from wlf_private.damage_demands where request_id=(p->>'id')::uuid;
      if not found then raise exception 'Damage demand not found.'; end if;
      if d.received_by is distinct from u.id then raise exception 'Already received by Dispatch. Refresh the list.'; end if;
    end if;
    return wlf_private.damage_demand_detail(d);
  end if;

  if include_stats then
    if not report_access then raise exception 'Damage Demand Dashboard access required.'; end if;
  elsif not demand_access then
    raise exception 'Damage Demand access required.';
  end if;
  if a='getDamageDemand' then
    select * into d from wlf_private.damage_demands where request_id=(p->>'id')::uuid;
    if not found then raise exception 'Damage demand not found.'; end if;
    return wlf_private.damage_demand_detail(d);
  end if;

  from_date := nullif(p->>'from','')::date;
  to_date := nullif(p->>'to','')::date;
  if from_date>to_date then raise exception 'From date must be on or before To date.'; end if;
  if a<>'getDamageReport' then cursor_no := nullif(p->>'cursor','')::bigint; end if;

  with filtered as materialized (
    select dmd.* from wlf_private.damage_demands dmd
    where (from_date is null or dmd.created_at >= from_date::timestamp at time zone 'Asia/Dhaka')
      and (to_date is null or dmd.created_at < (to_date+1)::timestamp at time zone 'Asia/Dhaka')
      and (coalesce(p->>'category','')='' or dmd.category=p->>'category')
      and (coalesce(p->>'status','')='' or p->>'status'=case when dmd.received_at is null then 'Pending' else 'Received' end)
      and position(lower(left(btrim(coalesce(p->>'lift','')),200)) in lower(dmd.lift_id))>0
      and position(lower(left(btrim(coalesce(p->>'project','')),200)) in lower(dmd.project))>0
      and wlf_private.damage_filter_choice(dmd.controllers,p->>'controller')
      and wlf_private.damage_filter_choice(dmd.problem_categories,p->>'problemCategory')
      and wlf_private.damage_filter_choice(array[dmd.item_name],p->>'component')
      and wlf_private.damage_warranty_match(dmd.form_values,p->>'warranty')
  ), page as materialized (
    select f.* from filtered f where cursor_no is null or f.demand_no<cursor_no
    order by f.demand_no desc limit page_size
  ), counts as (
    select count(*) as total,count(*) filter (where received_at is null) as pending,coalesce(sum(quantity),0) as units
    from filtered
  ), components as (
    select min(item_name) as component,sum(quantity) as units,count(*) as demands
    from filtered group by lower(item_name)
  )
  select jsonb_build_object(
    'rows',coalesce((select jsonb_agg(wlf_private.damage_demand_row(page) order by page.demand_no desc) from page),'[]'),
    'total',counts.total,
    'nextCursor',case when exists(select 1 from filtered where demand_no<(select min(demand_no) from page))
      then (select min(demand_no)::text from page) end
  ) || case when include_stats then jsonb_build_object(
    'pending',counts.pending,'received',counts.total-counts.pending,'units',counts.units,
    'components',coalesce((select jsonb_agg(jsonb_build_object(
      'label',c.component,'units',c.units,'demands',c.demands,
      'percentage',round(c.units*100.0/nullif(counts.units,0),2)
    ) order by c.units desc,lower(c.component)) from components c),'[]')
  ) else '{}'::jsonb end
  into result from counts;

  if a='getDamageReport' and (result->>'total')::bigint>page_size then
    raise exception 'More than 2500 demands match. Select a shorter date range or additional filters.';
  end if;
  if a='getDamageDashboard' then result := result||jsonb_build_object('facets',wlf_private.damage_facets()); end if;
  return result;
end
$$;


-- ---------------------------------------------------------------- 9. access catalog
do $r$ begin
  if to_regprocedure('wlf_private.catalog_before_v293()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v293;
  end if;
end $r$;

create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(case when e->>'key'='damage:repair' then jsonb_set(e,'{label}','"Damage Repair · Repair Done"'::jsonb) else e end order by o),'[]'::jsonb)
         || '[{"key":"damage:wastedone","label":"Damage Waste · Waste Done","group":"Damage Waste"}]'::jsonb
    from jsonb_array_elements(wlf_private.catalog_before_v293()) with ordinality t(e,o)
$$;

-- ---------------------------------------------------------------- 10. RPC wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v293(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v293;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  u public.wlf_profiles;
  result jsonb;
begin
  if a in ('damageItemStep','undoDamageItem','undoDamageReceive','getDamageFlow','getDamageFlowReport') then
    if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid request.'; end if;
    if a='damageItemStep' then return wlf_private.damage_item_act(p); end if;
    if a='undoDamageItem' then return wlf_private.damage_item_undo(p); end if;
    if a='undoDamageReceive' then return wlf_private.damage_receive_undo(p); end if;
    if a='getDamageFlow' then return wlf_private.damage_flow(p,false); end if;
    return wlf_private.damage_flow(p,true);
  end if;

  result := wlf_private.rpc_before_v293(a,args);

  if a='getNavBadges' and jsonb_typeof(result)='object' then
    u := wlf_private.me();
    result := result || jsonb_build_object(
      'repairPending',case when u.role='Super Admin' or u.permissions && array['damage:repair:view','damage:repair','damage:store','damage:waste'] then
        (select count(*) from wlf_private.damage_items i where i.stage='Repair Pending') end,
      'wastePending',case when u.role='Super Admin' or u.permissions && array['damage:waste:view','damage:waste','damage:wastedone'] then
        (select count(*) from wlf_private.damage_items i where i.stage='Wasted') end);
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.9.3');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.damage_warranty(jsonb), wlf_private.damage_warranty_match(jsonb,text) from public, anon, authenticated;
revoke all on function wlf_private.support_closed(text) from public, anon, authenticated;
revoke all on function wlf_private.hw_demand_prepare(jsonb), wlf_private.hw_demand_after(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.damage_action_label(text) from public, anon, authenticated;
revoke all on function wlf_private.damage_item_json(wlf_private.damage_items) from public, anon, authenticated;
revoke all on function wlf_private.damage_flow_status(wlf_private.damage_demands) from public, anon, authenticated;
revoke all on function wlf_private.damage_item_prepare(jsonb,integer) from public, anon, authenticated;
revoke all on function wlf_private.damage_item_act(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.damage_item_undo(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.damage_flow(jsonb,boolean) from public, anon, authenticated;
revoke all on function wlf_private.damage_item_stats(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.damage_demand_row(wlf_private.damage_demands) from public, anon, authenticated;
revoke all on function wlf_private.damage_demands_api(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.catalog_before_v293() from public, anon, authenticated;
revoke all on function wlf_private.rpc_before_v293(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

commit;

select to_regprocedure('wlf_private.rpc_before_v293(text,jsonb)') is not null as v293_ready,
       wlf_private.support_closed('Not Solved') as not_solved_closed,
       exists (select 1 from jsonb_array_elements(wlf_private.catalog()) e where e->>'key'='damage:wastedone') as tick_ready;
