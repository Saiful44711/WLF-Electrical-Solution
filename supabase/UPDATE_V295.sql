-- =====================================================================
-- WLF Electrical Solution v2.9.5
--   * Lift History (new menu under Technical Support, its own access tick "lift:history"): every support request,
--     damage demand with its items and supplier claim, and the QMS record of one lift, plus "Repeat problems":
--     lifts with several support requests in the last 30 / 90 / 180 days.
--   * Test mark: the Super Admin marks a support request as a test. Test entries stay in the lists (with a TEST label)
--     and in the backups, but are left out of the Technical Support report and Excel, the monthly reports,
--     the Damage Demand dashboard / report and the Damage Repair / Waste totals and Excel.
--   * Damage push notifications: Receive at Factory -> people with Damage Repair access; Waste -> people with the
--     Waste Done tick; Send to Site -> the person who raised the support request.
--   * Damage quality analysis: damaged pieces and cost by component and by supplier, warranty / non-warranty.
--   * Every earlier record keeps its data. Re-runnable.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v294(text,jsonb)') is null then
    raise exception 'apply UPDATE_V294.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. test mark
alter table public.wlf_requests add column if not exists is_test boolean not null default false;
create index if not exists wlf_requests_test_idx on public.wlf_requests(id) where is_test;

create or replace function wlf_private.request_is_test(rid uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select coalesce((select r.is_test from public.wlf_requests r where r.id=rid),false)
$$;

-- reports leave tests out; the Technical Support list (order 'open') shows them
do $r$ begin
  if to_regprocedure('wlf_private.filtered_before_v295(jsonb)') is null then
    alter function wlf_private.filtered(jsonb) rename to filtered_before_v295;
  end if;
  if to_regprocedure('wlf_private.support_report_rows_before_v295(jsonb)') is null then
    alter function wlf_private.support_report_rows(jsonb) rename to support_report_rows_before_v295;
  end if;
  if to_regprocedure('wlf_private.report_data_before_v295(text,date)') is null then
    alter function wlf_private.report_data(text,date) rename to report_data_before_v295;
  end if;
end $r$;

create or replace function wlf_private.filtered(f jsonb)
returns setof public.wlf_requests language sql stable security definer set search_path='' as $$
  select r.* from wlf_private.filtered_before_v295(f) r
  where f->>'order'='open' or f->>'tests'='include' or not r.is_test
  order by case when f->>'order'='open' then wlf_private.support_rank(r.status) else 0 end,
           case when f->>'order'='open' and r.status='Pending' then r.created_at end asc nulls last,
           r.updated_at desc, r.id
$$;

create or replace function wlf_private.support_report_rows(f jsonb) returns setof public.wlf_requests
language sql stable security definer set search_path='' as $$
  select r.* from wlf_private.support_report_rows_before_v295(f) r where not r.is_test order by r.updated_at desc, r.id
$$;

create or replace function wlf_private.report_data(kind text, mon date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare out jsonb;
begin
  out := wlf_private.report_data_before_v295(kind,mon);
  if kind in ('support','damage') and jsonb_typeof(out->'records')='array' then
    out := jsonb_set(out,'{records}',coalesce((
      select jsonb_agg(r order by o) from jsonb_array_elements(out->'records') with ordinality t(r,o)
       where not exists(select 1 from public.wlf_requests q where q.is_test and q.reference=r->>'reference')
         and not exists(select 1 from wlf_private.damage_demands d join public.wlf_requests q on q.id=d.request_id
                         where q.is_test and 'DD-'||d.demand_no=r->>'reference')),'[]'::jsonb));
  end if;
  return out;
end
$$;

-- ---------------------------------------------------------------- 2. damage lists, dashboard and report without test entries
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
    'flow',wlf_private.damage_flow_status(d),'warranty',wlf_private.damage_warranty(d.form_values),'test',wlf_private.request_is_test(d.request_id),
    'items',coalesce((select jsonb_agg(wlf_private.damage_item_json(i) order by i.position)
                        from wlf_private.damage_items i where i.demand_id=d.request_id),
             jsonb_build_array(jsonb_build_object('id',null,'position',1,'itemName',d.item_name,'itemCode',d.item_code,
               'itemSpec',d.item_spec,'quantity',d.quantity,'itemPrice',d.item_price,'supplier',coalesce(d.supplier,''),
               'stage',case when d.received_at is null then 'Demand' else 'In Process' end)))
  )
$$;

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
    select i.*, d.demand_no, d.category, d.project, d.lift_id, d.request_reference, wlf_private.damage_warranty(d.form_values) warranty,
           wlf_private.request_is_test(d.request_id) tst
      from wlf_private.damage_items i join wlf_private.damage_demands d on d.request_id=i.demand_id
     where (cat='' or d.category=cat)
       and wlf_private.damage_warranty_match(d.form_values,wf)
       and (comp='' or lower(i.item_name)=comp)
       and (q='' or position(q in lower('dd-'||d.demand_no||' '||d.project||' '||d.lift_id||' '||i.item_name||' '||d.request_reference))>0)
  ), live_items as materialized (
    select * from base where not tst
  ), listed as materialized (
    select b.* from base b
     where b.stage=any(stages) and (not report or not b.tst)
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
      from live_items group by lower(item_name)
  )
  select jsonb_build_object(
    'rows',coalesce((select jsonb_agg(wlf_private.damage_item_json(x) || jsonb_build_object(
          'demandId',z.demand_id,'reference','DD-'||z.demand_no,'category',z.category,'project',z.project,'lift',z.lift_id,
          'requestReference',z.request_reference,'warranty',z.warranty,'test',z.tst)
        order by (case when vw='waste' then z.wasted_at else z.factory_at end) desc, z.demand_no desc, z.position)
      from page z join wlf_private.damage_items x on x.id=z.id),'[]'::jsonb),
    'total',(select count(*) from listed),
    'units',(select coalesce(sum(quantity),0) from listed),
    'nextCursor',case when (select count(*) from listed)>skip+lim then (skip+lim)::text else '' end,
    'stats',jsonb_build_object(
      'sent',(select coalesce(sum(quantity),0) from live_items where sent_at>=t_from and sent_at<t_to),
      'received',(select coalesce(sum(quantity),0) from live_items where factory_at>=t_from and factory_at<t_to),
      'pending',(select coalesce(sum(quantity),0) from live_items where stage='Repair Pending' and factory_at>=t_from and factory_at<t_to),
      'repaired',(select coalesce(sum(quantity),0) from live_items where stage in ('Repaired','In Warranty Store') and repaired_at>=t_from and repaired_at<t_to),
      'store',(select coalesce(sum(quantity),0) from live_items where stage='In Warranty Store' and store_at>=t_from and store_at<t_to),
      'wasted',(select coalesce(sum(quantity),0) from live_items where stage in ('Wasted','Waste Done') and wasted_at>=t_from and wasted_at<t_to),
      'wastePending',(select coalesce(sum(quantity),0) from live_items where stage='Wasted' and wasted_at>=t_from and wasted_at<t_to),
      'wasteDone',(select coalesce(sum(quantity),0) from live_items where stage='Waste Done' and wasted_at>=t_from and wasted_at<t_to),
      'wastedDemands',(select count(distinct demand_id) from live_items where stage in ('Wasted','Waste Done') and wasted_at>=t_from and wasted_at<t_to)),
    'warrantyUnits',jsonb_build_object(
      'warranty',(select coalesce(sum(quantity),0) from listed where not tst and warranty='Warranty'),
      'nonWarranty',(select coalesce(sum(quantity),0) from listed where not tst and warranty='Non-warranty'),
      'notSpecified',(select coalesce(sum(quantity),0) from listed where not tst and warranty='')),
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
      and not wlf_private.request_is_test(dmd.request_id)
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
      and (not include_stats or not wlf_private.request_is_test(dmd.request_id))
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

-- ---------------------------------------------------------------- 3. Lift History
create or replace function wlf_private.lift_key(v text) returns text
language sql immutable set search_path='' as $$ select lower(btrim(coalesce(v,''))) $$;

create or replace function wlf_private.request_lift(r public.wlf_requests) returns text
language sql immutable set search_path='' as $$
  select btrim(coalesce(nullif(r.values->>'lift',''),nullif(r.values->>'field_1369800003',''),''))
$$;

create or replace function wlf_private.lift_history(p jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  u public.wlf_profiles := wlf_private.me();
  sup boolean := u.role='Super Admin';
  k text := wlf_private.lift_key(left(p->>'lift',80));
  q text := lower(btrim(left(coalesce(p->>'query',p->>'lift',''),80)));
  dmg boolean := sup or u.permissions && array['damage:demand','damage:dashboard'];
  sup_claim boolean := sup or u.permissions && array['supplier:view','supplier:claim','supplier:confirm','supplier:receive'];
  qms boolean := sup or u.permissions && array['qms:view','qms:components'];
  reqs jsonb; dms jsonb; lifts jsonb; cands jsonb;
begin
  if k='' and q='' then raise exception 'Enter a Lift ID or a project name.'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'reference',r.reference,'category',r.category,'status',r.status,
      'project',coalesce(r.values->>'project',''),'problem',coalesce(r.values->>'problem',''),
      'requester',coalesce(wlf_private.person_label(r.created_by),''),'assignedTo',coalesce(wlf_private.person_label(r.assigned_to),''),
      'solvedBy',coalesce(wlf_private.person_label(r.solved_by),''),'createdAt',r.created_at,'solvedAt',r.solved_at,
      'solution',left(coalesce(r.solution,''),600),'test',r.is_test) order by r.created_at desc),'[]'::jsonb) into reqs
    from public.wlf_requests r
   where r.deleted_at is null and wlf_private.visible(r.category,r.created_by) and wlf_private.lift_key(wlf_private.request_lift(r))=k;
  if dmg then
    select coalesce(jsonb_agg(jsonb_build_object('id',d.request_id,'reference','DD-'||d.demand_no,'requestReference',d.request_reference,
        'category',d.category,'project',d.project,'createdAt',d.created_at,'flow',wlf_private.damage_flow_status(d),
        'warranty',wlf_private.damage_warranty(d.form_values),'items',wlf_private.damage_items_export(d.request_id),
        'test',wlf_private.request_is_test(d.request_id),
        'claim',case when sup_claim then jsonb_build_object('claimed',d.claim_at is not null,'claimAt',d.claim_at,'supplier',coalesce(d.claim_supplier,''),
          'confirmed',d.confirm_at is not null,'received',d.sc_received_at is not null) end) order by d.created_at desc),'[]'::jsonb) into dms
      from wlf_private.damage_demands d where wlf_private.lift_key(d.lift_id)=k;
  end if;
  if qms then
    select coalesce(jsonb_agg(jsonb_build_object('liftId',l.lift_id,'project',l.project,'address',l.address,'system',l.system,
        'controllerModel',l.controller_model,'motorType',l.motor_type,'deliveryDate',l.delivery_date,'createdAt',l.created_at)),'[]'::jsonb) into lifts
      from wlf_private.qms_lifts l where l.deleted_at is null and wlf_private.lift_key(l.lift_id)=k;
  end if;
  -- nothing for this Lift ID: offer the lifts whose ID or project matches the text
  if k='' or (jsonb_array_length(reqs)=0 and coalesce(jsonb_array_length(dms),0)=0 and coalesce(jsonb_array_length(lifts),0)=0) then
    select coalesce(jsonb_agg(jsonb_build_object('lift',c.lift,'project',c.project,'requests',c.n) order by c.n desc, c.lift),'[]'::jsonb) into cands
      from (select min(x.lift) lift, max(x.project) project, count(*) n from (
              select wlf_private.request_lift(r) lift, coalesce(r.values->>'project','') project
                from public.wlf_requests r where r.deleted_at is null and wlf_private.visible(r.category,r.created_by)
              union all
              select l.lift_id, l.project from wlf_private.qms_lifts l where qms and l.deleted_at is null
              union all
              select d.lift_id, d.project from wlf_private.damage_demands d where dmg) x
             where x.lift<>'' and q<>'' and (position(q in lower(x.lift))>0 or position(q in lower(x.project))>0)
             group by wlf_private.lift_key(x.lift) limit 30) c;
  end if;
  return jsonb_build_object('lift',coalesce(nullif(btrim(left(p->>'lift',80)),''),''),'requests',reqs,'damage',dms,'qms',lifts,
    'candidates',coalesce(cands,'[]'::jsonb),'can',jsonb_build_object('damage',dmg,'claim',sup_claim,'qms',qms),
    'summary',jsonb_build_object('requests',jsonb_array_length(reqs),
      'open',(select count(*) from jsonb_array_elements(reqs) e where e->>'status' in ('Pending','Received','Forwarded','Hold','Under Observation')),
      'damage',coalesce(jsonb_array_length(dms),0),
      'pieces',(select coalesce(sum((i->>'quantity')::int),0) from jsonb_array_elements(coalesce(dms,'[]'::jsonb)) e, jsonb_array_elements(e->'items') i),
      'lastAt',(select max(e->>'createdAt') from jsonb_array_elements(reqs) e)));
end
$$;

-- lifts with several support requests in the period (tests left out)
create or replace function wlf_private.repeat_lifts(p jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  u public.wlf_profiles := wlf_private.me();
  days integer := case when coalesce(p->>'days','') in ('30','90','180','365') then (p->>'days')::integer else 30 end;
  least_n integer := case when coalesce(p->>'min','') ~ '^[2-9]$' then (p->>'min')::integer else 2 end;
  dmg boolean := u.role='Super Admin' or u.permissions && array['damage:demand','damage:dashboard'];
begin
  return jsonb_build_object('days',days,'min',least_n,'rows',coalesce((select jsonb_agg(z order by (z->>'requests')::int desc, z->>'lastAt' desc) from (
    select jsonb_build_object('lift',min(wlf_private.request_lift(r)),'project',max(coalesce(r.values->>'project','')),
        'requests',count(*),'open',count(*) filter (where r.status in ('Pending','Received','Forwarded','Hold','Under Observation')),
        'teams',(select jsonb_agg(distinct c) from unnest(array_agg(r.category)) c),
        'problems',(select jsonb_agg(distinct x) from unnest(array_agg(nullif(coalesce(r.values->>'problem',''),''))) x where x is not null),
        'lastAt',max(r.created_at),
        'damage',case when dmg then (select count(*) from wlf_private.damage_demands d where wlf_private.lift_key(d.lift_id)=wlf_private.lift_key(min(wlf_private.request_lift(r)))
                   and d.created_at>=now()-make_interval(days=>days) and not wlf_private.request_is_test(d.request_id)) end) z
      from public.wlf_requests r
     where r.deleted_at is null and not r.is_test and wlf_private.visible(r.category,r.created_by)
       and r.created_at>=now()-make_interval(days=>days) and wlf_private.request_lift(r)<>''
     group by wlf_private.lift_key(wlf_private.request_lift(r))
    having count(*)>=least_n
     limit 200) s),'[]'::jsonb));
end
$$;

-- ---------------------------------------------------------------- 4. Damage quality: pieces and cost by component and supplier
create or replace function wlf_private.damage_quality(p jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  f date := nullif(p->>'from','')::date;
  t date := nullif(p->>'to','')::date;
begin
  if f>t then raise exception 'From date must be on or before To date.'; end if;
  return (with it as materialized (
    select i.item_name, coalesce(nullif(btrim(i.supplier),''),'Not set') supplier, i.quantity, i.item_price, i.demand_id,
           wlf_private.damage_warranty(d.form_values) w
      from wlf_private.damage_items i join wlf_private.damage_demands d on d.request_id=i.demand_id
     where (f is null or d.created_at >= f::timestamp at time zone 'Asia/Dhaka')
       and (t is null or d.created_at < (t+1)::timestamp at time zone 'Asia/Dhaka')
       and (coalesce(p->>'category','')='' or d.category=p->>'category')
       and wlf_private.damage_warranty_match(d.form_values,p->>'warranty')
       and not wlf_private.request_is_test(d.request_id)
  ), grp as (
    select min(item_name) component, supplier, sum(quantity) pieces, count(distinct demand_id) demands,
           coalesce(sum(quantity) filter (where w='Warranty'),0) warranty, coalesce(sum(quantity) filter (where w='Non-warranty'),0) non_warranty,
           coalesce(sum(quantity) filter (where w=''),0) not_specified,
           sum(quantity*item_price) cost, coalesce(sum(quantity) filter (where item_price is not null),0) priced
      from it group by lower(item_name), supplier
  ), sup as (
    select supplier, sum(quantity) pieces, count(distinct demand_id) demands, count(distinct lower(item_name)) components,
           coalesce(sum(quantity) filter (where w='Warranty'),0) warranty, coalesce(sum(quantity) filter (where w='Non-warranty'),0) non_warranty,
           sum(quantity*item_price) cost
      from it group by supplier
  )
  select jsonb_build_object(
    'rows',coalesce((select jsonb_agg(jsonb_build_object('component',g.component,'supplier',g.supplier,'pieces',g.pieces,'demands',g.demands,
        'warranty',g.warranty,'nonWarranty',g.non_warranty,'notSpecified',g.not_specified,'cost',g.cost,'priced',g.priced)
        order by g.pieces desc, lower(g.component)) from (select * from grp order by pieces desc limit 300) g),'[]'::jsonb),
    'suppliers',coalesce((select jsonb_agg(jsonb_build_object('supplier',s.supplier,'pieces',s.pieces,'demands',s.demands,'components',s.components,
        'warranty',s.warranty,'nonWarranty',s.non_warranty,'cost',s.cost) order by s.pieces desc, s.supplier) from sup s),'[]'::jsonb),
    'totals',jsonb_build_object('pieces',(select coalesce(sum(quantity),0) from it),'cost',(select sum(quantity*item_price) from it),
        'warranty',(select coalesce(sum(quantity),0) from it where w='Warranty'),'nonWarranty',(select coalesce(sum(quantity),0) from it where w='Non-warranty'),
        'unpriced',(select coalesce(sum(quantity),0) from it where item_price is null))));
end
$$;

-- ---------------------------------------------------------------- 5. push notifications for the damage steps
create or replace function wlf_private.damage_push(act text, ids uuid[], actor uuid) returns void
language plpgsql security definer set search_path='' as $$
declare n integer; refs text; names text; who record;
begin
  if act not in ('send','factory','waste') or ids is null then return; end if;
  select count(*), string_agg(distinct 'DD-'||d.demand_no, ', '), string_agg(distinct i.item_name, ', ')
    into n, refs, names
    from wlf_private.damage_items i join wlf_private.damage_demands d on d.request_id=i.demand_id where i.id=any(ids);
  if coalesce(n,0)=0 then return; end if;
  if act='factory' then
    for who in select p.id from public.wlf_profiles p where p.status='Approved' and p.id is distinct from actor
                and p.permissions && array['damage:repair','damage:repair:view','damage:waste','damage:store'] loop
      perform wlf_private.push_enqueue(who.id,'Damage item at factory',n||' item(s) waiting for repair · '||refs||' · '||names,'./#damage-repair');
    end loop;
  elsif act='waste' then
    for who in select p.id from public.wlf_profiles p where p.status='Approved' and p.id is distinct from actor
                and 'damage:wastedone'=any(p.permissions) loop
      perform wlf_private.push_enqueue(who.id,'Wasted item waiting for Waste Done',n||' item(s) · '||refs||' · '||names,'./#damage-waste');
    end loop;
  else
    for who in select distinct r.created_by id from wlf_private.damage_items i join wlf_private.damage_demands d on d.request_id=i.demand_id
                 join public.wlf_requests r on r.id=d.request_id where i.id=any(ids) and r.created_by is distinct from actor loop
      perform wlf_private.push_enqueue(who.id,'Damage item sent to site',names||' · '||refs,'./#technical');
    end loop;
  end if;
end
$$;

-- ---------------------------------------------------------------- 6. access list
do $r$ begin
  if to_regprocedure('wlf_private.catalog_before_v295()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v295;
  end if;
end $r$;

create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.catalog_before_v295()
      || '[{"key":"lift:history","label":"Lift History (full history of a lift and repeat problems)","group":"Lift History"}]'::jsonb
$$;

-- ---------------------------------------------------------------- 7. RPC wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v295(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v295;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  u public.wlf_profiles;
  result jsonb;
  r public.wlf_requests;
  step_ids uuid[];
begin
  if a in ('getLiftHistory','getRepeatLifts','setRequestTest','getDamageQuality') then
    if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid request.'; end if;
    u := wlf_private.me();
    if u.id is null or u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
    if a in ('getLiftHistory','getRepeatLifts') then
      if not (u.role='Super Admin' or 'lift:history'=any(u.permissions)) then raise exception 'Lift History access required. Ask the Super Admin.'; end if;
      if a='getLiftHistory' then return wlf_private.lift_history(p); end if;
      return wlf_private.repeat_lifts(p);
    end if;
    if a='getDamageQuality' then
      if not (u.role='Super Admin' or 'damage:dashboard'=any(u.permissions)) then raise exception 'Damage Demand Dashboard access required.'; end if;
      return wlf_private.damage_quality(p);
    end if;
    -- setRequestTest
    if u.role<>'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
    update public.wlf_requests set is_test=coalesce((p->>'test')::boolean,false)
     where id=nullif(p->>'id','')::uuid and deleted_at is null returning * into r;
    if not found then raise exception 'Support request not found. Refresh the list.'; end if;
    insert into wlf_private.admin_log(actor,actor_name,action,detail)
      values(u.id,coalesce(u.name,''),'setRequestTest',jsonb_build_object('reference',r.reference,'test',r.is_test));
    return jsonb_build_object('id',r.id,'reference',r.reference,'test',r.is_test);
  end if;

  if a='damageItemStep' and p->>'action' in ('send','factory','waste') then
    u := wlf_private.me();
    if jsonb_typeof(p->'ids')='array' then
      select array_agg(x::uuid) into step_ids from jsonb_array_elements_text(p->'ids') x where x ~* '^[0-9a-f-]{36}$';
    elsif coalesce(p->>'id','') ~* '^[0-9a-f-]{36}$' then
      step_ids := array[(p->>'id')::uuid];
    end if;
  end if;

  result := wlf_private.rpc_before_v295(a,args);

  if step_ids is not null then
    begin
      perform wlf_private.damage_push(p->>'action', step_ids, u.id);
    exception when others then null;   -- a notification problem never stops the step
    end;
  end if;

  -- the TEST label on the Technical Support lists and the request itself
  if a='getSupportWorkspace' and jsonb_typeof(result->'tickets')='array' then
    result := jsonb_set(result,'{tickets}',coalesce((select jsonb_agg(t||jsonb_build_object('isTest',coalesce(q.is_test,false)) order by o)
      from jsonb_array_elements(result->'tickets') with ordinality x(t,o) left join public.wlf_requests q on q.id::text=t->>'id'),'[]'::jsonb));
  elsif a='getSupportCards' and jsonb_typeof(result->'cards')='array' then
    result := jsonb_set(result,'{cards}',coalesce((select jsonb_agg(c||jsonb_build_object('isTest',coalesce(q.is_test,false)) order by o)
      from jsonb_array_elements(result->'cards') with ordinality x(c,o) left join public.wlf_requests q on q.id::text=c->>'id'),'[]'::jsonb));
  elsif a in ('getSupportRequest','transitionSupportRequest','editSupportRequest') and jsonb_typeof(result)='object' then
    if result ? 'reference' and result ? 'id' then
      result := result||jsonb_build_object('isTest',coalesce((select q.is_test from public.wlf_requests q where q.id::text=result->>'id'),false));
    elsif jsonb_typeof(result->'ticket')='object' then
      result := jsonb_set(result,'{ticket}',(result->'ticket')||jsonb_build_object('isTest',coalesce((select q.is_test from public.wlf_requests q where q.id::text=result->'ticket'->>'id'),false)));
    end if;
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.9.5');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.request_is_test(uuid), wlf_private.filtered(jsonb), wlf_private.filtered_before_v295(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.support_report_rows(jsonb), wlf_private.support_report_rows_before_v295(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.report_data(text,date), wlf_private.report_data_before_v295(text,date) from public, anon, authenticated;
revoke all on function wlf_private.damage_demand_row(wlf_private.damage_demands), wlf_private.damage_flow(jsonb,boolean), wlf_private.damage_item_stats(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.damage_demands_api(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.lift_key(text), wlf_private.request_lift(public.wlf_requests), wlf_private.lift_history(jsonb), wlf_private.repeat_lifts(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.damage_quality(jsonb), wlf_private.damage_push(text,uuid[],uuid) from public, anon, authenticated;
revoke all on function wlf_private.catalog_before_v295() from public, anon, authenticated;
revoke all on function wlf_private.rpc_before_v295(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

commit;

select to_regprocedure('wlf_private.rpc_before_v295(text,jsonb)') is not null as v295_ready,
       exists (select 1 from information_schema.columns where table_schema='public' and table_name='wlf_requests' and column_name='is_test') as test_mark_ready,
       exists (select 1 from jsonb_array_elements(wlf_private.catalog()) e where e->>'key'='lift:history') as lift_history_ready;
