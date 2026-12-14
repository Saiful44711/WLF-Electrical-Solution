-- WLF Electrical Solution v3.4.0 - fresh install, part 2 of 4.
-- Only for a NEW, EMPTY Supabase project. Paste the whole file in SQL Editor > New query > Run.
-- Run part 1, then 2, then 3, then 4, in that order, each once.


-- ==================== UPDATE_SUPPORT_FORMS_20261107.sql ====================

-- Technical Support input fields from Technical support form.xlsx.
-- Run the complete file in the existing WLF v2.2 Supabase SQL Editor.
-- The previous definitions are recorded in a private audit table in this transaction.
begin;

do $$
begin
  if to_regprocedure('wlf_private.save_support_v220(text,jsonb)') is null
      or to_regprocedure('wlf_private.form_fields(jsonb)') is null then
    raise exception 'WLF v2.2 database required. Select the existing updated project.';
  end if;
end
$$;

create table if not exists wlf_private.support_form_updates (
  update_id text not null,
  category text not null,
  source_sha256 text not null,
  before_state jsonb not null,
  applied_state jsonb not null,
  applied_at timestamptz not null default now(),
  primary key (update_id, category)
);
alter table wlf_private.support_form_updates enable row level security;
revoke all on wlf_private.support_form_updates from public, anon, authenticated;

do $$
declare
  source_forms jsonb = '{"aftersales":{"title":"After Sales Team Support Request","fields":[{"id":"date","label":"Date","type":"date","help":"","required":true,"autoFill":"today","options":[]},{"id":"identity","label":"Name & ID","type":"text","help":"","required":true,"autoFill":"identity","options":[]},{"id":"area_csm","label":"Area CSM","type":"select","help":"","required":true,"autoFill":"","options":["Alamgir Hosen(54655)","Ashraful Alam(54950)","Mehedi Hasan(55514)","Ahmed Ashiq(54760)","Palash Chandra Roy(55009)"]},{"id":"project","label":"Project Name","type":"text","help":"","required":true,"autoFill":"","options":[]},{"id":"lift","label":"Lift ID","type":"number","help":"","required":true,"autoFill":"","options":[]},{"id":"controller","label":"Control System Brand","type":"select","help":"","required":true,"autoFill":"","options":["NICE3000+","MOT","MOTCUBE","Hydraulic-ARL700","Hydraulic-PLC","Home Lift"]},{"id":"problem_category","label":"Problem Category","type":"select","help":"","required":true,"autoFill":"","options":["Drive system related problem","Cartop board related problem","CPC/Call card related problem","COP display Issue","LOP display problem","Traction Machine related problem","Encoder problem","UPS/ARD related Issue","Braking Resistor problem","Intercom set issue","Light issue","Transformer","Door inverter","Switch","Sensor","Battery","Fan","AVR","Vibration/Rollback","Bumping","MOTCUBE Activation","Parameters Issue","Other:"]},{"id":"problem","label":"Problem Details","type":"text","help":"","required":true,"autoFill":"","options":[]},{"id":"remarks","label":"Remarks","type":"text","help":"","required":false,"autoFill":"","options":[]}]},"commissioning":{"title":"Commissioning Team Support Request","fields":[{"id":"date","label":"Date","type":"date","help":"","required":true,"autoFill":"today","options":[]},{"id":"identity","label":"Name & ID","type":"text","help":"","required":true,"autoFill":"identity","options":[]},{"id":"pm","label":"PM","type":"select","help":"","required":true,"autoFill":"","options":["Md. Rejaul Karim(47869)","Masum(51111)"]},{"id":"project","label":"Project Name","type":"text","help":"","required":true,"autoFill":"","options":[]},{"id":"lift","label":"Lift ID","type":"number","help":"","required":true,"autoFill":"","options":[]},{"id":"controller","label":"Control System Brand","type":"select","help":"","required":true,"autoFill":"","options":["NICE3000+","MOT","MOTCUBE","Hydraulic-ARL700","Hydraulic-PLC","Home Lift"]},{"id":"problem_category","label":"Problem Category","type":"select","help":"","required":true,"autoFill":"","options":["Drive system related problem","Cartop board related problem","CPC/Call card related problem","COP display Issue","LOP display problem","Traction Machine related problem","Encoder problem","UPS/ARD related Issue","Braking Resistor problem","Intercom set issue","Light issue","Transformer","Door inverter","Switch","Sensor","Battery","Fan","AVR","Vibration/Rollback","Bumping","MOTCUBE Activation","Parameters Issue","Other:"]},{"id":"problem","label":"Problem Details","type":"text","help":"","required":true,"autoFill":"","options":[]},{"id":"remarks","label":"Remarks","type":"text","help":"","required":false,"autoFill":"","options":[]}]},"production":{"title":"Production Team Support Request","fields":[{"id":"date","label":"Date","type":"date","help":"","required":true,"autoFill":"today","options":[]},{"id":"identity","label":"Name & ID","type":"text","help":"","required":true,"autoFill":"identity","options":[]},{"id":"project","label":"Project Name","type":"text","help":"","required":true,"autoFill":"","options":[]},{"id":"lift","label":"Lift ID","type":"number","help":"","required":true,"autoFill":"","options":[]},{"id":"controller","label":"Control System Brand","type":"select","help":"","required":true,"autoFill":"","options":["NICE3000+","MOT","MOTCUBE","Hydraulic-ARL700","Hydraulic-PLC","Home Lift"]},{"id":"problem_category","label":"Problem Category","type":"select","help":"","required":true,"autoFill":"","options":["Drive system related problem","Cartop board related problem","CPC/Call card related problem","COP display Issue","LOP display problem","Traction Machine related problem","Encoder problem","UPS/ARD related Issue","Braking Resistor problem","Intercom set issue","Light issue","Transformer","Door inverter","Switch","Sensor","Battery","Fan","AVR","Vibration/Rollback","Bumping","MOTCUBE Activation","Parameters Issue","Other:"]},{"id":"problem","label":"Problem Details","type":"text","help":"","required":true,"autoFill":"","options":[]},{"id":"remarks","label":"Remarks","type":"text","help":"","required":false,"autoFill":"","options":[]}]},"qc":{"title":"QC Team Support Request","fields":[{"id":"date","label":"Date","type":"date","help":"","required":true,"autoFill":"today","options":[]},{"id":"identity","label":"Name & ID","type":"text","help":"","required":true,"autoFill":"identity","options":[]},{"id":"project","label":"Project Name","type":"text","help":"","required":true,"autoFill":"","options":[]},{"id":"lift","label":"Lift ID","type":"number","help":"","required":true,"autoFill":"","options":[]},{"id":"controller","label":"Control System Brand","type":"select","help":"","required":true,"autoFill":"","options":["NICE3000+","MOT","MOTCUBE","Hydraulic-ARL700","Hydraulic-PLC","Home Lift"]},{"id":"problem_category","label":"Problem Category","type":"select","help":"","required":true,"autoFill":"","options":["Drive system related problem","Cartop board related problem","CPC/Call card related problem","COP display Issue","LOP display problem","Traction Machine related problem","Encoder problem","UPS/ARD related Issue","Braking Resistor problem","Intercom set issue","Light issue","Transformer","Door inverter","Switch","Sensor","Battery","Fan","AVR","Vibration/Rollback","Bumping","MOTCUBE Activation","Parameters Issue","Other:"]},{"id":"problem","label":"Problem Details","type":"text","help":"","required":true,"autoFill":"","options":[]},{"id":"remarks","label":"Remarks","type":"text","help":"","required":false,"autoFill":"","options":[]}]},"maintenance":{"title":"Factory Maintenance Team Support Request","fields":[{"id":"date","label":"Date","type":"date","help":"","required":true,"autoFill":"today","options":[]},{"id":"identity","label":"Name & ID","type":"text","help":"","required":true,"autoFill":"identity","options":[]},{"id":"project","label":"Project Name","type":"text","help":"","required":true,"autoFill":"","options":[]},{"id":"lift","label":"Lift ID","type":"number","help":"","required":true,"autoFill":"","options":[]},{"id":"controller","label":"Control System Brand","type":"select","help":"","required":true,"autoFill":"","options":["NICE3000+","MOT","MOTCUBE","Hydraulic-ARL700","Hydraulic-PLC","Home Lift"]},{"id":"problem_category","label":"Problem Category","type":"select","help":"","required":true,"autoFill":"","options":["Drive system related problem","Cartop board related problem","CPC/Call card related problem","COP display Issue","LOP display problem","Traction Machine related problem","Encoder problem","UPS/ARD related Issue","Braking Resistor problem","Intercom set issue","Light issue","Transformer","Door inverter","Switch","Sensor","Battery","Fan","AVR","Vibration/Rollback","Bumping","MOTCUBE Activation","Parameters Issue","Other:"]},{"id":"problem","label":"Problem Details","type":"text","help":"","required":true,"autoFill":"","options":[]},{"id":"remarks","label":"Remarks","type":"text","help":"","required":false,"autoFill":"","options":[]}]},"installation":{"title":"Installation Team Support Request","fields":[{"id":"date","label":"Date","type":"date","help":"","required":true,"autoFill":"today","options":[]},{"id":"identity","label":"Name & ID","type":"text","help":"","required":true,"autoFill":"identity","options":[]},{"id":"pm","label":"PM","type":"select","help":"","required":true,"autoFill":"","options":["Sabbir Ahmmed(55395)","Elias Hossain(52449)","Ashikur Rahman Akash(42976)","Taiful Islam(69313)"]},{"id":"project","label":"Project Name","type":"text","help":"","required":true,"autoFill":"","options":[]},{"id":"lift","label":"Lift ID","type":"number","help":"","required":true,"autoFill":"","options":[]},{"id":"capacity","label":"Capacity","type":"number","help":"","required":true,"autoFill":"","options":[]},{"id":"problem_category","label":"Problem Category","type":"select","help":"","required":true,"autoFill":"","options":["Mechanical","Electrical"]},{"id":"sub","label":"Problem Sub-Category","type":"select","help":"","required":true,"autoFill":"","options":["1. Asthetics","2. Steel Rope","3. Motor Related Issue","4. Door Related Issue","5. Vibration","6. Bumping","7. Electrical Layout","8. Slow Speed Issue","9. SDB Requirement","10. Others"]},{"id":"problem","label":"Problem Details","type":"text","help":"","required":true,"autoFill":"","options":[]},{"id":"remarks","label":"Remarks","type":"text","help":"","required":false,"autoFill":"","options":[]}]}}'::jsonb;
  workbook_update constant text = 'support-forms-20261107-2972fc9c03fe';
  workbook_sha constant text = '2972fc9c03fec1ebfd00f17c28d6254263d29b35b9e7b6cb0690951abc7c965b';
  entry record;
  live_form public.wlf_forms;
  previous_update wlf_private.support_form_updates;
  next_fields jsonb;
  before_state jsonb;
begin
  lock table public.wlf_forms in share row exclusive mode;
  for entry in select key, value from jsonb_each(source_forms) loop
    select * into live_form from public.wlf_forms where category = entry.key for update;
    if not found then
      raise exception 'Missing support team: %. Confirm that the v2.2 update is installed.', entry.key;
    end if;

    next_fields = wlf_private.form_fields(entry.value->'fields');
    select * into previous_update from wlf_private.support_form_updates
      where update_id = workbook_update and category = entry.key;
    if found then
      if previous_update.source_sha256 <> workbook_sha
          or live_form.schema->'fields' is distinct from next_fields then
        raise exception 'Workbook already applied; % was changed afterward. Review the saved definition before applying it again.', entry.key;
      end if;
      continue;
    end if;

    before_state = to_jsonb(live_form);
    if live_form.schema->'fields' is distinct from next_fields then
      update public.wlf_forms
        set schema = jsonb_set(schema, '{fields}', next_fields), revision = revision + 1
        where category = entry.key
        returning * into live_form;
    end if;

    insert into wlf_private.support_form_updates
      (update_id, category, source_sha256, before_state, applied_state)
      values (workbook_update, entry.key, workbook_sha, before_state, to_jsonb(live_form));
  end loop;
end
$$;

commit;

-- Six results, with field counts 9/9/8/8/8/10 and fields_match = true.
select
  f.category,
  jsonb_array_length(f.schema->'fields') as field_count,
  f.schema->'fields' = a.applied_state->'schema'->'fields' as fields_match,
  (select jsonb_agg(field->>'label' order by position)
   from jsonb_array_elements(f.schema->'fields') with ordinality fields(field, position)) as field_names
from public.wlf_forms f
join wlf_private.support_form_updates a on a.category = f.category
where a.update_id = 'support-forms-20261107-2972fc9c03fe'
order by array_position(array['aftersales','commissioning','production','qc','maintenance','installation'], f.category);


-- ==================== UPDATE_DAMAGE_DEMAND_20261107.sql ====================

-- WLF Electrical Solution. Apply to the existing v2.2 project in SQL Editor.
begin;

do $$
begin
  if to_regprocedure('wlf_private.rpc_v210(text,jsonb)') is null
     or to_regprocedure('wlf_private.field_choices(jsonb,jsonb,text)') is null
     or (select count(*) from public.wlf_forms) <> 6 then
    raise exception 'This update requires the WLF v2.2 database with all six Technical Support teams.';
  end if;
  if to_regprocedure('wlf_private.rpc_v220(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_v220;
  end if;
  if to_regprocedure('wlf_private.catalog_v220()') is null then
    alter function wlf_private.catalog() rename to catalog_v220;
  end if;
end
$$;

alter table public.wlf_requests
  add column if not exists duration_minutes numeric(8,2) check (duration_minutes >= 0),
  add column if not exists hardware_issue boolean;

-- This is a point-in-time demand record. It remains available after a support
-- request is archived by the existing Storage tools.
create table if not exists wlf_private.damage_demands (
  request_id uuid primary key,
  demand_no bigint generated always as identity unique,
  category text not null check (category in ('commissioning','aftersales','installation','maintenance')),
  request_reference text not null,
  requester_id uuid not null,
  requester_name text not null,
  requested_at timestamptz not null,
  project text not null,
  lift_id text not null,
  controllers text[] not null,
  problem_categories text[] not null,
  form_schema jsonb not null,
  form_values jsonb not null,
  confirmed_by uuid not null,
  confirmed_name text not null,
  created_at timestamptz not null default now(),
  duration_minutes numeric(8,2) check (duration_minutes >= 0),
  solution_statement text not null,
  item_name text not null check (length(item_name) between 1 and 180),
  item_code text not null check (length(item_code) <= 120),
  item_spec text not null check (length(item_spec) <= 240),
  quantity integer not null check (quantity between 1 and 999999),
  create_operation uuid not null,
  create_payload_hash bytea not null,
  received_at timestamptz,
  received_by uuid,
  received_name text,
  check ((received_at is null and received_by is null and received_name is null)
      or (received_at is not null and received_by is not null and received_name is not null))
);
alter table wlf_private.damage_demands enable row level security;
revoke all on wlf_private.damage_demands from public, anon, authenticated, service_role;
create index if not exists wlf_damage_demands_date_idx on wlf_private.damage_demands(created_at);
create index if not exists wlf_damage_demands_team_idx on wlf_private.damage_demands(category,demand_no desc);

create or replace function wlf_private.catalog()
returns jsonb language sql stable security definer set search_path='' as $$
  select wlf_private.catalog_v220() || '[
    {"key":"damage:demand","label":"Demand / View demand queue","group":"Damage Demand"},
    {"key":"damage:dashboard","label":"Dashboard / View and download reports","group":"Damage Demand"},
    {"key":"damage:receive","label":"Dispatch / Receive demands (also enable Demand)","group":"Damage Demand"}
  ]'::jsonb
$$;

-- Add the problem-category field role while keeping all existing field roles.
create or replace function wlf_private.field_role(field jsonb)
returns text language sql immutable set search_path='' as $$
  select case
    when field->>'id' in ('identity','field_1674702979')
      or lower(field->>'label') in ('name & id','name & (id)','name (id)','full name-id','responder name & id') then 'identity'
    when field->>'id' in ('controller','field_620050161','field_637986521')
      or lower(field->>'label') in ('controller','control system','control system brand') then 'controller'
    when field->>'id' in ('sub','field_295723266')
      or lower(regexp_replace(coalesce(field->>'label',''),'[^a-zA-Z]+','','g')) in ('subcategory','problemsubcategory') then 'sub'
    when field->>'id'='problem_category'
      or lower(regexp_replace(coalesce(field->>'label',''),'[^a-zA-Z]+','','g'))='problemcategory' then 'problem-category'
    when field->>'id' in ('lift','field_1369800003') or lower(field->>'label') in ('lift id','project lift id') then 'lift'
    when field->>'id' in ('project','field_1866778380','field_702543330')
      or lower(field->>'label') in ('project name','project / task name') then 'project'
    when field->>'id' = 'status' or lower(field->>'label') in ('task status','project/task status','solution status') then 'status'
    else '' end
$$;

create or replace function wlf_private.damage_team(team text)
returns boolean language sql immutable set search_path='' as $$
  select team in ('commissioning','aftersales','installation','maintenance')
$$;

create or replace function wlf_private.damage_duration(raw text)
returns numeric language plpgsql immutable set search_path='' as $$
begin
  if coalesce(raw,'')='' then return null; end if;
  if raw !~ '^[0-9]{1,6}([.][0-9]{1,2})?$' then
    raise exception 'Duration must be 0 to 999999.99 minutes, with up to two decimal places.';
  end if;
  return raw::numeric;
end
$$;

create or replace function wlf_private.damage_demand_row(d wlf_private.damage_demands)
returns jsonb language sql stable set search_path='' as $$
  select jsonb_build_object(
    'id',d.request_id,'number',d.demand_no,'reference','DD-'||d.demand_no,
    'category',d.category,'requestReference',d.request_reference,'requesterName',d.requester_name,
    'project',d.project,'lift',d.lift_id,'controllers',d.controllers,'problemCategories',d.problem_categories,
    'itemName',d.item_name,'itemCode',d.item_code,'itemSpec',d.item_spec,'quantity',d.quantity,
    'status',case when d.received_at is null then 'Pending' else 'Received' end,
    'createdAt',d.created_at,'receivedAt',d.received_at,'receivedBy',d.received_name,
    'confirmedBy',d.confirmed_name,'durationMinutes',d.duration_minutes
  )
$$;

create or replace function wlf_private.damage_demand_detail(d wlf_private.damage_demands)
returns jsonb language sql stable set search_path='' as $$
  select wlf_private.damage_demand_row(d)||jsonb_build_object(
    'supportForm',d.form_schema,'supportValues',d.form_values,'requestedAt',d.requested_at,
    'solutionStatement',d.solution_statement
  )
$$;

create or replace function wlf_private.damage_support_ticket(ticket jsonb)
returns jsonb language sql stable set search_path='' as $$
  select ticket || jsonb_build_object(
    'durationMinutes',r.duration_minutes,'hardwareIssue',r.hardware_issue,
    'damageDemand',case when d.request_id is not null then jsonb_build_object(
      'reference','DD-'||d.demand_no,
      'status',case when d.received_at is null then 'Pending' else 'Received' end,
      'receivedAt',d.received_at,
      'solutionStatement',case when u.role='R&I' and r.assigned_to=u.id then d.solution_statement end
    ) end
  )
  from public.wlf_requests r
  cross join wlf_private.me() u
  left join wlf_private.damage_demands d on d.request_id=r.id
    and (d.requester_id=u.id or u.role in ('Super Admin','R&I') or 'damage:demand'=any(u.permissions))
  where r.id=(ticket->>'id')::uuid
$$;

create or replace function wlf_private.create_damage_demand(p jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare
  u public.wlf_profiles := wlf_private.me();
  r public.wlf_requests;
  d wlf_private.damage_demands;
  operation uuid := (p->>'operation')::uuid;
  payload_hash bytea := sha256(convert_to(p::text,'UTF8'));
  item text := btrim(coalesce(p->>'itemName',''));
  item_code text := btrim(coalesce(p->>'itemCode',''));
  item_spec text := btrim(coalesce(p->>'itemSpec',''));
  quantity_text text := btrim(coalesce(p->>'quantity',''));
  statement text := btrim(coalesce(p->>'solutionStatement',''));
  duration numeric;
begin
  if u.role <> 'R&I' then raise exception 'Only the assigned R&I user can raise a demand.'; end if;
  if operation is null then raise exception 'Missing operation ID.'; end if;

  select * into r from public.wlf_requests where id=(p->>'id')::uuid and deleted_at is null for update;
  if not found then raise exception 'Support request no longer available.'; end if;

  select * into d from wlf_private.damage_demands where request_id=r.id;
  if found then
    if d.confirmed_by=u.id and d.create_operation=operation then
      if d.create_payload_hash<>payload_hash then raise exception 'Operation ID reused with different data.'; end if;
      return jsonb_build_object('ticket',wlf_private.damage_support_ticket(wlf_private.ticket(r)),
        'summary',wlf_private.summary());
    end if;
    raise exception 'A demand already exists for this request. Refresh the request.';
  end if;

  if r.status<>'Received' or r.assigned_to is distinct from u.id then
    raise exception 'Receive the request first. Only the assigned R&I user can raise its demand.';
  end if;
  if r.revision is distinct from (p->>'revision')::integer then
    raise exception 'CONFLICT: Request changed. Refresh and review.';
  end if;
  if not wlf_private.damage_team(r.category) then
    raise exception 'Replacement demands are available for Commissioning, After Sales, Installation and Factory Maintenance.';
  end if;
  if jsonb_typeof(p->'itemName') is distinct from 'string' or length(item) not between 1 and 180 then
    raise exception 'Enter an item name of up to 180 characters.';
  end if;
  if length(item_code)>120 or length(item_spec)>240 then raise exception 'Item code or model/spec is too long.'; end if;
  if quantity_text !~ '^[0-9]{1,6}$' or quantity_text::integer<1 then
    raise exception 'Item quantity must be a whole number from 1 to 999999.';
  end if;
  if jsonb_typeof(p->'solutionStatement') is distinct from 'string' or length(statement) not between 1 and 6000 then
    raise exception 'Enter the solution statement on the support request before submitting the demand.';
  end if;
  duration := wlf_private.damage_duration(p->>'durationMinutes');

  insert into wlf_private.damage_demands (
    request_id,category,request_reference,requester_id,requester_name,requested_at,project,lift_id,
    controllers,problem_categories,form_schema,form_values,confirmed_by,confirmed_name,duration_minutes,
    solution_statement,item_name,item_code,item_spec,quantity,create_operation,create_payload_hash
  ) values (
    r.id,r.category,r.reference,r.created_by,(select name from public.wlf_profiles where id=r.created_by),r.created_at,
    wlf_private.field_display(r.form_schema,r.values,'project'),wlf_private.field_display(r.form_schema,r.values,'lift'),
    array(select wlf_private.field_choices(r.form_schema,r.values,'controller')),
    array(select wlf_private.field_choices(r.form_schema,r.values,'problem-category')),
    r.form_schema,r.values,u.id,u.name,duration,statement,item,item_code,item_spec,quantity_text::integer,operation,payload_hash
  ) returning * into d;

  update public.wlf_requests set duration_minutes=duration,hardware_issue=true,
    revision=revision+1,updated_at=now() where id=r.id returning * into r;
  insert into public.wlf_history(request_id,actor,action,comment,to_user)
    values(r.id,u.id,'damage demand','DD-'||d.demand_no||' submitted to Dispatch',r.assigned_to);
  return jsonb_build_object('ticket',wlf_private.damage_support_ticket(wlf_private.ticket(r)),
    'summary',wlf_private.summary());
end
$$;

create or replace function wlf_private.save_support_review(request_id uuid, review jsonb)
returns void language plpgsql set search_path='' as $$
declare
  team text;
  has_demand boolean;
  issue boolean;
  duration numeric;
begin
  if jsonb_typeof(review) is distinct from 'object'
     or coalesce(jsonb_typeof(review->'hardwareIssue'),'null') not in ('boolean','null') then
    raise exception 'Choose Yes or No for Hardware Issue.';
  end if;
  issue := (review->>'hardwareIssue')::boolean;
  duration := wlf_private.damage_duration(review->>'durationMinutes');
  select r.category into team from public.wlf_requests r where r.id=request_id;
  select exists(select 1 from wlf_private.damage_demands d where d.request_id=save_support_review.request_id) into has_demand;
  if has_demand and issue is distinct from true then
    raise exception 'Hardware Issue is Yes because a demand already exists.';
  end if;
  if not has_demand and issue and wlf_private.damage_team(team) then
    raise exception 'Submit the Damage Demand before saving Hardware Issue as Yes.';
  end if;
  update public.wlf_requests set duration_minutes=duration,hardware_issue=issue where id=request_id;
end
$$;

create or replace function wlf_private.damage_filter_choice(choices text[], filter_value text)
returns boolean language sql immutable set search_path='' as $$
  select coalesce(filter_value,'')='' or (filter_value='missing' and cardinality(choices)=0)
    or exists(select 1 from unnest(choices) choice where 'v:'||lower(choice)=filter_value)
$$;

create or replace function wlf_private.damage_facets()
returns jsonb language sql stable set search_path='' as $$
  with choices as (
    select 'controller' as kind, choice from wlf_private.damage_demands
    cross join lateral unnest(case when cardinality(controllers)=0 then array[null::text] else controllers end) choice
    union all
    select 'problemCategory', choice from wlf_private.damage_demands
    cross join lateral unnest(case when cardinality(problem_categories)=0 then array[null::text] else problem_categories end) choice
    union all
    select 'component', item_name from wlf_private.damage_demands
  ), options as (
    select kind,coalesce('v:'||lower(choice),'missing') as value,coalesce(min(choice),'Not recorded') as label
    from choices group by kind,lower(choice)
  ), grouped as (
    select kind,jsonb_agg(jsonb_build_object('value',value,'label',label) order by lower(label),value) as items
    from options group by kind
  )
  select coalesce(jsonb_object_agg(kind,items),'{}') from grouped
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

create or replace function wlf_private.rpc(a text,args jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}');
  result jsonb;
begin
  if not wlf_private.approved() then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
  if octet_length(args::text)>100000 then raise exception 'Request too large'; end if;

  if a='createDamageDemand' then
    return wlf_private.create_damage_demand(p);
  elsif a in ('getDamageDemands','getDamageDemand','getDamageDashboard','getDamageReport','receiveDamageDemand') then
    return wlf_private.damage_demands_api(a,p);
  end if;

  result := wlf_private.rpc_v220(a,args);
  if a in ('getSession','getAppContext') then
    return result||jsonb_build_object('damageDemand',true);
  elsif a='getSupportRequest' then
    return wlf_private.damage_support_ticket(result);
  elsif a in ('transitionSupportRequest','createSupportRequest','editSupportRequest') and result ? 'ticket' then
    -- The existing transition checks assignment, revision and retry ID first.
    -- Review validation or write failure rolls back the whole transition.
    if a='transitionSupportRequest' and p->>'action'<>'receive' and p ? 'review'
       and not coalesce((result->>'duplicate')::boolean,false) then
      perform wlf_private.save_support_review((result->>'id')::uuid,p->'review');
    end if;
    return jsonb_set(result,'{ticket}',wlf_private.damage_support_ticket(result->'ticket'));
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_v220(text,jsonb),wlf_private.catalog_v220(),
  wlf_private.catalog(),wlf_private.damage_team(text),wlf_private.damage_duration(text),
  wlf_private.damage_demand_row(wlf_private.damage_demands),wlf_private.damage_demand_detail(wlf_private.damage_demands),
  wlf_private.damage_support_ticket(jsonb),wlf_private.create_damage_demand(jsonb),wlf_private.save_support_review(uuid,jsonb),
  wlf_private.damage_filter_choice(text[],text),wlf_private.damage_facets(),wlf_private.damage_demands_api(text,jsonb)
  from public, anon, authenticated, service_role;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst,'reload schema';
commit;

select
  to_regprocedure('wlf_private.rpc_v220(text,jsonb)') is not null as damage_demand_ready,
  (select count(*)=3 from jsonb_array_elements(wlf_private.catalog()) p where p->>'key' like 'damage:%') as access_options_ready,
  (select relrowsecurity from pg_class where oid='wlf_private.damage_demands'::regclass)
    and not has_table_privilege('authenticated','wlf_private.damage_demands','SELECT')
    and not has_table_privilege('anon','wlf_private.damage_demands','SELECT') as demand_table_private,
  (select count(*)=6 from public.wlf_forms) as support_forms_ready;


-- ==================== UPDATE_WORKSPACE_20261107.sql ====================

-- WLF Electrical Solution. Run once on the existing Damage Demand database.
-- The entire migration is transactional and can be reapplied safely.
begin;

do $$
begin
  if to_regprocedure('wlf_private.rpc_v220(text,jsonb)') is null
     or to_regclass('wlf_private.damage_demands') is null
     or (select count(*) from public.wlf_forms) <> 6 then
    raise exception 'Apply the existing six-team Technical Support and Damage Demand updates first.';
  end if;
  if to_regprocedure('wlf_private.rpc_before_workspace(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_workspace;
    alter function wlf_private.catalog() rename to catalog_before_workspace;
    alter function public.wlf_backup_admin(text,uuid,jsonb) rename to wlf_backup_admin_before_workspace;
  end if;
end
$$;

-- Extend only the live form definitions. Existing requests retain their form snapshots.
do $$
declare
  form public.wlf_forms;
  fields jsonb;
  after_project integer;
  address jsonb := '{"id":"project_address","label":"Project Address","type":"textarea","required":false,"options":[],"autoFill":"none"}';
begin
  for form in select * from public.wlf_forms
    where category in ('commissioning','aftersales','installation') order by category for update
  loop
    fields := form.schema->'fields';
    if exists(select 1 from jsonb_array_elements(fields) f
      where lower(btrim(f->>'label'))='project address') then continue; end if;
    if exists(select 1 from jsonb_array_elements(fields) f where f->>'id'='project_address') then
      raise exception 'Field ID project_address is already used in %. Review the form before applying.',form.category;
    end if;
    select ord::integer-1 into after_project
    from jsonb_array_elements(fields) with ordinality f(field,ord)
    where wlf_private.field_role(f.field)='project' order by ord limit 1;
    fields := jsonb_insert(fields,array[coalesce(after_project,-1)::text],address,true);
    perform wlf_private.form_fields(fields);
    update public.wlf_forms set schema=jsonb_set(schema,'{fields}',fields),revision=revision+1
      where category=form.category;
  end loop;
end
$$;

create or replace function wlf_private.catalog()
returns jsonb language sql stable security definer set search_path='' as $$
  select wlf_private.catalog_before_workspace() || '[
    {"key":"qms:components","label":"Component Tracking / View and record","group":"QMS"},
    {"key":"workspace:dashboard","label":"Dashboard / View team performance and export","group":"Workspace Dashboard"}
  ]'::jsonb
$$;

-- Keep the stable profile ID referenced by work records after the Auth login is removed.
-- SET NULL and the profile trigger run in the same transaction as Auth deletion.
alter table wlf_private.deleting_users
  add column if not exists reserved_by uuid,
  add column if not exists reserved_at timestamptz;
do $$
begin
  if not exists(select 1 from pg_attribute where attrelid='public.wlf_profiles'::regclass
      and attname='auth_user_id' and not attisdropped) then
    alter table public.wlf_profiles add column auth_user_id uuid;
    alter table public.wlf_profiles disable trigger wlf_deletion_guard;
    update public.wlf_profiles set auth_user_id=id;
    alter table public.wlf_profiles enable trigger wlf_deletion_guard;
    alter table public.wlf_profiles drop constraint wlf_profiles_id_fkey;
    alter table public.wlf_profiles
      add constraint wlf_profiles_auth_user_id_key unique(auth_user_id),
      add constraint wlf_profiles_auth_user_id_fkey foreign key(auth_user_id) references auth.users(id) on delete set null,
      add constraint wlf_profiles_auth_identity check(
        (auth_user_id is not null and auth_user_id=id)
        or (auth_user_id is null and status='Rejected' and cardinality(permissions)=0)
      );
  end if;
end
$$;

create or replace function wlf_private.new_user()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  insert into public.wlf_profiles(id,auth_user_id,email,name) values(
    new.id,new.id,lower(new.email),
    left(coalesce(nullif(new.raw_user_meta_data->>'name',''),split_part(new.email,'@',1)),120));
  return new;
end
$$;

create or replace function wlf_private.deletion_guard()
returns trigger language plpgsql security definer set search_path='' as $$
declare admin_id uuid;
begin
  if old.auth_user_id is null then raise exception 'This account was deleted.'; end if;
  select reserved_by into admin_id from wlf_private.deleting_users
    where id=old.id and reserved_at > now()-interval '15 minutes';
  if new.auth_user_id is null then
    -- An Auth account can also be removed by its project administrator.
    new.status := 'Rejected';
    new.permissions := '{}';
    new.access_revision := old.access_revision+1;
    new.email := 'deleted/'||old.id;

    -- Retain prior assignee/solver history and return open work to the queue.
    with returned as (
      update public.wlf_requests set assigned_to=null,status='Pending',updated_at=now(),revision=revision+1
      where assigned_to=old.id and deleted_at is null and status<>'Solved' returning id
    )
    insert into public.wlf_history(request_id,actor,action,comment)
    select id,coalesce(admin_id,old.id),'assignee account closed','Returned to Pending after assignee account deletion.'
    from returned;
    delete from wlf_private.deleting_users where id=old.id;
  elsif admin_id is not null then
    raise exception 'Account deletion in progress.';
  end if;
  return new;
end
$$;

drop policy if exists wlf_profile_read on public.wlf_profiles;
create policy wlf_profile_read on public.wlf_profiles for select to authenticated
  using(auth_user_id is not null and (id=(select auth.uid()) or (select wlf_private.super())));

create or replace function public.wlf_backup_admin(action text,actor uuid,payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare target uuid;
begin
  if action not in ('reserveDeleteUser','releaseDeleteUser') then
    return public.wlf_backup_admin_before_workspace(action,actor,payload);
  end if;
  if not exists(select 1 from public.wlf_profiles p
    where p.id=actor and p.auth_user_id is not null and p.status='Approved' and p.role='Super Admin') then
    raise exception 'Super Admin only';
  end if;
  if action='releaseDeleteUser' then
    delete from wlf_private.deleting_users where id=(payload->>'id')::uuid and reserved_by=actor;
    return 'true';
  end if;
  select p.id into target from public.wlf_profiles p
    where p.email=lower(btrim(payload->>'email')) and p.status='Rejected' and p.auth_user_id is not null
      and p.id<>actor for update;
  if not found then raise exception 'Only rejected users can be deleted'; end if;
  insert into wlf_private.deleting_users(id,reserved_by,reserved_at) values(target,actor,now())
    on conflict(id) do update set reserved_by=excluded.reserved_by,reserved_at=excluded.reserved_at
    where wlf_private.deleting_users.reserved_at is null
      or wlf_private.deleting_users.reserved_at<=now()-interval '15 minutes';
  if not found then raise exception 'Account deletion in progress. Refresh the user list.'; end if;
  return jsonb_build_object('id',target);
end
$$;

-- QMS starts with a shared project component register. The creator and Super Admin
-- can edit records, with revision and operation checks on the server.
create table if not exists wlf_private.qms_components (
  id uuid primary key,
  owner uuid not null references public.wlf_profiles(id),
  project text not null check(length(project) between 1 and 180),
  lift_id text not null check(length(lift_id)<=120),
  component text not null check(length(component) between 1 and 180),
  item_code text not null check(length(item_code)<=120),
  model text not null check(length(model)<=180),
  quantity integer not null check(quantity between 1 and 999999),
  status text not null check(status in ('Planned','In progress','Verified')),
  note text not null check(length(note)<=2000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  revision integer not null default 1,
  last_operation uuid not null,
  last_payload_hash bytea not null
);
alter table wlf_private.qms_components enable row level security;
revoke all on wlf_private.qms_components from public,anon,authenticated,service_role;
create index if not exists wlf_qms_created_idx on wlf_private.qms_components(created_at desc,id desc);

create or replace function wlf_private.qms_component_row(r wlf_private.qms_components, u public.wlf_profiles)
returns jsonb language sql stable set search_path='' as $$
  select to_jsonb(r)-'last_operation'-'last_payload_hash'-'owner' || jsonb_build_object(
    'ownerName',(select name from public.wlf_profiles where id=r.owner),
    'canEdit',r.owner=u.id or u.role='Super Admin')
$$;

create or replace function wlf_private.qms_components_api(a text,p jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare
  u public.wlf_profiles := wlf_private.me();
  r wlf_private.qms_components;
  rows jsonb;
  row_id uuid;
  op uuid;
  signature bytea;
  project_name text := btrim(coalesce(p->>'project',''));
  component_name text := btrim(coalesce(p->>'component',''));
  qty text := p->>'quantity';
  prior_revision integer;
begin
  if not wlf_private.ri_enabled('qms:components') then raise exception 'QMS Component Tracking access required'; end if;
  if a='getQmsComponents' then
    select coalesce(jsonb_agg(wlf_private.qms_component_row(x,u) order by x.created_at desc,x.id desc),'[]') into rows
    from (
      select c.* from wlf_private.qms_components c
      where position(lower(left(project_name,180)) in lower(c.project))>0
        and (coalesce(p->>'status','')='' or c.status=p->>'status')
        and (nullif(p->>'beforeAt','') is null or (c.created_at,c.id)<((p->>'beforeAt')::timestamptz,(p->>'beforeId')::uuid))
      order by c.created_at desc,c.id desc limit 26
    ) x;
    return jsonb_build_object('rows',case when jsonb_array_length(rows)>25 then rows-25 else rows end,
      'hasMore',jsonb_array_length(rows)>25);
  end if;

  row_id := (p->>'id')::uuid;
  op := (p->>'operation')::uuid;
  prior_revision := (p->>'revision')::integer;
  signature := sha256(convert_to(p::text,'UTF8'));
  if row_id is null or op is null then raise exception 'Missing record or operation ID.'; end if;
  if length(project_name) not between 1 and 180 or length(component_name) not between 1 and 180 then
    raise exception 'Enter a project name and component name.';
  end if;
  if coalesce(qty,'') !~ '^[1-9][0-9]{0,5}$' then raise exception 'Quantity must be a whole number from 1 to 999999.'; end if;
  if coalesce(p->>'status','') not in ('Planned','In progress','Verified') then raise exception 'Select a tracking status.'; end if;
  perform pg_advisory_xact_lock(hashtextextended('wlf-qms-component:'||row_id,0));
  select * into r from wlf_private.qms_components where id=row_id for update;
  if found then
    if r.owner<>u.id and u.role<>'Super Admin' then raise exception 'Only the creator or Super Admin can edit this record.'; end if;
    if r.last_operation=op then
      if r.last_payload_hash<>signature then raise exception 'Operation ID reused with different data.'; end if;
      return wlf_private.qms_component_row(r,u);
    end if;
    if r.revision is distinct from prior_revision then raise exception 'CONFLICT: Component record changed. Refresh and review.'; end if;
    update wlf_private.qms_components set project=project_name,component=component_name,
      lift_id=btrim(coalesce(p->>'lift_id','')),item_code=btrim(coalesce(p->>'item_code','')),
      model=btrim(coalesce(p->>'model','')),quantity=qty::integer,status=p->>'status',note=btrim(coalesce(p->>'note','')),
      updated_at=now(),revision=revision+1,last_operation=op,last_payload_hash=signature
    where id=row_id returning * into r;
  else
    if prior_revision is distinct from 0 then raise exception 'Component record no longer available.'; end if;
    insert into wlf_private.qms_components(id,owner,project,component,lift_id,item_code,model,quantity,status,note,last_operation,last_payload_hash)
    values(row_id,u.id,project_name,component_name,btrim(coalesce(p->>'lift_id','')),btrim(coalesce(p->>'item_code','')),
      btrim(coalesce(p->>'model','')),qty::integer,p->>'status',btrim(coalesce(p->>'note','')),op,signature)
    returning * into r;
  end if;
  return wlf_private.qms_component_row(r,u);
end
$$;

-- Reporting uses the same option gates as the source workspaces.
create or replace function wlf_private.workspace_sections(own boolean)
returns table(section text,label text) language sql stable set search_path='' as $$
  select v.section,v.label from (values
    ('support','Technical Support',exists(select 1 from wlf_private.support_teams() t where wlf_private.team(t.id))),
    ('activity','R&I Team Activity',wlf_private.ri_enabled('ri:activity')),
    ('projects','R&I Project Manager',wlf_private.ri_enabled('ri:projects')),
    ('damage','Damage Demand',wlf_private.ri_enabled('damage:dashboard') or
      (own and (wlf_private.ri_enabled('damage:demand') or (wlf_private.me()).role='R&I'))),
    ('qms','QMS',wlf_private.ri_enabled('qms:components')),
    ('selection','Component Selection',wlf_private.can('selection')),
    ('calculations','Calculations',exists(select 1 from unnest(array['travel','power','speed','motor','energy','solar']) x where wlf_private.can('calc:'||x))),
    ('troubleshooting','Troubleshooting',exists(
      select 1 from public.wlf_troubleshooting t where not t.deleted and wlf_private.can(
        case when t.controller='GENERAL' then 'tb:general:'||t.id
        when t.content->>'kind'='procedure' then 'tb:option:'||t.id else 'tb:'||t.controller||':error' end))),
    ('documents','Documents Links',wlf_private.approved())
  ) v(section,label,allowed) where v.allowed
$$;

create or replace function wlf_private.workspace_activity(own boolean, since_at timestamptz, until_at timestamptz)
returns table(actor uuid,happened_at timestamptz,section text,entry text,outcome text,minutes numeric,completed boolean)
language sql stable set search_path='' as $$
  with viewer as (select * from wlf_private.me()), allowed as materialized (
    select s.section from wlf_private.workspace_sections(own) s
  ), support as not materialized (
    select r.* from public.wlf_requests r cross join viewer u
    where r.deleted_at is null and exists(select 1 from allowed a where a.section='support')
      and wlf_private.team(r.category) and (u.role<>'User' or r.created_by=u.id)
  ), usage_codes(action,option_key,section) as (values
    ('Component Selection','selection','selection'),
    ('Travel Time Calculation','calc:travel','calculations'),
    ('Power Calculation','calc:power','calculations'),
    ('Speed & Slip Calculation','calc:speed','calculations'),
    ('Motor Power Justification','calc:motor','calculations'),
    ('Energy Bill Calculation','calc:energy','calculations'),
    ('Solar Sizing Calculation','calc:solar','calculations')
  ), entries(actor,happened_at,section,entry,outcome,minutes,completed) as not materialized (
    select r.created_by,r.created_at,'support',r.reference||' · '||t.title,'Submitted',null::numeric,false
    from support r join wlf_private.support_teams() t on t.id=r.category
    union all
    select h.actor,h.at,'support',r.reference||' · '||t.title,
      case h.action when 'receive' then 'Received' when 'solve' then 'Solved' when 'notSolved' then 'Not Solved'
      when 'forward' then 'Forwarded' else 'Kept pending' end,
      case when h.action='solve' and h.actor=r.solved_by and h.at=r.solved_at then r.duration_minutes end,
      h.action='solve'
    from public.wlf_history h join support r on r.id=h.request_id
    join wlf_private.support_teams() t on t.id=r.category
    where h.action in ('receive','solve','notSolved','forward','pending')
    union all
    select e.owner,e.created_at,'activity',coalesce(
      (select nullif(e.values->>(f->>'id'),'')||' · '||c.name
        from jsonb_array_elements(e.form_schema->'fields') f
        where lower(btrim(f->>'label')) in ('task name','project name','report title')
          and coalesce(e.values->>(f->>'id'),'')<>'' limit 1),c.name),e.status,
      (select (e.values->>(f->>'id'))::numeric
        from jsonb_array_elements(e.form_schema->'fields') f
        where lower(regexp_replace(f->>'label','[^a-zA-Z]','','g')) in ('durationmin','durationminute','durationminutes')
          and (e.values->>(f->>'id')) ~ '^[0-9]{1,8}([.][0-9]{1,2})?$' limit 1),
      e.status in ('Completed','Solved','Done')
    from public.wlf_ri_entries e join public.wlf_ri_categories c on c.id=e.category
    where e.deleted_at is null and exists(select 1 from allowed a where a.section='activity')
    union all
    select r.owner,r.created_at,'projects',r.data->>'name',r.data->>'status',null::numeric,r.data->>'status'='Done'
    from public.wlf_ri_projects r where r.deleted_at is null and exists(select 1 from allowed a where a.section='projects')
    union all
    select e.actor,e.event_at,'damage','DD-'||d.demand_no||' · '||d.item_name,e.outcome,null::numeric,e.outcome='Received'
    from wlf_private.damage_demands d cross join lateral
      (values(d.confirmed_by,d.created_at,'Demand raised'),(d.received_by,d.received_at,'Received')) e(actor,event_at,outcome)
    where e.event_at is not null and exists(select 1 from allowed a where a.section='damage')
    union all
    select q.owner,q.created_at,'qms',q.project||' · '||q.component,q.status,null::numeric,q.status='Verified'
    from wlf_private.qms_components q where exists(select 1 from allowed a where a.section='qms')
    union all
    select l.actor,l.at,k.section,l.action,'Used',null::numeric,false
    from public.wlf_usage l join usage_codes k on k.action=l.action
    where wlf_private.can(k.option_key)
    union all
    select l.actor,l.at,'troubleshooting',l.action,'Viewed',null::numeric,false
    from public.wlf_usage l where l.action like 'Troubleshooting / %' and exists(
      select 1 from public.wlf_troubleshooting t
      where not t.deleted and t.controller=split_part(l.action,' / ',2)
        and (case when t.controller='GENERAL' or t.content->>'kind'='procedure'
          then t.content->>'category' else 'Error Solution' end)=split_part(l.action,' / ',3)
        and wlf_private.can(case when t.controller='GENERAL' then 'tb:general:'||t.id
          when t.content->>'kind'='procedure' then 'tb:option:'||t.id else 'tb:'||t.controller||':error' end))
    union all
    select l.actor,l.at,'documents',l.details,'Link opened',null::numeric,false
    from public.wlf_usage l where l.action='Documents Links'
      and exists(select 1 from allowed a where a.section='documents')
  )
  select e.* from entries e cross join viewer u
  where (not own or e.actor=u.id)
    and (since_at is null or e.happened_at>=since_at)
    and (until_at is null or e.happened_at<until_at)
$$;

create or replace function wlf_private.workspace_insights(a text,p jsonb)
returns jsonb language plpgsql stable set search_path='' as $$
declare
  u public.wlf_profiles := wlf_private.me();
  own boolean := a='getMyWorkspaceProfile';
  full_report boolean := a='getWorkspaceReport';
  from_date date := nullif(p->>'from','')::date;
  to_date date := nullif(p->>'to','')::date;
  member_id uuid := nullif(p->>'member','')::uuid;
  section_key text := coalesce(p->>'section','');
  row_offset integer := greatest(0,coalesce((p->>'offset')::integer,0));
  month_at timestamptz := date_trunc('month',now() at time zone 'Asia/Dhaka') at time zone 'Asia/Dhaka';
  result jsonb;
begin
  if not own and not wlf_private.ri_enabled('workspace:dashboard') then
    raise exception 'Workspace Dashboard access required';
  end if;
  if own then
    from_date := null;
    to_date := null;
    member_id := u.id;
    section_key := '';
  end if;
  if from_date>to_date then raise exception 'From date must be on or before To date.'; end if;
  if section_key<>'' and not exists(select 1 from wlf_private.workspace_sections(own) s where s.section=section_key) then
    raise exception 'You do not have access to that section.';
  end if;

  with available as materialized (select * from wlf_private.workspace_sections(own)),
  events as materialized (
    select e.* from wlf_private.workspace_activity(own,from_date::timestamp at time zone 'Asia/Dhaka',
      (to_date+1)::timestamp at time zone 'Asia/Dhaka') e
    where section_key='' or e.section=section_key
  ), filtered as materialized (
    select e.* from events e where member_id is null or e.actor=member_id
  ), modules as (
    select s.section,s.label,count(e.section) as activities,count(*) filter(where e.completed) as completed,
      coalesce(sum(e.minutes),0) as minutes
    from available s left join filtered e on e.section=s.section
    where section_key='' or s.section=section_key group by s.section,s.label
  ), totals as (
    select count(*) as activities,count(distinct actor) as members,
      count(*) filter(where completed) as completed,coalesce(sum(minutes),0) as minutes,
      min(happened_at) as first_at,max(happened_at) as last_at,
      count(*) filter(where happened_at>=month_at and happened_at<=now()) as month_activities,
      coalesce(sum(minutes) filter(where happened_at>=month_at and happened_at<=now()),0) as month_minutes
    from filtered
  ), members as (
    select p.id,p.name,p.role,count(*) as activities,count(*) filter(where e.completed) as completed,
      coalesce(sum(e.minutes),0) as minutes,max(e.happened_at) as last_at
    from filtered e join public.wlf_profiles p on p.id=e.actor group by p.id
  ), people as (
    select distinct p.id,p.name,p.role from events e join public.wlf_profiles p on p.id=e.actor
  ), weeks as (
    select date_trunc('week',e.happened_at at time zone 'Asia/Dhaka')::date as week,
      count(*) as activities,coalesce(sum(e.minutes),0) as minutes
    from filtered e group by week order by week desc limit 12
  ), recent as (
    select e.happened_at,e.section,e.entry,e.outcome,e.minutes,p.name
    from filtered e join public.wlf_profiles p on p.id=e.actor
    order by e.happened_at desc,e.section,e.entry,e.outcome,e.actor
    limit case when full_report then 2500 else 25 end offset case when full_report then 0 else row_offset end
  ), previous as (
    select count(*) as activities,count(distinct e.actor) as members,
      count(*) filter(where e.completed) as completed,coalesce(sum(e.minutes),0) as minutes
    from wlf_private.workspace_activity(false,
      (from_date-(to_date-from_date+1))::timestamp at time zone 'Asia/Dhaka',
      from_date::timestamp at time zone 'Asia/Dhaka') e
    where (section_key='' or e.section=section_key) and (member_id is null or e.actor=member_id)
  )
  select jsonb_build_object(
    'totals',to_jsonb(t),
    'previous',case when not own and from_date is not null and to_date is not null then (select to_jsonb(v) from previous v) end,
    'sections',coalesce((select jsonb_agg(to_jsonb(s) order by s.label) from available s),'[]'),
    'modules',coalesce((select jsonb_agg(to_jsonb(m) order by m.activities desc,m.label) from modules m),'[]'),
    'members',coalesce((select jsonb_agg(to_jsonb(m) order by m.activities desc,m.name,m.id) from members m),'[]'),
    'people',coalesce((select jsonb_agg(to_jsonb(m) order by m.name,m.id) from people m),'[]'),
    'weeks',coalesce((select jsonb_agg(to_jsonb(w) order by w.week) from weeks w),'[]'),
    'recent',coalesce((select jsonb_agg(to_jsonb(r) order by r.happened_at desc,r.section,r.entry,r.outcome) from recent r),'[]')
  ) into result from totals t;
  if full_report and (result->'totals'->>'activities')::bigint>2500 then
    raise exception 'More than 2500 activities match. Choose a shorter date range or a section.';
  end if;
  if own then
    result := result||jsonb_build_object(
      'profile',jsonb_build_object('name',u.name,'email',u.email,'role',u.role,'status',u.status,
        'joinedAt',u.created_at,'lastSignIn',(select last_sign_in_at from auth.users where id=u.auth_user_id)),
      'projects',case when wlf_private.ri_enabled('ri:projects') then (
        select jsonb_build_object(
          'led',count(*) filter(where data->>'lead'=u.id::text),
          'collaborating',count(*) filter(where data->'collaborators' ? u.id::text),
          'completed',count(*) filter(where data->>'status'='Done'),
          'active',count(*) filter(where data->>'status' in ('In Progress','On Hold')))
        from public.wlf_ri_projects r where r.deleted_at is null and (r.owner=u.id or data->>'lead'=u.id::text
          or data->'collaborators' ? u.id::text
          or exists(select 1 from jsonb_array_elements(r.data->'tasks') t where t->>'owner'=u.id::text))
      ) end);
  end if;
  return result;
end
$$;

create or replace function wlf_private.rpc(a text,args jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}');
  result jsonb;
  selected jsonb;
  doc_name text;
begin
  if not wlf_private.approved() then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
  if octet_length(args::text)>100000 then raise exception 'Request too large'; end if;
  if a in ('getQmsComponents','saveQmsComponent') then
    return wlf_private.qms_components_api(a,p);
  elsif a in ('getMyWorkspaceProfile','getWorkspaceDashboard','getWorkspaceReport') then
    return wlf_private.workspace_insights(a,p);
  elsif a in ('listAppUsers','adminListUsers') then
    if not wlf_private.super() then raise exception 'Permission denied: Super Admin only'; end if;
    return jsonb_build_object('users',coalesce((select jsonb_agg(wlf_private.safe_user(u) order by u.created_at)
      from public.wlf_profiles u where u.auth_user_id is not null),'[]'),'catalog',wlf_private.catalog());
  elsif a='getDamageDashboard' and p->>'status' in ('Pending','Received') then
    selected := wlf_private.damage_demands_api(a,p);
    result := wlf_private.damage_demands_api(a,p-'status'-'cursor');
    return result||jsonb_build_object('rows',selected->'rows','nextCursor',selected->'nextCursor','pageTotal',selected->'total');
  elsif a='logAction' and args->>0='Documents Links' then
    select name into doc_name from public.wlf_documents where id=(args->>1)::uuid;
    if not found then raise exception 'Document link no longer available.'; end if;
    insert into public.wlf_usage(actor,action,details) values(auth.uid(),'Documents Links',doc_name);
    return 'true';
  end if;
  result := wlf_private.rpc_before_workspace(a,args);
  if a in ('getSession','getAppContext') then return result||jsonb_build_object('workspaceUpdate',true); end if;
  return result;
end
$$;

revoke all on function public.wlf_backup_admin_before_workspace(text,uuid,jsonb),
  public.wlf_backup_admin(text,uuid,jsonb),wlf_private.rpc_before_workspace(text,jsonb),
  wlf_private.catalog_before_workspace(),wlf_private.catalog(),
  wlf_private.qms_component_row(wlf_private.qms_components,public.wlf_profiles),wlf_private.qms_components_api(text,jsonb),
  wlf_private.workspace_sections(boolean),wlf_private.workspace_activity(boolean,timestamptz,timestamptz),
  wlf_private.workspace_insights(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.wlf_backup_admin(text,uuid,jsonb) to service_role;
revoke all on function wlf_private.rpc(text,jsonb) from public,anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
-- Refresh the existing invoker endpoint so it resolves the new dispatch function.
create or replace function public.wlf_rpc(action text,args jsonb default '[]')
returns jsonb language sql security invoker set search_path='' as $$select wlf_private.rpc(action,args)$$;
notify pgrst,'reload schema';
commit;

select
  (select count(*)=3 from public.wlf_forms f where f.category in ('commissioning','aftersales','installation')
    and exists(select 1 from jsonb_array_elements(f.schema->'fields') x where lower(btrim(x->>'label'))='project address')) as project_address_ready,
  to_regprocedure('wlf_private.workspace_insights(text,jsonb)') is not null as dashboard_and_profile_ready,
  not has_table_privilege('authenticated','wlf_private.qms_components','select') as qms_private,
  has_function_privilege('service_role','public.wlf_backup_admin(text,uuid,jsonb)','execute')
    and not has_function_privilege('authenticated','public.wlf_backup_admin(text,uuid,jsonb)','execute') as deletion_server_only;


-- ==================== UPDATE_SECTIONS_V230.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.3.0 : Sections, Name & ID, permission update
-- Run in Supabase > SQL Editor on the EXISTING v2.2 project (after the
-- 7 Nov 2026 Damage Demand and Workspace updates). Safe to run twice.
-- Take a backup first (Backup kit: 01_STRUCTURE_BACKUP + 02_DATA_BACKUP).
--
-- What changes
--  * Profiles get Employee ID and Section. Sign-up stores Name, ID, Section.
--  * User types: Super Admin, R&I user (Section R&I Electrical/Mechanical),
--    section user. The old Admin role is removed.
--  * Nobody except Super Admin gets any option automatically.
--  * Support / R&I forms: "Name & ID" becomes two locked fields, Name and ID,
--    filled from the login profile on the server.
--  * Support tickets return Name (ID) labels instead of e-mail addresses.
--  * SUPPORT USER filter: requesters of the team's section.
--  * Super Admin profile: Md. Saiful Islam / 44711 / R&I Electrical.
-- Nothing here deletes users or records. That is the separate
-- CLEANUP_KEEP_SUPER_ADMIN_V230.sql file.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc(text,jsonb)') is null
     or to_regprocedure('wlf_private.workspace_insights(text,jsonb)') is null
     or to_regprocedure('wlf_private.damage_demands_api(text,jsonb)') is null
     or to_regprocedure('wlf_private.save_support_v220(text,jsonb)') is null then
    raise exception 'STOP: apply the v2.2 and 7 November 2026 updates first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- sections
create or replace function wlf_private.sections() returns text[]
language sql immutable set search_path='' as $$
  select array['Sales','R&I Electrical','R&I Mechanical','Production','QM','Installation',
    'Commissioning','After Sales','SCM','Dispatch','Process','Business Planning & Development',
    'Factory Maintenance']
$$;

-- Support team -> requester section (SUPPORT USER filter)
create or replace function wlf_private.team_section(team text) returns text
language sql immutable set search_path='' as $$
  select case team when 'commissioning' then 'Commissioning' when 'aftersales' then 'After Sales'
    when 'installation' then 'Installation' when 'production' then 'Production'
    when 'qc' then 'QM' when 'maintenance' then 'Factory Maintenance' end
$$;

-- R&I Electrical / R&I Mechanical users process support (internal role 'R&I')
create or replace function wlf_private.role_for(section text) returns text
language sql immutable set search_path='' as $$
  select case when section in ('R&I Electrical','R&I Mechanical') then 'R&I' else 'User' end
$$;

-- ---------------------------------------------------------------- profiles
alter table public.wlf_profiles add column if not exists employee_id text;
alter table public.wlf_profiles add column if not exists section text;
do $cols$ begin
  if not exists (select 1 from pg_constraint where conrelid='public.wlf_profiles'::regclass and conname='wlf_profiles_employee_id_check') then
    alter table public.wlf_profiles add constraint wlf_profiles_employee_id_check
      check (employee_id is null or employee_id ~ '^[A-Za-z0-9][A-Za-z0-9 ./_-]{0,29}$');
  end if;
  if not exists (select 1 from pg_constraint where conrelid='public.wlf_profiles'::regclass and conname='wlf_profiles_section_check') then
    alter table public.wlf_profiles add constraint wlf_profiles_section_check
      check (section is null or section in ('Sales','R&I Electrical','R&I Mechanical','Production','QM','Installation',
        'Commissioning','After Sales','SCM','Dispatch','Process','Business Planning & Development','Factory Maintenance'));
  end if;
end $cols$;
create index if not exists wlf_profiles_section_idx on public.wlf_profiles(section) where status='Approved';

-- Role list without Admin. Former Admin accounts become section users with no options.
alter table public.wlf_profiles disable trigger wlf_deletion_guard;
do $roles$ declare c text; begin
  for c in select conname from pg_constraint where conrelid='public.wlf_profiles'::regclass and contype='c'
           and pg_get_constraintdef(oid) like '%role%' and conname<>'wlf_profiles_role_v230' loop
    execute format('alter table public.wlf_profiles drop constraint %I', c);
  end loop;
end $roles$;
update public.wlf_profiles set role='User', permissions='{}', access_revision=access_revision+1 where role='Admin';
do $roles2$ begin
  if not exists (select 1 from pg_constraint where conrelid='public.wlf_profiles'::regclass and conname='wlf_profiles_role_v230') then
    alter table public.wlf_profiles add constraint wlf_profiles_role_v230 check (role in ('Super Admin','R&I','User'));
  end if;
end $roles2$;

-- Super Admin profile details (e-mail, password and access stay unchanged)
update public.wlf_profiles set name='Md. Saiful Islam', employee_id='44711', section='R&I Electrical'
 where email='liftrndelectrical@gmail.com' and role='Super Admin'
   and (name, coalesce(employee_id,''), coalesce(section,'')) is distinct from ('Md. Saiful Islam','44711','R&I Electrical');
alter table public.wlf_profiles enable trigger wlf_deletion_guard;

-- ---------------------------------------------------------------- people labels
create or replace function wlf_private.person_label(person uuid) returns text
language sql stable security definer set search_path='' as $$
  select case when p.id is null then ''
    else coalesce(nullif(p.name,''), p.email) || case when coalesce(p.employee_id,'')<>'' then ' ('||p.employee_id||')' else '' end end
  from (select null::int) d left join public.wlf_profiles p on p.id=person
$$;
-- Name and ID for server-side form auto-fill, separated by the unit separator
create or replace function wlf_private.person_tag(person uuid) returns text
language sql stable security definer set search_path='' as $$
  select coalesce((select coalesce(p.name,'')||chr(31)||coalesce(p.employee_id,'') from public.wlf_profiles p where p.id=person),'')
$$;

-- ---------------------------------------------------------------- access
create or replace function wlf_private.can(k text) returns boolean
language sql stable security definer set search_path='' as $$
  select coalesce((select p.status='Approved' and (p.role='Super Admin' or k=any(p.permissions))
    from public.wlf_profiles p where p.id=auth.uid()),false)
$$;

create or replace function wlf_private.safe_user(p public.wlf_profiles) returns jsonb
language sql immutable set search_path='' as $$
  select jsonb_build_object('email',p.email,'name',p.name,'role',p.role,'status',p.status,
    'permissions',p.permissions,'accessRevision',p.access_revision,
    'empId',coalesce(p.employee_id,''),'section',coalesce(p.section,''),
    'label',coalesce(nullif(p.name,''),p.email)||case when coalesce(p.employee_id,'')<>'' then ' ('||p.employee_id||')' else '' end)
$$;

-- R&I users for forwarding, labels and filters (teams = support access)
create or replace function wlf_private.directory() returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(jsonb_build_object('email',p.email,'name',p.name,'role',p.role,'status',p.status,
      'empId',coalesce(p.employee_id,''),'section',coalesce(p.section,''),
      'label',coalesce(nullif(p.name,''),p.email)||case when coalesce(p.employee_id,'')<>'' then ' ('||p.employee_id||')' else '' end,
      'teams',to_jsonb(array(select t.id from wlf_private.support_teams() t where ('support:'||t.id||':request')=any(p.permissions) order by t.sort_order)))
    order by p.name),'[]')
  from public.wlf_profiles p where p.status='Approved' and p.role='R&I' and p.auth_user_id is not null and wlf_private.approved()
$$;

-- Approved requesters of one support team, by Section
create or replace function wlf_private.team_users(team text) returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(jsonb_build_object('email',p.email,'name',p.name,'empId',coalesce(p.employee_id,''),
      'section',p.section,
      'label',coalesce(nullif(p.name,''),p.email)||case when coalesce(p.employee_id,'')<>'' then ' ('||p.employee_id||')' else '' end)
    order by p.name,p.email),'[]')
  from public.wlf_profiles p
  where p.status='Approved' and p.auth_user_id is not null and p.section=wlf_private.team_section(team)
$$;

-- Sign-up: Name, Employee ID and Section from Auth metadata. Status stays Pending.
create or replace function wlf_private.new_user() returns trigger
language plpgsql security definer set search_path='' as $$
declare
  meta jsonb := coalesce(new.raw_user_meta_data,'{}'::jsonb);
  sec text := nullif(btrim(coalesce(meta->>'section','')),'');
  emp text := nullif(btrim(coalesce(meta->>'employeeId','')),'');
begin
  if sec is not null and not (sec = any(wlf_private.sections())) then sec := null; end if;
  if emp is not null and emp !~ '^[A-Za-z0-9][A-Za-z0-9 ./_-]{0,29}$' then emp := null; end if;
  insert into public.wlf_profiles(id,auth_user_id,email,name,employee_id,section,role) values(
    new.id,new.id,lower(new.email),
    left(coalesce(nullif(btrim(coalesce(meta->>'name','')),''),split_part(new.email,'@',1)),120),
    emp, sec, wlf_private.role_for(sec));
  return new;
end
$$;

-- Catalog: team access labels (normal users submit, R&I users handle)
do $cat$ begin
  if to_regprocedure('wlf_private.catalog_before_sections()') is null then
    alter function wlf_private.catalog() rename to catalog_before_sections;
  end if;
end $cat$;
create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(case when e->>'key' like 'support:%:request' then
      jsonb_set(e,'{label}',to_jsonb(coalesce((select replace(t.title,' Support Request','') from wlf_private.support_teams() t
        where 'support:'||t.id||':request'=e->>'key'), e->>'label'))) else e end order by o),'[]')
  from jsonb_array_elements(wlf_private.catalog_before_sections()) with ordinality x(e,o)
$$;

-- ---------------------------------------------------------------- forms
-- "Name & ID" -> Name + ID (locked, filled from the login profile)
create or replace function wlf_private.split_identity_fields(fields jsonb) returns jsonb
language sql immutable set search_path='' as $$
  select case when jsonb_typeof(fields)<>'array' or fields @> '[{"id":"login_name"}]'::jsonb then fields else
   coalesce((select jsonb_agg(s.f order by e.o, s.sub)
    from jsonb_array_elements(fields) with ordinality e(f,o)
    cross join lateral (
      select 1 as sub, case when (e.f->>'autoFill'='identity' or (coalesce(e.f->>'autoFill','')='' and wlf_private.field_role(e.f)='identity')) and e.o=(select min(z.o) from jsonb_array_elements(fields) with ordinality z(f,o) where z.f->>'autoFill'='identity' or (coalesce(z.f->>'autoFill','')='' and wlf_private.field_role(z.f)='identity'))
        then jsonb_build_object('id','login_name','label','Name','type','text','help','Filled from your login profile.','required',true,'autoFill','name','options','[]'::jsonb)
        else e.f end as f
      union all
      select 2, jsonb_build_object('id','login_id','label','ID','type','text','help','Filled from your login profile.','required',true,'autoFill','empid','options','[]'::jsonb)
      where (e.f->>'autoFill'='identity' or (coalesce(e.f->>'autoFill','')='' and wlf_private.field_role(e.f)='identity')) and e.o=(select min(z.o) from jsonb_array_elements(fields) with ordinality z(f,o) where z.f->>'autoFill'='identity' or (coalesce(z.f->>'autoFill','')='' and wlf_private.field_role(z.f)='identity'))
    ) s), fields) end
$$;
-- Field editor: new auto-fill options name (Login Name) and empid (Login ID)
CREATE OR REPLACE FUNCTION wlf_private.form_fields(fields jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare field jsonb; field_id text; label text; kind text; auto_fill text; choices jsonb; result jsonb='[]';
begin
  if jsonb_typeof(fields) is distinct from 'array' or jsonb_array_length(fields)>60
      or octet_length(fields::text)>45000 then
    raise exception 'A form can contain up to 60 fields and 45 KB of settings.';
  end if;
  for field in select value from jsonb_array_elements(fields) loop
    field_id=field->>'id'; label=btrim(field->>'label'); kind=field->>'type';
    auto_fill=coalesce(field->>'autoFill','');
    choices=coalesce(field->'options','[]');
    if coalesce(field_id,'') !~ '^[-a-zA-Z0-9_]{2,100}$'
        or result @> jsonb_build_array(jsonb_build_object('id',field_id))
        or coalesce(length(label),0) not between 1 and 180
        or coalesce(kind,'') not in ('text','textarea','date','number','select','multi','radio','checkbox')
        or auto_fill not in ('','today','identity','name','empid','none')
        or jsonb_typeof(choices)<>'array' or jsonb_array_length(choices)>100 then
      raise exception 'Check field names, types and unique IDs.';
    end if;
    if exists(select 1 from jsonb_array_elements(choices) c
        where jsonb_typeof(c)<>'string' or length(btrim(c#>>'{}')) not between 1 and 300)
        or (select count(distinct btrim(value)) from jsonb_array_elements_text(choices))<>jsonb_array_length(choices)
        or (kind in ('select','multi','radio') and jsonb_array_length(choices)=0) then
      raise exception 'Check the options for %.', label;
    end if;
    if kind not in ('select','multi','radio','checkbox') then choices='[]'; end if;
    if (auto_fill in ('identity','name','empid') and kind not in ('text','textarea')) or (auto_fill='today' and kind<>'date') then
      auto_fill='none';
    end if;
    result=result||jsonb_build_array(jsonb_build_object('id',field_id,'label',label,'type',kind,
      'help',left(coalesce(field->>'help',''),2000),'required',coalesce((field->>'required')::boolean,false),
      'autoFill',auto_fill,'options',choices));
  end loop;
  return result;
end
$function$;

-- Server fills Name and ID from the login profile (identity_name carries name<US>id)
CREATE OR REPLACE FUNCTION wlf_private.form_values(form jsonb, vals jsonb, identity_name text, submitted_on date, previous jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare f jsonb; x jsonb; txt text; field_id text; kind text; auto_fill text; choices jsonb; result jsonb='{}';
begin
  if jsonb_typeof(vals) is distinct from 'object' or octet_length(vals::text)>64000 then
    raise exception 'Invalid or oversized submission.';
  end if;
  for f in select value from jsonb_array_elements(form->'fields') loop
    field_id=f->>'id'; kind=f->>'type'; choices=coalesce(f->'options','[]');
    auto_fill=coalesce(f->>'autoFill','');
    if auto_fill='name' and kind in ('text','textarea') then
      x=coalesce(previous->field_id,to_jsonb(split_part(coalesce(identity_name,''),chr(31),1)));
    elsif auto_fill='empid' and kind in ('text','textarea') then
      x=coalesce(previous->field_id,to_jsonb(split_part(coalesce(identity_name,''),chr(31),2)));
    elsif (auto_fill='identity' or (auto_fill='' and wlf_private.field_role(f)='identity'))
        and kind in ('text','textarea') then
      x=coalesce(previous->field_id,to_jsonb(case when position(chr(31) in coalesce(identity_name,''))>0
        then split_part(identity_name,chr(31),1)||case when split_part(identity_name,chr(31),2)<>'' then ' - '||split_part(identity_name,chr(31),2) else '' end
        else identity_name end));
    elsif (auto_fill='today' or (auto_fill='' and field_id='submitted_date')) and kind='date' then
      x=coalesce(previous->field_id,to_jsonb(to_char(submitted_on,'YYYY-MM-DD')));
    elsif kind='multi' or (kind='checkbox' and jsonb_array_length(choices)>0) then
      x=coalesce(vals->field_id,'[]');
      if jsonb_typeof(x)<>'array' or jsonb_array_length(x)>100 then
        raise exception 'Invalid multiple choice: %.', f->>'label';
      end if;
    elsif kind='checkbox' then
      x=coalesce(vals->field_id,'false');
      if jsonb_typeof(x)<>'boolean' then raise exception 'Invalid checkbox: %.', f->>'label'; end if;
    else
      x=coalesce(vals->field_id,'""');
      if jsonb_typeof(x) not in ('string','number') then raise exception 'Invalid field: %.',f->>'label'; end if;
      txt=btrim(x#>>'{}');
      if length(txt)>4000 then raise exception 'Field text too long: %.', f->>'label'; end if;
      if txt<>'' and kind='number' and txt !~ '^[-+]?[0-9]+([.][0-9]+)?$' then
        raise exception 'Enter a number for %.', f->>'label';
      end if;
      if txt<>'' and kind='date' and (txt !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or to_char(txt::date,'YYYY-MM-DD')<>txt) then
        raise exception 'Invalid date: %.', f->>'label';
      end if;
      x=to_jsonb(txt);
    end if;
    if coalesce((f->>'required')::boolean,false) and (x is null or x in ('""','[]','false','null')) then
      raise exception 'Required: %.',f->>'label';
    end if;
    if jsonb_array_length(choices)>0 and exists(
        select 1 from jsonb_array_elements(case when jsonb_typeof(x)='array' then x else jsonb_build_array(x) end) a
        where a<>'""' and not(choices @> jsonb_build_array(a))) then
      raise exception 'Invalid choice: %.',f->>'label';
    end if;
    result=result||jsonb_build_object(field_id,x);
  end loop;
  return result;
end
$function$;

-- Support submit/edit: pass Name and ID of the requester to auto-fill
CREATE OR REPLACE FUNCTION wlf_private.save_support_v220(action text, payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  u public.wlf_profiles=wlf_private.me(); r public.wlf_requests; form public.wlf_forms;
  receipt public.wlf_operations; op text=payload->>'mutationId'; team text=payload->>'category';
  vals jsonb; lift text; ref text; event_name text; comment text;
  today date=(now() at time zone 'Asia/Dhaka')::date;
begin
  if u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED'; end if;
  if action='saveSupportSchema' then
    if u.role<>'Super Admin' then raise exception 'Super Admin only'; end if;
    vals=wlf_private.form_fields(payload->'schema'->'fields');
    update public.wlf_forms set schema=jsonb_set(schema,'{fields}',vals),revision=revision+1
      where category=team and revision=(payload->>'revision')::integer returning * into form;
    if not found then raise exception 'CONFLICT: Form changed. Refresh before editing.'; end if;
    return form.schema||jsonb_build_object('revision',form.revision);
  end if;
  if action not in ('createSupportRequest','editSupportRequest') then raise exception 'Unsupported support action'; end if;
  if action='editSupportRequest' and u.role<>'Super Admin' then raise exception 'Super Admin only'; end if;
  if coalesce(op,'') !~ '^[-a-zA-Z0-9]{12,100}$' then raise exception 'Invalid operation ID'; end if;
  perform pg_advisory_xact_lock(hashtextextended(u.id::text||op,0));
  if exists(select 1 from wlf_private.archived_operations where actor=u.id and mutation_id=op) then
    raise exception 'This operation belongs to an archived request.';
  end if;
  select * into receipt from public.wlf_operations where actor=u.id and mutation_id=op;
  if found then
    if receipt.action<>action or receipt.payload<>payload then raise exception 'Operation ID reused with different data'; end if;
    select * into r from public.wlf_requests where id=receipt.request_id and deleted_at is null
      and wlf_private.visible(category,created_by);
    if not found then raise exception 'Request no longer available'; end if;
    return jsonb_build_object('id',r.id,'revision',r.revision,'status',r.status,'duplicate',true,
      'ticket',wlf_private.ticket(r),'summary',wlf_private.summary());
  end if;
  if action='createSupportRequest' then
    if not coalesce(wlf_private.team(team),false) or u.role not in ('User','Super Admin') then raise exception 'Permission denied'; end if;
    select * into form from public.wlf_forms where category=team for share;
    if not found then raise exception 'Unknown support team'; end if;
    if payload ? 'formRevision' and form.revision is distinct from (payload->>'formRevision')::integer then
      raise exception 'CONFLICT: Form changed. Reopen the request form.';
    end if;
    vals=wlf_private.form_values(form.schema,payload->'values',wlf_private.person_tag(u.id),today);
    lift=left(regexp_replace(wlf_private.field_display(form.schema,vals,'lift'),'[^[:alnum:]_.-]+','-','g'),64);
    ref='TCS'||nextval('wlf_private.support_reference_sequence')||'-'||coalesce(nullif(lift,''),'NO-LIFT')||'-'||to_char(today,'YYYYMMDD');
    insert into public.wlf_requests(category,created_by,values,form_schema,reference,search_text)
      values(team,u.id,vals,form.schema,ref,vals::text) returning * into r;
    event_name='submit'; comment='Request submitted';
  else
    select * into r from public.wlf_requests where id=(payload->>'id')::uuid and deleted_at is null for update;
    if not found or r.revision is distinct from (payload->>'revision')::integer then
      raise exception 'CONFLICT: Request changed. Refresh and review.';
    end if;
    vals=wlf_private.form_values(r.form_schema,payload->'values',
      wlf_private.person_tag(r.created_by),(r.created_at at time zone 'Asia/Dhaka')::date,r.values);
    update public.wlf_requests set values=vals, search_text=vals::text, revision=revision+1,updated_at=now()
      where id=r.id returning * into r;
    event_name='edit form'; comment='Form corrected by Super Admin';
  end if;
  insert into public.wlf_history(request_id,actor,action,comment,to_user) values(r.id,u.id,event_name,comment,r.assigned_to);
  insert into public.wlf_operations(actor,mutation_id,action,request_id,payload) values(u.id,op,action,r.id,payload);
  return jsonb_build_object('id',r.id,'revision',r.revision,'status',r.status,'ticket',wlf_private.ticket(r),
    'summary',wlf_private.summary());
end
$function$;

-- R&I activity: Name and ID auto-fill; "Submitted by" stores Name (ID)
CREATE OR REPLACE FUNCTION wlf_private.ri_activity(action text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  u public.wlf_profiles=wlf_private.me(); c public.wlf_ri_categories; rec public.wlf_ri_entries;
  entry_id uuid; op uuid; payload_hash text; vals jsonb; current_status text; title text; category_id text=p->>'category';
  section_name text; after_at timestamptz; after_id uuid; start_date date; end_date date; rows jsonb;
begin
  if not wlf_private.ri_enabled('ri:activity') then raise exception 'R&I Team Activity access required'; end if;
  if action='getRiCategories' then return wlf_private.ri_categories(); end if;

  if action='saveRiCategory' or action='setRiCategoryActive' then
    if u.role<>'Super Admin' then raise exception 'Super Admin only'; end if;
    if action='setRiCategoryActive' then
      update public.wlf_ri_categories set active=(p->>'active')::boolean,revision=revision+1
        where id=category_id and revision=(p->>'revision')::integer returning * into c;
    else
      title=btrim(coalesce(p->>'name',''));
      section_name=p->>'section';
      if length(title) not between 1 and 120 or coalesce(section_name,'') not in ('team','scm','sales','reports') then
        raise exception 'Enter a category name and select its tab.';
      end if;
      vals=jsonb_build_object('fields',wlf_private.form_fields(p->'fields'));
      if (p->>'revision')::integer=0 then
        if coalesce(category_id,'') !~ '^custom-[-a-f0-9]{36}$' then raise exception 'Invalid category ID'; end if;
        perform pg_advisory_xact_lock(hashtextextended('wlf-category:'||section_name,0));
        insert into public.wlf_ri_categories(id,section,name,position,schema)
          values(category_id,section_name,title,coalesce((select max(position)+1 from public.wlf_ri_categories),1),vals)
          on conflict(id) do nothing returning * into c;
      else
        update public.wlf_ri_categories set section=section_name,name=title,schema=vals,revision=revision+1
          where id=category_id and revision=(p->>'revision')::integer returning * into c;
      end if;
    end if;
    if not found then raise exception 'CONFLICT: Category changed. Refresh and review.'; end if;
    return to_jsonb(c);
  end if;

  select * into c from public.wlf_ri_categories where id=category_id and (active or u.role='Super Admin');
  if not found then raise exception 'Activity category not found'; end if;

  if action='getRiEntries' then
    start_date=nullif(p->>'from','')::date; end_date=nullif(p->>'to','')::date;
    if start_date>end_date then raise exception 'Invalid date range'; end if;
    after_at=nullif(p->>'beforeAt','')::timestamptz; after_id=nullif(p->>'beforeId','')::uuid;
    select coalesce(jsonb_agg(to_jsonb(e)-'last_operation'-'last_payload_hash' order by created_at desc,id desc),'[]')
    into rows
    from (
      select * from public.wlf_ri_entries e
      where e.category=c.id and deleted_at is null
        and (start_date is null or (created_at at time zone 'Asia/Dhaka')::date>=start_date)
        and (end_date is null or (created_at at time zone 'Asia/Dhaka')::date<=end_date)
        and (coalesce(p->>'status','')='' or status=p->>'status')
        and (coalesce(p->>'query','')='' or position(lower(left(p->>'query',200)) in lower(author_name||' '||values::text))>0)
        and (after_at is null or (created_at,id)<(after_at,after_id))
      order by created_at desc,id desc limit 26
    ) e;
    return jsonb_build_object('entries',case when jsonb_array_length(rows)>25 then rows-25 else rows end,
      'hasMore',jsonb_array_length(rows)>25,
      'statuses',(select coalesce(jsonb_agg(status order by status),'[]') from (
        select distinct status from public.wlf_ri_entries where category=c.id and deleted_at is null) s));
  end if;

  if action not in ('saveRiEntry','deleteRiEntry') then raise exception 'Unsupported activity action'; end if;
  if action='deleteRiEntry' and u.role<>'Super Admin' then raise exception 'Super Admin only'; end if;
  entry_id=(p->>'id')::uuid; op=(p->>'operation')::uuid; payload_hash=md5(action||p::text);
  if entry_id is null or op is null then raise exception 'Missing activity or operation ID'; end if;
  perform pg_advisory_xact_lock(hashtextextended('wlf-ri-entry:'||entry_id,0));
  select * into rec from public.wlf_ri_entries where id=entry_id and category=c.id for update;
  if found then
    if rec.owner<>u.id and u.role<>'Super Admin' then raise exception 'Only the creator or Super Admin can edit this entry'; end if;
    if rec.last_operation=op then
      if rec.last_payload_hash<>payload_hash then raise exception 'Operation ID reused with different data'; end if;
      return to_jsonb(rec)-'last_operation'-'last_payload_hash';
    end if;
    if rec.deleted_at is not null or rec.revision is distinct from (p->>'revision')::integer then
      raise exception 'CONFLICT: Activity changed. Refresh and review.';
    end if;
    if action='deleteRiEntry' then
      update public.wlf_ri_entries set deleted_at=now(),updated_at=now(),revision=revision+1,
        last_operation=op,last_payload_hash=payload_hash where id=entry_id returning * into rec;
    else
      vals=wlf_private.form_values(rec.form_schema,p->'values',wlf_private.person_tag(rec.owner),
        (rec.created_at at time zone 'Asia/Dhaka')::date,rec.values);
      current_status=coalesce(nullif(wlf_private.field_display(rec.form_schema,vals,'status'),''),'Submitted');
      update public.wlf_ri_entries set values=vals,status=current_status,updated_at=now(),revision=revision+1,
        last_operation=op,last_payload_hash=payload_hash where id=entry_id returning * into rec;
    end if;
  else
    if action<>'saveRiEntry' or (p->>'revision')::integer is distinct from 0
        or exists(select 1 from wlf_private.ri_entry_archive where id=entry_id) then
      raise exception 'Activity no longer available';
    end if;
    select * into c from public.wlf_ri_categories where id=category_id for share;
    if not c.active or c.revision is distinct from (p->>'formRevision')::integer then
      raise exception 'CONFLICT: Form changed. Reopen the form.';
    end if;
    vals=wlf_private.form_values(c.schema,p->'values',wlf_private.person_tag(u.id),(now() at time zone 'Asia/Dhaka')::date);
    current_status=coalesce(nullif(wlf_private.field_display(c.schema,vals,'status'),''),'Submitted');
    insert into public.wlf_ri_entries(id,category,owner,author_name,status,form_schema,values,last_operation,last_payload_hash)
      values(entry_id,c.id,u.id,wlf_private.person_label(u.id),current_status,c.schema,vals,op,payload_hash) returning * into rec;
    insert into public.wlf_usage(actor,action,details) values(u.id,'R&I Team Activity',c.name);
  end if;
  return to_jsonb(rec)-'last_operation'-'last_payload_hash';
end
$function$;

-- Tickets: Name (ID) labels for requester, assignee, solver and history
CREATE OR REPLACE FUNCTION wlf_private.ticket(r wlf_requests, full_data boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select jsonb_build_object('id',r.id,'reference',r.reference,'category',r.category,'status',r.status,'createdBy',(select email from public.wlf_profiles where id=r.created_by),'createdByLabel',wlf_private.person_label(r.created_by),'assignedToLabel',case when r.assigned_to is null then '' else wlf_private.person_label(r.assigned_to) end,'solvedByLabel',case when r.solved_by is null then '' else wlf_private.person_label(r.solved_by) end,'notSolvedByLabel',case when r.not_solved_by is null then '' else wlf_private.person_label(r.not_solved_by) end,'assignedTo',coalesce((select email from public.wlf_profiles where id=r.assigned_to),''),'createdAt',r.created_at,'updatedAt',r.updated_at,'revision',r.revision,'values',r.values,
  'project',wlf_private.field_display(r.form_schema,r.values,'project'),
  'lift',wlf_private.field_display(r.form_schema,r.values,'lift'),
  'controller',to_jsonb(array(select wlf_private.field_choices(r.form_schema,r.values,'controller'))),
  'sub',to_jsonb(array(select wlf_private.field_choices(r.form_schema,r.values,'sub'))),
  'authorName',(select name from public.wlf_profiles where id=r.created_by),'formSchema',case when full_data then r.form_schema else '{}'::jsonb end,'solution',case when full_data then r.solution else '' end,'solvedBy',coalesce((select email from public.wlf_profiles where id=r.solved_by),''),'solvedAt',r.solved_at,'notSolvedBy',coalesce((select email from public.wlf_profiles where id=r.not_solved_by),''),'notSolvedAt',r.not_solved_at,'history',case when full_data then coalesce((select jsonb_agg(ev order by hid) from(select h.id hid,jsonb_build_object('at',h.at,'actor',p.email,'actorLabel',wlf_private.person_label(h.actor),'action',h.action,'comment',h.comment,'to',coalesce(q.email,''),'toLabel',case when h.to_user is null then '' else wlf_private.person_label(h.to_user) end) ev from public.wlf_history h join public.wlf_profiles p on p.id=h.actor left join public.wlf_profiles q on q.id=h.to_user where h.request_id=r.id order by h.id desc limit 150)x),'[]') else '[]'::jsonb end)$function$;

-- Support filter: SUPPORT USER (requester)
CREATE OR REPLACE FUNCTION wlf_private.filtered(f jsonb)
 RETURNS SETOF wlf_requests
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select r.* from public.wlf_requests r where r.deleted_at is null and wlf_private.visible(r.category,r.created_by)
 and(coalesce(f->>'category','')='' or r.category=f->>'category')
 and(coalesce(f->>'status','')='' or r.status=f->>'status')
 and(coalesce(f->>'requester','')='' or r.created_by=(select id from public.wlf_profiles where email=f->>'requester'))
 and(coalesce(f->>'assignee','')='' or r.assigned_to=(select id from public.wlf_profiles where email=f->>'assignee'))
 and(coalesce(f->>'engineer','')='' or case when f->>'dateBasis'='solved' or f->>'status'='Solved' then r.solved_by=(select id from public.wlf_profiles where email=f->>'engineer') else exists(select 1 from public.wlf_history h join public.wlf_profiles p on p.id=h.actor where h.request_id=r.id and p.email=f->>'engineer' and h.action in ('receive','solve','forward','notSolved','pending')) end)
 and(coalesce(f->>'from','')='' or (case when f->>'dateBasis'='solved' then r.solved_at else r.created_at end at time zone 'Asia/Dhaka')::date >= (f->>'from')::date)
 and(coalesce(f->>'to','')='' or (case when f->>'dateBasis'='solved' then r.solved_at else r.created_at end at time zone 'Asia/Dhaka')::date <= (f->>'to')::date)
 and(coalesce(f->>'query','')='' or position(lower(left(f->>'query',200)) in lower(r.search_text||' '||r.reference||' '||r.id||' '||r.solution))>0)
 and(coalesce(f->>'controller','')='' or exists(select 1 from wlf_private.field_choices(r.form_schema,r.values,'controller') x where lower(x)=lower(btrim(f->>'controller'))))
 and(coalesce(f->>'sub','')='' or exists(select 1 from wlf_private.field_choices(r.form_schema,r.values,'sub') x where lower(x)=lower(btrim(f->>'sub'))))
 order by r.updated_at desc,r.id$function$;

-- Convert the live form definitions (submitted requests keep their own snapshot)
update public.wlf_forms set schema=jsonb_set(schema,'{fields}',wlf_private.split_identity_fields(schema->'fields')),revision=revision+1
 where schema->'fields' is distinct from wlf_private.split_identity_fields(schema->'fields');
update public.wlf_ri_categories set schema=jsonb_set(schema,'{fields}',wlf_private.split_identity_fields(schema->'fields')),revision=revision+1
 where jsonb_typeof(schema->'fields')='array' and schema->'fields' is distinct from wlf_private.split_identity_fields(schema->'fields');

-- ---------------------------------------------------------------- RPC layer
do $layer$ begin
  if to_regprocedure('wlf_private.rpc_before_sections(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_sections;
  end if;
end $layer$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}');
  u public.wlf_profiles;
  target public.wlf_profiles;
  result jsonb;
  cat text;
  v_name text; v_emp text; v_section text; v_status text; v_role text;
begin
  u := wlf_private.me();
  if u.id is null or u.status is distinct from 'Approved' then
    raise exception 'SESSION_EXPIRED: Account is pending approval or inactive';
  end if;
  if octet_length(args::text)>100000 then raise exception 'Request too large'; end if;

  if a='saveAppUserAccess' then
    if u.role<>'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
    select * into target from public.wlf_profiles where email=lower(btrim(p->>'email')) and auth_user_id is not null for update;
    if not found then raise exception 'User not found'; end if;
    if target.access_revision is distinct from (p->>'accessRevision')::integer then raise exception 'CONFLICT: Access changed'; end if;
    v_name := btrim(coalesce(p->>'name', target.name));
    v_emp := nullif(btrim(coalesce(p->>'empId', target.employee_id, '')),'');
    v_section := nullif(btrim(coalesce(p->>'section', target.section, '')),'');
    v_status := coalesce(p->>'status','');
    if length(v_name) not between 1 and 120 then raise exception 'Enter the user name (1-120 characters).'; end if;
    if v_emp is null or v_emp !~ '^[A-Za-z0-9][A-Za-z0-9 ./_-]{0,29}$' then raise exception 'Enter a valid ID (letters or digits, up to 30).'; end if;
    if v_section is null or not (v_section = any(wlf_private.sections())) then raise exception 'Choose a section.'; end if;
    if v_status not in ('Approved','Pending','Rejected') then raise exception 'Invalid status'; end if;
    v_role := case when coalesce((p->>'superAdmin')::boolean,false) then 'Super Admin' else wlf_private.role_for(v_section) end;
    if target.id=u.id and (v_role<>'Super Admin' or v_status<>'Approved') then
      raise exception 'Cannot remove your own Super Admin access';
    end if;
    if jsonb_typeof(p->'permissions')<>'array' or jsonb_array_length(p->'permissions')>500
       or exists(select 1 from jsonb_array_elements_text(p->'permissions') k
                 where not exists(select 1 from jsonb_array_elements(wlf_private.catalog()) x where x->>'key'=k)) then
      raise exception 'Invalid permissions';
    end if;
    update public.wlf_profiles set name=v_name, employee_id=v_emp, section=v_section, role=v_role, status=v_status,
      permissions=array(select distinct jsonb_array_elements_text(p->'permissions')), access_revision=access_revision+1
      where id=target.id returning * into target;
    return wlf_private.safe_user(target);
  elsif a='adminGetComponents' and u.role<>'Super Admin' then
    raise exception 'Permission denied: Super Admin only';
  elsif a='transitionSupportRequest' and p->>'action'='forward' then
    select category into cat from public.wlf_requests where id=nullif(p->>'id','')::uuid;
    if cat is not null and not exists(select 1 from public.wlf_profiles t
        where t.email=lower(btrim(coalesce(p->>'to',''))) and t.status='Approved' and t.role='R&I'
          and t.id<>u.id and ('support:'||cat||':request')=any(t.permissions)) then
      raise exception 'Select another approved R&I user who has access to this team.';
    end if;
  end if;

  result := wlf_private.rpc_before_sections(a,args);

  if a in ('getSession','getAppContext') then
    result := result||jsonb_build_object(
      'canCalculate', u.role='Super Admin' or exists(select 1 from unnest(u.permissions) k where k like 'calc:%'),
      'sectionsUpdate', true, 'sections', to_jsonb(wlf_private.sections()), 'build', '2.3.0');
  elsif a='getSupportWorkspace' and coalesce(p->>'category','')<>'' and u.role in ('Super Admin','R&I') then
    result := result||jsonb_build_object('teamUsers', wlf_private.team_users(p->>'category'),
      'teamSection', wlf_private.team_section(p->>'category'));
  elsif a='getMyWorkspaceProfile' and jsonb_typeof(result->'profile')='object' then
    result := jsonb_set(result,'{profile}',(result->'profile')||jsonb_build_object(
      'empId',coalesce(u.employee_id,''),'section',coalesce(u.section,''),'label',wlf_private.person_label(u.id)));
  end if;
  return result;
end
$$;

-- ---------------------------------------------------------------- grants
revoke all on function wlf_private.rpc_before_sections(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.catalog_before_sections() from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
revoke all on function wlf_private.sections() from public, anon, authenticated;
revoke all on function wlf_private.team_section(text) from public, anon, authenticated;
revoke all on function wlf_private.role_for(text) from public, anon, authenticated;
revoke all on function wlf_private.person_label(uuid) from public, anon, authenticated;
revoke all on function wlf_private.person_tag(uuid) from public, anon, authenticated;
revoke all on function wlf_private.team_users(text) from public, anon, authenticated;
revoke all on function wlf_private.split_identity_fields(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.catalog() from public, anon, authenticated;
revoke all on function wlf_private.safe_user(public.wlf_profiles) from public, anon, authenticated;
revoke all on function wlf_private.directory() from public, anon, authenticated;
grant select on public.wlf_profiles to service_role;

notify pgrst, 'reload schema';
commit;

-- ---------------------------------------------------------------- check
select
  exists(select 1 from information_schema.columns where table_schema='public' and table_name='wlf_profiles' and column_name='employee_id') as profile_id_section_ready,
  not exists(select 1 from public.wlf_profiles where role not in ('Super Admin','R&I','User')) as admin_role_removed,
  not exists(select 1 from public.wlf_forms f, jsonb_array_elements(f.schema->'fields') x where x->>'autoFill'='identity') as support_forms_split,
  not exists(select 1 from public.wlf_ri_categories c, jsonb_array_elements(c.schema->'fields') x where x->>'autoFill'='identity') as ri_forms_split,
  coalesce((select employee_id='44711' and section='R&I Electrical' from public.wlf_profiles
    where email='liftrndelectrical@gmail.com' and role='Super Admin'),false) as super_admin_profile_ready;


-- ==================== UPDATE_V240.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.4.1 : Document folders, task Assignee,
-- spelling corrections.
-- Run in Supabase > SQL Editor on the project that already has v2.3.0
-- (UPDATE_SECTIONS_V230.sql). Safe to run twice. Back up first.
-- v2.4.1: only the task error text says Assignee. If the v2.4.0 copy of this
-- file was already run, running this copy again is safe and updates that text.
--
--  * Documents Links: folders (and sub-folders, up to 6 levels) inside every
--    sub menu. Only Super Admin creates, renames, moves or deletes them.
--    A folder can be deleted only when it is empty.
--  * R&I Project Manager: a task must be assigned to the project lead or a
--    collaborator (checked on the server). People show as Name (ID).
--  * Spelling: "1. Asthetics" -> "1. Aesthetics" (Installation form) and
--    "runs in in up direction" -> "runs in up direction" (Troubleshooting).
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_sections(text,jsonb)') is null
     or to_regprocedure('wlf_private.person_label(uuid)') is null then
    raise exception 'STOP: apply UPDATE_SECTIONS_V230.sql (v2.3.0) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- folders
create table if not exists public.wlf_document_folders(
  id uuid primary key default gen_random_uuid(),
  category uuid not null references public.wlf_document_categories(id) on delete cascade,
  parent uuid references public.wlf_document_folders(id) on delete cascade,
  name text not null check (length(btrim(name)) between 1 and 120),
  revision integer not null default 1,
  created_at timestamptz not null default now()
);
create unique index if not exists wlf_document_folders_sibling_name_idx
  on public.wlf_document_folders(category, coalesce(parent,'00000000-0000-0000-0000-000000000000'::uuid), lower(btrim(name)));
create index if not exists wlf_document_folders_parent_idx on public.wlf_document_folders(parent);
alter table public.wlf_documents add column if not exists folder uuid references public.wlf_document_folders(id) on delete set null;
create index if not exists wlf_documents_folder_idx on public.wlf_documents(folder);

alter table public.wlf_document_folders enable row level security;
drop policy if exists wlf_doc_folders_read on public.wlf_document_folders;
create policy wlf_doc_folders_read on public.wlf_document_folders for select to authenticated using ((select wlf_private.approved()));
revoke all on public.wlf_document_folders from public, anon, authenticated;
grant select on public.wlf_document_folders to authenticated;

-- Depth of a folder (1 = directly inside the sub menu)
create or replace function wlf_private.folder_depth(f uuid) returns integer
language sql stable security definer set search_path='' as $$
  with recursive up(id, parent, n) as (
    select id, parent, 1 from public.wlf_document_folders where id=f
    union all
    select x.id, x.parent, up.n+1 from public.wlf_document_folders x join up on x.id=up.parent where up.n<50)
  select coalesce(max(n),0) from up
$$;
-- True when "candidate" is f itself or one of its sub-folders (prevents loops on move)
create or replace function wlf_private.folder_within(candidate uuid, f uuid) returns boolean
language sql stable security definer set search_path='' as $$
  with recursive down(id, n) as (
    select id, 1 from public.wlf_document_folders where id=f
    union all
    select x.id, down.n+1 from public.wlf_document_folders x join down on x.parent=down.id where down.n<50)
  select exists(select 1 from down where id=candidate)
$$;
-- Height of the sub-tree under f (1 = no sub-folders)
create or replace function wlf_private.folder_height(f uuid) returns integer
language sql stable security definer set search_path='' as $$
  with recursive down(id, n) as (
    select id, 1 from public.wlf_document_folders where id=f
    union all
    select x.id, down.n+1 from public.wlf_document_folders x join down on x.parent=down.id where down.n<50)
  select coalesce(max(n),0) from down
$$;
-- Tasks: Assignee must be the project lead or a collaborator (or keep the earlier user)
CREATE OR REPLACE FUNCTION wlf_private.ri_project_data(data jsonb, previous jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  proj_name text=btrim(coalesce(data->>'name','')); lead uuid; collaborator uuid; member_ids jsonb;
  old_members jsonb; task jsonb; old_task jsonb; tasks jsonb='[]'; task_id uuid; task_owner uuid;
  task_name text; task_progress integer; task_status text; start_date date; end_date date;
  task_start date; task_end date;
begin
  if jsonb_typeof(data) is distinct from 'object' or octet_length(data::text)>65000 or length(proj_name) not between 1 and 180
      or coalesce(data->>'impact','') not in ('Product Development','Process Improvement','Business Development')
      or coalesce(data->>'status','') not in ('In Progress','On Hold','Done','Cancelled') then
    raise exception 'Check the project name, impact type and status.';
  end if;
  start_date=nullif(data->>'start','')::date; end_date=nullif(data->>'end','')::date;
  if start_date is null or end_date is null or start_date>end_date then raise exception 'Select valid project dates'; end if;
  lead=nullif(data->>'lead','')::uuid;
  if lead is null or (not wlf_private.ri_person_allowed(lead) and lead::text is distinct from previous->>'lead') then
    raise exception 'Choose a project lead with access.';
  end if;
  member_ids=coalesce(data->'collaborators','[]'); old_members=coalesce(previous->'collaborators','[]');
  if jsonb_typeof(member_ids)<>'array' or jsonb_array_length(member_ids)>50
     or (select count(distinct value) from jsonb_array_elements_text(member_ids))<>jsonb_array_length(member_ids) then
    raise exception 'Choose up to 50 distinct collaborators.';
  end if;
  for collaborator in select value::uuid from jsonb_array_elements_text(member_ids) loop
    if collaborator is null or collaborator=lead or
      (not wlf_private.ri_person_allowed(collaborator) and not (old_members ? collaborator::text)) then
      raise exception 'Choose collaborators with project access who are different from the lead.';
    end if;
  end loop;
  if jsonb_typeof(data->'tasks') is distinct from 'array' or jsonb_array_length(data->'tasks')>150 then
    raise exception 'A project can contain up to 150 tasks.';
  end if;
  for task in select value from jsonb_array_elements(data->'tasks') loop
    task_id=(task->>'id')::uuid; task_name=btrim(coalesce(task->>'name',''));
    task_owner=nullif(task->>'owner','')::uuid;
    task_progress=(task->>'progress')::integer; task_status=task->>'status';
    task_start=nullif(task->>'start','')::date; task_end=nullif(task->>'end','')::date;
    select t into old_task from jsonb_array_elements(coalesce(previous->'tasks','[]')) t where t->>'id'=task_id::text;
    if task_id is null or tasks @> jsonb_build_array(jsonb_build_object('id',task_id))
      or length(task_name) not between 1 and 180 or task_start is null or task_end is null or task_start>task_end
      or task_progress is null or task_progress not between 0 and 100
      or coalesce(task_status,'') not in ('Pending','In Progress','On Hold','Done','Cancelled')
      or (task_owner is not null and not wlf_private.ri_person_allowed(task_owner)
          and task_owner::text is distinct from old_task->>'owner')
      or (task_owner is null and old_task is null)
      or (task_owner is not null and task_owner<>lead and not (member_ids ? task_owner::text)
          and task_owner::text is distinct from old_task->>'owner') then
      raise exception 'Check the task name, dates, progress, status and Assignee (project lead or a collaborator).';
    end if;
    tasks=tasks||jsonb_build_array(jsonb_build_object('id',task_id,'name',task_name,'owner',coalesce(task_owner::text,''),
      'start',task_start,'end',task_end,'status',task_status,'progress',task_progress));
  end loop;
  return jsonb_build_object('name',proj_name,'lead',lead,'collaborators',member_ids,'start',start_date,'end',end_date,
    'impact',data->>'impact','status',data->>'status','brief',left(coalesce(data->>'brief',''),4000),
    'financial',coalesce((data->>'financial')::boolean,false),'documentation',coalesce((data->>'documentation')::boolean,false),
    'tasks',tasks);
end
$function$;

-- Projects: people shown as Name (ID)
CREATE OR REPLACE FUNCTION wlf_private.ri_projects(action text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  u public.wlf_profiles=wlf_private.me(); rec public.wlf_ri_projects;
  project_id uuid; op uuid; payload_hash text; vals jsonb; people jsonb; rows jsonb;
  after_at timestamptz; after_id uuid;
begin
  if not wlf_private.ri_enabled('ri:projects') then raise exception 'R&I Project Manager access required'; end if;
  if action='getRiProjects' then
    after_at=nullif(p->>'beforeAt','')::timestamptz; after_id=nullif(p->>'beforeId','')::uuid;
    select coalesce(jsonb_agg(to_jsonb(r)-'last_operation'-'last_payload_hash' order by created_at desc,id desc),'[]') into rows
    from (select r.*,wlf_private.person_label(profile.id) owner_name from public.wlf_ri_projects r
      join public.wlf_profiles profile on profile.id=r.owner where r.deleted_at is null
      and (coalesce(p->>'query','')='' or position(lower(left(p->>'query',200)) in lower(r.data->>'name'))>0)
      and (coalesce(p->>'lead','')='' or r.data->>'lead'=p->>'lead')
      and (coalesce(p->>'collaborator','')='' or r.data->'collaborators' ? (p->>'collaborator'))
      and (coalesce(p->>'impact','')='' or r.data->>'impact'=p->>'impact')
      and (coalesce(p->>'status','')='' or r.data->>'status'=p->>'status')
      and (after_at is null or (r.created_at,r.id)<(after_at,after_id))
      order by r.created_at desc,r.id desc limit 21) r;
    -- Include historic display names for returned projects even if access was subsequently removed.
    select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',wlf_private.person_label(p.id),'eligible',wlf_private.ri_person_allowed(p.id)) order by p.name,p.id),'[]') into people
    from public.wlf_profiles p
    where (p.status='Approved' and (p.role='Super Admin' or 'ri:projects'=any(p.permissions))) or p.id::text in (
      select r->'data'->>'lead' from jsonb_array_elements(rows) r
      union select c from jsonb_array_elements(rows) r cross join lateral jsonb_array_elements_text(r->'data'->'collaborators') c
      union select t->>'owner' from jsonb_array_elements(rows) r cross join lateral jsonb_array_elements(r->'data'->'tasks') t
    );
    return jsonb_build_object('projects',case when jsonb_array_length(rows)>20 then rows-20 else rows end,
      'hasMore',jsonb_array_length(rows)>20,'people',people);
  end if;

  if action not in ('saveRiProject','deleteRiProject') then raise exception 'Unsupported project action'; end if;
  project_id=(p->>'id')::uuid; op=(p->>'operation')::uuid; payload_hash=md5(action||p::text);
  if project_id is null or op is null then raise exception 'Missing project or operation ID'; end if;
  perform pg_advisory_xact_lock(hashtextextended('wlf-ri-project:'||project_id,0));
  select * into rec from public.wlf_ri_projects where id=project_id for update;
  if found then
    if rec.owner<>u.id and u.role<>'Super Admin' then raise exception 'Only the project creator or Super Admin can change the project or its tasks'; end if;
    if rec.last_operation=op then
      if rec.last_payload_hash<>payload_hash then raise exception 'Operation ID reused with different data'; end if;
      return to_jsonb(rec)-'last_operation'-'last_payload_hash';
    end if;
    if rec.deleted_at is not null or rec.revision is distinct from (p->>'revision')::integer then
      raise exception 'CONFLICT: Project changed. Refresh and review.';
    end if;
    if action='deleteRiProject' then
      update public.wlf_ri_projects set deleted_at=now(),updated_at=now(),revision=revision+1,
        last_operation=op,last_payload_hash=payload_hash where id=project_id returning * into rec;
    else
      vals=wlf_private.ri_project_data(p->'data',rec.data);
      update public.wlf_ri_projects set data=vals,updated_at=now(),revision=revision+1,
        last_operation=op,last_payload_hash=payload_hash where id=project_id returning * into rec;
    end if;
  else
    if action<>'saveRiProject' or (p->>'revision')::integer is distinct from 0 then raise exception 'Project no longer available'; end if;
    vals=wlf_private.ri_project_data(p->'data','{}');
    insert into public.wlf_ri_projects(id,owner,data,last_operation,last_payload_hash) values(project_id,u.id,vals,op,payload_hash) returning * into rec;
    insert into public.wlf_usage(actor,action,details) values(u.id,'R&I Project Manager',vals->>'name');
  end if;
  return to_jsonb(rec)-'last_operation'-'last_payload_hash';
end
$function$;

-- ---------------------------------------------------------------- spelling
update public.wlf_forms set schema=replace(schema::text,'"1. Asthetics"','"1. Aesthetics"')::jsonb, revision=revision+1
 where schema::text like '%"1. Asthetics"%';
update public.wlf_troubleshooting set content=replace(content::text,'runs in in up direction','runs in up direction')::jsonb, revision=revision+1
 where content::text like '%runs in in up direction%';

-- ---------------------------------------------------------------- RPC layer
do $layer$ begin
  if to_regprocedure('wlf_private.rpc_before_v240(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v240;
  end if;
end $layer$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}');
  u public.wlf_profiles;
  result jsonb;
  f public.wlf_document_folders;
  v_name text; v_parent uuid; v_category uuid; v_folder uuid;
begin
  u := wlf_private.me();
  if u.id is null or u.status is distinct from 'Approved' then
    raise exception 'SESSION_EXPIRED: Account is pending approval or inactive';
  end if;
  if octet_length(args::text)>100000 then raise exception 'Request too large'; end if;

  if a='saveDocumentFolder' then
    if u.role<>'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
    v_name := btrim(coalesce(p->>'name',''));
    if length(v_name) not between 1 and 120 then raise exception 'Enter a folder name (1-120 characters).'; end if;
    v_parent := nullif(p->>'parent','')::uuid;
    if coalesce(p->>'id','')='' then
      v_category := nullif(p->>'category','')::uuid;
      if not exists(select 1 from public.wlf_document_categories where id=v_category) then raise exception 'Sub menu not found'; end if;
    else
      select * into f from public.wlf_document_folders where id=(p->>'id')::uuid for update;
      if not found then raise exception 'Folder not found. Refresh the list.'; end if;
      if f.revision is distinct from (p->>'revision')::integer then raise exception 'CONFLICT: Folder changed. Refresh the list.'; end if;
      v_category := f.category;
    end if;
    if v_parent is not null then
      if not exists(select 1 from public.wlf_document_folders where id=v_parent and category=v_category) then
        raise exception 'Choose a folder in the same sub menu.';
      end if;
      if f.id is not null and wlf_private.folder_within(v_parent, f.id) then
        raise exception 'A folder cannot be moved into itself or its own sub-folder.';
      end if;
    end if;
    if (coalesce(wlf_private.folder_depth(v_parent),0) + (case when f.id is null then 1 else wlf_private.folder_height(f.id) end)) > 6 then
      raise exception 'Folders can be nested up to 6 levels.';
    end if;
    begin
      if f.id is null then
        insert into public.wlf_document_folders(category,parent,name) values(v_category,v_parent,v_name) returning * into f;
      else
        update public.wlf_document_folders set name=v_name, parent=v_parent, revision=revision+1 where id=f.id returning * into f;
      end if;
    exception when unique_violation then
      raise exception 'A folder with this name already exists here.';
    end;
    return to_jsonb(f);

  elsif a='deleteDocumentFolder' then
    if u.role<>'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
    select * into f from public.wlf_document_folders where id=nullif(p->>'id','')::uuid for update;
    if not found then raise exception 'Folder not found. Refresh the list.'; end if;
    if f.revision is distinct from (p->>'revision')::integer then raise exception 'CONFLICT: Folder changed. Refresh the list.'; end if;
    if exists(select 1 from public.wlf_document_folders where parent=f.id) or exists(select 1 from public.wlf_documents where folder=f.id) then
      raise exception 'This folder is not empty. Move or delete its folders and documents first.';
    end if;
    delete from public.wlf_document_folders where id=f.id;
    return 'true';

  elsif a='saveDocument' and p ? 'folder' then
    if u.role<>'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
    v_folder := nullif(p->>'folder','')::uuid;
    if v_folder is not null and not exists(select 1 from public.wlf_document_folders
        where id=v_folder and category=nullif(p->>'category','')::uuid) then
      raise exception 'Choose a folder in the same sub menu.';
    end if;
    result := wlf_private.rpc_before_v240(a, jsonb_build_array(p-'folder')||(args-0));
    update public.wlf_documents set folder=v_folder where id=(result->>'id')::uuid;
    return (select to_jsonb(d) from public.wlf_documents d where d.id=(result->>'id')::uuid);
  end if;

  result := wlf_private.rpc_before_v240(a,args);

  if a='getDocuments' then
    result := result||jsonb_build_object('folders',coalesce((select jsonb_agg(to_jsonb(x) order by lower(x.name), x.id)
      from public.wlf_document_folders x),'[]'::jsonb));
  elsif a in ('getSession','getAppContext') then
    result := result||jsonb_build_object('build','2.4.1','documentFolders',true);
  end if;
  return result;
end
$$;

-- ---------------------------------------------------------------- grants
revoke all on function wlf_private.rpc_before_v240(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
revoke all on function wlf_private.folder_depth(uuid) from public, anon, authenticated;
revoke all on function wlf_private.folder_within(uuid,uuid) from public, anon, authenticated;
revoke all on function wlf_private.folder_height(uuid) from public, anon, authenticated;

notify pgrst, 'reload schema';
commit;

-- ---------------------------------------------------------------- check
select
  to_regclass('public.wlf_document_folders') is not null as document_folders_ready,
  exists(select 1 from information_schema.columns where table_schema='public' and table_name='wlf_documents' and column_name='folder') as document_folder_column_ready,
  coalesce((select relrowsecurity from pg_class where oid='public.wlf_document_folders'::regclass),false) as folders_protected,
  not exists(select 1 from public.wlf_forms where schema::text like '%Asthetics%')
    and not exists(select 1 from public.wlf_troubleshooting where content::text like '%runs in in up%') as spelling_fixed,
  to_regprocedure('wlf_private.rpc_before_v240(text,jsonb)') is not null as task_and_folder_rules_ready;


-- ==================== UPDATE_V250.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.5.0
--  * User Management: change history (who changed Name, ID, Section, type,
--    status or options, and when). Super Admin only.
--  * Technical Support: old-request colours (yellow after 2 days, red after
--    3 days by default; Super Admin can change the days).
--  * Push notifications: new access request -> Super Admins; forwarded
--    support request -> the receiving R&I user. Needs the wlf-push Edge
--    Function (see the guide). Keys are created by the function itself.
--  * Troubleshooting in Bangla (MOT and NICE3000+), from the Bangla manuals.
--  * R&I Activity status "Canceled" -> "Cancelled".
-- Run in Supabase > SQL Editor after v2.4.1 (UPDATE_V240.sql). Safe to run
-- twice. Back up first. If Supabase shows an RLS warning, choose
-- "Run without RLS": every new table here enables RLS itself.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v240(text,jsonb)') is null
     or to_regclass('public.wlf_document_folders') is null then
    raise exception 'STOP: apply UPDATE_V240.sql (v2.4.x) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- change history
create table if not exists wlf_private.access_log(
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid,
  target uuid not null,
  changes jsonb not null
);
create index if not exists access_log_target_idx on wlf_private.access_log(target, at desc);
alter table wlf_private.access_log enable row level security;
revoke all on wlf_private.access_log from public, anon, authenticated;

-- ---------------------------------------------------------------- push notifications
create table if not exists wlf_private.push_keys(
  id integer primary key check (id=1),
  public_key text not null,
  private_key text not null,
  created_at timestamptz not null default now()
);
create table if not exists wlf_private.push_subscriptions(
  endpoint text primary key check (endpoint ~ '^https://' and length(endpoint)<=1000),
  profile uuid not null references public.wlf_profiles(id) on delete cascade,
  p256dh text not null check (length(p256dh) between 20 and 200),
  auth text not null check (length(auth) between 8 and 100),
  device text not null default '',
  created_at timestamptz not null default now()
);
create index if not exists push_subscriptions_profile_idx on wlf_private.push_subscriptions(profile);
create table if not exists wlf_private.push_outbox(
  id bigint generated always as identity primary key,
  profile uuid not null references public.wlf_profiles(id) on delete cascade,
  title text not null,
  body text not null,
  url text not null default './',
  created_at timestamptz not null default now(),
  attempts integer not null default 0,
  sent_at timestamptz
);
create index if not exists push_outbox_pending_idx on wlf_private.push_outbox(id) where sent_at is null;
alter table wlf_private.push_keys enable row level security;
alter table wlf_private.push_subscriptions enable row level security;
alter table wlf_private.push_outbox enable row level security;
revoke all on wlf_private.push_keys, wlf_private.push_subscriptions, wlf_private.push_outbox from public, anon, authenticated;

create or replace function wlf_private.push_enqueue(target uuid, p_title text, p_body text, p_url text default './')
returns void language sql security definer set search_path='' as $$
  insert into wlf_private.push_outbox(profile,title,body,url)
  select target, left(p_title,120), left(p_body,300), left(coalesce(p_url,'./'),300)
  where exists(select 1 from wlf_private.push_subscriptions s where s.profile=target)
$$;

-- New access request -> every approved Super Admin
create or replace function wlf_private.push_new_request() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if new.status='Pending' then
    perform wlf_private.push_enqueue(p.id, 'New access request',
      coalesce(nullif(new.name,''),new.email)
        ||case when coalesce(new.employee_id,'')<>'' then ' ('||new.employee_id||')' else '' end
        ||case when coalesce(new.section,'')<>'' then ' · '||new.section else '' end,
      './#users')
    from public.wlf_profiles p where p.role='Super Admin' and p.status='Approved' and p.auth_user_id is not null;
  end if;
  return new;
end
$$;
drop trigger if exists wlf_push_new_request on public.wlf_profiles;
create trigger wlf_push_new_request after insert on public.wlf_profiles for each row execute function wlf_private.push_new_request();

-- Service API for the wlf-push Edge Function (service role only)
create or replace function public.wlf_push_service(action text, payload jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare k wlf_private.push_keys; result jsonb;
begin
  if action='keys' then
    if coalesce(payload->>'publicKey','')<>'' and coalesce(payload->>'privateKey','')<>'' then
      insert into wlf_private.push_keys(id,public_key,private_key) values(1,payload->>'publicKey',payload->>'privateKey') on conflict(id) do nothing;
    end if;
    select * into k from wlf_private.push_keys where id=1;
    return case when k.id is null then null else jsonb_build_object('publicKey',k.public_key,'privateKey',k.private_key) end;
  elsif action='claim' then
    with picked as (
      select id from wlf_private.push_outbox
       where sent_at is null and attempts<5 and created_at>now()-interval '3 days'
       order by id limit 50 for update skip locked),
    upd as (update wlf_private.push_outbox o set attempts=o.attempts+1 from picked where o.id=picked.id returning o.*)
    select coalesce(jsonb_agg(jsonb_build_object('id',u.id,'title',u.title,'body',u.body,'url',u.url,
      'subscriptions',coalesce((select jsonb_agg(jsonb_build_object('endpoint',s.endpoint,'p256dh',s.p256dh,'auth',s.auth))
        from wlf_private.push_subscriptions s where s.profile=u.profile),'[]'::jsonb)) order by u.id),'[]'::jsonb)
      into result from upd u;
    return result;
  elsif action='done' then
    update wlf_private.push_outbox set sent_at=now()
     where id in (select jsonb_array_elements_text(coalesce(payload->'ids','[]'::jsonb))::bigint);
    return 'true';
  elsif action='gone' then
    delete from wlf_private.push_subscriptions
     where endpoint in (select jsonb_array_elements_text(coalesce(payload->'endpoints','[]'::jsonb)));
    return 'true';
  end if;
  raise exception 'Unsupported push action';
end
$$;
revoke all on function public.wlf_push_service(text,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_push_service(text,jsonb) to service_role;

-- ---------------------------------------------------------------- old-request colours
insert into public.wlf_settings(key,value) values ('supportAging','{"yellowDays":2,"redDays":3}'::jsonb)
on conflict (key) do nothing;

-- ---------------------------------------------------------------- Cancelled spelling
update public.wlf_ri_categories set schema=replace(schema::text,'"Canceled"','"Cancelled"')::jsonb, revision=revision+1
 where schema::text like '%"Canceled"%';
update public.wlf_ri_entries set
  status=case when status='Canceled' then 'Cancelled' else status end,
  values=replace(values::text,'"Canceled"','"Cancelled"')::jsonb,
  form_schema=replace(form_schema::text,'"Canceled"','"Cancelled"')::jsonb
 where status='Canceled' or values::text like '%"Canceled"%' or form_schema::text like '%"Canceled"%';

-- ---------------------------------------------------------------- Troubleshooting in Bangla
-- Each entry gets content.bn {description, conditions, solution[], subcodes[]}.
-- English stays unchanged; the app falls back to English where Bangla is missing.
create temp table wlf_tb_bn(id text primary key, bn jsonb not null) on commit drop;
insert into wlf_tb_bn(id,bn) values
('mot-er01','{"description":"Parameter (সেটিং মান) পড়া যায়নি। Checksum (ডেটা যাচাইয়ের সংখ্যা) ভুল।","conditions":"Hardware fault।","solution":["Walton Technical Support-এর সাথে যোগাযোগ করুন।"]}'::jsonb),
('mot-er02','{"description":"Parameter লেখা যায়নি। Verify error।","conditions":"Hardware fault।","solution":["Walton Technical Support-এর সাথে যোগাযোগ করুন।"]}'::jsonb),
('mot-er03','{"description":"Parameter-গুলো নতুন version দিয়ে লেখা হয়েছিল। কিছু parameter হারিয়ে যাবে।","conditions":"পুরোনো version-এ downgrade করলে, যে function ও parameter পুরোনো version-এ নেই কিন্তু up-to-date version-এ আছে, downgrade-এর পর সেগুলোর মান মুছে যাবে।","solution":["MOT (লিফট কন্ট্রোলার/ড্রাইভ ইউনিট)-এর নতুন/up-to-date version-এ bug fix, software enhancement, নতুন feature ও function এবং আচরণগত পরিবর্তন ও উন্নতি থাকে। পুরোনো version ইনস্টল করা সত্যিই প্রয়োজন কি না ভেবে দেখুন।"]}'::jsonb),
('mot-er04','{"description":"ENCA board (এনকোডার ইন্টারফেস বোর্ড)-এর সাথে সংযোগ নেই।","conditions":"MOT 1 সেকেন্ডের বেশি সময় ENCA board-এর সাথে communicate করতে না পারলে এই error দেয়।","solution":["Encoder (ঘূর্ণন অবস্থান সেন্সর)-এর সংযোগ পরীক্ষা করুন। সংযোগ ভুল হতে পারে, অথবা encoder supply-তে সমস্যা থাকতে পারে।","MOT ও ENCA board-এর মধ্যকার flat cable পরীক্ষা করুন। এটি খুলে যেতে বা ক্ষতিগ্রস্ত হতে পারে।","“Encode type [P0520]” ও “Motor type [P0229]” parameter পরীক্ষা করুন। Synchronous motor-এর সাথে ব্যবহৃত ENCA board-এ এই error আসে। Synchronous motor ব্যবহার করলে system-এ ENCA board আছে কি না নিশ্চিত করুন। Asynchronous motor ব্যবহার করার পরও এই error এলে “Motor type [P0229]” ভুলক্রমে “Synchronous” সিলেক্ট করা হয়ে থাকতে পারে।","ENCA board ত্রুটিপূর্ণ হতে পারে।"]}'::jsonb),
('mot-er05','{"description":"DIP-switch (ছোট কনফিগারেশন সুইচ) configuration ভুল অথবা পড়া যায়নি।","conditions":"Hardware fault।","solution":["Walton Technical Support-এর সাথে যোগাযোগ করুন।"]}'::jsonb),
('mot-er06','{"description":"Encoder-এর একটি channel বিচ্ছিন্ন।","conditions":"ENCA board থেকে 1 সেকেন্ড কোনো data না এলে এই error হয়।","solution":["MOT ও ENCA board-এর মধ্যকার flat cable পরীক্ষা করুন। Encoder-এর সংযোগ ঠিকমতো করা আছে কি না নিশ্চিত করুন।"]}'::jsonb),
('mot-er07','{"description":"Current driver limit ছাড়িয়েছে।","conditions":"Motor current “Motor overcurrent limit” [P0429] parameter-এ সেট করা IPM (ইন্টেলিজেন্ট পাওয়ার মডিউল) module-এর সর্বোচ্চ current-এর শতাংশ মান ছাড়ালে এই error হয়।","solution":["MOT class current-এর মান motor-এর জন্য উপযুক্ত কি না নিশ্চিত করুন।","Car আটকে থাকতে পারে (car shoe খুব টাইট), motor brake সম্পূর্ণ খোলেনি এমনও হতে পারে।","Error দুই দিকেই হচ্ছে কি না দেখুন। শুধু এক দিকে হলে counterweight (ভারসাম্য ওজন)-এর balance ঠিক নেই; তখন counterweight balance পরীক্ষা করুন।","Geared (asynchronous) motor-এর ক্ষেত্রে “Nominal slip frequency” [P0603] ও “No-load current” [P0430] parameter ভুল সেট করা হয়ে থাকতে পারে।","Current ও speed PID (প্রোপোরশনাল-ইন্টিগ্রাল-ডেরিভেটিভ কন্ট্রোল) gain-এর মান খুব বেশি হতে পারে।","Motor cable-এর cross section current-এর জন্য উপযুক্ত কি না নিশ্চিত করুন।","MOT-এর সর্বশেষ firmware (ডিভাইসের ভেতরের সফটওয়্যার) ইনস্টল করা আছে কি না নিশ্চিত করুন।"]}'::jsonb),
('mot-er08','{"description":"Current ক্রমাগত driver limit-এর কাছাকাছি ছিল।","conditions":"Motor current “Motor overcurrent error time” [P1089] parameter-এ সেট করা সময় (standard 6 সেকেন্ড) ধরে IPM module-এর সর্বোচ্চ current-এর 250% ছাড়িয়ে গেলে এই error হয়।","solution":["MOT class current-এর মান motor-এর জন্য উপযুক্ত কি না নিশ্চিত করুন।","Car আটকে থাকতে পারে (car shoe খুব টাইট), motor brake সম্পূর্ণ খোলেনি এমনও হতে পারে।","Error দুই দিকেই হচ্ছে কি না দেখুন। শুধু এক দিকে হলে counterweight-এর balance ঠিক নেই; তখন counterweight balance পরীক্ষা করুন।","Geared (asynchronous) motor-এর ক্ষেত্রে “Nominal slip frequency” [P0603] ও “No-load current” [P0430] parameter ভুল সেট করা হয়ে থাকতে পারে।","Current ও speed PID gain-এর মান খুব বেশি হতে পারে।","Motor cable-এর cross section current-এর জন্য উপযুক্ত কি না নিশ্চিত করুন।"]}'::jsonb),
('mot-er09','{"description":"Motor বা control cabinet overheat হয়েছে।","conditions":"T1 – T2 input short circuit না থাকলে এই error হয়। MOT, T1 ও T2 input-এ সিরিজে সংযুক্ত panel, motor ও brake resistor (ব্রেকিং রোধ) PTC (তাপমাত্রা-সংবেদনশীল রোধক) পরীক্ষা করে। যেকোনো কারণে এই circuit খুলে গেলে এই error দেয়।","solution":["Motor বা panel-এর temperature খুব বেশি হতে পারে। Cooling fan পরীক্ষা করুন।","Motor, panel ও brake resistor-এর PTC এবং তাদের সংযোগ পরীক্ষা করুন।","MOT-এর T1 ও T2 input স্বাভাবিকভাবে কাজ করছে কি না দেখুন; T1 ও T2 short circuit থাকতে হবে।"]}'::jsonb),
('mot-er10','{"description":"Main contactor (বৈদ্যুতিক সুইচিং ডিভাইস) drop হওয়া শনাক্ত করা যায়নি।","conditions":"Main contactor ও brake inactive থাকা অবস্থায় “(KRC) Main contactor check back” input signal 3 সেকেন্ড active না হলে এই error হয়। Main contactor relay (RP) drop হওয়ার পরও (KRC) monitoring signal থেকে main contactor-এর অবস্থা (contactor passive) যাচাই করা যায়নি। (KM1), (KM2) ও (KM3) contactor-এর “Normally closed” contact দিয়ে আসা (100) (24VDC) signal MOT-এর (KRC) signal input-এ সংযুক্ত। সব contactor passive থাকলে (KRC) signal input-এ (100) (24VDC) signal থাকতে হবে।","solution":["(KRC) line-এ KM1, KM2 ও KM3 contactor-এর auxiliary contact ত্রুটিপূর্ণ হতে পারে।","যে input-এ (KRC) signal program করা আছে সেখানে voltage drop থাকতে পারে।","Door bridging board (দরজার safety circuit (নিরাপত্তা সার্কিট) ব্রিজিং বোর্ড) (DBR) ইনস্টল করা থাকলে এবং menu থেকে board-টি “Installed” সিলেক্ট করা থাকলে, কিন্তু 140-140P-এর মধ্যকার bridge খোলা না হলে এই error হয় (door bridging board (140) – (140P)-এর মাঝে বসে)। (DBR) board ইনস্টল করা না থাকলে (140) – (140P)-এর মধ্যে bridge থাকতে হবে।","Elevator থামা অবস্থায় Handset screen থেকে (KRC) signal active কি না দেখুন।","Note (নোট): এই error কয়েকবার ঘটলে এটি permanent error হয়ে যায়। “System Tools” menu-তে “Clear permanent error” সিলেক্ট করে permanent error মুছতে হয়।"]}'::jsonb),
('mot-er11','{"description":"Main contactor pick-up হওয়া শনাক্ত করা যায়নি।","conditions":"Main contactor ও brake active থাকা অবস্থায় “(KRC) Main contactor check back” input signal 3 সেকেন্ড active থাকলে এই error হয়। Main contactor relay (RP) active থাকার পরও (KRC) monitoring signal থেকে main contactor-এর অবস্থা (contactor active) যাচাই করা যায়নি। MOT (140P)-এর পরের safety circuit monitor করতে পারে না। তাই (140P)-এর পরের কোনো contact pick-up না করলে MOT (140P) signal দেখে (RP) relay active করে, কিন্তু contactor-এ যাওয়া safety circuit সংযোগ খোলা থাকায় contactor energize হয় না এবং এই error হয়। (KM1), (KM2) ও (KM3) contactor-এর “Normally closed” contact দিয়ে আসা (100) (24VDC) signal MOT-এর (KRC) signal input-এ সংযুক্ত। সব contactor active থাকলে (car চলার সময়) (KRC) signal input-এ (1000) (0VDC) signal থাকতে হবে।","solution":["(KRC) line-এ KM1, KM2 ও KM3 contactor-এর auxiliary contact ত্রুটিপূর্ণ হতে পারে।","যে input-এ (KRC) signal program করা আছে সেখানে voltage থাকতে পারে।","Safety circuit-এ signal (140) on কিন্তু (140P) off থাকা অবস্থায় system car চালানোর চেষ্টা করলে এই error হতে পারে।","(140P)-এর পরের safety circuit contact গুলো বন্ধ আছে কি না নিশ্চিত করুন।","“Door contacts settling time” [P0053] parameter-এর মান খুব কম সেট করা থাকলে চলা শুরুর সময় (140P) signal দেখামাত্র MOT সরাসরি (RP) relay active করে। তখন door contact পুরোপুরি বন্ধ না থাকলে (এক সেকেন্ডের ভগ্নাংশের জন্য খুলে গেলে) চলা শুরুর সময় এই error হতে পারে। এটি এড়াতে সময় কমপক্ষে “0, 3” সেকেন্ড দিতে হবে।","Car চালানোর চেষ্টার সময় Handset screen-এ “MCT” signal active কিন্তু contactor pick-up না করলে SB1 SB2 button-এর সংযোগ পরীক্ষা করুন; SB1 SB2 button-এর contact conduct না করতে পারে।","Note (নোট): এই error কয়েকবার ঘটলে এটি permanent error হয়ে যায়। “System Tools” menu-তে “Clear permanent error” সিলেক্ট করে permanent error মুছতে হয়।"]}'::jsonb),
('mot-er12','{"description":"Mechanical brake-এর holding (আটকে থাকা) শনাক্ত হয়নি।","conditions":"Brake passive থাকা অবস্থায় “(BRC) Mechanical brake check back” ও “(BRC2) Mechanical brake-2 check back” signal 3 সেকেন্ড active না হলে এই error হয়। “Mechanical brake monitoring” [P0045] ও “Mechanical brake-2 monitoring” [P0800] parameter “On” থাকা অবস্থায় brake relay “(MBR) Mechanical brake”/“(MBR2) Mechanical brake-2” drop করলে, যে input-এ brake monitoring signal (BRC) ও (BRC2) program করা আছে সেখান থেকে brake বন্ধ (passive) হওয়া শনাক্ত করা যায়নি।","solution":["Elevator থামার সময় (brake passive/বন্ধ থাকলে) যে input-এ (BRC) ও (BRC2) signal program করা আছে সেখানে 24VDC থাকতে হবে। Voltage পরীক্ষা করুন।","Brake micro switch পরীক্ষা করুন। এগুলো অস্থিরভাবে কাজ করতে পারে।","“Mechanical brake monitoring” parameter “Off” করে এই error সাময়িকভাবে বন্ধ করা যায়।","Note (নোট): এটি একটি permanent error। “System Tools” menu-তে “Clear permanent error” সিলেক্ট করে এই error-এর স্থায়িত্ব মুছতে হয়।"]}'::jsonb),
('mot-er13','{"description":"Mechanical brake release হওয়া শনাক্ত হয়নি।","conditions":"Brake active থাকা অবস্থায় “(BRC) Mechanical brake check back” ও “(BRC2) Mechanical brake-2 check back” signal 3 সেকেন্ড active থাকলে এই error হয়। “Mechanical brake monitoring” [P0045] ও “Mechanical brake-2 monitoring” [P0800] parameter “On” থাকা অবস্থায় brake relay “(MBR) Mechanical brake”/“(MBR2) Mechanical brake-2” energize করলে, যে input-এ brake monitoring signal (BRC) ও (BRC2) program করা আছে সেখান থেকে brake খোলা (active) হওয়া শনাক্ত করা যায়নি।","solution":["Elevator চলার সময় (brake active/খোলা থাকলে) যে input-এ (BRC) ও (BRC2) signal program করা আছে সেখানে 0VDC থাকতে হবে। Voltage পরীক্ষা করুন।","Brake micro switch পরীক্ষা করুন। এগুলো অস্থিরভাবে কাজ করতে পারে।","“Mechanical brake monitoring” parameter “Off” করে এই error সাময়িকভাবে বন্ধ করা যায়।","Note (নোট): এটি একটি permanent error। “System Tools” menu-তে “Clear permanent error” সিলেক্ট করে এই error-এর স্থায়িত্ব মুছতে হয়।"]}'::jsonb),
('mot-er14','{"description":"DC-bus (ডিসি লিংক) voltage খুব বেশি।","conditions":"DC-bus voltage limit voltage-এর উপরে গেলে এই error হয়। DC-bus voltage MOT class-এর rated limit voltage-এর চেয়ে বেশি। MOT 380VAC-এর জন্য: 715 V MOT 220VAC-এর জন্য: 420 V","solution":["B ও P terminal-এ উপযুক্ত brake resistor সংযুক্ত আছে কি না পরীক্ষা করুন।","Mains line (প্রধান বিদ্যুৎ লাইন) voltage খুব বেশি হলে এই error হতে পারে। Mains line voltage 420V-এর উপরে নেই তা নিশ্চিত করুন।","Device প্রথমবার চালু করার সময় এই error এলে mains line voltage পরীক্ষা করুন। Mains voltage স্থিতিশীল ও সঠিক হলে device ত্রুটিপূর্ণ হতে পারে।","Motor coil-এর insulation খুব দুর্বল হলে এই error আসতে পারে। Motor coil-এর insulation পরীক্ষা করুন।","Control panel ও motor-এর grounding পরীক্ষা করতে হবে।"]}'::jsonb),
('mot-er15','{"description":"DC-bus voltage খুব কম।","conditions":"DC-bus voltage 3 সেকেন্ড ধরে limit voltage-এর নিচে থাকলে এই error হয়। Mains line voltage operation-এর মানের নিচে নামলে এই error আসে।","solution":["B ও P terminal-এ উপযুক্ত brake resistor সংযুক্ত আছে কি না পরীক্ষা করুন।","Mains line voltage খুব কম হলে এই error হতে পারে। Mains line voltage 320V-এর নিচে নেই তা নিশ্চিত করুন।","Mains voltage স্থিতিশীল ও সঠিক হলে device ত্রুটিপূর্ণ হতে পারে। Walton Technical Support-এর সাথে যোগাযোগ করুন।"]}'::jsonb),
('mot-er16','{"description":"Power-module (IPM) error রিপোর্ট করেছে।","conditions":"MOT-এর power module (IPM) error signal পাঠিয়েছে। এই signal overcurrent, overvoltage বা over-temperature থেকে আসতে পারে।","solution":["Travel-এর সময় safety circuit কেটে যেতে পারে অথবা কোনো কারণে contactor drop করতে পারে। নির্দিষ্ট কোনো ফ্লোরে error হলে সেই landing door contact পরীক্ষা করুন। বিভিন্ন ফ্লোরে হলে car door contact পরীক্ষা করুন। Contactor ত্রুটিপূর্ণ হওয়ার সম্ভাবনা থাকলে motor cable সরাসরি MOT-এর “U, V, W” output terminal-এ সংযুক্ত করে (panel bypass করে) system-এর কাজ পরীক্ষা করুন। এ ক্ষেত্রে error না এলে contactor ও সংযোগ পরীক্ষা করুন।","Elevator easy direction-এ চলার সময় (motor generator হিসেবে কাজ করে) বা ফ্লোরে অপেক্ষার সময় এই error এলে brake resistor-এর সংযোগ পরীক্ষা করতে হবে। পরীক্ষার জন্য brake resistor সরাসরি MOT-এর “B” ও “P” output terminal-এ সংযুক্ত করা যায়।","Inspection বা recall mode-এ চলার সময় চেপে রাখা (up বা down) button ছেড়ে দিলে safety circuit কেটে যায় এবং contactor হঠাৎ drop করে। এতে car সঙ্গে সঙ্গে থামে এবং কখনো কখনো MOT IPM error দেয়। এই error এড়াতে চেপে রাখা button ছাড়ার বদলে অন্য button-টিও (up বা down) চাপুন। দুটি button চাপা থাকলে car ধীর হয়ে থেমে যাবে। Car পুরোপুরি থামার পর দুটি button ছেড়ে দিতে পারেন।"]}'::jsonb),
('mot-er17','{"description":"Encoder speed reading অসামঞ্জস্যপূর্ণ।","conditions":"Encoder থেকে পাওয়া তথ্যে অস্বাভাবিক পরিবর্তন হলে এই error হয়।","solution":["Motor parameter সঠিকভাবে সেট করা আছে কি না নিশ্চিত করুন।","Motor-এ encoder-এর mounting পরীক্ষা করুন। ঘোরার সময় encoder slip করতে পারে।","Encoder-এর সংযোগ ও grounding পরীক্ষা করতে হবে।","Encoder cable AC voltage wire থেকে কমপক্ষে 10 cm দূর দিয়ে নিতে হবে।"]}'::jsonb),
('mot-er18','{"description":"Car over speed হয়েছে।","conditions":"Encoder থেকে পাওয়া speed, হিসাব করা speed-এর চেয়ে বেশি হলে এই error হয়।","solution":["Encoder-এর সংযোগ ও motor parameter পরীক্ষা করতে হবে।","Elevator-এর counterweight balance সঠিকভাবে সেট করতে হবে। Cabin-এ nominal load-এর অর্ধেক রেখে counterweight balance পরীক্ষা করা উচিত।","Safety circuit পরীক্ষা করতে হবে। Travel-এর সময় হঠাৎ safety circuit কেটে গেলে car কিছুক্ষণের জন্য accelerate করতে পারে এবং এই error হতে পারে।","Encoder-এ electromagnetic interference থাকতে পারে, যার ফলে signal বিকৃত হয়। Panel-এর grounding সংযোগ পরীক্ষা করুন।","“Incremental” encoder ব্যবহার করলে supply ঠিকভাবে সংযুক্ত কি না নিশ্চিত করুন। Encoder supply voltage 5VDC হলে 5V terminal-এ, 5-30VDC হলে 24V terminal-এ সংযুক্ত করতে হবে। “Absolute” encoder ব্যবহার করলে “Encoder offset” angle সঠিকভাবে হিসাব হয়েছে কি না নিশ্চিত করুন। Inspection-এ “auto tune (স্বয়ংক্রিয়ভাবে মোটরের বৈশিষ্ট্য শনাক্তকরণ)” process দুইবার করুন (প্রথম “auto tune”-এর পর car-কে উপরে-নিচে চালিয়ে নেওয়া ভালো) এবং “Encoder offset” angle প্রায় একই হিসাব হয়েছে কি না নিশ্চিত করুন।"]}'::jsonb),
('mot-er19','{"description":"Required speed-এ পৌঁছানো যায়নি।","conditions":"Motor 5 সেকেন্ডের মধ্যে reference speed-এ পৌঁছাতে না পারলে এই error হয়। Motor-এ প্রয়োজনীয় power দেওয়ার পরও motor কাঙ্ক্ষিত speed-এ না পৌঁছালেও এই error আসে। Encoder দিয়ে মাপা speed 5 সেকেন্ড ধরে target speed-এর 30%-এর কম থাকলে এই error হয়। Target speed 0.05 m/s-এর কম হলে এই error দেওয়া হয় না।","solution":["Motor-এর সংযোগ ঠিকভাবে করা আছে কি না এবং motor parameter সঠিক কি না পরীক্ষা করুন।","Counterweight balance পরীক্ষা করুন।","PID control setting-এ speed PID gain অপর্যাপ্ত হতে পারে। PID gain বাড়ান।","Geared (asynchronous) motor-এর ক্ষেত্রে motor-কে open loop-এ চালান। Open loop-এ error না এলে ENCI board-এর সংযোগ ও encoder direction পরীক্ষা করুন। “Encoder direction” [P0519] parameter পরিবর্তন করে তারপর আবার auto tune process করতে হবে।","Geared (asynchronous) motor-এর ক্ষেত্রে machine plate information parameter-এর অধীনে “No-load current” [P0430] parameter 20%-এ সেট করুন।","Travel-এর সময় brake সম্পূর্ণ খোলা আছে কি না পরীক্ষা করুন।","Brake contactor active থাকা অবস্থায় motor brake পরীক্ষা করতে হবে। Brake সম্পূর্ণ না খুললে MOT এই error দেবে।"]}'::jsonb),
('mot-er20','{"description":"Encoder সংযোগ ত্রুটি।","conditions":"Absolute encoder ও ENCA board-এর মধ্যে communication নেই, অথবা ENCA board থেকে ভুল তথ্য এসেছে। এই error শুধু synchronous motor-যুক্ত system-এ আসে।","solution":["Encoder ও encoder board (ENCA)-এর মধ্যকার সংযোগ পরীক্ষা করুন।","“Encoder type” [P0520] parameter সঠিকভাবে সেট করা আছে কি না নিশ্চিত করুন।"]}'::jsonb),
('mot-er21','{"description":"অন্তত একটি phase নেই।","conditions":"এক বা একাধিক phase-এ (L1, L2 বা L3) voltage নেই অথবা voltage-এর মান খুব কম।","solution":["L1, L2, L3 phase পরীক্ষা করুন।","Normal operation-এ নয়, শুধু evacuation-এর সময় এই error এলে: “Evacuation method” [P0712] “Evacuation disabled” সিলেক্ট করা থাকলে এবং MOT-এর main power বন্ধ হলে এই error হতে পারে।"]}'::jsonb),
('mot-er22','{"description":"3-Phase sequence ভুল।","conditions":"L1, L2, L3 phase প্রত্যাশিত sequence-এ নেই।","solution":["L2 phase-কে L3 বা L1-এর সাথে বদলাতে হবে।"]}'::jsonb),
('mot-er23','{"description":"24V supply voltage খুব কম।","conditions":"MOT-এর 24VDC input-এ voltage 18-19 VDC-এর নিচে নামলে এই error হয়।","solution":["MOT-এর 24VDC input মাপুন। মাপা মান 18-19 VDC-এর নিচে হলে এই error আসে। Car না চলা অবস্থায় MOT-এর input-এ 18-19 VDC পাওয়া গেলে সম্ভবত car চলা শুরু হওয়ার পর কিছু device active হয়ে current টানতে থাকায় voltage এর নিচে নেমে যায়। Car চালিয়ে voltage পরীক্ষা করুন।","Bridge rectifier-এর আগে ব্যবহৃত 24 V transformer-এর output পরীক্ষা করুন; সেখানে 19 VAC মাপা যাওয়া উচিত। 19 VAC-এর কম হলে transformer ত্রুটিপূর্ণ হতে পারে, অথবা কোনো device বেশি current টানায় 24 VDC output voltage কমে যেতে পারে। Transformer-এর বদলে SMPS (সুইচড-মোড পাওয়ার সাপ্লাই) ব্যবহার করা হলে SMPS-এর output-এ 24VDC মাপা যেতে হবে।","Power supply-র সর্বোচ্চ current output system-এর জন্য উপযুক্ত কি না পরীক্ষা করুন।","এই error থাকা অবস্থায়ও MOT এমনকি 15 VDC threshold voltage পর্যন্ত energized থাকতে পারে। তবে চলার সময় current-খরচকারী device বেশি হলে voltage আরও কমে যেতে পারে এবং system বন্ধ হয়ে যেতে পারে।"]}'::jsonb),
('mot-er24','{"description":"Car top floor level-এর উপরে চলে গিয়েছিল।","conditions":"Car top floor level-এ থাকা অবস্থায় ML2 magnetic switch (চুম্বক-সংবেদী সুইচ) door zone magnet (দরজা-অঞ্চল নির্দেশক চুম্বক) পার করলে (ML2 signal “Off” হলে) এই error হয়। এই error শনাক্ত করার সময় encoder বিবেচনা করা হয় না; শুধু signal 818, ML1 ও ML2 বিবেচনা করা হয়।","solution":["Door zone magnet-এর অবস্থান বদলে গিয়ে থাকতে পারে।","818 magnet-এর অবস্থান বদলে গিয়ে থাকতে পারে। Shaft learning (শ্যাফটের ফ্লোর তথ্য শেখানো) done অবস্থা “No” সিলেক্ট করার পর shaft learning আবার করতে হবে।","Car top floor-এ থাকলে ML1/ML2 signal-এর একটি বা দুটিই কেটে গিয়ে থাকতে পারে। Switch পরীক্ষা করুন। Switch-এর supply voltage 19VDC-এর নিচে নেই তা নিশ্চিত করুন।","Motor parameter motor plate অনুযায়ী সেট না করা হলে বা ভুল সেট করা হলে shaft ভুলভাবে learn হয়। Motor parameter পরীক্ষা করুন।"]}'::jsonb),
('mot-er25','{"description":"Car bottom floor level-এর নিচে চলে গিয়েছিল।","conditions":"Car bottom floor level-এ থাকা অবস্থায় ML1 magnetic switch door zone magnet পার করলে (ML1 signal “Off” হলে) এই error হয়। এই error শনাক্ত করার সময় encoder বিবেচনা করা হয় না; শুধু signal 817, ML1 ও ML2 বিবেচনা করা হয়।","solution":["Door zone magnet-এর অবস্থান বদলে গিয়ে থাকতে পারে।","817 magnet-এর অবস্থান বদলে গিয়ে থাকতে পারে। Shaft learning done অবস্থা “No” সিলেক্ট করার পর shaft learning আবার করতে হবে।","Car bottom floor-এ থাকলে ML1/ML2 signal-এর একটি বা দুটিই কেটে গিয়ে থাকতে পারে। Switch পরীক্ষা করুন। Switch-এর supply voltage 19VDC-এর নিচে নেই তা নিশ্চিত করুন।","Motor parameter motor plate অনুযায়ী সেট না করা হলে বা ভুল সেট করা হলে shaft ভুলভাবে learn হয়। Motor parameter পরীক্ষা করুন।"]}'::jsonb),
('mot-er26','{"description":"মোট current measurement শূন্য ছিল না।","conditions":"U, V, W current-এর vector sum 100 milliseconds ধরে শূন্য না হলে এই error হয়।","solution":["Motor cable ও motor contactor-এর সংযোগ পরীক্ষা করুন।","Motor cable-এর সংযোগ ঠিক থাকা সত্ত্বেও এই error ক্রমাগত আসলে MOT-এর current sensor-এ সমস্যা থাকতে পারে। সমস্যাটি controller-এর না motor-এর, তা বোঝার জন্য motor cable-এর অবস্থান বদলাতে হয়। “Info” menu-র “System information” screen থেকে current sensor-এর মান দেখুন। Car ফ্লোরে থামা অবস্থায় এই তিনটি current sensor-এর মান সমান থাকা উচিত। কোনোটি আলাদা হলে একটি current sensor ত্রুটিপূর্ণ হতে পারে। Elevator থামা অবস্থায় মান সমান কিন্তু চলার সময় আলাদা হলে coil insulation-এ সমস্যা থাকতে পারে। যে output-এ current-এর মান অন্যদের থেকে আলাদা, সেখানে সংযুক্ত motor cable (U, V ও W cable) অন্য একটির সাথে বদলে দিন। Cable বদলানোর পর আলাদা মানটি অন্য sensor-এ চলে গেলে সমস্যা motor-এর। আলাদা মান একই sensor-এ থাকলে sensor ত্রুটিপূর্ণ।"]}'::jsonb),
('mot-er27','{"description":"Maximum travel time ছাড়িয়েছে।","conditions":"“Maximum allowed time of travel between floors” [P0044] parameter-এ নির্ধারিত সময়ের মধ্যে car door zone magnet (ML1 ও ML2)-এ পৌঁছাতে না পারলে এই error হয়। Car door zone-এ পৌঁছানোর পর elevator “Maximum allowed time of travel between floors” [P0044]-এ নির্ধারিত সময়ের মধ্যে পরবর্তী door zone magnet (ML1 ও ML2) দেখার জন্য অপেক্ষা করে।","solution":["Car-এর চলাচলে বাধার কারণে এই error হতে পারে। Elevator পরীক্ষা করুন।","Maximum travel time motor speed অনুযায়ী সামঞ্জস্য করতে হবে।","ML1 ও ML2 magnetic switch পরীক্ষা করতে হবে। Magnetic switch ও door zone magnet-এর মধ্যকার দূরত্ব প্রায় 1 – 1.5cm হওয়া উচিত। Magnetic switch-এর সংযোগ পরীক্ষা করতে হবে।","Door zone magnet পরীক্ষা করতে হবে।","[P0044] parameter-এর সর্বোচ্চ মান 45 সেকেন্ড, যা দীর্ঘ floor distance-এর building-এর (উঁচু tower building) জন্য যথেষ্ট নাও হতে পারে। EN-81 standard অনুযায়ী এই মান 45 সেকেন্ডের বেশি হতে পারে না। এ ক্ষেত্রে shaft-এ অতিরিক্ত magnet এবং এই magnet পড়ার জন্য একটি magnetic switch থাকতে হবে, যা “(TTR) Reset max. Travel timer” signal-যুক্ত input-এ সংযুক্ত থাকবে, যাতে 45 সেকেন্ডের সময় ছাড়িয়ে না যায়।","Note (নোট): এই error আসার পর এটি মুছতে reset করতে হবে। System-কে Inspection-এ নিয়ে আবার Normal-এ ফিরিয়ে আনলে এই error মুছবে না।"]}'::jsonb),
('mot-er28','{"description":"EN signal নেই।","conditions":"Main contactor relay (RP) ও (140P) signal active থাকার পরও 3 সেকেন্ডের মধ্যে (EN) signal active না হলে এই error হয়। (EN) signal-এ 100 (24VDC) signal যে circuit দিয়ে যায়, সেটি main contactor-এর normally open contact দিয়ে যায়।","solution":["(RP) relay active হলে (contact বন্ধ হলে) main contactor-ও active হচ্ছে কি না নিশ্চিত করুন (Handset tool-এর main screen-এর “MCT” signal দেখায় main contactor relay (RP) active কি না)।","Main contactor active হওয়ার পর (EN) signal active কি না দেখুন। Main contactor active থাকলে MOT-এর (EN) input-এ 100 (24VDC) signal আসতে হবে।","System-এ door bridging board (DBR) ইনস্টল করা (available) থাকলে “Door safety circuit bridging board” [P0069] parameter “Installed” সেট আছে কি না এবং 140 ও 140P-এর মধ্যে কোনো bridge নেই কি না নিশ্চিত করুন।","System-এ door bridging board (DBR) ইনস্টল করা না থাকলে (available না থাকলে) “Door safety circuit bridging board” [P0069] parameter “Not installed” সেট আছে কি না নিশ্চিত করুন। এ ক্ষেত্রে 140 ও 140P-এর মধ্যে bridge থাকতে হবে।"]}'::jsonb),
('mot-er29','{"description":"ML1-ML2 short circuit হয়েছে।","conditions":"ML1 ও ML2 input একই সময়ে active (“ON”) অথবা বন্ধ (“OFF”) থাকলে এই error হয়। ML1 ও ML2 door zone magnet level-এ থাকা অবস্থায় একটি magnet থেকে সরে গেলে এবং 5 milliseconds-এর মধ্যে অন্যটিও magnet level-এ না থাকলে (ML1 = ML2 = 0) এই error হয়। একইভাবে ML1 ও ML2 door zone magnet level-এর বাইরে থাকা অবস্থায় একটি magnet-এর কাছে গেলে এবং 5 milliseconds-এর মধ্যে অন্যটিও magnet level-এ এলে (ML1 = ML2 = 1) এই error হয়।","solution":["ML1 ও ML2 input-এর মধ্যে short circuit আছে কি না পরীক্ষা করুন।","ML1 ও ML2 magnetic switch-এর সংযোগ পরীক্ষা করুন। হয়তো একটি signal ক্রমাগত আসছে না। ML1 ও ML2 sensor-এর supply IBC board-এর ML0 terminal-এ (100 terminal-এ নয়) সংযুক্ত করতে হবে। নইলে system আবার energize করার পরপরই এই error হবে।","Door zone magnet গুলো একদম খাড়া (vertical) আছে এবং rail-এর জোড়ার (joint) উপর বসানো নেই তা নিশ্চিত করুন। Car ফ্লোর level-এ থাকলে sensor magnet থেকে সরে যাচ্ছে না তা নিশ্চিত করুন।","Note (নোট): এটি একটি permanent error। “System Tools” menu-তে “Clear permanent error” সিলেক্ট করে এই error-এর স্থায়িত্ব মুছতে হয়।"]}'::jsonb),
('mot-er30','{"description":"ML1-ML2 sequence ভুল অথবা পড়া যায়নি।","conditions":"Car up direction-এ চলার সময় door zone magnet-এ পৌঁছে প্রথমে ML1 signal active হলে এই error হয়। একইভাবে car down direction-এ চলার সময় door zone magnet-এ পৌঁছে প্রথমে ML2 signal active হলেও এই error হয়।","solution":["ML1 ও ML2 signal-এর একটি সংযুক্ত নেই অথবা কাজ করছে না।","ML1 ও ML2 signal-এর মধ্যে short circuit আছে কি না পরীক্ষা করুন।","ML1 ও ML2 signal উল্টো সংযুক্ত (ML2 উপরের sensor-এ, ML1 নিচের sensor-এ সংযুক্ত হওয়া উচিত)।","Magnet ML1-ML2 magnetic sensor থেকে অনেক দূরে বসানো। Magnet ও switch-এর মধ্যকার দূরত্ব প্রায় 1, 5 – 2 cm হওয়া উচিত।","Rail-এ magnetization থাকতে পারে।","Car ফ্লোরে থাকলে door zone magnet-এর মাঝখান ML1 ও ML2 sensor-এর মাঝখানের সাথে একরেখায় থাকতে হবে। Mounting পরীক্ষা করুন।","Inspection-এ car চালিয়ে ML1-ML2 signal-এর সঠিক কাজ এবং door zone magnet-এর সঠিক mounting পরীক্ষা করুন। (উদাহরণ: car ধীরে উপরে যাওয়ার সময় door zone-এ পৌঁছালে প্রথমে ML2, তারপর ML1 active হওয়া উচিত; door zone ছাড়ার সময় প্রথমে ML2, তারপর ML1 off হওয়া উচিত। নিচে যাওয়ার সময় এর উল্টো হবে।)","Note (নোট): এটি একটি permanent error। “System Tools” menu-তে “Clear permanent error” সিলেক্ট করে এই error-এর স্থায়িত্ব মুছতে হয়।"]}'::jsonb),
('mot-er31','{"description":"Door বন্ধ হয়নি।","conditions":"MOT door close command পাঠানোর পর “Door normal closing time” [P0017]/[P0050] parameter-এ নির্ধারিত সময়ের শেষে door বন্ধ হওয়া শনাক্ত না হলে (140 signal active না হলে), এবং “Time to wait after photocell (দরজার ফটোসেল সেন্সর) interruption” [P0023]-এ নির্ধারিত সময় অপেক্ষার পর controller আবার door বন্ধ করার চেষ্টা করে। “Number of unjamming tries” [P0033]-এ নির্ধারিত মানে না পৌঁছানো পর্যন্ত পুনরায় বন্ধ করার চেষ্টা চলতে থাকে।","solution":["“Door-A normal closing time” [P0017] ও “Door-B normal closing time” [P0050] parameter-এ নির্ধারিত সময় door-এর প্রকৃত বন্ধ হওয়ার সময়ের চেয়ে কম হতে পারে। এ ক্ষেত্রে এই parameter-গুলোতে closing time বাড়িয়ে আবার চেষ্টা করুন।","Door বন্ধ থাকা সত্ত্বেও signal (140) active না হলে contact খারাপ থাকতে পারে। Door contact ও সংযোগ পরীক্ষা করুন।","Semi-automatic door-এ controller board-কে (K3A) বা (K3B) close output relay-এর সাথে সংযুক্ত করতে হবে, (LIR) signal output-এর সাথে নয়। (LIR) signal door close command হিসেবে ব্যবহার করা উচিত নয়।","Door limit switch সংযুক্ত না থাকলে বা system-এ না থাকলে “Door-A limit switches” [P0013] ও “Door-B limit switches” [P0020] parameter “Not used” সেট করতে হবে।"]}'::jsonb),
('mot-er32','{"description":"Door খোলেনি।","conditions":"MOT door open command দেওয়ার পরও door parameter-এর অধীনে “Door normal opening time” [P0016]/[P0049]-এ নির্ধারিত সময়ের মধ্যে door না খুললে এই error হবে।","solution":["“Door-A normal opening time” [P0016] ও “Door-B normal opening time” [P0049] parameter-এ নির্ধারিত সময় door-এর প্রকৃত খোলার সময়ের চেয়ে কম হতে পারে। এ ক্ষেত্রে এই parameter-গুলোতে opening time বাড়িয়ে আবার চেষ্টা করুন।","Door open command active হওয়ার পর door বাস্তবেও খুলছে কি না পরীক্ষা করুন।","MOT door খোলার চেষ্টা করার সময় EN 81-1 standard অনুযায়ী automatic door-এর জন্য MOT-এর (130) ও (140) LED বন্ধ হচ্ছে কি না পরীক্ষা করুন। Safety circuit-এ bridge থাকলে সেগুলো খুলে দিন।","EN 81-20 standard অনুযায়ী automatic door-এর জন্য safety circuit signal (135) ও (140) পরীক্ষা করুন। Door খোলার পর এগুলো off থাকা উচিত (120 – 130 signal-এর মধ্যে স্থায়ী bridge থাকায় signal 130 on থাকবে)। Safety circuit-এ bridge থাকলে সেগুলো খুলে দিন।"]}'::jsonb),
('mot-er33','{"description":"Door lock হয়নি।","conditions":"Door বন্ধ থাকা সত্ত্বেও signal (137) ও (140) active না হলে এই error হয়।","solution":["Inspection বা installation-এর সময় এই error এলে operation mode installation mode-এ সেট করা আছে কি না নিশ্চিত করুন।","Normal operation-এর সময় এই error এলে door বন্ধ হওয়ার পর signal (137) ও (140) পাওয়া যাচ্ছে কি না পরীক্ষা করতে হবে। না পাওয়া গেলে door contact পরীক্ষা করতে হবে।","Photocell signal MOT-এ না দিয়ে door controller board-এ সংযুক্ত থাকলে, door খোলার পর photocell signal কেটে গেলে door controller board open command দেবে, কিন্তু MOT তা জানবে না। MOT তখনও door close command দিতে থাকবে এবং door বন্ধ না হওয়ায় এই error হবে।","Signal (140) ও (140P)-এর সংযোগ উল্টো হয়ে থাকতে পারে। পরীক্ষা করুন।"]}'::jsonb),
('mot-er34','{"description":"140 on থাকা অবস্থায় 130 off। Safety circuit পরীক্ষা করুন।","conditions":"Safety circuit signal (140) on (active) কিন্তু safety circuit signal (130) off হলে এই error হয়। UCM (অনিচ্ছাকৃত কার চলাচল) test বা door pre-opening (car থামার আগেই দরজা খোলা)-এর সময় এই error দেওয়া হয় না। DBR board দ্বারা door bridge করা থাকলেও এই error দেওয়া হয় না।","solution":["Safety circuit-এর সংযোগ পরীক্ষা করুন। Landing door বন্ধ হওয়ার পর signal (130) এবং car door বন্ধ হওয়ার পর signal (140) on (active) থাকা উচিত।"]}'::jsonb),
('mot-er35','{"description":"Travel-এর সময় safety-chain (120) বিচ্ছিন্ন হয়েছে।","conditions":"“When safety chain (120) is off” [P0795] parameter “Block elevator” বা “Block until a car call” সেট থাকলে এবং elevator inspection/recall mode-এ না থাকা অবস্থায় চলার সময় safety chain (120) signal কেটে গেলে এই error দেওয়া হয়।","solution":["120 circuit পরীক্ষা করুন। 120-এর আগের door, slack rope, regulator contact এবং অন্য যেকোনো safety circuit contact (যেগুলো সরাসরি car-এর চলাচলের সাথে সম্পর্কিত) পরীক্ষা করুন।"]}'::jsonb),
('mot-er36','{"description":"Absolute encoder fault (Elgo Limax)।","conditions":"Absolute encoder parameter [(P1041) Abs.position shaft encoder settings] সঠিকভাবে সেট করা হয়নি। Elgo Limax ও MOT-এর মধ্যে communication ব্যর্থ হয়েছে। Limax over speed, UCM, ভুল direction এবং limit অতিক্রম (normal operation ও inspection limit) শনাক্ত করেছে। (Fault signal) Limax একটি internal error দিয়েছে। (Defect code)","solution":["Limax33RED + SAFEBOX অথবা Limax33CP ব্যবহার করলে “Error 36” আসার পর “Info” menu-র “Limax Status” screen পরীক্ষা করতে হবে।","MOT-Arlim-Limax-এর মধ্যকার communication status “Limax Status” screen-এ দেখা যায়। (Arlim board MOT ও Limax-এর মধ্যে communication সরবরাহ করে)","“Fault” দেখালে “Limax Status” screen-এর পরের পাতাগুলোতে কোন red box active তা খুঁজে দেখতে হবে।","“Defect” দেখালে defect code-এর অর্থ Elgo-র লেখা user manual থেকে দেখতে হবে।"]}'::jsonb),
('mot-er37','{"description":"Travel-এর সময় 140 বিচ্ছিন্ন হয়েছে।","conditions":"Travel-এর সময় signal (140) 50 milliseconds না থাকলে এই error হয়।","solution":["Door safety circuit-এর contact ও mechanism পরীক্ষা করুন।","Travel-এর সময় car door contact কেটে যেতে পারে। Car door contact পরীক্ষা করুন।","Travel-এর সময় door close signal কেটে যেতে পারে। Door ও door signal-এর সংযোগ পরীক্ষা করুন।"]}'::jsonb),
('mot-er38','{"description":"Encoder position, magnet reading থেকে অনেক আলাদা ছিল।","conditions":"Normal operation-এর সময় car door zone magnet পার হলে encoder-এর তথ্য এবং shaft learning-এর সময় শেখা তথ্য তুলনা করা হয়। পার্থক্য 15 cm-এর বেশি হলে এই error হয়।","solution":["Encoder ঠিকমতো কাজ না করতে পারে, অথবা encoder coupling slip করছে।","Shaft learning-এর পর door zone magnet-এর অবস্থান বদলে গিয়ে থাকতে পারে। মনে রাখতে হবে, যেকোনো magnet-এর অবস্থান বদলালে shaft learning আবার করতে হবে।","Rail-এর magnetization-এর কারণে magnetic switch-এ অনাকাঙ্ক্ষিত signal আসতে পারে। Inspection-এ car-কে top floor থেকে bottom floor পর্যন্ত চালিয়ে ML1 ও ML2 switch-এর কাজ পরীক্ষা করুন। Magnet না থাকা সত্ত্বেও switch active হলে rail-এর ওই অংশ পরিষ্কার করুন।"]}'::jsonb),
('mot-er39','{"description":"Door-zone magnet পাওয়া যায়নি।","conditions":"Shaft learning-এর সময় শেখা door zone magnet-এর অবস্থানের ±3 cm-এর মধ্যে car থাকা অবস্থায় ML1 বা ML2 signal-এর একটি active না থাকলে এই error হয়।","solution":["ML1 ও ML2 magnetic switch পরীক্ষা করুন।","Door zone magnet পরীক্ষা করুন। Magnet সরে গিয়ে থাকতে পারে। আবার shaft learning করুন।","Encoder ঠিকমতো কাজ না করতে পারে, অথবা encoder coupling slip করছে।"]}'::jsonb),
('mot-er40','{"description":"Earthquake sensor active হয়েছে।","conditions":"(DEP) input active হলে এই error হয়।","solution":["(DEP) signal হিসেবে যে programmable input নির্ধারিত, সেটি LOW (0 VDC) না HIGH (24 VDC) তা পরীক্ষা করুন।","Note (নোট): এটি একটি permanent error। “System Tools” menu-তে “Clear permanent error” সিলেক্ট করে এই error-এর স্থায়িত্ব মুছতে হয়। তারপর system reset করুন। System-কে Inspection-এ নিয়ে আবার Normal-এ ফিরিয়ে আনলে এই error মুছবে না।"]}'::jsonb),
('mot-er41','{"description":"817 signal যখন OFF হওয়ার কথা তখন OFF হয়নি।","conditions":"Normal operation-এর সময় encoder থেকে পাওয়া position তথ্য অনুযায়ী car 817 magnet-এর নিচে থাকলে এবং 817 signal না কাটলে এই error হয়।","solution":["817 magnet সরে গিয়ে থাকতে পারে। Magnet ঠিক করার পর shaft learning আবার করুন।","Rope অতিরিক্ত slip করলে এই error হতে পারে, কারণ তখন encoder-এর তথ্য শেখা shaft তথ্যের সাথে মিলবে না।","Note (নোট): এটি একটি permanent error। “System Tools” menu-তে “Clear permanent error” সিলেক্ট করে এই error-এর স্থায়িত্ব মুছতে হয়।"]}'::jsonb),
('mot-er42','{"description":"817 signal যখন ON হওয়ার কথা তখন ON হয়নি।","conditions":"Normal operation-এর সময় encoder থেকে পাওয়া position তথ্য অনুযায়ী car 817 magnet-এর উপরে থাকলে এবং 817 signal active না হলে এই error হয়।","solution":["817 magnet সরে গিয়ে থাকতে পারে। Magnet ঠিক করার পর shaft learning আবার করুন।","Rope অতিরিক্ত slip করলে এই error হতে পারে, কারণ তখন encoder-এর তথ্য শেখা shaft তথ্যের সাথে মিলবে না।"]}'::jsonb),
('mot-er43','{"description":"818 signal যখন OFF হওয়ার কথা তখন OFF হয়নি।","conditions":"Normal operation-এর সময় encoder থেকে পাওয়া position তথ্য অনুযায়ী car 818 magnet-এর উপরে থাকলে এবং 818 signal না কাটলে এই error হয়।","solution":["818 magnet সরে গিয়ে থাকতে পারে। Magnet ঠিক করার পর shaft learning আবার করুন।","Rope অতিরিক্ত slip করলে এই error হতে পারে, কারণ তখন encoder-এর তথ্য শেখা shaft তথ্যের সাথে মিলবে না।","Note (নোট): এটি একটি permanent error। “System Tools” menu-তে “Clear permanent error” সিলেক্ট করে এই error-এর স্থায়িত্ব মুছতে হয়।"]}'::jsonb),
('mot-er44','{"description":"818 signal যখন ON হওয়ার কথা তখন ON হয়নি।","conditions":"Normal operation-এর সময় encoder থেকে পাওয়া position তথ্য অনুযায়ী car 818 magnet-এর নিচে থাকলে এবং 818 signal active না হলে এই error হয়।","solution":["818 magnet সরে গিয়ে থাকতে পারে। Magnet ঠিক করার পর shaft learning আবার করুন।","Rope অতিরিক্ত slip করলে এই error হতে পারে, কারণ তখন encoder-এর তথ্য শেখা shaft তথ্যের সাথে মিলবে না।"]}'::jsonb),
('mot-er45','{"description":"Door limit-switch fault।","conditions":"“Door-A limit switches” [P0013] এবং/অথবা “Door-B limit switches” [P0020] parameter-এ নির্ধারিত door limit switch ঠিকমতো কাজ না করলে এই error হয়।","solution":["Door limit switch ব্যবহার না করলে parameter “Not used” সেট করতে হবে; ব্যবহার করলে wiring সঠিকভাবে করতে হবে।","HANDSET-এর basic status screen-এ যেখানে door দেখানো হয়, সেখানে door সম্পূর্ণ খোলা ও সম্পূর্ণ বন্ধ থাকার limit তথ্য নীল “I” চিহ্ন দিয়ে দেখা যায়। Door সম্পূর্ণ খোলা থাকলে door-এর সবুজ ত্রিভুজ আইকনের বাইরে door open limit তথ্য নীল “I” চিহ্নে দেখায়। Door সম্পূর্ণ বন্ধ থাকলে door-এর লাল ত্রিভুজ আইকনের ভেতরে door close limit তথ্য নীল “I” চিহ্নে দেখায়।","Limit গুলো input-এ সঠিকভাবে program করা আছে কি না পরীক্ষা করুন। Door fully-opened (IBC board PI5 input) ও fully-closed (IBC board PI6 input) input এবং input-এর contact type পরীক্ষা করতে হবে। সংশ্লিষ্ট input-এর contact type HANDSET tool-এ F2 button চেপে বদলানো যায়।"]}'::jsonb),
('mot-er47','{"description":"Brake resistor overheat হয়েছে।","conditions":"Brake resistor-এর temperature sensor দিয়ে মাপা হয় না। তবে brake resistor-এর On/Off অবস্থা ও DC-bus voltage-এর ভিত্তিতে brake resistor-এর আনুমানিক temperature সবসময় হিসাব করা হয়। এই হিসাব করা temperature নির্দিষ্ট limit-এর উপরে গেলে এই error দেওয়া হয়।","solution":["Brake resistor MOT-এর জন্য উপযুক্ত কি না পরীক্ষা করুন।","Brake resistor নির্দেশনা অনুযায়ী ইনস্টল করা এবং সঠিক বাতাস চলাচলের জন্য চার দিকেই খোলা আছে কি না নিশ্চিত করুন।"]}'::jsonb),
('mot-er48','{"description":"Heatsink overheat হয়েছে।","conditions":"MOT-এর ভেতরে IPM module ও bridge rectifier diode-এর সাথে যুক্ত refrigerant (cooling অংশ)-এর temperature একটি sensor দিয়ে monitor করা হয়। Refrigerant-এর temperature “Heatsink overheat error threshold” [P0774] parameter-এ দেওয়া মান ছাড়ালে এই error দেওয়া হয়।","solution":["Device-এর নিচের fan গুলো কাজ করছে কি না পরীক্ষা করুন।","Device বাতাস চলাচলহীন, সংকীর্ণ জায়গায় চালালে খুব গরম হয়ে যাবে। MOT যেখানে চলছে সেই জায়গার ventilation পরীক্ষা করুন।","সময়ের সাথে MOT ও তার fan-এ ধুলো জমতে পারে। এই ধুলো তাপ বিনিময়ে বাধা দিয়ে এই error ঘটাতে পারে। ধুলো থাকলে পরিষ্কার করুন।","প্রয়োজন হলে [P0774] parameter-এর temperature মান বাড়ানো যায়।"]}'::jsonb),
('mot-er49','{"description":"External error (XER1) signal active হয়েছে।","conditions":"(XER1) input signal active হলে এই error হয়।","solution":["যে programmable input-এ (XER1) signal নির্ধারিত, সেটি signal 100 (24VDC) দিয়ে trigger হলে system এই error দেবে। Input trigger হয়েছে কি না নিশ্চিত করুন। Input low (off) হওয়ার পর elevator 5 সেকেন্ডের মধ্যে normal operation-এ ফিরে যাবে।"]}'::jsonb),
('mot-er50','{"description":"External error (XER2) signal active হয়েছে।","conditions":"Car ফ্লোরে থাকা অবস্থায় (XER2) input signal active হলে এই error হয়।","solution":["যে programmable input-এ (XER2) signal নির্ধারিত, সেটি signal 100 (24VDC) দিয়ে trigger হলে system এই error দেবে। Input trigger হয়েছে কি না নিশ্চিত করুন। Input low (off) হওয়ার পর elevator 5 সেকেন্ডের মধ্যে normal operation-এ ফিরে যাবে।"]}'::jsonb),
('mot-er51','{"description":"External blocking signal (XBL1) active হয়েছে।","conditions":"(XBL1) input signal active হলে এই error হয়।","solution":["যে programmable input-এ (XBL1) signal নির্ধারিত, সেটি signal 100 (24VDC) দিয়ে trigger হলে system এই error দেবে। Input trigger হয়েছে কি না নিশ্চিত করুন। Input low (off) হওয়ার পরও elevator blocked থাকবে।","Note (নোট): Signal আর active না থাকার পর system-কে normal operation-এ ফিরিয়ে আনতে inspection key ঘুরিয়ে system-কে inspection-এ নিন, তারপর আবার normal-এ ফিরিয়ে দিন।"]}'::jsonb),
('mot-er52','{"description":"External blocking signal (XBL2) active হয়েছে।","conditions":"Car ফ্লোরে থাকা অবস্থায় (XBL2) input signal active হলে এই error হয়।","solution":["যে programmable input-এ (XBL2) signal নির্ধারিত, সেটি signal 100 (24VDC) দিয়ে trigger হলে system এই error দেবে। Input trigger হয়েছে কি না নিশ্চিত করুন। Input low (off) হওয়ার পরও elevator blocked থাকবে।","Note (নোট): Signal আর active না থাকার পর system-কে normal operation-এ ফিরিয়ে আনতে inspection key ঘুরিয়ে system-কে inspection-এ নিন, তারপর আবার normal-এ ফিরিয়ে দিন।"]}'::jsonb),
('mot-er53','{"description":"Encoder direction ভুল।","conditions":"MOT positive direction signal দেওয়ার পরও encoder থেকে negative signal এলে, অথবা এর উল্টো হলে, এই error হবে।","solution":["“Encoder direction” [P0519] parameter পরিবর্তন করে আবার চেষ্টা করুন। (Gearless machine-এর ক্ষেত্রে encoder direction বদলালে Auto-Tune process আবার করতে হবে)"]}'::jsonb),
('mot-er54','{"description":"OGD error।","conditions":"Anti-Rollback PID gain-এর মান খুব বেশি সেট করা হলে start ঝাঁকুনিযুক্ত (jerky) হবে। এ ক্ষেত্রে এই error দেওয়া হবে।","solution":["Anti-Rollback PID gain-এর মান কমান।"]}'::jsonb),
('mot-er55','{"description":"Contactor drop করেছে।","conditions":"Motor চালু হওয়ার সময়, travel-এর সময় বা থামার সময় “(EN) Main contactor active” signal active না থাকলে এই error হয়। (KM1) ও (KM2) contactor-এর “Normally open” contact দিয়ে আসা (100) (24VDC) signal (EN) signal input-এ সংযুক্ত। সব contactor active থাকলে (EN) signal input-এ (100) signal থাকতে হবে। Travel-এর সময় কোনো contactor drop করলে অথবা (EN) signal input থেকে (100) signal কেটে গেলে এই error দেওয়া হয়।","solution":["Travel-এর সময় safety circuit কেটে গিয়ে থাকতে পারে।","(EN) signal-এর সংযোগ হয়তো ঠিকভাবে wiring করা হয়নি, অথবা terminal-এ voltage drop থাকতে পারে। (EN) signal input মাপুন।","(EN) signal input-এ সংযুক্ত auxiliary contactor-এ সমস্যা থাকতে পারে। Contactor পরীক্ষা করুন।","Door pre-opening-এর সময় এই error এলে ML1-ML2 signal-এ electromagnetic noise এসে থাকতে পারে।"]}'::jsonb),
('mot-er56','{"description":"817 ও 818 একই সময়ে কেটে গেছে।","conditions":"Signal (817) ও (818) একই সময়ে কেটে গেলে এই error হয়। শুধু 2 তলার elevator-এ এই error দেওয়া হয় না।","solution":["817 ও 818 signal-এর wiring এবং তাদের magnetic switch পরীক্ষা করুন।","Travel cable-এ signal line (817) এবং/অথবা (818)-এ ছিঁড়ে যাওয়া থাকতে পারে। (817) ও (818) signal-এর জন্য travelling cable-এর spare wire ব্যবহার করুন।"]}'::jsonb),
('mot-er57','{"description":"Motor current unbalanced।","conditions":"Motor-এর এক বা দুই phase motor-কে supply না দিলে এই error হয়।","solution":["Main contactor KM1 ও KM2 পরীক্ষা করুন। পরীক্ষার জন্য motor cable সরাসরি MOT-এর motor terminal-এ সংযুক্ত করা যায়। সমস্যা থেকে গেলে MOT-এর motor output-এ অথবা motor winding-এ সমস্যা থাকতে পারে।"]}'::jsonb),
('mot-er58','{"description":"Current sensor offset fault।","conditions":"Current sensor পড়া যায় না। U, V ও W current sensor-এর offset মান 1 সেকেন্ড ধরে গ্রহণযোগ্য সর্বনিম্ন ও সর্বোচ্চ মানের মধ্যে না থাকলে এই error দেওয়া হয়।","solution":["“Info” menu-র “System information” screen থেকে current sensor-এর মান দেখুন। Car ফ্লোরে থামা অবস্থায় এই তিনটি current sensor-এর মান সমান থাকা উচিত। কোনোটি আলাদা হলে একটি current sensor ত্রুটিপূর্ণ হতে পারে। Elevator থামা অবস্থায় মান সমান কিন্তু চলার সময় আলাদা হলে coil insulation-এ সমস্যা থাকতে পারে।","সমস্যাটি controller-এর না motor-এর, তা বোঝার জন্য motor cable-এর অবস্থান বদলাতে হয়। যে output-এ current-এর মান অন্যদের থেকে আলাদা, সেখানে সংযুক্ত motor cable (U, V ও W cable) অন্য একটির সাথে বদলে দিন। Cable বদলানোর পর আলাদা মানটি অন্য sensor-এ চলে গেলে সমস্যা motor-এর। আলাদা মান একই sensor-এ থাকলে sensor ত্রুটিপূর্ণ।","Walton Technical Support-এর সাথে যোগাযোগ করুন।"]}'::jsonb),
('mot-er59','{"description":"Car ভুল direction-এ চলছে।","conditions":"Car reference speed positive থাকা অবস্থায় signal 817 active থেকে passive (on থেকে off) হলে, অথবা car reference speed negative থাকা অবস্থায় signal 818 active থেকে passive (on থেকে off) হলে এই error হয়।","solution":["Up travel-এর সময় error এলে 817 signal, down travel-এর সময় এলে 818 signal পরীক্ষা করতে হবে।","817, 818 কেটে গিয়ে থাকতে পারে অথবা short circuit থাকতে পারে।","817, 818 signal cable ছিঁড়ে থাকতে পারে।","Inspection-এ car চালিয়ে motor direction ও signal-গুলোর কাজ পরীক্ষা করুন।"]}'::jsonb),
('mot-er60','{"description":"Door bridging failure।","conditions":"Door bridging-এর সময় কোনো error শনাক্ত হলে অথবা DBR board সংক্রান্ত কোনো সমস্যা শনাক্ত হলে এই error দেওয়া হয়।","solution":["DBR board ত্রুটিপূর্ণ হতে পারে।","ML1 ও ML2 signal-এ electrical noise আসছে অথবা signal গুলো অস্থিরভাবে কাজ করছে।"]}'::jsonb),
('mot-er61','{"description":"UDI exception।","conditions":"CPU (প্রধান প্রসেসর) error।","solution":["Walton Technical Support-এর সাথে যোগাযোগ করুন।"]}'::jsonb),
('mot-er62','{"description":"Overflow exception।","conditions":"CPU error।","solution":["Walton Technical Support-এর সাথে যোগাযোগ করুন।"]}'::jsonb),
('mot-er63','{"description":"Watchdog (প্রোগ্রাম হ্যাং শনাক্তকারী টাইমার) timeout।","conditions":"CPU error।","solution":["Walton Technical Support-এর সাথে যোগাযোগ করুন।"]}'::jsonb),
('mot-er65','{"description":"DFC communication error।","conditions":"Menu থেকে “Door safety contact connections” [P1029] parameter “EN81-20 compatible” সিলেক্ট করা থাকলে এবং DFC board সংযুক্ত না থাকলে, অথবা সংযোগ থাকলেও DFC board-এর firmware up-to-date না হলে এই error দেওয়া হয়। DFC board ত্রুটিপূর্ণ কি না পরীক্ষা করুন।","solution":["DFC board-এর সংযোগ পরীক্ষা করতে হবে এবং DFC board-এর firmware up-to-date কি না নিশ্চিত হতে হবে। DFC board-এর MCU LED synchronously blink না করলে MOT software update করতে হবে এবং update process-এর সময় “DFC” board পাওয়া যাচ্ছে কি না নিশ্চিত হতে হবে। Update করতে “Tools” menu-র “Software update” screen-এ গিয়ে সর্বশেষ তারিখের (সবচেয়ে নতুন) version-এ ক্লিক করে system update করুন।"]}'::jsonb),
('mot-er66','{"description":"Door contact বা DFC board error।","conditions":"EN 81-20 standard অনুযায়ী প্রতিবার ফ্লোরে door খোলার সময় door contact-এ কোনো bridge (যা স্বাভাবিকভাবে থাকার কথা নয়) আছে কি না পরীক্ষা করা হয়। পরীক্ষার সময় DFC board কোনো অপ্রত্যাশিত signal শনাক্ত করলে (door contact signal যেখানে কাটার কথা সেখানে না কাটলে) এই error হয়।","solution":["Door type ও safety circuit-এর সংযোগ পরীক্ষা করতে হবে। নিচের table অনুযায়ী safety circuit signal গুলো সঠিকভাবে active হচ্ছে কি না পরীক্ষা করতে হবে।","দুটি door একই সাথে খুললে দুটি test করা হয়। Test-এর ফল table অনুযায়ী সঠিক না হলে system error দেবে।","EN 81-20 standard অনুযায়ী full-automatic door-এর জন্য landing A door contact 130-133-এর মধ্যে, landing B contact 133-135-এর মধ্যে, car A door contact 135-137-এর মধ্যে (IBC board-এর KA1-KA2 terminal-এ) এবং car B door contact 137-140-এর মধ্যে (IBC board-এর KB1-KB2 terminal-এ) সংযুক্ত থাকে। Door wiring পরীক্ষা করুন। System-এর প্রথম installation-এর সময় করা bridge গুলো খুলে দেওয়া হয়েছে এবং door wiring সঠিকভাবে করা হয়েছে কি না নিশ্চিত করুন। এছাড়া full-automatic door-এর জন্য safety circuit signal 120 ও 130-এর মধ্যে সবসময় একটি স্থায়ী bridge থাকে।"]}'::jsonb),
('mot-er71','{"description":"License key (dongle (লাইসেন্স কী ডিভাইস)) পাওয়া যায়নি।","conditions":"“Device Class” [P0839] parameter “Midline” সেট থাকলে এবং system-এ কোনো “Midline” বা “Highline” dongle ইনস্টল না থাকলে, অথবা parameter “Highline” সেট থাকলে এবং system-এ কোনো “Highline” dongle ইনস্টল না থাকলে এই error দেওয়া হয়।","solution":["প্রয়োজনীয় dongle ARKEL থেকে অর্ডার করার পর system-এ ইনস্টল করুন। এটি CANbus (কন্ট্রোলার যোগাযোগ বাস) line-এ সংযুক্ত করে firmware update করুন।","MOT-কে “Basic” function-এ ব্যবহার করতে চাইলে এই parameter “Basic” সেট করুন।"]}'::jsonb),
('mot-er72','{"description":"Feature সীমিত।","conditions":"“Device Class” [P0839] parameter “Basic” সেট থাকলে এবং নিচের যেকোনো অবস্থা থাকলে এই error হয়। “Number of floors” [P0002] 16-এর বেশি সেট করা হয়েছে। “Maximum travel speed” [P0135] 1.6 m/s-এর বেশি সেট করা হয়েছে। Group-এ 2টির বেশি MOT আছে। “Firefighter operation (Phase-2) enabled” [P0842] “Yes” সেট করা হয়েছে। “Priority service function” [P0890] “Enabled” সেট করা হয়েছে। “Park floor selection method” [P0942] “Park floor is selected by time zone” সেট করা হয়েছে। Fire evacuation ও firefighting setting-এ “U36 function [P0959] is set as ON”। “Device Class” [P0839] parameter “Midline” সেট থাকলে এবং নিচের যেকোনো অবস্থা থাকলে এই error হয়। “Number of floors” [P0002] 24-এর বেশি সেট করা হয়েছে। “Maximum travel speed” [P0135] 2.5 m/s-এর বেশি সেট করা হয়েছে। কোনো license code দেওয়া না হলে বা [P1255] “CANbus protocol license code” parameter-এ license code ভুল দেওয়া হলে, অথচ “CANbus protocol” [P1254] “Protocol OEM” সেট করা থাকলে। MODBUS license code ভুল বা অনুপস্থিত থাকা অবস্থায় Serial communication port-এ read বা write request পাঠানো হলে।","solution":["উপরে উল্লিখিত function গুলো ব্যবহার করতে চাইলে এবং system-এ MOT Dongle ইনস্টল করা থাকলে [P0839] parameter dongle অনুযায়ী সেট করুন। আপনার “Basic” model MOT থাকলে এবং উপরের কোনো function ব্যবহার করতে চাইলে Walton Technical Support-এর সাথে যোগাযোগ করুন।"]}'::jsonb),
('mot-er73','{"description":"Shaft-এর ভেতরে প্রবেশ শনাক্ত হয়েছে।","conditions":"Shaft entry protection active থাকলে, car যে ফ্লোরে আছে সেটি ছাড়া অন্য কোনো ফ্লোর থেকে “(SPR*) Shaft entry protection switch Floor-*” signal এলে এই error দেওয়া হয় (door বন্ধ থাকলে স্বাভাবিকভাবে কোনো signal থাকার কথা নয়। Shaft-এ প্রবেশ শনাক্ত হলে signal আসে)।","solution":["Door contact এবং SPR signal-এর signal status পরীক্ষা করুন (SPR signal গুলো “Input/output States by Function” menu থেকে পরীক্ষা করতে হবে)।","Note (নোট): এটি একটি permanent error। “System Tools” menu-তে “Clear permanent error” সিলেক্ট করে এই error-এর স্থায়িত্ব মুছতে হয়।"]}'::jsonb),
('mot-er74','{"description":"Encoder offset angle পাওয়া যায়নি।","conditions":"Synchronous motor (gearless)-এর সাথে “incremental encoder” ব্যবহার করলে এবং Auto-Tune process-এর সময় encoder “offset angle” পাওয়া না গেলে এই error হয়।","solution":["Encoder-এর সংযোগ electrical diagram অনুযায়ী পরীক্ষা করে ঠিক করতে হবে। বিশেষ করে Z channel পরীক্ষা করতে হবে।","“Absolute encoder” ব্যবহার করলে encoder parameter পরীক্ষা করতে হবে।"]}'::jsonb),
('mot-er75','{"description":"CML feedback error।","conditions":"Motor brake UCM-এর সমাধান হিসেবে ব্যবহার না করা হলে কখনো কখনো car-এর নিচে একটি বিশেষ coil ব্যবহার করা হয়। Car চলার আগে সেই coil energize করা হয় এবং car থামলে de-energize করা হয়। Car থামলে CML input high এবং car চললে low থাকে। এই device যে (CMLC) signal (input) দিয়ে monitor করা হয়, তাতে অস্থির কাজ থাকলে এই error হয়।","solution":["Car চলার সময় যে input-এ (CMLC) signal program করা আছে সেখানে 0VDC মাপা যাওয়া উচিত; car ফ্লোরে থাকলে input voltage 24VDC মাপা যাওয়া উচিত।","CML device ব্যবহার না করলে “Car movement lock (CML) monitoring” [P1056] parameter “Off” সেট করে monitoring বন্ধ করা যায়।","Note (নোট): এটি একটি permanent error। “System Tools” menu-তে “Clear permanent error” সিলেক্ট করে এই error-এর স্থায়িত্ব মুছতে হয়।"]}'::jsonb),
('mot-er76','{"description":"Shaft protection reset key active আছে।","conditions":"EN 81-21 application-এ ব্যবহৃত shaft protection reset input (DOMRS) 60 সেকেন্ডের বেশি সময় ধরে ক্রমাগত active থাকলে এই error দেওয়া হয়।","solution":["এই input শুধু reset process-এর সময় active করা উচিত। তারপর এই input de-energize করতে হবে। যে input-এ (DOMRS) signal নির্ধারিত, সেটি ক্রমাগত energized নেই তা পরীক্ষা করুন।"]}'::jsonb),
('mot-er79','{"description":"Current motor limit ছাড়িয়েছে।","conditions":"Motor-এ পাঠানো current-এর মান “Nominal motor current” [P0159] parameter-এ নির্ধারিত মান ছাড়িয়ে গেছে।","solution":["Motor parameter পরীক্ষা করুন।","Counterweight load পরীক্ষা করুন।","MOT-এর power class motor current-এর জন্য উপযুক্ত কি না পরীক্ষা করুন।","Car-এর চলাচলে কোনো আটকে যাওয়া নেই তা নিশ্চিত করুন।","Brake সম্পূর্ণ খোলা আছে কি না নিশ্চিত করুন।"]}'::jsonb),
('mot-er80','{"description":"Current ক্রমাগত motor limit-এর কাছাকাছি ছিল।","conditions":"Motor current “Nominal motor current” [P0159] ও “Motor overcurrent limit” [P0429] parameter-দ্বয়ের গুণফলের চেয়ে 6 সেকেন্ড ধরে বেশি থাকলে এই error দেওয়া হয়।","solution":["Motor parameter পরীক্ষা করুন।","Counterweight load পরীক্ষা করুন।","MOT-এর power class motor current-এর জন্য উপযুক্ত কি না পরীক্ষা করুন।","Car-এর চলাচলে কোনো আটকে যাওয়া নেই তা নিশ্চিত করুন।","Brake সম্পূর্ণ খোলা আছে কি না নিশ্চিত করুন।"]}'::jsonb),
('mot-er81','{"description":"Group identity conflict error।","conditions":"“Group identity” [P0086] parameter-এ নির্ধারিত group-এর MOT identity-গুলোর মধ্যে conflict থাকলে এই error হয়।","solution":["System-এর সব device-এর [P0086] parameter-এ আলাদা identity নম্বর আছে কি না পরীক্ষা করুন এবং দুই বা ততোধিক device-এর ID এক হলে বদলে দিন।"]}'::jsonb),
('mot-er82','{"description":"Group-এর সব lift-এর stop সংখ্যা সমান হতে হবে।","conditions":"System-এর (group control) কোনো elevator-এর “Number of floors” [P0002] parameter আলাদাভাবে সেট করা থাকলে এই error দেওয়া হয়।","solution":["Group-এর সব elevator-এ [P0002] parameter একই সেট করা আছে কি না নিশ্চিত করুন। নিচের এবং/অথবা উপরের অনুপস্থিত ফ্লোর “Bottom missing floors” [P0087] ও “Top missing floors” [P0088] parameter-এ সেট করতে হবে।"]}'::jsonb),
('mot-er83','{"description":"APRE unlock করা যায়নি।","conditions":"“Over speed governor monitoring” [P0788] parameter active থাকলে এবং brake খোলার পর 3 সেকেন্ডের মধ্যে “(APRI) APRE monitoring” input signal “0” অবস্থায় না এলে এই error দেওয়া হয়।","solution":["Over speed governor system ও ApRe card পরীক্ষা করুন।","যে input-এ (APRI) signal এবং যে output-এ (APRO) signal নির্ধারিত সেগুলো পরীক্ষা করুন। Signal গুলো program করা এবং wiring করা আছে কি না নিশ্চিত করুন।","Over speed governor ব্যবহার না করলে “Over speed governor monitoring” [P0788] parameter “No monitoring” সেট করুন।","Note (নোট): এটি একটি permanent error। “System Tools” menu-তে “Clear permanent error” সিলেক্ট করে এই error-এর স্থায়িত্ব মুছতে হয়।"]}'::jsonb),
('mot-er84','{"description":"APRE lock করা যায়নি।","conditions":"“Over speed governor monitoring” [P0788] parameter active থাকলে এবং output signal “(RP) Main contactor” ও “(APRO) APRE activation” “0” অবস্থায় থাকার পর “Speed governor locking time” [P0804] parameter-এর সময় পার হয়ে গেলেও “(APRI) APRE monitoring” input “1” অবস্থায় না এলে এই error দেওয়া হয়।","solution":["Over speed governor system ও ApRe card পরীক্ষা করুন।","যে input-এ (APRI) signal এবং যে output-এ (APRO) signal নির্ধারিত সেগুলো পরীক্ষা করুন। Signal গুলো program করা এবং wiring করা আছে কি না নিশ্চিত করুন।","Over speed governor ব্যবহার না করলে “Over speed governor monitoring” [P0788] parameter “No monitoring” সেট করুন।","Note (নোট): এটি একটি permanent error। “System Tools” menu-তে “Clear permanent error” সিলেক্ট করে এই error-এর স্থায়িত্ব মুছতে হয়।"]}'::jsonb),
('mot-er85','{"description":"Encoder reference error।","conditions":"“Encoder coupling type” [P0868] parameter “Indirect incremental encoder” সেট থাকলে এবং angle correction ratio 120 degree (magnetic angle) ছাড়ালে এই error হয়।","solution":["Encoder-এর সংযোগ পরীক্ষা করুন। Encoder-এর grounding সংযুক্ত আছে কি না নিশ্চিত করুন।","Encoder-এর mechanical coupling পরীক্ষা করুন। Encoder wheel slip করতে পারে।","Z channel থেকে পাওয়া reference signal সঠিক কি না পরীক্ষা করুন।"]}'::jsonb),
('mot-er86','{"description":"UCM শনাক্ত হয়েছে।","conditions":"Door bridge করা অবস্থায় signal 140 বা 130-এর একটি “0” (door খোলা) হলে অথবা ML1-ML2 signal-এর একটি “0” (door zone-এর বাইরে) হলে এই error হয়।","solution":["ML1 ও ML2 magnetic switch-এর supply পরীক্ষা করুন।","Pre-opening ও re-levelling (ফ্লোরের সাথে car পুনরায় সমান করা) function বন্ধ করুন।","Note (নোট): এটি একটি permanent error। “System Tools” menu-তে “Clear permanent error” সিলেক্ট করে এই error-এর স্থায়িত্ব মুছতে হয়।"]}'::jsonb),
('mot-er87','{"description":"Re-level zone-এর বাইরে।","conditions":"“Releveling (ফ্লোরের সাথে car পুনরায় সমান করা) function” [P0075] parameter “Releveling using 141-142 signals” সেট থাকলে: car ফ্লোরে থাকা অবস্থায় “(141) Relevel down trigger” ও “(142) Relevel up trigger” signal input “0” হলে এই error হয়। “Releveling function” [P0075] parameter “With LiftSense” সেট থাকলে: car ফ্লোরে থাকা অবস্থায় LiftSense থেকে পড়া slip value +7 ও -7 cm-এর মধ্যে না থাকলে এই error হয়। LiftSense দিয়ে releveling হলেও যদি releveling ভুল direction-এ হয় (car উপরে সরলে up direction-এ, নিচে সরলে down direction-এ releveling হওয়ার কথা), তাহলে “Manyeto sensor orientation” [P0823] parameter-এর মান বদলান।","solution":["Magnetic switch পরীক্ষা করুন। Magnetic switch অস্থিরভাবে কাজ করলে এই error আসতে পারে।","Releveling function-এ সমস্যা থাকলে বা এটি ব্যবহারের অনুপযোগী হলে pre-opening ও re-levelling function বন্ধ করুন।","Note (নোট): এটি একটি permanent error। “System Tools” menu-তে “Clear permanent error” সিলেক্ট করে এই error-এর স্থায়িত্ব মুছতে হয়।"]}'::jsonb),
('mot-er89','{"description":"Start-এর সময় car ধরে রাখা যায়নি।","conditions":"চলা শুরুর সময় rotor এক-চতুর্থাংশ পাকের (quarter-turn) বেশি ঘুরলে এই error দেয়।","solution":["Anti-Rollback PID gain (KP ও KD parameter) সামঞ্জস্য করুন।"]}'::jsonb),
('mot-er90','{"description":"Pre-opening-এর সময় over speed।","conditions":"Door bridge করা অবস্থায় car speed “Over speed error limit on preopening” [P0813] parameter-এ সেট করা মান ছাড়ালে এই error দেওয়া হয়।","solution":["[P0813] parameter-এর মান খুব কম দেওয়া হলে এই error হতে পারে।","Door pre-opening-এর সময় encoder-এ electromagnetic noise আসছে না তা নিশ্চিত করুন।"]}'::jsonb),
('mot-er91','{"description":"Shaft খুব লম্বা।","conditions":"Shaft copying-এর সময় shaft ভুলভাবে learn হলে এই error হয়। Motor speed ভুল সেট করা হলে, shaft-এর কোনো door zone magnet-এর দৈর্ঘ্য ভুল হলে অথবা flag length parameter ভুল হলে এই error দেওয়া হবে।","solution":["পরিবর্তন করার পর shaft copy process আবার করতে হবে।"]}'::jsonb),
('mot-er92','{"description":"Position tracking error।","conditions":"বিশেষ করে “incremental encoder” ব্যবহৃত KONE motor-এ error rate খুব বেশি হলে এই error দেওয়া হয়।","solution":["এই error-এর trigger sensitivity “Pos. tracking error sensitivity” [P1085] parameter দিয়ে সেট করা যায়।","Standard geared বা gearless motor-এ এই error হলে “Pos. tracking error sensitivity” [P1085] parameter “Off” সিলেক্ট করা যায়।"]}'::jsonb),
('mot-er93','{"description":"Maintenance time ছাড়িয়েছে।","conditions":"System clock “Maintenance time” [P1006] parameter-এ সেট করা সময় ছাড়িয়ে গেলে system এই error দেয় এবং service-এর বাইরে চলে যায়।","solution":["“Maintenance time” [P1006] parameter active হওয়ার জন্য আগে “Maintenance time control” [P1005] parameter “On” সেট করতে হবে।","Error active হওয়ার পর এটি মুছতে [P1006]-এ maintenance time পরবর্তী কোনো সময়ে সেট করতে হবে অথবা [P1005] parameter “Off” সেট করতে হবে।"]}'::jsonb),
('mot-er94','{"description":"Car light fuse পুড়ে গেছে।","conditions":"“Behavior when car light fuse is blown” [P0799] parameter “Only inspection” সেট থাকলে এবং MOT 3 phase-এর উপস্থিতি শনাক্ত করলেও IBC board-এর terminal 1-এ 220VAC voltage না থাকলে এবং system inspection mode-এ না থাকলে এই error হবে।","solution":["IBC board-এর input terminal 1-এ কেন 220VAC voltage নেই তা পরীক্ষা করুন।"]}'::jsonb),
('mot-er95','{"description":"Manual rescue (SEV key)।","conditions":"“Acceptance test tools” [P0810] parameter “Off” থাকা অবস্থায় “(MEM) Manual-evacuation mode switch” signal active হলে এই error দেওয়া হয়। Main power চলে যাওয়ার পর manual evacuation switch ব্যবহার করা হয় বলে এই error একটি সতর্কবার্তা হিসেবে দেওয়া হয়।","solution":["“Acceptance test tools” শুধু test-এর সময় active করা উচিত।","“SEV” switch-এর প্রয়োজন না থাকলে সেটি বন্ধ আছে কি না নিশ্চিত করুন।"]}'::jsonb),
('mot-er96','{"description":"Test-এ UPS (ব্যাকআপ বিদ্যুৎ ব্যবস্থা) ব্যর্থ হয়েছে।","conditions":"UPS test সফলভাবে সম্পন্ন না হলে এই error হবে।","solution":["Battery পরীক্ষা করুন।","UPS battery charge terminal পরীক্ষা করুন।","Note (নোট): এটি একটি permanent error। “System Tools” menu-তে “Clear permanent error” সিলেক্ট করে এই error-এর স্থায়িত্ব মুছতে হয়।"]}'::jsonb),
('mot-er97','{"description":"Direction change limit-এ পৌঁছেছে।","conditions":"“Direction change count limit” [P0964] parameter “0” ছাড়া অন্য কোনো মানে সেট থাকলে এবং direction change counter এই মানে পৌঁছালে, ফ্লোরে প্রথম থামার পর এই error হয়।","solution":["এই function সাধারণত plastic-coated rope তার duty cycle-এ পৌঁছানোর পর ব্যবহার আটকাতে ব্যবহার করা হয়। Rope বদলানোর পর [P0964] parameter উপযুক্ত মানে বাড়াতে হবে।","Rope plastic-coated না হলে এই মান “0” সেট করতে হবে।","Rope বদলানোর পর “Direction change count limit” মান আবার সেট করলে মনে রাখতে হবে, নতুন মান আগের মানের সাথে যোগ হবে।","Note (নোট): এটি একটি permanent error। “System Tools” menu-তে “Clear permanent error” সিলেক্ট করে এই error-এর স্থায়িত্ব মুছতে হয়।"]}'::jsonb),
('mot-er98','{"description":"একটি critical device offline।","conditions":"Normal operation-এর সময় critical signal হিসেবে programmable input নির্ধারিত কোনো peripheral device থেকে CANbus সংযোগ (communication) কেটে গেলে এই error হয়। উদাহরণস্বরূপ, photocell input (FSLA) কোনো একটি IBC board-এর programmable input-এ program করা থাকলে এবং main controller সেই IBC board-এর সাথে communicate করতে না পারলে normal operation-এর সময় এই error দেওয়া হয়।","solution":["এই error code EN 81-20 standard অনুযায়ী যোগ করা হয়েছে। Installation-এর সময় এই error এড়াতে “Operation mode” [P0292] parameter “Installation mode” সেট করতে হবে।","Critical signal হলো সেই signal গুলো, যেগুলো programmable input menu-তে লাল রঙে দেখানো হয়। Critical signal গুলো: 869, 870, 868, FSLHA, FSLA, K19A, BYP, FSLHB, FSLB, K19B, SPR*, FES1, FES2, FFKL, FRES, FFKC, PAN, DEP, FD0A, FD0B, FDL*, U36*।","Critical signal গুলো কোথায় program করা আছে তা “Info” menu-র “Inputs/Outputs by Function” screen থেকে দেখা যায়।","এই error-এর কারণ বিশ্লেষণ ছাড়াই system-কে এই error না দেখাতে চাইলে “Critical device monitoring” [P1035] parameter “Off” সেট করুন; এতে protection monitoring বন্ধ হয়ে যায় এবং এই error আর দেওয়া হয় না।","সম্ভবত কোনো critical signal কোনো peripheral device-এর input-এ নির্ধারিত আছে, কিন্তু হয় সেই peripheral device সংযুক্ত করা হয়নি, অথবা সংযুক্ত করার পর update করা হয়নি। Firmware update করুন।"]}'::jsonb),
('mot-er99','{"description":"Rope slip correction error।","conditions":"“Rope slip correction” [P1033] parameter active থাকলে MOT-এর door zone correction movement সর্বোচ্চ 100 cm পর্যন্ত হতে পারে। 100 cm চলার পরও door zone পাওয়া না গেলে এই error দেওয়া হয়। এই parameter active করার পর MOT rope slip করার সম্ভাবনা বিবেচনা করে এবং door zone পার হওয়ার সময় encoder থেকে পাওয়া তথ্য অনুযায়ী দূরত্বের error সংশোধন করে। MOT সংশোধন করলে MOT-এর buzzer থেকে শব্দ পাওয়া যায় এবং সংশোধন হয়েছে বোঝাতে MOT-এর “floor level” LED জ্বলতে-নিভতে থাকে।","solution":["Rope-এর slip পরীক্ষা করুন।"]}'::jsonb),
('mot-er100','{"description":"External Perm. Error-1 (Recall ছাড়া)।","conditions":"“(XPE1) Ext. Perm. Error-1(Except/inspection recall)” input signal active হলে এই error হয়।","solution":["সংশ্লিষ্ট input-এর সংযোগ পরীক্ষা করুন।","এই input active হয়ে এই error এলেও Inspection বা Recall mode-এ car চালানো সম্ভব।","Note (নোট): এটি একটি permanent error। “System Tools” menu-তে “Clear permanent error” সিলেক্ট করে এই error-এর স্থায়িত্ব মুছতে হয়।"]}'::jsonb),
('mot-er101','{"description":"Insp. /Recall terminal সংযোগ ভুল।","conditions":"কোনো inspection/recall key inspection position-এ নেওয়ার পর up/down button না চাপা থাকলেও signal 120 active থাকলে এই error দেওয়া হয়।","solution":["এই error বোঝায় যে inspection/recall terminal circuit-এর wiring-এ সমস্যা আছে। Wiring পরীক্ষা করুন।","System inspection mode-এ থাকলে safety circuit signal 120 কেটে যাচ্ছে কি না নিশ্চিত করুন।","“Operation mode” [P0292] parameter “Normal operation” সেট থাকলে এই protection সবসময় active থাকে। Parameter “Installation mode” সেট থাকলে এবং “Bridged hand-terminal detection” [P1127] parameter “Disabled (Warning: Danger of death!!!)” সেট থাকলে এই protection active থাকবে না এবং এই error হবে না।"]}'::jsonb),
('mot-er102','{"description":"EN signal কাটেনি।","conditions":"(RP) (main contactor) relay off (power নেই) থাকলে বা (140P) signal off থাকলে এবং (EN) signal তখনও active থাকলে এই error হয়। অর্থাৎ contactor drop করেছে, কিন্তু (EN) signal ক্রমাগত active। Normal operation-এ elevator চলার সময় (EN) signal active হয় এবং elevator স্থির থাকলে (EN) signal off থাকে।","solution":["Contactor de-energized থাকা অবস্থায় যে input-এ (EN) signal program করা আছে সেটি কেন active হলো তা পরীক্ষা করুন।","(EN) signal-এ 100 (24VDC) signal যে circuit দিয়ে যায়, সেটি main contactor-এর NO contact দিয়ে যায়। Main contactor ঠিকমতো কাজ করছে কি না নিশ্চিত করুন এবং contact আটকে যাওয়ার সম্ভাবনা পরীক্ষা করুন।","(EN) input ও 100 (24VDC)-এর মধ্যে কোনো bridge নেই তা নিশ্চিত করুন।"]}'::jsonb),
('mot-er104','{"description":"140 ON এবং 140P OFF।","conditions":"Hardware error।","solution":["MOT-এ update-এর সর্বশেষ firmware version আছে কি না নিশ্চিত করুন।"]}'::jsonb),
('mot-er108','{"description":"SD card error। কোনো SD card নেই।","conditions":"Arpass function active থাকলে এবং কাজের ধরন “With magnetic card” সিলেক্ট করা থাকলে device-এ SD card থাকতে হবে।","solution":["আপনার device-এ SD card লাগান।"]}'::jsonb),
('mot-er110','{"description":"IPM error। Drive supply under voltage। Supply voltage 19 VDC-এর নিচে নেমে গেছে।","conditions":"24 VDC limit-এর নিচে নামলে অথবা SMPS-এ short circuit থাকলে এই error দেওয়া হয়।","solution":["24 VDC supply পরীক্ষা করতে হবে।"]}'::jsonb),
('mot-er111','{"description":"IPM error। Transistor short-circuit।","conditions":"Travel-এর সময় safety circuit কেটে যেতে পারে, অথবা কোনো কারণে contactor drop করতে পারে।","solution":["নির্দিষ্ট কোনো ফ্লোরে এই error হলে সেই landing door contact পরীক্ষা করুন।","বিভিন্ন ফ্লোরে এই error হলে car door contact পরীক্ষা করুন।","Contactor ত্রুটিপূর্ণ হওয়ার সম্ভাবনা থাকলে motor cable সরাসরি MOT-এর “U, V, W” output terminal-এ সংযুক্ত করে (panel bypass করে) system-এর কাজ পরীক্ষা করুন। এ ক্ষেত্রে error না এলে contactor ও সংযোগ পরীক্ষা করুন।"]}'::jsonb),
('mot-er112','{"description":"IPM error। IPM overheat হয়েছে।","conditions":"IPM temperature 120 degree-এর উপরে গেলে এই error দেওয়া হয়। এছাড়া 24 VDC voltage কমে গেলেও এই error আসতে পারে।","solution":["Motor অনুযায়ী device সঠিকভাবে নির্বাচন করা হয়েছে কি না নিশ্চিত করুন।"]}'::jsonb),
('mot-er113','{"description":"Movement-এর সময় 130 OFF।","conditions":"Movement-এর সময় signal 130 কেটে গেলে এই error দেখা যায়।","solution":["Door semi-automatic হলে landing door contact পরীক্ষা করতে হবে। Error log থেকে যে landing door contact-এ error হয়েছে সেটি পরীক্ষা করতে হবে।","Door full automatic হলে [P1029] “Door safety connections” parameter যেভাবে সেট করা আছে সেই অনুযায়ী:","“EN81-20 compatible” হলে 120-130-এর মধ্যে একটি bridge থাকতে হবে। এই bridge পরীক্ষা করুন।","“EN81-1 compatible” হলে landing door contact 120-130-এর মধ্যে সংযুক্ত থাকতে হবে। সংযোগ সেই অনুযায়ী করতে হবে। Error log থেকে যে landing door contact-এ error হয়েছে সেটি পরীক্ষা করতে হবে।"]}'::jsonb),
('mot-er114','{"description":"Movement-এর সময় 140P ক্ষণিকের জন্য বিচ্ছিন্ন হয়েছে।","conditions":"Movement-এর সময় signal 140P বিচ্ছিন্ন হলে এই error দেখা যায়।","solution":["DBR board ব্যবহার করা হলে নিচের parameter সেই অনুযায়ী সেট করতে হবে: Device settings > DBR card functions > Door early opening card: installed।","MOT-এর ভেতরের DBR board পরীক্ষা করতে হবে; ribbon cable বা wiring-এ সমস্যা থাকতে পারে।","140 থেকে 140P-এ একটি bridge দেওয়া যায় এবং (P0069) Door safety circuit bridging board: not installed সেট করতে হবে। Er114 চলে গেলে বোঝা যাবে DBR board ত্রুটিপূর্ণ।"]}'::jsonb),
('nice-err02','{"description":"Acceleration-এর সময় overcurrent","solution":["কারণ: Main circuit output ground হয়ে গেছে অথবা short circuit হয়েছে। | Motor cable ও PE cable (প্রোটেকটিভ আর্থ ক্যাবল) ভুলভাবে সংযুক্ত আছে কি না দেখুন। Shorting PMSM (স্থায়ী চুম্বক সিঙ্ক্রোনাস মোটর) stator contactor (বৈদ্যুতিক সুইচিং ডিভাইস)-এর কারণে controller output side-এ short circuit হচ্ছে কি না দেখুন। Motor cable-এর jacket (বাইরের আবরণ) ক্ষতিগ্রস্ত কি না দেখুন।","কারণ: Motor auto-tuning (স্বয়ংক্রিয়ভাবে মোটরের বৈশিষ্ট্য শনাক্তকরণ) ঠিকভাবে করা হয়নি। | Motor nameplate অনুযায়ী motor parameter (সেটিং মান) সঠিকভাবে সেট করুন এবং আবার motor auto-tuning করুন।","কারণ: Encoder signal ভুল বা অস্বাভাবিক। | Encoder PPR (pulses per revolution) সঠিকভাবে সেট করা আছে কি না দেখুন। Encoder signal-এ interference (ব্যাঘাত) হচ্ছে কি না, encoder (ঘূর্ণন অবস্থান সেন্সর) cable আলাদা duct দিয়ে গেছে কি না, cable বেশি লম্বা কি না এবং shield শুধু এক প্রান্তে earth করা আছে কি না দেখুন। Encoder নির্ভরযোগ্যভাবে লাগানো আছে কি না এবং ঘূর্ণায়মান shaft motor shaft-এর সাথে ঠিকমতো যুক্ত আছে কি না দেখুন — normal-speed running-এর সময় encoder স্থির (stable) আছে কি না লক্ষ্য করে বুঝুন। Encoder wiring সঠিক কি না দেখুন। Asynchronous motor-এর ক্ষেত্রে SVC (সেন্সরলেস ভেক্টর কন্ট্রোল) চালিয়ে current তুলনা করে encoder ঠিকমতো কাজ করছে কি না বিচার করুন।","কারণ: Motor phase sequence ভুল। | Motor-এর UVW cable-এর যেকোনো দুটি অদলবদল করুন।","কারণ: Acceleration rate খুব ছোট। | Acceleration rate কমান।"]}'::jsonb),
('nice-err03','{"description":"Deceleration-এর সময় overcurrent","solution":["কারণ: Main circuit output ground হয়ে গেছে অথবা short circuit হয়েছে। | Motor cable ও PE cable ভুলভাবে সংযুক্ত আছে কি না দেখুন। Shorting PMSM stator contactor-এর কারণে controller output side-এ short circuit হচ্ছে কি না দেখুন। Motor cable-এর jacket (বাইরের আবরণ) ক্ষতিগ্রস্ত কি না দেখুন।","কারণ: Motor auto-tuning ঠিকভাবে করা হয়নি। | Motor nameplate অনুযায়ী motor parameter সঠিকভাবে সেট করুন এবং আবার motor auto-tuning করুন।","কারণ: Encoder signal ভুল বা অস্বাভাবিক। | Encoder PPR (pulses per revolution) সঠিকভাবে সেট করা আছে কি না দেখুন। Encoder signal-এ interference (ব্যাঘাত) হচ্ছে কি না, encoder cable আলাদা duct দিয়ে গেছে কি না, cable বেশি লম্বা কি না এবং shield শুধু এক প্রান্তে earth করা আছে কি না দেখুন। Encoder নির্ভরযোগ্যভাবে লাগানো আছে কি না এবং ঘূর্ণায়মান shaft motor shaft-এর সাথে ঠিকমতো যুক্ত আছে কি না দেখুন — normal-speed running-এর সময় encoder স্থির (stable) আছে কি না লক্ষ্য করে বুঝুন। Encoder wiring সঠিক কি না দেখুন। Asynchronous motor-এর ক্ষেত্রে SVC চালিয়ে current তুলনা করে encoder ঠিকমতো কাজ করছে কি না বিচার করুন।","কারণ: Deceleration curve খুব steep (খাড়া)। | Deceleration rate কমান।"]}'::jsonb),
('nice-err04','{"description":"Constant speed-এ overcurrent","solution":["কারণ: Main circuit output ground হয়ে গেছে অথবা short circuit হয়েছে। | Motor cable ও PE cable ভুলভাবে সংযুক্ত আছে কি না দেখুন। Shorting PMSM stator contactor-এর কারণে controller output side-এ short circuit হচ্ছে কি না দেখুন। Motor cable-এর jacket (বাইরের আবরণ) ক্ষতিগ্রস্ত কি না দেখুন।","কারণ: Motor auto-tuning ঠিকভাবে করা হয়নি। | Motor nameplate অনুযায়ী motor parameter সঠিকভাবে সেট করুন এবং আবার motor auto-tuning করুন।","কারণ: Encoder signal ভুল বা অস্বাভাবিক। | Encoder PPR (pulses per revolution) সঠিকভাবে সেট করা আছে কি না দেখুন। Encoder signal-এ interference (ব্যাঘাত) হচ্ছে কি না, encoder cable আলাদা duct দিয়ে গেছে কি না, cable বেশি লম্বা কি না এবং shield শুধু এক প্রান্তে earth করা আছে কি না দেখুন। Encoder নির্ভরযোগ্যভাবে লাগানো আছে কি না এবং ঘূর্ণায়মান shaft motor shaft-এর সাথে ঠিকমতো যুক্ত আছে কি না দেখুন — normal-speed running-এর সময় encoder স্থির (stable) আছে কি না লক্ষ্য করে বুঝুন। Encoder wiring সঠিক কি না দেখুন। Asynchronous motor-এর ক্ষেত্রে SVC চালিয়ে current তুলনা করে encoder ঠিকমতো কাজ করছে কি না বিচার করুন।"]}'::jsonb),
('nice-err05','{"description":"Acceleration-এর সময় overvoltage","solution":["কারণ: Input voltage খুব বেশি। | Input voltage খুব বেশি কি না দেখুন। Bus voltage খুব বেশি কি না লক্ষ্য করুন (normal: 380 V input-এর জন্য 540 থেকে 580 V)।","কারণ: Braking resistor-এর resistance অতিরিক্ত বেশি, অথবা braking unit ফেইল করেছে। | Balance coefficient পরীক্ষা করুন। Running-এর সময় bus voltage (ডিসি লিংক ভোল্টেজ) খুব দ্রুত বাড়ছে কি না দেখুন। যদি বাড়ে, তাহলে braking resistor (ব্রেকিং রোধ) কাজ করছে না অথবা এর model উপযুক্ত নয়: a. Braking resistor-এর সাথে সংযুক্ত cable ক্ষতিগ্রস্ত কি না, copper wire ground স্পর্শ করছে কি না এবং সংযোগ নির্ভরযোগ্য কি না দেখুন। b. Recommendation অনুযায়ী resistance উপযুক্ত কি না দেখুন এবং উপযুক্ত braking resistor বেছে নিন। Braking resistor-এর resistance ঠিক আছে, কিন্তু লিফট target speed-এ পৌঁছালেই প্রতিবার overvoltage হচ্ছে — এ ক্ষেত্রে F2-01 বা F2-04-এর মান কমান, যাতে curve following error কমে এবং system overshoot-এর কারণে overvoltage না হয়।","কারণ: Acceleration rate খুব ছোট। | Acceleration rate কমান।"]}'::jsonb),
('nice-err06','{"description":"Deceleration-এর সময় overvoltage","solution":["কারণ: Input voltage খুব বেশি। | Input voltage খুব বেশি কি না দেখুন। Bus voltage খুব বেশি কি না লক্ষ্য করুন (normal: 380 V input-এর জন্য 540 থেকে 580 V)।","কারণ: Braking resistor-এর resistance অতিরিক্ত বেশি, অথবা braking unit ফেইল করেছে। | Balance coefficient পরীক্ষা করুন। Running-এর সময় bus voltage খুব দ্রুত বাড়ছে কি না দেখুন। যদি বাড়ে, তাহলে braking resistor কাজ করছে না অথবা এর model উপযুক্ত নয়: a. Braking resistor-এর সাথে সংযুক্ত cable ক্ষতিগ্রস্ত কি না, copper wire ground স্পর্শ করছে কি না এবং সংযোগ নির্ভরযোগ্য কি না দেখুন। b. Recommendation অনুযায়ী resistance উপযুক্ত কি না দেখুন এবং উপযুক্ত braking resistor বেছে নিন। Braking resistor-এর resistance ঠিক আছে, কিন্তু লিফট target speed-এ পৌঁছালেই প্রতিবার overvoltage হচ্ছে — এ ক্ষেত্রে F2-01 বা F2-04-এর মান কমান, যাতে curve following error কমে এবং system overshoot-এর কারণে overvoltage না হয়।","কারণ: Deceleration rate খুব ছোট। | Deceleration rate কমান।"]}'::jsonb),
('nice-err07','{"description":"Constant speed-এ overvoltage","solution":["কারণ: Input voltage খুব বেশি। | Input voltage খুব বেশি কি না দেখুন। Bus voltage খুব বেশি কি না লক্ষ্য করুন (normal: 380 V input-এর জন্য 540 থেকে 580 V)।","কারণ: Braking resistor-এর resistance অতিরিক্ত বেশি, অথবা braking unit ফেইল করেছে। | Balance coefficient পরীক্ষা করুন। Running-এর সময় bus voltage খুব দ্রুত বাড়ছে কি না দেখুন। যদি বাড়ে, তাহলে braking resistor কাজ করছে না অথবা এর model উপযুক্ত নয়: a. Braking resistor-এর সাথে সংযুক্ত cable ক্ষতিগ্রস্ত কি না, copper wire ground স্পর্শ করছে কি না এবং সংযোগ নির্ভরযোগ্য কি না দেখুন। b. Recommendation অনুযায়ী resistance উপযুক্ত কি না দেখুন এবং উপযুক্ত braking resistor বেছে নিন। Braking resistor-এর resistance ঠিক আছে, কিন্তু লিফট target speed-এ পৌঁছালেই প্রতিবার overvoltage হচ্ছে — এ ক্ষেত্রে F2-01 বা F2-04-এর মান কমান, যাতে curve following error কমে এবং system overshoot-এর কারণে overvoltage না হয়।"]}'::jsonb),
('nice-err08','{"description":"Maintenance notification period শেষ হয়েছে","solution":["কারণ: নির্ধারিত notification period-এর মধ্যে লিফটের maintenance করা হয়নি। | লিফট power-off করে maintenance করুন। F9-13 কে 0 সেট করে maintenance notification ফাংশন বন্ধ করুন। R&I team-এর সাথে যোগাযোগ করুন।"]}'::jsonb),
('nice-err09','{"description":"Under voltage","solution":["কারণ: Input power supply-তে মুহূর্তের (instantaneous) power failure হয়েছে। | Running-এর সময় power চলে যায় কি না দেখুন। সব power input cable-এর wiring শক্তভাবে সংযুক্ত কি না দেখুন।","কারণ: Input voltage খুব কম। | বাইরের power voltage খুব কম কি না দেখুন।","কারণ: Drive control board ফেইল করেছে। | R&I team-এর সাথে যোগাযোগ করুন।"]}'::jsonb),
('nice-err10','{"description":"Controller overload","solution":["কারণ: Mechanical resistance খুব বেশি। | Brake release হয়েছে কি না এবং brake power supply normal কি না দেখুন। Guide shoe খুব টাইট কি না দেখুন।","কারণ: Balance coefficient ঠিক নেই। | Balance coefficient সঠিক কি না দেখুন।","কারণ: Encoder feedback signal অস্বাভাবিক। | Encoder feedback signal ও parameter সেটিং সঠিক কি না, এবং PMSM-এর জন্য encoder-এর initial angle সঠিক কি না দেখুন।","কারণ: Motor auto-tuning ঠিকভাবে করা হয়নি (এ ক্ষেত্রে লিফটের running current normal-এর চেয়ে বেশি হয়)। | Motor parameter সেটিং পরীক্ষা করে আবার motor auto-tuning করুন। Slip experiment চালানোর সময় এই fault এলে F3-24-এ সেট করা ফাংশন ব্যবহার করে slip experiment করুন।","কারণ: Motor phase sequence ভুল। | Motor-এর UVW cable-এর যেকোনো দুই phase অদলবদল করুন।","কারণ: ছোট power class-এর controller ব্যবহার করা হয়েছে। | Car-এ load ছাড়া constant speed running-এর সময় current AC drive-এর rated current-এর উপরে চলে যায়।"]}'::jsonb),
('nice-err11','{"description":"Motor overload","solution":["কারণ: Mechanical resistance খুব বেশি। | Brake release হয়েছে কি না এবং brake power supply normal কি না দেখুন। Guide shoe খুব টাইট কি না দেখুন।","কারণ: Balance coefficient ঠিক নেই। | Balance coefficient সঠিক কি না দেখুন।","কারণ: Motor auto-tuning ঠিকভাবে করা হয়নি (এ ক্ষেত্রে লিফটের running current normal-এর চেয়ে বেশি হয়)। | Motor parameter সেটিং পরীক্ষা করে আবার motor auto-tuning করুন। Slip experiment চালানোর সময় এই fault এলে F3-24-এ সেট করা ফাংশন ব্যবহার করে slip experiment করুন।","কারণ: Motor phase sequence ভুল। | Motor-এর UVW cable-এর যেকোনো দুই phase অদলবদল করুন।","কারণ: ছোট power class-এর motor ব্যবহার করা হয়েছে। | Car-এ load ছাড়া constant speed running-এর সময় current motor-এর rated current-এর উপরে চলে যায়।"]}'::jsonb),
('nice-err12','{"description":"Power supply phase loss","solution":["কারণ: Power input-এর phase গুলো symmetric (সমান) নয়। | Three-phase power supply-র কোনো phase হারিয়ে গেছে কি না দেখুন। Power supply-র তিনটি phase balanced কি না দেখুন। Power voltage normal কি না দেখুন এবং voltage ঠিক করুন। 220 V model-এর ক্ষেত্রে এই fault-এর detection বাতিল করতে FC-01-এর bit 14 কে 1 সেট করুন।","কারণ: Drive control board ফেইল করেছে। | সরাসরি আমাদের বা আমাদের agent-এর সাথে যোগাযোগ করুন।"]}'::jsonb),
('nice-err13','{"description":"Power output phase loss","solution":["কারণ: Main circuit-এর output wiring ঢিলা। | Motor wiring শক্তভাবে সংযুক্ত কি না দেখুন। Output side-এর RUN contactor normal কি না দেখুন।","কারণ: Motor ক্ষতিগ্রস্ত। | Motor-এর fault দূর করুন।"]}'::jsonb),
('nice-err14','{"description":"IGBT (পাওয়ার সুইচিং সেমিকন্ডাক্টর) overheat","solution":["কারণ: Ambient temperature (পরিবেশের তাপমাত্রা) খুব বেশি। | Ambient temperature কমান।","কারণ: Fan ক্ষতিগ্রস্ত। | ক্ষতিগ্রস্ত fan বদলান।","কারণ: Air filter আটকে গেছে। | Air filter পরিষ্কার করুন। Controller-এর installation clearance (চারপাশের ফাঁকা জায়গা) প্রয়োজনীয় মান পূরণ করছে কি না দেখুন।"]}'::jsonb),
('nice-err15','{"description":"Output abnormal","subcodes":[{"code":"1","description":"Braking resistor short-circuited।","solution":["Braking resistor ও braking unit-এর wiring সঠিক এবং short circuit ছাড়া কি না দেখুন।","Main contactor ঠিকমতো কাজ করছে কি না এবং arc বা stuck (আটকে যাওয়া) সমস্যা আছে কি না দেখুন।"]},{"code":"2","description":"Braking IGBT short-circuited।","solution":["R&I team-এর সাথে যোগাযোগ করুন।"]}]}'::jsonb),
('nice-err16','{"description":"Current control fault","subcodes":[{"code":"1","description":"Current deviation খুব বেশি।","solution":["Input voltage কম কি না দেখুন (প্রায়ই temporary power supply-তে হয়)।","Controller ও motor-এর মধ্যে cable সংযোগ শক্ত কি না দেখুন।","RUN contactor ঠিকমতো কাজ করছে কি না দেখুন।"]},{"code":"2","description":"Speed deviation খুব বেশি।","solution":["Input voltage কম কি না দেখুন (প্রায়ই temporary power supply-তে হয়)।","Controller ও motor-এর মধ্যে cable সংযোগ শক্ত কি না দেখুন।","RUN contactor ঠিকমতো কাজ করছে কি না দেখুন।"]},{"code":"3","description":"Speed deviation খুব বেশি।","solution":["Encoder-এর circuit পরীক্ষা করুন:","Encoder PPR (pulses per revolution) সঠিকভাবে সেট করা আছে কি না দেখুন।","Encoder signal-এ interference আছে কি না দেখুন।","Encoder cable আলাদা duct দিয়ে গেছে কি না, cable বেশি লম্বা কি না এবং shield শুধু এক প্রান্তে earth করা আছে কি না দেখুন।","Encoder নির্ভরযোগ্যভাবে লাগানো আছে কি না এবং ঘূর্ণায়মান shaft motor shaft-এর সাথে ঠিকমতো যুক্ত আছে কি না দেখুন — normal-speed running-এর সময় encoder স্থির আছে কি না লক্ষ্য করে বুঝুন।","Motor parameter সঠিক কি না দেখুন এবং আবার motor auto-tuning করুন।","F2-08-এ torque upper limit বাড়ান।"]}]}'::jsonb),
('nice-err17','{"description":"Motor auto-tuning-এর সময় encoder interference","subcodes":[{"code":"1","description":"Reserved।","solution":["-"]},{"code":"2","description":"SIN/COS encoder signal অস্বাভাবিক।","solution":["SIN/COS encoder-এর C, D ও Z signal-এ গুরুতর interference আছে। Encoder cable power cable থেকে আলাদা করে বসানো আছে কি না এবং system grounding নির্ভরযোগ্য কি না দেখুন।","PG card (এনকোডার ইন্টারফেস কার্ড) সঠিকভাবে wiring করা আছে কি না দেখুন।"]},{"code":"3","description":"UVW encoder signal অস্বাভাবিক।","solution":["UVW encoder-এর U, V ও W signal-এ গুরুতর interference আছে। Encoder cable power cable থেকে আলাদা করে বসানো আছে কি না এবং system grounding নির্ভরযোগ্য কি না দেখুন।","PG card সঠিকভাবে wiring করা আছে কি না দেখুন।"]}]}'::jsonb),
('nice-err18','{"description":"Current detection fault","solution":["কারণ: Drive control board ফেইল করেছে। | R&I team-এর সাথে যোগাযোগ করুন।"]}'::jsonb),
('nice-err19','{"description":"Motor auto-tuning fault","subcodes":[{"code":"1","description":"Stator resistance শেখা ব্যর্থ হয়েছে।","solution":["Motor wiring সঠিক কি না দেখুন।"]},{"code":"5","description":"Magnetic pole position শেখা ব্যর্থ হয়েছে।","solution":["Motor wiring সঠিক কি না দেখুন।"]},{"code":"8","description":"Synchronous motor static auto-tuning mode বাছাই করা হয়েছে, কিন্তু encoder SIN/COS নয়।","solution":["অন্য একটি auto-tuning mode বেছে নিন অথবা SIN/COS encoder ব্যবহার করুন।"]},{"code":"9","description":"Synchronous motor static auto-tuning-এ C ও D signal-এর fluctuation (ওঠানামা) বেশি।","solution":["Hardware interference আছে। Grounding সঠিক কি না দেখুন।"]},{"code":"12","description":"Synchronous motor angle-free auto-tuning-এ encoder zero-position angle শেখা ব্যর্থ হয়েছে।","solution":["Inspection state-এ encoder zero-point angle সংগ্রহ করুন, তারপর normal-speed running-এ half-automatic angle-free auto-tuning করুন।"]}]}'::jsonb),
('nice-err20','{"description":"Speed feedback ভুল","subcodes":[{"code":"1","description":"Synchronous motor no-load auto-tuning-এর সময় encoder signal শনাক্ত হয়নি।","solution":["Encoder signal circuit normal কি না দেখুন।","PG card normal কি না দেখুন।","Brake release হয়েছে কি না দেখুন।"]},{"code":"4","description":"Synchronous motor auto-tuning-এর সময় Z signal শনাক্ত হয়নি।","solution":["Encoder signal circuit normal কি না দেখুন।","PG card normal কি না দেখুন।"]},{"code":"5","description":"SIN/COS encoder-এর cable ছিঁড়ে গেছে।","solution":["Encoder signal circuit normal কি না দেখুন।","PG card normal কি না দেখুন।"]},{"code":"7","description":"UVW encoder-এর cable ছিঁড়ে গেছে।","solution":["Encoder signal circuit normal কি না দেখুন।","PG card normal কি না দেখুন।"]},{"code":"14","description":"Normal running-এর সময় Z signal হারিয়ে গেছে।","solution":["Encoder signal circuit normal কি না দেখুন।","PG card normal কি না দেখুন।"]},{"code":"2","description":"Reserved।","solution":["-"]},{"code":"8","description":"Reserved।","solution":["-"]},{"code":"3","description":"Motor-এর phase sequence ভুল।","solution":["Motor-এর UVW cable-এর যেকোনো দুই phase অদলবদল করুন।","Synchronous motor with-load auto-tuning mode-এ brake release হয়েছে কি না দেখুন।","Brake circuit ও brake পরীক্ষা করুন।","Power cable সঠিকভাবে সংযুক্ত কি না দেখুন। RST ও UVW cable-এর সংযোগ ঢিলা হলে system বেশি current টানবে।","Motor parameter F1-05 সঠিকভাবে সেট করা আছে কি না দেখুন।","Hardware faulty কি না যাচাই করতে encoder বা encoder cable বদলে দেখুন।"]},{"code":"15","description":"Motor-এর phase sequence ভুল।","solution":["Motor-এর UVW cable-এর যেকোনো দুই phase অদলবদল করুন।","Synchronous motor with-load auto-tuning mode-এ brake release হয়েছে কি না দেখুন।","Brake circuit ও brake পরীক্ষা করুন।","Power cable সঠিকভাবে সংযুক্ত কি না দেখুন। RST ও UVW cable-এর সংযোগ ঢিলা হলে system বেশি current টানবে।","Motor parameter F1-05 সঠিকভাবে সেট করা আছে কি না দেখুন।","Hardware faulty কি না যাচাই করতে encoder বা encoder cable বদলে দেখুন।"]},{"code":"9","description":"Speed deviation খুব বেশি।","solution":["Synchronous motor-এর angle অস্বাভাবিক। আবার motor auto-tuning করুন।","Position lock speed loop KP-এর মান অতিরিক্ত বেশি। এই মান কমান।","Speed loop proportional gain কম অথবা integral time বেশি। Proportional gain বাড়ান অথবা integral time যথাযথভাবে কমান।","Motor phase sequence সঠিক কি না দেখুন।","No-load tune-এর সময় motor vibrate করলে F2-00 ও F2-03-এর মান কমান।","With-load tune-এর সময় motor vibrate করলে F2-00 ও F2-03-এর মান বাড়ান।","Encoder PPR সঠিকভাবে সেট করা আছে কি না দেখুন।","Running-এর সময় এই fault এলে safety circuit ও door contact পরীক্ষা করুন।"]},{"code":"12","description":"Startup-এর সময় encoder AB signal হারিয়ে গেছে।","solution":["Brake release হয়েছে কি না দেখুন।","Encoder-এর AB signal cable ছিঁড়ে গেছে কি না দেখুন।","Slip experiment-এ motor চালু না হলে F3-24-এ সেট করা ফাংশন ব্যবহার করে slip experiment করুন।","Encoder-এর A ও B signal বিচ্ছিন্ন (disconnected) কি না দেখুন। Motor চালিয়ে F4 pulse value পরিবর্তন হচ্ছে কি না দেখুন।"]},{"code":"13","description":"Running-এর সময় encoder AB signal হারিয়ে গেছে।","solution":["Encoder-এর AB signal হঠাৎ হারিয়ে গেছে। পরীক্ষা করুন:","Encoder wiring সঠিক কি না।","Encoder cable normal কি না এবং শক্তিশালী interference আছে কি না।","Running-এর সময় brake-এর power হঠাৎ চলে যাওয়ায় motor আটকে গেছে কি না।","Brake power supply পরীক্ষা করুন।"]},{"code":"19","description":"Running-এর সময় SIN/COS encoder-এর signal-এ গুরুতর interference আছে।","solution":["Motor চলার সময় encoder-এর analog signal-এ গুরুতর interference হয়েছে, অথবা encoder signal-এর contact খারাপ। Encoder circuit পরীক্ষা করা প্রয়োজন।"]},{"code":"55","description":"Motor auto-tuning-এর সময় SIN/COS encoder-এর signal-এ গুরুতর interference আছে, অথবা C ও D signal ভুল।","solution":["Motor auto-tuning-এর সময় encoder-এর analog signal-এ গুরুতর interference হয়েছে, অথবা encoder-এর C ও D signal ভুল sequence-এ আছে।"]}]}'::jsonb),
('nice-err21','{"description":"Parameter setting ভুল","subcodes":[{"code":"2","description":"Maximum frequency, motor rated frequency-র চেয়ে ছোট।","solution":["F0-06-এর মান motor rated frequency-র চেয়ে বড় করুন।"]},{"code":"3","description":"Encoder type ভুল।","solution":["SIN/COS, absolute বা ABZ encoder ব্যবহার করলে encoder type UVW হিসেবে সেট করুন। F1-00 প্রকৃত encoder type অনুযায়ী সেট করা আছে কি না দেখুন।"]}]}'::jsonb),
('nice-err22','{"description":"Leveling signal অস্বাভাবিক","subcodes":[{"code":"101","description":"Leveling signal আটকে আছে (stuck)।","solution":["Leveling ও door zone sensor ঠিকমতো কাজ করছে কি না দেখুন।","Leveling plate-এর installation verticality (সোজা অবস্থান) ও depth প্রয়োজনীয় মান পূরণ করছে কি না দেখুন।","MCB (মেইন কন্ট্রোল বোর্ড)-এর leveling (ফ্লোরের সাথে কার সমান করা) signal input point গুলো normal কি না দেখুন।"]},{"code":"102","description":"Leveling signal হারিয়ে গেছে।","solution":["Leveling ও door zone sensor ঠিকমতো কাজ করছে কি না দেখুন।","Leveling plate-এর installation verticality (সোজা অবস্থান) ও depth প্রয়োজনীয় মান পূরণ করছে কি না দেখুন।","MCB (মেইন কন্ট্রোল বোর্ড)-এর leveling (ফ্লোরের সাথে কার সমান করা) signal input point গুলো normal কি না দেখুন।"]},{"code":"103","description":"লিফটের auto running অবস্থায় leveling position deviation খুব বেশি।","solution":["Steel rope slip করছে কি না দেখুন।"]}]}'::jsonb),
('nice-err23','{"description":"Motor ground-এর সাথে short circuit","subcodes":[{"code":"1","description":"Ground-এর সাথে short circuit আছে।","solution":["AC drive-এর three-phase output ground হয়ে আছে কি না দেখুন।"]},{"code":"2","description":"Ground-এর সাথে short circuit আছে।","solution":["AC drive-এর three-phase output ground হয়ে আছে কি না দেখুন।"]},{"code":"3","description":"Ground-এর সাথে short circuit আছে।","solution":["AC drive-এর three-phase output ground হয়ে আছে কি না দেখুন।"]},{"code":"4","description":"Inter-phase short circuit আছে।","solution":["AC drive-এর three-phase output-এ inter-phase short circuit আছে কি না দেখুন।"]}]}'::jsonb),
('nice-err24','{"description":"RTC (রিয়েল-টাইম ঘড়ি) clock fault","subcodes":[{"code":"101","description":"MCB-এর RTC clock information অস্বাভাবিক।","solution":["Clock battery বদলান।","MCB বদলান।"]}]}'::jsonb),
('nice-err25','{"description":"Storage data অস্বাভাবিক","subcodes":[{"code":"101","description":"MCB-এর storage data অস্বাভাবিক।","solution":["R&I team-এর সাথে যোগাযোগ করুন।"]},{"code":"102","description":"MCB-এর storage data অস্বাভাবিক।","solution":["R&I team-এর সাথে যোগাযোগ করুন।"]},{"code":"103","description":"MCB-এর storage data অস্বাভাবিক।","solution":["R&I team-এর সাথে যোগাযোগ করুন।"]}]}'::jsonb),
('nice-err26','{"description":"Earthquake signal","subcodes":[{"code":"101","description":"Earthquake signal active এবং সময় 2s ছাড়িয়েছে।","solution":["Earthquake signal MCB-এর parameter সেটিং (NC, NO)-এর সাথে সামঞ্জস্যপূর্ণ কি না দেখুন।"]}]}'::jsonb),
('nice-err27','{"description":"Customized model fault","solution":["কারণ: - | -"]}'::jsonb),
('nice-err28','{"description":"Maintenance fault","solution":["কারণ: - | -"]}'::jsonb),
('nice-err29','{"description":"Shorting PMSM stator contactor feedback অস্বাভাবিক","subcodes":[{"code":"101","description":"Shorting PMSM stator contactor-এর MCB-তে feedback অস্বাভাবিক।","solution":["Contactor-এর feedback contact-এর signal feature (NO, NC) সঠিক কি না দেখুন।","Contactor ও তার সংশ্লিষ্ট feedback contact সঠিকভাবে কাজ করছে কি না দেখুন।","Shorting PMSM stator contactor-এর coil circuit পরীক্ষা করুন।"]},{"code":"102","description":"Shorting PMSM stator contactor-এর I/O extension board-এ feedback অস্বাভাবিক।","solution":["Contactor-এর feedback contact-এর signal feature (NO, NC) সঠিক কি না দেখুন।","Contactor ও তার সংশ্লিষ্ট feedback contact সঠিকভাবে কাজ করছে কি না দেখুন।","Shorting PMSM stator contactor-এর coil circuit পরীক্ষা করুন।"]}]}'::jsonb),
('nice-err30','{"description":"Elevator position অস্বাভাবিক","subcodes":[{"code":"101","description":"Normal-speed running বা re-leveling running mode-এ নির্দিষ্ট সময়ের মধ্যে leveling signal-এর কোনো পরিবর্তন হয়নি।","solution":["Leveling signal cable নির্ভরযোগ্যভাবে সংযুক্ত কি না এবং signal-এর copper wire ground স্পর্শ করছে বা অন্য signal cable-এর সাথে short circuit হচ্ছে কি না দেখুন।","দুই ফ্লোরের দূরত্ব খুব বেশি কি না, অথবা F3-21-এ সেট করা re-leveling time খুব কম কি না দেখুন, যার ফলে re-leveling running time অতিরিক্ত দীর্ঘ হচ্ছে।"]},{"code":"102","description":"Normal-speed running বা re-leveling running mode-এ নির্দিষ্ট সময়ের মধ্যে leveling signal-এর কোনো পরিবর্তন হয়নি।","solution":["Leveling signal cable নির্ভরযোগ্যভাবে সংযুক্ত কি না এবং signal-এর copper wire ground স্পর্শ করছে বা অন্য signal cable-এর সাথে short circuit হচ্ছে কি না দেখুন।","দুই ফ্লোরের দূরত্ব খুব বেশি কি না, অথবা F3-21-এ সেট করা re-leveling time খুব কম কি না দেখুন, যার ফলে re-leveling running time অতিরিক্ত দীর্ঘ হচ্ছে।"]}]}'::jsonb),
('nice-err31','{"description":"DPRAM (ডুয়াল-পোর্ট মেমরি) abnormal (NICE3000+)","solution":["কারণ: DPRAM read/write অস্বাভাবিক। | MCB বদলানোর জন্য সরাসরি R&I team-এর সাথে যোগাযোগ করুন।"]}'::jsonb),
('nice-err32','{"description":"CPU abnormal (NICE3000+)","solution":["কারণ: CPU অস্বাভাবিক। | MCB-এর jumper J9 ও J10 দেখুন — J9-এর ডান দিকের শুধু দুটি pin short করা আছে কি না। MCB বদলানোর জন্য সরাসরি R&I team-এর সাথে যোগাযোগ করুন।"]}'::jsonb),
('nice-err33','{"description":"Elevator speed অস্বাভাবিক","subcodes":[{"code":"101","description":"Normal-speed running-এ শনাক্ত running speed limit ছাড়িয়েছে।","solution":["Encoder-এর parameter সেটিং ও wiring সঠিক কি না দেখুন।","Motor nameplate parameter-এর সেটিং পরীক্ষা করুন। আবার motor auto-tuning করুন।"]},{"code":"102","description":"Inspection বা shaft auto-tuning (শ্যাফটের ফ্লোর তথ্য শেখানো)-এর সময় speed limit ছাড়িয়েছে।","solution":["Inspection speed কমান অথবা আবার motor auto-tuning করুন।"]},{"code":"103","description":"Shorting stator braking mode-এ speed limit ছাড়িয়েছে।","solution":["Shorting PMSM stator ফাংশন enabled কি না দেখুন।","Motor phase sequence সঠিক কি না দেখুন।"]},{"code":"104","description":"Emergency running-এর সময় speed limit ছাড়িয়েছে।","solution":["Emergency power capacity প্রয়োজনীয় মান পূরণ করছে কি না দেখুন।","Emergency running speed যথাযথভাবে সেট করা আছে কি না দেখুন।"]},{"code":"105","description":"Emergency running-এর সময় speed limit ছাড়িয়েছে।","solution":["Emergency power capacity প্রয়োজনীয় মান পূরণ করছে কি না দেখুন।","Emergency running speed যথাযথভাবে সেট করা আছে কি না দেখুন।"]},{"code":"106","description":"MCB দ্বারা শনাক্ত speed deviation খুব বেশি।","solution":["Encoder-এর wiring পরীক্ষা করুন।","MCB ও drive board-এর মধ্যে SPI (সিরিয়াল পেরিফেরাল ইন্টারফেস) communication normal কি না দেখুন।"]}]}'::jsonb),
('nice-err34','{"description":"Logic fault","solution":["কারণ: MCB-এর logic অস্বাভাবিক। | MCB বদলানোর জন্য সরাসরি R&I team-এর সাথে যোগাযোগ করুন।"]}'::jsonb),
('nice-err35','{"description":"Shaft auto-tuning data অস্বাভাবিক","subcodes":[{"code":"101","description":"Shaft auto-tuning শুরুর সময় লিফট bottom floor-এ নেই, অথবা down slow-down switch (গতি কমানোর সুইচ) invalid।","solution":["Down slow-down switch valid কি না এবং F4-01 (Current floor) bottom floor নম্বরে সেট করা আছে কি না দেখুন।"]},{"code":"102","description":"Shaft auto-tuning করার সময় system inspection state-এ নেই (inspection switch চালু করা নেই)।","solution":["Inspection switch inspection state-এ দেওয়া আছে কি না দেখুন।"]},{"code":"103","description":"Power-on-এর সময় শনাক্ত হয়েছে যে shaft auto-tuning করা হয়নি।","solution":["আবার shaft auto-tuning করুন।"]},{"code":"104","description":"Distance control mode-এ running startup-এর সময় শনাক্ত হয়েছে যে shaft auto-tuning করা হয়নি।","solution":["আবার shaft auto-tuning করুন।"]},{"code":"113","description":"Distance control mode-এ running startup-এর সময় শনাক্ত হয়েছে যে shaft auto-tuning করা হয়নি।","solution":["আবার shaft auto-tuning করুন।"]},{"code":"114","description":"Distance control mode-এ running startup-এর সময় শনাক্ত হয়েছে যে shaft auto-tuning করা হয়নি।","solution":["আবার shaft auto-tuning করুন।"]},{"code":"105","description":"লিফটের running direction ও pulse পরিবর্তন সামঞ্জস্যপূর্ণ নয়।","solution":["লিফটের running direction F4-03-এর pulse পরিবর্তনের সাথে মিলছে কি না দেখুন: up direction-এ F4-03 বাড়ে এবং down direction-এ কমে। না মিললে মিল রাখতে F2-10-এর মান পরিবর্তন করুন।"]},{"code":"106","description":"Up/down leveling-এ plate pulse length অস্বাভাবিক।","solution":["Leveling sensor-এর NO/NC state সঠিকভাবে সেট করা আছে কি না দেখুন।","Leveling plate সঠিকভাবে বসানো আছে কি না এবং leveling sensor signal blink করলে শক্তিশালী power interference আছে কি না দেখুন।"]},{"code":"107","description":"Up/down leveling-এ plate pulse length অস্বাভাবিক।","solution":["Leveling sensor-এর NO/NC state সঠিকভাবে সেট করা আছে কি না দেখুন।","Leveling plate সঠিকভাবে বসানো আছে কি না এবং leveling sensor signal blink করলে শক্তিশালী power interference আছে কি না দেখুন।"]},{"code":"109","description":"Up/down leveling-এ plate pulse length অস্বাভাবিক।","solution":["Leveling sensor-এর NO/NC state সঠিকভাবে সেট করা আছে কি না দেখুন।","Leveling plate সঠিকভাবে বসানো আছে কি না এবং leveling sensor signal blink করলে শক্তিশালী power interference আছে কি না দেখুন।"]},{"code":"108","description":"45s continuous running-এর মধ্যে কোনো leveling signal পাওয়া যায়নি।","solution":["Leveling sensor-এর wiring সঠিক কি না দেখুন।","ফ্লোরের দূরত্ব খুব বেশি কি না দেখুন, যার কারণে running time-out হচ্ছে। F3-11-এ সেট করা speed বাড়ান এবং আবার shaft auto-tuning করুন, যাতে 45s-এর মধ্যে সব ফ্লোর শেখা শেষ হয়।"]},{"code":"110","description":"45s continuous running-এর মধ্যে কোনো leveling signal পাওয়া যায়নি।","solution":["Leveling sensor-এর wiring সঠিক কি না দেখুন।","ফ্লোরের দূরত্ব খুব বেশি কি না দেখুন, যার কারণে running time-out হচ্ছে। F3-11-এ সেট করা speed বাড়ান এবং আবার shaft auto-tuning করুন, যাতে 45s-এর মধ্যে সব ফ্লোর শেখা শেষ হয়।"]},{"code":"111","description":"সংরক্ষিত floor height 50 cm-এর কম।","solution":["Floor distance 50 cm-এর কম হলে super short floor ফাংশন enable করুন।","Floor distance normal হলে এই ফ্লোরের leveling plate-এর installation ও sensor পরীক্ষা করুন।"]},{"code":"115","description":"সংরক্ষিত floor height 50 cm-এর কম।","solution":["Floor distance 50 cm-এর কম হলে super short floor ফাংশন enable করুন।","Floor distance normal হলে এই ফ্লোরের leveling plate-এর installation ও sensor পরীক্ষা করুন।"]},{"code":"112","description":"Auto-tuning শেষে লিফট যে ফ্লোরে আছে সেটি top floor নয়।","solution":["F6-00 (Top floor of the elevator) সঠিকভাবে সেট করা আছে কি না এবং leveling plate অনুপস্থিত কি না দেখুন।"]}]}'::jsonb),
('nice-err36','{"description":"RUN contactor feedback অস্বাভাবিক","subcodes":[{"code":"101","description":"RUN contactor-এর feedback active, কিন্তু contactor-এর output নেই।","solution":["Contactor-এর feedback contact সঠিকভাবে কাজ করছে কি না দেখুন।","Feedback contact-এর signal feature (NO, NC) পরীক্ষা করুন।"]},{"code":"102","description":"Controller RUN signal output দিচ্ছে, কিন্তু RUN feedback পাচ্ছে না।","solution":["Contactor-এর feedback contact সঠিকভাবে কাজ করছে কি না দেখুন।","Feedback contact-এর signal feature (NO, NC) পরীক্ষা করুন।"]},{"code":"104","description":"RUN contactor-এর দুটি feedback signal-ই enabled থাকলে তাদের state অসামঞ্জস্যপূর্ণ।","solution":["Contactor-এর feedback contact সঠিকভাবে কাজ করছে কি না দেখুন।","Feedback contact-এর signal feature (NO, NC) পরীক্ষা করুন।"]},{"code":"105","description":"Re-leveling শুরুর আগেই RUN contactor active।","solution":["Contactor-এর feedback contact সঠিকভাবে কাজ করছে কি না দেখুন।","Feedback contact-এর signal feature (NO, NC) পরীক্ষা করুন।"]},{"code":"103","description":"Acceleration থেকে constant-speed running পর্যন্ত asynchronous motor-এর current খুব কম (≤ 0.1 A)।","solution":["Controller-এর output cable UVW সঠিকভাবে সংযুক্ত কি না দেখুন।","RUN contactor coil-এর control circuit normal কি না দেখুন।"]}]}'::jsonb),
('nice-err37','{"description":"Brake contactor feedback অস্বাভাবিক","subcodes":[{"code":"101","description":"Brake contactor-এর output, feedback-এর সাথে অসামঞ্জস্যপূর্ণ।","solution":["Brake contactor ঠিকমতো open ও close হচ্ছে কি না দেখুন।","Brake contactor-এর feedback contact-এর signal feature (NO, NC) সঠিকভাবে সেট করা আছে কি না দেখুন।","Brake contactor-এর feedback circuit normal কি না দেখুন।"]},{"code":"102","description":"Brake contactor-এর দুটি feedback signal-ই enabled থাকলে তাদের state অসামঞ্জস্যপূর্ণ।","solution":["Multi-way contact-এর signal feature (NO, NC) সঠিকভাবে সেট করা আছে কি না দেখুন।","Multi-way feedback contact-এর state গুলো সামঞ্জস্যপূর্ণ কি না দেখুন।"]},{"code":"103","description":"Brake contactor-এর output, brake travel switch 1 feedback-এর সাথে অসামঞ্জস্যপূর্ণ।","solution":["Brake travel switch 1/2 feedback-এর signal feature (NO, NC) সঠিকভাবে সেট করা আছে কি না দেখুন।","Brake travel switch 1/2 feedback-এর circuit normal কি না দেখুন।"]},{"code":"106","description":"Brake contactor-এর output, brake travel switch 2 feedback-এর সাথে অসামঞ্জস্যপূর্ণ।","solution":["Brake travel switch 1/2 feedback-এর signal feature (NO, NC) সঠিকভাবে সেট করা আছে কি না দেখুন।","Brake travel switch 1/2 feedback-এর circuit normal কি না দেখুন।"]},{"code":"105","description":"Brake contactor open হওয়ার আগেই brake contactor feedback valid।","solution":["Brake contactor-এর feedback contact ত্রুটিপূর্ণ (malfunction) কি না দেখুন।"]},{"code":"104","description":"Brake travel switch 1-এর দুটি feedback signal-ই enabled থাকলে তাদের state অসামঞ্জস্যপূর্ণ।","solution":["Brake travel switch 1/2 feedback-এর signal feature (NO, NC) সঠিকভাবে সেট করা আছে কি না দেখুন।","Multi-way feedback contact-এর state গুলো সামঞ্জস্যপূর্ণ কি না দেখুন।"]},{"code":"107","description":"Brake travel switch 2-এর দুটি feedback signal-ই enabled থাকলে তাদের state অসামঞ্জস্যপূর্ণ।","solution":["Brake travel switch 1/2 feedback-এর signal feature (NO, NC) সঠিকভাবে সেট করা আছে কি না দেখুন।","Multi-way feedback contact-এর state গুলো সামঞ্জস্যপূর্ণ কি না দেখুন।"]},{"code":"108","description":"Brake contactor-এর output, I/O extension board-এ brake travel switch 1-এর feedback signal-এর সাথে অসামঞ্জস্যপূর্ণ।","solution":["I/O extension board-এ brake travel switch 1/2 feedback-এর signal feature (NO, NC) সঠিকভাবে সেট করা আছে কি না দেখুন।","Brake travel switch 1/2 feedback-এর circuit normal কি না দেখুন।"]},{"code":"109","description":"Brake contactor-এর output, I/O extension board-এ brake travel switch 2-এর feedback signal-এর সাথে অসামঞ্জস্যপূর্ণ।","solution":["I/O extension board-এ brake travel switch 1/2 feedback-এর signal feature (NO, NC) সঠিকভাবে সেট করা আছে কি না দেখুন।","Brake travel switch 1/2 feedback-এর circuit normal কি না দেখুন।"]}]}'::jsonb),
('nice-err38','{"description":"Encoder signal অস্বাভাবিক","subcodes":[{"code":"101","description":"F4-03-এর pulse, F1-13-এর time threshold-এর মধ্যে পরিবর্তন হয়নি।","solution":["Encoder সঠিকভাবে ব্যবহার করা হয়েছে কি না দেখুন।","Brake ঠিকমতো কাজ করছে কি না দেখুন।"]},{"code":"102","description":"Down direction-এ F4-03 বাড়ে।","solution":["Encoder-এর parameter সেটিং ও wiring সঠিক কি না দেখুন।","System grounding ও signal grounding নির্ভরযোগ্য কি না দেখুন।","Motor phase sequence সঠিক কি না দেখুন।"]},{"code":"103","description":"Up direction-এ F4-03 কমে।","solution":["Encoder-এর parameter সেটিং ও wiring সঠিক কি না দেখুন।","System grounding ও signal grounding নির্ভরযোগ্য কি না দেখুন।","Motor phase sequence সঠিক কি না দেখুন।"]},{"code":"104","description":"Distance control mode-এ SVC ব্যবহার করা হয়েছে।","solution":["Distance control mode-এ F0-00 (Control mode) কে 1 (Feedback vector control) সেট করুন।"]},{"code":"105","description":"লিফট down direction-এ চলার সময় up limit switch (সীমা সুইচ) কাজ করে।","solution":["Up ও down limit switch-এর wiring normal কি না দেখুন।"]},{"code":"106","description":"লিফট up direction-এ চলার সময় down limit switch কাজ করে।","solution":["Up ও down limit switch-এর wiring normal কি না দেখুন।"]},{"code":"107","description":"Down direction-এ up slow-down switch কাজ করে এবং up direction-এ down slow-down switch কাজ করে।","solution":["Up/down slow-down switch-এর wiring সঠিক কি না দেখুন।"]}]}'::jsonb),
('nice-err39','{"description":"Motor overheat","subcodes":[{"code":"101","description":"Motor overheat relay input নির্দিষ্ট সময় ধরে valid থাকে।","solution":["Parameter সেটিং (NO, NC) সঠিক কি না দেখুন।","Thermal protection relay socket normal কি না দেখুন।","Motor সঠিকভাবে ব্যবহার করা হচ্ছে কি না এবং ক্ষতিগ্রস্ত কি না দেখুন।","Motor-এর cooling condition উন্নত করুন।"]}]}'::jsonb),
('nice-err40','{"description":"Reserved","solution":["কারণ: - | -"]}'::jsonb),
('nice-err41','{"description":"Safety circuit disconnected","subcodes":[{"code":"101","description":"Safety circuit signal off হয়ে যায়।","solution":["Safety circuit switch ও তাদের state পরীক্ষা করুন।","বাইরের power supply normal কি না দেখুন।","Safety circuit contactor ঠিকমতো কাজ করছে কি না দেখুন।","Safety circuit contactor-এর feedback contact-এর signal feature (NO, NC) নিশ্চিত করুন।"]}]}'::jsonb),
('nice-err42','{"description":"Running-এর সময় door lock disconnected","subcodes":[{"code":"101","description":"লিফট চলার সময় door lock circuit feedback invalid।","solution":["Hall door lock ও car door lock ভালো contact-এ আছে কি না দেখুন।","Door lock contactor ঠিকমতো কাজ করছে কি না দেখুন।","Door lock contactor-এর feedback contact-এর signal feature (NO, NC) দেখুন।","বাইরের power supply normal কি না দেখুন।"]},{"code":"102","description":"লিফট চলার সময় door lock circuit feedback invalid।","solution":["Hall door lock ও car door lock ভালো contact-এ আছে কি না দেখুন।","Door lock contactor ঠিকমতো কাজ করছে কি না দেখুন।","Door lock contactor-এর feedback contact-এর signal feature (NO, NC) দেখুন।","বাইরের power supply normal কি না দেখুন।"]}]}'::jsonb),
('nice-err43','{"description":"Up limit signal অস্বাভাবিক","subcodes":[{"code":"101","description":"লিফট up direction-এ চলার সময় up limit switch কাজ করে।","solution":["Up limit switch-এর signal feature (NO, NC) দেখুন।","Up limit switch ভালো contact-এ আছে কি না দেখুন।","Limit switch তুলনামূলক নিচু অবস্থানে লাগানো আছে কি না দেখুন — এ ক্ষেত্রে লিফট স্বাভাবিকভাবে terminal floor-এ পৌঁছালেও এটি কাজ করে।"]}]}'::jsonb),
('nice-err44','{"description":"Down limit signal অস্বাভাবিক","subcodes":[{"code":"101","description":"লিফট down direction-এ চলার সময় down limit switch কাজ করে।","solution":["Down limit switch-এর signal feature (NO, NC) দেখুন।","Down limit switch ভালো contact-এ আছে কি না দেখুন।","Limit switch তুলনামূলক উঁচু অবস্থানে লাগানো আছে কি না দেখুন — এ ক্ষেত্রে লিফট স্বাভাবিকভাবে terminal floor-এ পৌঁছালেও এটি কাজ করে।"]}]}'::jsonb),
('nice-err45','{"description":"Slow down switch অস্বাভাবিক","subcodes":[{"code":"101","description":"Shaft auto-tuning-এর সময় down slow-down distance অপর্যাপ্ত।","solution":["Up ও down slow-down switch ভালো contact-এ আছে কি না দেখুন।","Up ও down slow-down switch-এর signal feature (NO, NC) দেখুন।","প্রাপ্ত slow-down distance লিফটের speed-এর slow-down প্রয়োজনীয়তা পূরণ করছে কি না নিশ্চিত করুন।"]},{"code":"102","description":"Shaft auto-tuning-এর সময় up slow-down distance অপর্যাপ্ত।","solution":["Up ও down slow-down switch ভালো contact-এ আছে কি না দেখুন।","Up ও down slow-down switch-এর signal feature (NO, NC) দেখুন।","প্রাপ্ত slow-down distance লিফটের speed-এর slow-down প্রয়োজনীয়তা পূরণ করছে কি না নিশ্চিত করুন।"]},{"code":"103","description":"Normal running-এর সময় slow-down switch আটকে গেছে (stuck) বা অস্বাভাবিক।","solution":["Up ও down slow-down switch ভালো contact-এ আছে কি না দেখুন।","Up ও down slow-down switch-এর signal feature (NO, NC) দেখুন।","প্রাপ্ত slow-down distance লিফটের speed-এর slow-down প্রয়োজনীয়তা পূরণ করছে কি না নিশ্চিত করুন।"]},{"code":"106","description":"Shaft auto-tuning-এ up ও down slow-down switch 2 ভুলভাবে কাজ করে।","solution":["Up/down slow-down switch 2 সঠিকভাবে wiring করা আছে কি না দেখুন।","Up ও down slow-down switch 2-এর signal feature (NO, NC) দেখুন।"]}]}'::jsonb),
('nice-err46','{"description":"Re-leveling অস্বাভাবিক","subcodes":[{"code":"101","description":"Re-leveling-এর সময় leveling signal inactive।","solution":["Leveling signal normal কি না দেখুন।"]},{"code":"102","description":"Re-leveling running speed 0.1 m/s ছাড়িয়েছে।","solution":["Encoder সঠিকভাবে ব্যবহার করা হয়েছে কি না দেখুন।"]}]}'::jsonb),
('nice-err47','{"description":"SCB Advance door opening board communication fault","subcodes":[{"code":"101","description":"Re-leveling বা preopen running-এর সময় shorting door lock circuit contactor টানা 2s output দেয়, কিন্তু feedback invalid এবং door lock disconnected।","solution":["Shorting door lock circuit contactor-এর feedback contact-এর signal feature (NO, NC) দেখুন।","Shorting door lock circuit contactor ঠিকমতো কাজ করছে কি না দেখুন।"]},{"code":"102","description":"Re-leveling বা preopen running-এর সময় shorting door lock circuit contactor-এর output নেই, কিন্তু feedback টানা 2s valid।","solution":["Shorting door lock circuit contactor-এর feedback contact-এর signal feature (NO, NC) দেখুন।","Shorting door lock circuit contactor ঠিকমতো কাজ করছে কি না দেখুন।"]},{"code":"106","description":"Re-leveling-এর আগেই shorting door circuit relay-এর feedback valid।","solution":["Shorting door lock circuit contactor-এর feedback contact-এর signal feature (NO, NC) দেখুন।","Shorting door lock circuit contactor ঠিকমতো কাজ করছে কি না দেখুন।"]},{"code":"103","description":"Re-leveling বা pre-open running-এর সময় shorting door lock circuit contactor-এর output সময় 15s-এর বেশি।","solution":["Leveling ও re-leveling signal normal কি না দেখুন।","Re-leveling speed খুব কম সেট করা হয়েছে কি না দেখুন।"]}]}'::jsonb),
('nice-err48','{"description":"Door open fault","subcodes":[{"code":"101","description":"দরজা limit পর্যন্ত খোলেনি — এমন পরপর ঘটনার সংখ্যা Fb-09-এর সেটিংয়ে পৌঁছেছে।","solution":["Door machine system ঠিকমতো কাজ করছে কি না দেখুন।","CTB (কার টপ বোর্ড) output normal কি না দেখুন।","Door open limit signal ও door lock signal normal কি না দেখুন।"]}]}'::jsonb),
('nice-err49','{"description":"Door close fault","subcodes":[{"code":"101","description":"দরজা limit পর্যন্ত বন্ধ হয়নি — এমন পরপর ঘটনার সংখ্যা Fb-09-এর সেটিংয়ে পৌঁছেছে।","solution":["Door machine system ঠিকমতো কাজ করছে কি না দেখুন।","CTB output normal কি না দেখুন।","Door close limit signal ও door lock signal normal কি না দেখুন।"]}]}'::jsonb),
('nice-err50','{"description":"Leveling signal পরপর হারিয়ে যাওয়া","subcodes":[{"code":"101","description":"পরপর তিনবার leveling signal আটকে যাওয়া (stuck) শনাক্ত হয়েছে।","solution":["Leveling ও door zone sensor ঠিকমতো কাজ করছে কি না দেখুন।","Leveling plate-এর installation verticality ও depth দেখুন।","MCB-এর leveling signal input point গুলো দেখুন।","Steel rope slip করছে কি না দেখুন।"]},{"code":"102","description":"পরপর তিনবার leveling signal loss শনাক্ত হয়েছে।","solution":["Leveling ও door zone sensor ঠিকমতো কাজ করছে কি না দেখুন।","Leveling plate-এর installation verticality ও depth দেখুন।","MCB-এর leveling signal input point গুলো দেখুন।","Steel rope slip করছে কি না দেখুন।"]}]}'::jsonb),
('nice-err51','{"description":"CAN communication অস্বাভাবিক","subcodes":[{"code":"101","description":"CTB-এর সাথে CANbus communication-এর feedback data ক্রমাগত ভুল।","solution":["Communication cable-এর সংযোগ দেখুন।","CTB-এর power supply দেখুন।","Controller-এর 24 V power supply normal কি না দেখুন।","Communication-এ strong-power interference আছে কি না দেখুন।"]}]}'::jsonb),
('nice-err52','{"description":"HCB (হল কল বোর্ড) communication অস্বাভাবিক","subcodes":[{"code":"101","description":"HCB-এর সাথে Modbus communication-এর feedback data ক্রমাগত ভুল।","solution":["Communication cable-এর সংযোগ দেখুন।","Controller-এর 24 V power supply normal কি না দেখুন।","HCB address পুনরাবৃত্তি (duplicate) হয়েছে কি না দেখুন।","Communication-এ strong-power interference আছে কি না দেখুন।"]}]}'::jsonb),
('nice-err53','{"description":"Door lock fault","subcodes":[{"code":"101","description":"Door open output দেওয়ার 3s পরও door lock feedback signal active থাকে।","solution":["Door lock circuit normal কি না দেখুন।","Door lock feedback সঠিক কি না দেখুন।"]},{"code":"102","description":"Door lock multi-way feedback contact-এর state অসামঞ্জস্যপূর্ণ, অথবা door lock 1 ও door lock 2-এর state অসামঞ্জস্যপূর্ণ।","solution":["Door lock circuit normal কি না দেখুন।","Door lock feedback সঠিক কি না দেখুন।"]},{"code":"105","description":"Door open-এর 3s পরে door lock circuit relay output দেওয়ার পরও door lock 1 shorting signal active।","solution":["Door lock circuit normal কি না দেখুন।","Door lock feedback সঠিক কি না দেখুন।"]},{"code":"106","description":"Door open-এর 3s পরে door lock circuit relay output দেওয়ার পরও door lock 2 shorting signal active।","solution":["Door lock circuit normal কি না দেখুন।","Door lock feedback সঠিক কি না দেখুন।"]},{"code":"104","description":"Higher-voltage ও low-voltage door lock signal অসামঞ্জস্যপূর্ণ।","solution":["Higher-voltage ও low-voltage door lock signal একই সময়ে শনাক্ত হলে, MCB দুটি signal পাওয়ার সময়ের পার্থক্য 1.5s-এর বেশি হয়।","এই sub code power-off করে আবার power-on করলে reset হয়।"]},{"code":"107","description":"Door lock shorting input বাছাই করা হয়েছে, কিন্তু feedback signal off থাকে বা disconnected।","solution":["Door lock shorting feedback-এর signal cable সংযুক্ত না থাকা বা ছিঁড়ে যাওয়া আছে কি না দেখুন।"]}]}'::jsonb),
('nice-err54','{"description":"Inspection startup-এ overcurrent","subcodes":[{"code":"102","description":"Inspection-এর startup-এ current rated current-এর 120% ছাড়িয়েছে।","solution":["Load কমান।","Motor phase sequence সঠিক কি না দেখুন।","Startup current detection ফাংশন বাতিল করতে FC-00-এর Bit1 কে 1 করুন।"]}]}'::jsonb),
('nice-err55','{"description":"অন্য landing floor-এ থামা","subcodes":[{"code":"101","description":"লিফটের automatic running-এর সময় Fb-06-এর time threshold-এর মধ্যে door open limit পাওয়া যায়নি।","solution":["বর্তমান ফ্লোরের door open limit signal পরীক্ষা করুন।"]}]}'::jsonb),
('nice-err56','{"description":"Door open/close signal fault","subcodes":[{"code":"101","description":"Running-এর সময় door open limit signal active।","solution":["F5-25-এ door open ও close-এর NO/NC সেটিং দেখুন।","Door open ও close signal-এর wiring দেখুন।"]},{"code":"102","description":"Running-এর সময় door close limit signal active।","solution":["F5-25-এ door open ও close-এর NO/NC সেটিং দেখুন।","Door open ও close signal-এর wiring দেখুন।"]},{"code":"103","description":"Door open ও close উভয় signal active।","solution":["F5-25-এ door open ও close-এর NO/NC সেটিং দেখুন।","Door open ও close signal-এর wiring দেখুন।"]},{"code":"104","description":"Door open-এর 3s পরেও door close limit signal active থাকে। Door lock bypass সেট করার পর এই fault sub code শনাক্ত হয়।","solution":["Door open/close limit signal ক্রমাগত active থাকছে কি না দেখুন।"]}]}'::jsonb),
('nice-err57','{"description":"Serial peripheral interface (SPI) communication অস্বাভাবিক","subcodes":[{"code":"101","description":"SPI communication অস্বাভাবিক।","solution":["Control board ও drive board-এর মধ্যে wiring পরীক্ষা করুন।"]},{"code":"102","description":"SPI communication অস্বাভাবিক।","solution":["Control board ও drive board-এর মধ্যে wiring পরীক্ষা করুন।"]},{"code":"103","description":"MCB, AC drive-এর সাথে মেলে না।","solution":["R&I team-এর সাথে যোগাযোগ করুন।"]}]}'::jsonb),
('nice-err58','{"description":"Shaft position switch অস্বাভাবিক","subcodes":[{"code":"101","description":"Up slow-down switch ও down slow-down switch একসাথে disconnected।","solution":["Slow-down switch ও limit switch-এর signal feature (NO, NC) MCB-এর parameter সেটিংয়ের সাথে সামঞ্জস্যপূর্ণ কি না দেখুন।","Slow-down switch ও limit switch-এ ত্রুটি (malfunction) আছে কি না দেখুন।"]},{"code":"102","description":"Up limit feedback ও down limit feedback একসাথে disconnected।","solution":["Slow-down switch ও limit switch-এর signal feature (NO, NC) MCB-এর parameter সেটিংয়ের সাথে সামঞ্জস্যপূর্ণ কি না দেখুন।","Slow-down switch ও limit switch-এ ত্রুটি (malfunction) আছে কি না দেখুন।"]}]}'::jsonb),
('nice-err59','{"description":"Reserved","solution":["কারণ: - | -"]}'::jsonb),
('nice-err60','{"description":"Reserved","solution":["কারণ: - | -"]}'::jsonb),
('nice-err61','{"description":"Reserved","solution":["কারণ: - | -"]}'::jsonb),
('nice-err62','{"description":"Analog input cable ছিঁড়ে গেছে","subcodes":[{"code":"101","description":"Analog input cable ছিঁড়ে গেছে।","solution":["F5-36 সঠিকভাবে সেট করা আছে কি না দেখুন।","CTB বা MCB-এর analog input cable ভুলভাবে সংযুক্ত বা ছিঁড়ে গেছে কি না দেখুন। Load cell switch ফাংশন সামঞ্জস্য করুন।"]}]}'::jsonb),
('nice-err63','{"description":"Special fault","solution":["কারণ: - | R&I team-এর সাথে যোগাযোগ করুন।"]}'::jsonb),
('nice-err64','{"description":"External fault","subcodes":[{"code":"101","description":"External fault signal 2s ধরে active থাকে।","solution":["External fault-এর NO/NC সেটিং দেখুন।","External fault signal-এর input state দেখুন।"]}]}'::jsonb),
('nice-err65','{"description":"UCMP (অনিচ্ছাকৃত কার চলাচল প্রতিরোধ) detection অস্বাভাবিক","solution":["কারণ: UCMP ফাংশন enabled থাকলে অথবা accidental car movement (অনিচ্ছাকৃত car চলাচল) ঘটলে এই fault জানানো হয়। | Motor brake সম্পূর্ণভাবে apply হয়েছে কি না এবং car accidentally নড়বে না তা নিশ্চিত করুন।"]}'::jsonb),
('nice-err66','{"description":"Braking force detection অস্বাভাবিক","solution":["কারণ: শনাক্ত braking force অপর্যাপ্ত। | Brake clearance পরীক্ষা করুন।"]}'::jsonb),
('nice-err74','{"description":"STO (সেফ টর্ক অফ) fault","subcodes":[{"code":"1","description":"STO fault","solution":["Safety circuit disconnected কি না দেখুন।","Door lock circuit disconnected কি না দেখুন।","Y1 output active কি না দেখুন।","STO card normal কি না দেখুন।"]}]}'::jsonb);

update public.wlf_troubleshooting t
   set content=jsonb_set(t.content||jsonb_build_object('bn',b.bn),'{revision}',to_jsonb(t.revision+1)),
       revision=t.revision+1
  from wlf_tb_bn b
 where t.id=b.id and t.content->'bn' is distinct from b.bn;

-- ---------------------------------------------------------------- RPC layer
do $layer$ begin
  if to_regprocedure('wlf_private.rpc_before_v250(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v250;
  end if;
end $layer$;

create or replace function wlf_private.access_snapshot(x public.wlf_profiles) returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_build_object('name',x.name,'empId',coalesce(x.employee_id,''),'section',coalesce(x.section,''),
    'role',x.role,'status',x.status,'permissions',to_jsonb(coalesce(x.permissions,'{}'::text[])))
$$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}');
  u public.wlf_profiles;
  before_row public.wlf_profiles;
  after_row public.wlf_profiles;
  req public.wlf_requests;
  result jsonb;
  diff jsonb;
  v_rev integer;
  v_yellow integer; v_red integer;
  v_key text;
begin
  u := wlf_private.me();
  if u.id is null or u.status is distinct from 'Approved' then
    raise exception 'SESSION_EXPIRED: Account is pending approval or inactive';
  end if;
  if octet_length(args::text)>100000 then raise exception 'Request too large'; end if;

  -- ---- push subscriptions (each user manages only their own devices)
  if a='savePushSubscription' then
    if coalesce(p->>'endpoint','') !~ '^https://' or length(p->>'endpoint')>1000
       or length(coalesce(p->>'p256dh','')) not between 20 and 200 or length(coalesce(p->>'auth','')) not between 8 and 100 then
      raise exception 'Invalid notification subscription';
    end if;
    insert into wlf_private.push_subscriptions(endpoint,profile,p256dh,auth,device)
    values(p->>'endpoint',u.id,p->>'p256dh',p->>'auth',left(coalesce(p->>'device',''),120))
    on conflict(endpoint) do update set profile=excluded.profile,p256dh=excluded.p256dh,auth=excluded.auth,device=excluded.device,created_at=now();
    delete from wlf_private.push_subscriptions where profile=u.id and endpoint in (
      select endpoint from wlf_private.push_subscriptions where profile=u.id order by created_at desc offset 10);
    return jsonb_build_object('devices',(select count(*) from wlf_private.push_subscriptions where profile=u.id));
  elsif a='deletePushSubscription' then
    delete from wlf_private.push_subscriptions where profile=u.id and endpoint=coalesce(p->>'endpoint','');
    return jsonb_build_object('devices',(select count(*) from wlf_private.push_subscriptions where profile=u.id));
  elsif a='getPushStatus' then
    return jsonb_build_object('publicKey',(select public_key from wlf_private.push_keys where id=1),
      'devices',(select count(*) from wlf_private.push_subscriptions where profile=u.id),
      'subscribed',coalesce(p->>'endpoint','')<>'' and exists(select 1 from wlf_private.push_subscriptions where profile=u.id and endpoint=p->>'endpoint'));

  -- ---- change history
  elsif a='getUserAccessLog' then
    if u.role<>'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
    select * into after_row from public.wlf_profiles where email=lower(btrim(coalesce(p->>'email','')));
    if not found then raise exception 'User not found'; end if;
    return coalesce((select jsonb_agg(jsonb_build_object('at',l.at,
        'by',case when l.actor is null then '' else coalesce(wlf_private.person_label(l.actor),'') end,
        'changes',l.changes) order by l.at desc, l.id desc)
      from (select * from wlf_private.access_log where target=after_row.id order by at desc, id desc limit 200) l),'[]'::jsonb);

  -- ---- old-request colours
  elsif a='saveSupportAging' then
    if u.role<>'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
    v_yellow := nullif(p->>'yellowDays','')::integer; v_red := nullif(p->>'redDays','')::integer;
    if v_yellow is null or v_red is null or v_yellow not between 1 and 365 or v_red not between 1 and 365 or v_red<=v_yellow then
      raise exception 'Enter whole days: yellow 1-365 and red greater than yellow.';
    end if;
    insert into public.wlf_settings(key,value) values('supportAging',jsonb_build_object('yellowDays',v_yellow,'redDays',v_red))
    on conflict(key) do update set value=excluded.value;
    return jsonb_build_object('yellowDays',v_yellow,'redDays',v_red);

  elsif a='saveAppUserAccess' then
    select * into before_row from public.wlf_profiles where email=lower(btrim(coalesce(p->>'email','')));
  elsif a='transitionSupportRequest' and p->>'action'='forward' then
    select revision into v_rev from public.wlf_requests where id=nullif(p->>'id','')::uuid;
  end if;

  result := wlf_private.rpc_before_v250(a,args);

  if a='saveAppUserAccess' and before_row.id is not null then
    select * into after_row from public.wlf_profiles where id=before_row.id;
    diff := '{}'::jsonb;
    foreach v_key in array array['name','empId','section','role','status'] loop
      if wlf_private.access_snapshot(before_row)->>v_key is distinct from wlf_private.access_snapshot(after_row)->>v_key then
        diff := diff||jsonb_build_object(v_key,jsonb_build_object('from',wlf_private.access_snapshot(before_row)->>v_key,'to',wlf_private.access_snapshot(after_row)->>v_key));
      end if;
    end loop;
    if exists(select unnest(after_row.permissions) except select unnest(before_row.permissions)) then
      diff := diff||jsonb_build_object('added',(select jsonb_agg(k order by k) from (select unnest(after_row.permissions) k except select unnest(before_row.permissions)) x));
    end if;
    if exists(select unnest(before_row.permissions) except select unnest(after_row.permissions)) then
      diff := diff||jsonb_build_object('removed',(select jsonb_agg(k order by k) from (select unnest(before_row.permissions) k except select unnest(after_row.permissions)) x));
    end if;
    if diff<>'{}'::jsonb then
      insert into wlf_private.access_log(actor,target,changes) values(u.id,after_row.id,diff);
    end if;
  elsif a='transitionSupportRequest' and p->>'action'='forward' then
    select * into req from public.wlf_requests where id=nullif(p->>'id','')::uuid;
    if req.id is not null and req.status='Forwarded' and req.assigned_to is not null and req.revision is distinct from v_rev then
      perform wlf_private.push_enqueue(req.assigned_to, 'Support request forwarded to you',
        req.reference||' · '||initcap(replace(req.category,'-',' '))||' · from '||coalesce(wlf_private.person_label(u.id),u.name),
        './#technical');
    end if;
  elsif a in ('getSession','getAppContext') then
    result := result||jsonb_build_object('build','2.5.0',
      'supportAging',coalesce((select value from public.wlf_settings where key='supportAging'),'{"yellowDays":2,"redDays":3}'::jsonb),
      'pushPublicKey',(select public_key from wlf_private.push_keys where id=1),
      'accessLog',true,'troubleshootingBangla',true);
  elsif a='getSupportWorkspace' then
    result := result||jsonb_build_object('supportAging',
      coalesce((select value from public.wlf_settings where key='supportAging'),'{"yellowDays":2,"redDays":3}'::jsonb));
  end if;
  return result;
end
$$;

-- ---------------------------------------------------------------- grants
revoke all on function wlf_private.rpc_before_v250(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
revoke all on function wlf_private.access_snapshot(public.wlf_profiles) from public, anon, authenticated;
revoke all on function wlf_private.push_enqueue(uuid,text,text,text) from public, anon, authenticated;
revoke all on function wlf_private.push_new_request() from public, anon, authenticated;

notify pgrst, 'reload schema';
commit;

-- ---------------------------------------------------------------- check
select
  to_regclass('wlf_private.access_log') is not null as change_history_ready,
  to_regclass('wlf_private.push_outbox') is not null
    and exists(select 1 from pg_trigger where tgname='wlf_push_new_request') as push_ready,
  exists(select 1 from public.wlf_settings where key='supportAging') as support_colours_ready,
  not exists(select 1 from public.wlf_ri_categories where schema::text like '%"Canceled"%')
    and not exists(select 1 from public.wlf_ri_entries where status='Canceled') as cancelled_spelling_fixed,
  (select count(*) from public.wlf_troubleshooting where content ? 'bn') as bangla_entries,
  to_regprocedure('wlf_private.rpc_before_v250(text,jsonb)') is not null as v250_rules_ready;


-- ==================== UPDATE_V251.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.5.1
--  * Troubleshooting: Bangla text can be edited; each Bangla part remembers
--    which English text it was written for (bn.src). If the English changes
--    and the Bangla does not, the Bangla view shows English for that part.
--  * Forms: an "Other" choice can carry a name, saved as "Other: <name>".
--  * Team Activity: "Project / Task Name" removed (Task Name stays).
--    Old entries keep their own saved form, so their data still shows.
--  * Sales Support: optional Task Start Date and Task Complete Date.
-- Run in Supabase > SQL Editor after v2.5.0 (UPDATE_V250.sql). Safe to run
-- twice. Back up first. If an RLS warning appears, choose "Run without RLS".
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v250(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V250.sql (v2.5.0) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- "Other: <name>"
create or replace function wlf_private.other_choice(choices jsonb, a jsonb) returns boolean
language sql immutable set search_path='' as $$
  select jsonb_typeof(a)='string' and exists(
    select 1 from jsonb_array_elements_text(choices) o,
      lateral (select btrim(regexp_replace(btrim(o),':+$','')) as base) b
    where lower(b.base) in ('other','others')
      and left(a#>>'{}',length(b.base)+2)=b.base||': '
      and length(btrim(substr(a#>>'{}',length(b.base)+3))) between 1 and 300)
$$;
revoke all on function wlf_private.other_choice(jsonb,jsonb) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION wlf_private.form_values(form jsonb, vals jsonb, identity_name text, submitted_on date, previous jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare f jsonb; x jsonb; txt text; field_id text; kind text; auto_fill text; choices jsonb; result jsonb='{}';
begin
  if jsonb_typeof(vals) is distinct from 'object' or octet_length(vals::text)>64000 then
    raise exception 'Invalid or oversized submission.';
  end if;
  for f in select value from jsonb_array_elements(form->'fields') loop
    field_id=f->>'id'; kind=f->>'type'; choices=coalesce(f->'options','[]');
    auto_fill=coalesce(f->>'autoFill','');
    if auto_fill='name' and kind in ('text','textarea') then
      x=coalesce(previous->field_id,to_jsonb(split_part(coalesce(identity_name,''),chr(31),1)));
    elsif auto_fill='empid' and kind in ('text','textarea') then
      x=coalesce(previous->field_id,to_jsonb(split_part(coalesce(identity_name,''),chr(31),2)));
    elsif (auto_fill='identity' or (auto_fill='' and wlf_private.field_role(f)='identity'))
        and kind in ('text','textarea') then
      x=coalesce(previous->field_id,to_jsonb(case when position(chr(31) in coalesce(identity_name,''))>0
        then split_part(identity_name,chr(31),1)||case when split_part(identity_name,chr(31),2)<>'' then ' - '||split_part(identity_name,chr(31),2) else '' end
        else identity_name end));
    elsif (auto_fill='today' or (auto_fill='' and field_id='submitted_date')) and kind='date' then
      x=coalesce(previous->field_id,to_jsonb(to_char(submitted_on,'YYYY-MM-DD')));
    elsif kind='multi' or (kind='checkbox' and jsonb_array_length(choices)>0) then
      x=coalesce(vals->field_id,'[]');
      if jsonb_typeof(x)<>'array' or jsonb_array_length(x)>100 then
        raise exception 'Invalid multiple choice: %.', f->>'label';
      end if;
    elsif kind='checkbox' then
      x=coalesce(vals->field_id,'false');
      if jsonb_typeof(x)<>'boolean' then raise exception 'Invalid checkbox: %.', f->>'label'; end if;
    else
      x=coalesce(vals->field_id,'""');
      if jsonb_typeof(x) not in ('string','number') then raise exception 'Invalid field: %.',f->>'label'; end if;
      txt=btrim(x#>>'{}');
      if length(txt)>4000 then raise exception 'Field text too long: %.', f->>'label'; end if;
      if txt<>'' and kind='number' and txt !~ '^[-+]?[0-9]+([.][0-9]+)?$' then
        raise exception 'Enter a number for %.', f->>'label';
      end if;
      if txt<>'' and kind='date' and (txt !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or to_char(txt::date,'YYYY-MM-DD')<>txt) then
        raise exception 'Invalid date: %.', f->>'label';
      end if;
      x=to_jsonb(txt);
    end if;
    if coalesce((f->>'required')::boolean,false) and (x is null or x in ('""','[]','false','null')) then
      raise exception 'Required: %.',f->>'label';
    end if;
    if jsonb_array_length(choices)>0 and exists(
        select 1 from jsonb_array_elements(case when jsonb_typeof(x)='array' then x else jsonb_build_array(x) end) a
        where a<>'""' and not(choices @> jsonb_build_array(a)) and not wlf_private.other_choice(choices,a)) then
      raise exception 'Invalid choice: %.',f->>'label';
    end if;
    result=result||jsonb_build_object(field_id,x);
  end loop;
  return result;
end
$function$;

-- ---------------------------------------------------------------- R&I forms
do $forms$
declare f jsonb; dates jsonb := '[{"id":"start_date","label":"Task Start Date","type":"date","required":false,"options":[]},{"id":"end_date","label":"Task Complete Date","type":"date","required":false,"options":[]}]';
  pos integer;
begin
  -- Team Activity: keep only Task Name
  select schema->'fields' into f from public.wlf_ri_categories where id='wb-team';
  if f is not null and exists(select 1 from jsonb_array_elements(f) x where x->>'id'='project') then
    f := (select jsonb_agg(x order by o) from jsonb_array_elements(f) with ordinality t(x,o) where x->>'id'<>'project');
    perform wlf_private.form_fields(f);
    update public.wlf_ri_categories set schema=jsonb_set(schema,'{fields}',f), revision=revision+1 where id='wb-team';
  end if;
  -- Sales Support: optional start / complete dates after Task Details
  select schema->'fields' into f from public.wlf_ri_categories where id='wb-sales';
  if f is not null and not exists(select 1 from jsonb_array_elements(f) x where x->>'id' in ('start_date','end_date')) then
    select o::integer into pos from jsonb_array_elements(f) with ordinality t(x,o) where x->>'id'='problem' order by o limit 1;
    pos := coalesce(pos, jsonb_array_length(f));
    f := (select jsonb_agg(x order by k) from (
            select x, o::numeric k from jsonb_array_elements(f) with ordinality t(x,o)
            union all select d, pos + o::numeric/10 from jsonb_array_elements(dates) with ordinality u(d,o)) z);
    perform wlf_private.form_fields(f);
    update public.wlf_ri_categories set schema=jsonb_set(schema,'{fields}',f), revision=revision+1 where id='wb-sales';
  end if;
end $forms$;

-- ---------------------------------------------------------------- Troubleshooting Bangla fingerprints
create temp table wlf_tb_src(id text primary key, src jsonb not null) on commit drop;
insert into wlf_tb_src(id,src) values
('mot-er01','{"d":"7f8a26b3","c":"20381021","s":"65047644"}'::jsonb),
('mot-er02','{"d":"de8f3c9d","c":"20381021","s":"65047644"}'::jsonb),
('mot-er03','{"d":"ca00e4fa","c":"40e99640","s":"8a5d123b"}'::jsonb),
('mot-er04','{"d":"637767f5","c":"3f5706d0","s":"32ac977f"}'::jsonb),
('mot-er05','{"d":"414a1638","c":"20381021","s":"65047644"}'::jsonb),
('mot-er06','{"d":"3104ff48","c":"42783908","s":"ba5e27e1"}'::jsonb),
('mot-er07','{"d":"3a35cf24","c":"afa2ec16","s":"442ec4bf"}'::jsonb),
('mot-er08','{"d":"f662c790","c":"e694bcd6","s":"23f91e47"}'::jsonb),
('mot-er09','{"d":"bf7e9b17","c":"94459e51","s":"0481e7fa"}'::jsonb),
('mot-er10','{"d":"b6ca57a1","c":"23d04944","s":"9cbf72d4"}'::jsonb),
('mot-er11','{"d":"2c9d8865","c":"48f6203a","s":"bc205c45"}'::jsonb),
('mot-er12','{"d":"7dd55828","c":"06e50ae5","s":"8feb6226"}'::jsonb),
('mot-er13','{"d":"5748e0ae","c":"772987bb","s":"741638a5"}'::jsonb),
('mot-er14','{"d":"5b2524cf","c":"646a985f","s":"b7df0fe1"}'::jsonb),
('mot-er15','{"d":"5c901e03","c":"0549783e","s":"fa6ca9b1"}'::jsonb),
('mot-er16','{"d":"51ea65ab","c":"e91702f9","s":"fd46f853"}'::jsonb),
('mot-er17','{"d":"ae9ff0a9","c":"9c38aaf7","s":"c1c1d209"}'::jsonb),
('mot-er18','{"d":"3ccd9233","c":"ad264128","s":"5018d71b"}'::jsonb),
('mot-er19','{"d":"35209106","c":"8698aaec","s":"1eaa768b"}'::jsonb),
('mot-er20','{"d":"74e07bd9","c":"a87693c9","s":"be99bb7b"}'::jsonb),
('mot-er21','{"d":"3442fbae","c":"ce0b6874","s":"08079b64"}'::jsonb),
('mot-er22','{"d":"c6b89c2a","c":"a7ac5035","s":"55381a7e"}'::jsonb),
('mot-er23','{"d":"9243b93c","c":"a8f488ae","s":"71c046a9"}'::jsonb),
('mot-er24','{"d":"7efbd38d","c":"5d24981f","s":"e701fde4"}'::jsonb),
('mot-er25','{"d":"5d4e39c4","c":"79800d8a","s":"deb8d7dd"}'::jsonb),
('mot-er26','{"d":"0572e487","c":"4db62c65","s":"a8f06700"}'::jsonb),
('mot-er27','{"d":"abc2aa2e","c":"40f54191","s":"b3a40b5d"}'::jsonb),
('mot-er28','{"d":"9b078bb3","c":"63d850d3","s":"3745f4b9"}'::jsonb),
('mot-er29','{"d":"d64124c3","c":"c251e1f0","s":"89ac0ddd"}'::jsonb),
('mot-er30','{"d":"b44cab79","c":"4557b24f","s":"ddb284ea"}'::jsonb),
('mot-er31','{"d":"d0c6adcb","c":"68149f8c","s":"1cebb4ae"}'::jsonb),
('mot-er32','{"d":"238e3499","c":"daf38713","s":"cd4ab923"}'::jsonb),
('mot-er33','{"d":"c7a1615a","c":"3bf394d0","s":"741638a5"}'::jsonb),
('mot-er34','{"d":"3700eebd","c":"81475400","s":"66a2f941"}'::jsonb),
('mot-er35','{"d":"f093eeca","c":"98891f0c","s":"0e1f36ea"}'::jsonb),
('mot-er36','{"d":"e7f62e5f","c":"78c1c791","s":"741bef80"}'::jsonb),
('mot-er37','{"d":"135f2a65","c":"b47fa952","s":"b7573c30"}'::jsonb),
('mot-er38','{"d":"e73706b6","c":"dc45eae4","s":"9016b681"}'::jsonb),
('mot-er39','{"d":"774ee2e9","c":"7afac6d2","s":"ff106245"}'::jsonb),
('mot-er40','{"d":"44e31b91","c":"c2fdbe0f","s":"4f07a09b"}'::jsonb),
('mot-er41','{"d":"25ceb6e8","c":"9f5bdb28","s":"28d12331"}'::jsonb),
('mot-er42','{"d":"5c785eaa","c":"c11123e8","s":"68a9d33d"}'::jsonb),
('mot-er43','{"d":"011de80d","c":"4786e8a2","s":"b8eda3da"}'::jsonb),
('mot-er44','{"d":"7f0c14d9","c":"39584fca","s":"df7f3c94"}'::jsonb),
('mot-er45','{"d":"338997dd","c":"add88037","s":"48d3bf89"}'::jsonb),
('mot-er47','{"d":"3d25b7d4","c":"db407924","s":"4c984d89"}'::jsonb),
('mot-er48','{"d":"3a51a54d","c":"ef7a48ff","s":"52a22294"}'::jsonb),
('mot-er49','{"d":"80266c70","c":"7696d7f7","s":"945bc2d7"}'::jsonb),
('mot-er50','{"d":"f78aebd9","c":"332f4647","s":"83942372"}'::jsonb),
('mot-er51','{"d":"c11225ea","c":"1470818c","s":"098cb525"}'::jsonb),
('mot-er52','{"d":"ffeb21e9","c":"d4657bf8","s":"bc764e10"}'::jsonb),
('mot-er53','{"d":"93af123f","c":"b3b0eef3","s":"f935aa94"}'::jsonb),
('mot-er54','{"d":"c0ea84eb","c":"eccd2643","s":"e5f3e22d"}'::jsonb),
('mot-er55','{"d":"ac972850","c":"9e37451c","s":"d5932b64"}'::jsonb),
('mot-er56','{"d":"597ee74d","c":"7c908cdb","s":"2e3aca05"}'::jsonb),
('mot-er57','{"d":"80562ace","c":"5e4a1212","s":"ceedd518"}'::jsonb),
('mot-er58','{"d":"948f435f","c":"d2427089","s":"add56e4e"}'::jsonb),
('mot-er59','{"d":"d68cae7e","c":"471b1ae8","s":"1b900f7a"}'::jsonb),
('mot-er60','{"d":"0c343cbb","c":"ca5e15ce","s":"eede6f7f"}'::jsonb),
('mot-er61','{"d":"d40e9556","c":"d37c473f","s":"65047644"}'::jsonb),
('mot-er62','{"d":"00fa1c52","c":"d37c473f","s":"65047644"}'::jsonb),
('mot-er63','{"d":"6cb9655d","c":"d37c473f","s":"65047644"}'::jsonb),
('mot-er65','{"d":"41efd91e","c":"9fe209af","s":"bbc74d77"}'::jsonb),
('mot-er66','{"d":"2dc9472e","c":"7054bfc7","s":"1373018a"}'::jsonb),
('mot-er71','{"d":"718ff848","c":"b4b5b28f","s":"5ddcd660"}'::jsonb),
('mot-er72','{"d":"1865268f","c":"72390b1c","s":"03acd96a"}'::jsonb),
('mot-er73','{"d":"19e2fd49","c":"69370494","s":"d514c3e6"}'::jsonb),
('mot-er74','{"d":"62defd09","c":"6d436a46","s":"54159065"}'::jsonb),
('mot-er75','{"d":"e55262e4","c":"e7d35d17","s":"6942c7e4"}'::jsonb),
('mot-er76','{"d":"e72f0610","c":"ae45f4b1","s":"83c088c6"}'::jsonb),
('mot-er79','{"d":"9e59fe61","c":"0a5dfafa","s":"51a39c63"}'::jsonb),
('mot-er80','{"d":"cd14693f","c":"e4875c23","s":"51a39c63"}'::jsonb),
('mot-er81','{"d":"d33cccd6","c":"2d874a27","s":"77fc0f79"}'::jsonb),
('mot-er82','{"d":"6a1fb549","c":"999a95a0","s":"b1bc06d3"}'::jsonb),
('mot-er83','{"d":"1db13f43","c":"b665aae1","s":"4cedd1c4"}'::jsonb),
('mot-er84','{"d":"44075864","c":"c0e7ab2e","s":"4cedd1c4"}'::jsonb),
('mot-er85','{"d":"4bfd5818","c":"07808772","s":"7aa5984f"}'::jsonb),
('mot-er86','{"d":"f1244e5a","c":"7ea66171","s":"881e9d51"}'::jsonb),
('mot-er87','{"d":"96854620","c":"cda1812f","s":"5ec61292"}'::jsonb),
('mot-er89','{"d":"5df65dd9","c":"c9b949a3","s":"f4c1d357"}'::jsonb),
('mot-er90','{"d":"064c909f","c":"b759ad41","s":"056cef45"}'::jsonb),
('mot-er91','{"d":"a640d28f","c":"dfd36252","s":"15700865"}'::jsonb),
('mot-er92','{"d":"eebb0781","c":"eab42a11","s":"2578447d"}'::jsonb),
('mot-er93','{"d":"ee9cd766","c":"5319f737","s":"3a093aa6"}'::jsonb),
('mot-er94','{"d":"2ea3d790","c":"a7228cbc","s":"ae35558a"}'::jsonb),
('mot-er95','{"d":"8cb65e08","c":"0dd267e0","s":"9324e566"}'::jsonb),
('mot-er96','{"d":"4189cb45","c":"b03ec682","s":"e9ecc3be"}'::jsonb),
('mot-er97','{"d":"c82333bb","c":"667d9d90","s":"9e40938a"}'::jsonb),
('mot-er98','{"d":"e55c2e29","c":"45ed505b","s":"53ea9ed2"}'::jsonb),
('mot-er99','{"d":"2fc2aa19","c":"98ad248a","s":"7736a9e7"}'::jsonb),
('mot-er100','{"d":"43934bcf","c":"96c1bde8","s":"6638971d"}'::jsonb),
('mot-er101','{"d":"b3509b32","c":"e91e10dd","s":"01ec57a4"}'::jsonb),
('mot-er102','{"d":"43b57793","c":"0a332bde","s":"21d0a4e9"}'::jsonb),
('mot-er104','{"d":"33058302","c":"1fd79ecf","s":"b6d207f1"}'::jsonb),
('mot-er108','{"d":"eec73b48","c":"a78abc71","s":"5e06f70b"}'::jsonb),
('mot-er110','{"d":"700b79bb","c":"01598723","s":"a41b321c"}'::jsonb),
('mot-er111','{"d":"4b64f105","c":"26358b43","s":"a37f0778"}'::jsonb),
('mot-er112','{"d":"54d1769a","c":"bfb22f72","s":"0b14aa54"}'::jsonb),
('mot-er113','{"d":"f0b3c4ff","c":"efaf64fe","s":"605632be"}'::jsonb),
('mot-er114','{"d":"73fba31c","c":"03ed4e8b","s":"48837acb"}'::jsonb),
('nice-err02','{"d":"0beb4833","s":"c3601a2a"}'::jsonb),
('nice-err03','{"d":"a2a1221e","s":"c12e0b2d"}'::jsonb),
('nice-err04','{"d":"a57076ca","s":"1b770360"}'::jsonb),
('nice-err05','{"d":"669340a2","s":"b4269c7c"}'::jsonb),
('nice-err06','{"d":"40d2b9db","s":"5372b28a"}'::jsonb),
('nice-err07','{"d":"2bec4a8f","s":"ca276087"}'::jsonb),
('nice-err08','{"d":"01cf1904","s":"e95e8c03"}'::jsonb),
('nice-err09','{"d":"78278b2d","s":"bc00ab46"}'::jsonb),
('nice-err10','{"d":"d4d84f3d","s":"f2f1f3f9"}'::jsonb),
('nice-err11','{"d":"44657ab6","s":"4c45d746"}'::jsonb),
('nice-err12','{"d":"dd26fed5","s":"46a237d4"}'::jsonb),
('nice-err13','{"d":"513c6c53","s":"19869089"}'::jsonb),
('nice-err14','{"d":"7f91ef4d","s":"67ff0404"}'::jsonb),
('nice-err15','{"d":"7480148e","sub":{"1":"e8bf7bb9","2":"70fe074b"}}'::jsonb),
('nice-err16','{"d":"c87aa2eb","sub":{"1":"62cfb042","2":"d7123e98","3":"208d39ca"}}'::jsonb),
('nice-err17','{"d":"ee7983a2","sub":{"1":"aa6d8b2b","2":"71b8c311","3":"ecdfa5ef"}}'::jsonb),
('nice-err18','{"d":"bee3552d","s":"abcc43dd"}'::jsonb),
('nice-err19','{"d":"c5358949","sub":{"1":"dfc5a6a6","5":"ebdca22f","8":"dacd851c","9":"07c5501d","12":"3e244003"}}'::jsonb),
('nice-err20','{"d":"8a2ecc7a","sub":{"1":"083379db","4":"6447d762","5":"76b8f61f","7":"d4399e59","14":"85432236","2":"e8988c4d","8":"e8988c4d","3":"cebb61bc","15":"cebb61bc","9":"cf0305c9","12":"5ff79c6a","13":"fe98860f","19":"fac64bb3","55":"4657d3d1"}}'::jsonb),
('nice-err21','{"d":"8e60f15f","sub":{"2":"1b3d1bc8","3":"9c95885e"}}'::jsonb),
('nice-err22','{"d":"161d70ab","sub":{"101":"8683fc3f","102":"fb003a0f","103":"d6ee5b22"}}'::jsonb),
('nice-err23','{"d":"e6aaa214","sub":{"1":"6260f917","2":"6260f917","3":"6260f917","4":"e98a4153"}}'::jsonb),
('nice-err24','{"d":"ae1bbd64","sub":{"101":"69caaf98"}}'::jsonb),
('nice-err25','{"d":"0c81d2f0","sub":{"101":"7bd4202d","102":"7bd4202d","103":"7bd4202d"}}'::jsonb),
('nice-err26','{"d":"8c5f75a2","sub":{"101":"25a407f7"}}'::jsonb),
('nice-err27','{"d":"d9a8062d","s":"3722cad9"}'::jsonb),
('nice-err28','{"d":"cac34e42","s":"df7fe43c"}'::jsonb),
('nice-err29','{"d":"6756566d","sub":{"101":"029620a9","102":"27345b53"}}'::jsonb),
('nice-err30','{"d":"30c58568","sub":{"101":"1d9d92ff","102":"1d9d92ff"}}'::jsonb),
('nice-err31','{"d":"30fe4fc4","s":"aa467523"}'::jsonb),
('nice-err32','{"d":"80405e3a","s":"36de72fc"}'::jsonb),
('nice-err33','{"d":"f68fd71a","sub":{"101":"a473450d","102":"5fb296c3","103":"47553de6","104":"32030bea","105":"32030bea","106":"7f5557fb"}}'::jsonb),
('nice-err34','{"d":"12dc5455","s":"d035f6de"}'::jsonb),
('nice-err35','{"d":"3adb8302","sub":{"101":"de369df5","102":"ae0e909d","103":"fb0a9727","104":"aeb5b497","113":"aeb5b497","114":"aeb5b497","105":"e9b71cff","106":"3392a39c","107":"3392a39c","109":"3392a39c","108":"6a46efe7","110":"6a46efe7","111":"dfa4cc6e","115":"dfa4cc6e","112":"7eb5b89f"}}'::jsonb),
('nice-err36','{"d":"55ad7c54","sub":{"101":"73e5a5ed","102":"da673369","104":"b0fb75bd","105":"4323635c","103":"5be31f0a"}}'::jsonb),
('nice-err37','{"d":"55ad7c54","sub":{"101":"3ec18aea","102":"9eea5d39","103":"068e547c","106":"0f67c177","105":"4bf75a1d","104":"db04ce70","107":"a2bb1d56","108":"fd904469","109":"c7673cc8"}}'::jsonb),
('nice-err38','{"d":"04554c17","sub":{"101":"87a0c051","102":"9b997b6b","103":"0747db5c","104":"dfe409eb","105":"35fd8277","106":"6e2f3ee1","107":"75d24593"}}'::jsonb),
('nice-err39','{"d":"fb4bc7f4","sub":{"101":"a215d632"}}'::jsonb),
('nice-err40','{"d":"e1073e4d","s":"3722cad9"}'::jsonb),
('nice-err41','{"d":"523b6caf","sub":{"101":"d2d1d314"}}'::jsonb),
('nice-err42','{"d":"6333ab3f","sub":{"101":"b8c89e09","102":"b8c89e09"}}'::jsonb),
('nice-err43','{"d":"9a62a32b","sub":{"101":"1f653169"}}'::jsonb),
('nice-err44','{"d":"50eaf994","sub":{"101":"4753a7d3"}}'::jsonb),
('nice-err45','{"d":"a8093b13","sub":{"101":"de5752db","102":"f4e504a0","103":"211eb7b7","106":"3354aaa9"}}'::jsonb),
('nice-err46','{"d":"7eb80ac7","sub":{"101":"9657a2c1","102":"0434b691"}}'::jsonb),
('nice-err47','{"d":"af22933c","sub":{"101":"b14aee30","102":"ccea848f","106":"09a5c7d0","103":"89dcfa9a"}}'::jsonb),
('nice-err48','{"d":"df0dc577","sub":{"101":"27ffa2c6"}}'::jsonb),
('nice-err49','{"d":"60158d75","sub":{"101":"121d6f92"}}'::jsonb),
('nice-err50','{"d":"e3515213","sub":{"101":"6bc9274e","102":"faad1a8f"}}'::jsonb),
('nice-err51','{"d":"fbc17457","sub":{"101":"ea25ddbb"}}'::jsonb),
('nice-err52','{"d":"7a3a5acc","sub":{"101":"b032f564"}}'::jsonb),
('nice-err53','{"d":"b39d2d7e","sub":{"101":"b3ecae9d","102":"0b17457e","105":"aef680e8","106":"9d3facab","104":"26625cfd","107":"059928be"}}'::jsonb),
('nice-err54','{"d":"e40247da","sub":{"102":"cfaa3585"}}'::jsonb),
('nice-err55','{"d":"f21cf516","sub":{"101":"832ef25f"}}'::jsonb),
('nice-err56','{"d":"3e19bfb2","sub":{"101":"16f18d10","102":"b82acc82","103":"9dc6241c","104":"d74e4c07"}}'::jsonb),
('nice-err57','{"d":"24d482cf","sub":{"101":"588f4373","102":"588f4373","103":"1a160da7"}}'::jsonb),
('nice-err58','{"d":"b763cc14","sub":{"101":"7628ccc1","102":"c09d212d"}}'::jsonb),
('nice-err59','{"d":"e1073e4d","s":"3722cad9"}'::jsonb),
('nice-err60','{"d":"e1073e4d","s":"3722cad9"}'::jsonb),
('nice-err61','{"d":"e1073e4d","s":"3722cad9"}'::jsonb),
('nice-err62','{"d":"82904add","sub":{"101":"525755fa"}}'::jsonb),
('nice-err63','{"d":"b1aa6552","s":"6fe7b3cc"}'::jsonb),
('nice-err64','{"d":"7685cf80","sub":{"101":"50f39e37"}}'::jsonb),
('nice-err65','{"d":"bb8e2d21","s":"8f00bbed"}'::jsonb),
('nice-err66','{"d":"8ee02655","s":"cc7dfa5a"}'::jsonb),
('nice-err74','{"d":"d9d1ad37","sub":{"1":"3636864b"}}'::jsonb);

update public.wlf_troubleshooting t
   set content=jsonb_set(jsonb_set(t.content,'{bn,src}',s.src),'{revision}',to_jsonb(t.revision+1)),
       revision=t.revision+1
  from wlf_tb_src s
 where t.id=s.id and t.content ? 'bn' and t.content #> '{bn,src}' is null;

-- ---------------------------------------------------------------- RPC layer (build number)
do $layer$ begin
  if to_regprocedure('wlf_private.rpc_before_v251(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v251;
  end if;
end $layer$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  result := wlf_private.rpc_before_v251(a,args);
  if a in ('getSession','getAppContext') then
    result := result||jsonb_build_object('build','2.5.1','otherChoices',true,'troubleshootingBanglaEdit',true);
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v251(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;

-- ---------------------------------------------------------------- check
select
  wlf_private.other_choice('["A","Other:"]','"Other: Hall button"') and not wlf_private.other_choice('["A","Other:"]','"Other: "') as other_name_ready,
  not exists(select 1 from public.wlf_ri_categories c, jsonb_array_elements(c.schema->'fields') x where c.id='wb-team' and x->>'id'='project') as team_task_name_only,
  (select count(*) from public.wlf_ri_categories c, jsonb_array_elements(c.schema->'fields') x where c.id='wb-sales' and x->>'id' in ('start_date','end_date'))=2 as sales_dates_ready,
  (select count(*) from public.wlf_troubleshooting where content ? 'bn' and content #> '{bn,src}' is null)=0 as bangla_tracking_ready,
  to_regprocedure('wlf_private.rpc_before_v251(text,jsonb)') is not null as v251_ready;


-- ==================== UPDATE_V252.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.5.2
--  * Technical Support forms (Commissioning, After Sales, Production, QC,
--    Factory Maintenance): new Problem Category list (36) and a Problem
--    Sub-Category that opens for drive/door errors and AVR. Super Admin can
--    edit the sub-category lists in Manage form fields. Installation unchanged.
--  * Damage Demand: Receive access per team (Commissioning, After Sales,
--    Installation, Factory Maintenance). Holders of the old single Receive
--    option get all four.
--  * My Profile: requests forwarded to you that you have not received yet.
--  * Request access: Name, Employee ID and Section are required.
-- Run in Supabase > SQL Editor after v2.5.1 (UPDATE_V251.sql). Safe to run
-- twice. Back up first. If an RLS warning appears, choose "Run without RLS".
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v251(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V251.sql (v2.5.1) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- form rules (sub-category)
CREATE OR REPLACE FUNCTION wlf_private.form_fields(fields jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare field jsonb; field_id text; label text; kind text; auto_fill text; choices jsonb; result jsonb='[]';
  parent jsonb; dep text; omap jsonb; k text; lst jsonb;
begin
  if jsonb_typeof(fields) is distinct from 'array' or jsonb_array_length(fields)>60
      or octet_length(fields::text)>60000 then
    raise exception 'A form can contain up to 60 fields and 60 KB of settings.';
  end if;
  for field in select value from jsonb_array_elements(fields) loop
    field_id=field->>'id'; label=btrim(field->>'label'); kind=field->>'type';
    auto_fill=coalesce(field->>'autoFill','');
    choices=coalesce(field->'options','[]');
    if coalesce(field_id,'') !~ '^[-a-zA-Z0-9_]{2,100}$'
        or result @> jsonb_build_array(jsonb_build_object('id',field_id))
        or coalesce(length(label),0) not between 1 and 180
        or coalesce(kind,'') not in ('text','textarea','date','number','select','multi','radio','checkbox')
        or auto_fill not in ('','today','identity','name','empid','none')
        or jsonb_typeof(choices)<>'array' or jsonb_array_length(choices)>100 then
      raise exception 'Check field names, types and unique IDs.';
    end if;
    if exists(select 1 from jsonb_array_elements(choices) c
        where jsonb_typeof(c)<>'string' or length(btrim(c#>>'{}')) not between 1 and 300)
        or (select count(distinct btrim(value)) from jsonb_array_elements_text(choices))<>jsonb_array_length(choices)
        or (kind in ('select','multi','radio') and jsonb_array_length(choices)=0 and coalesce(field->>'dependsOn','')='') then
      raise exception 'Check the options for %.', label;
    end if;
    if kind not in ('select','multi','radio','checkbox') then choices='[]'; end if;
    if (auto_fill in ('identity','name','empid') and kind not in ('text','textarea')) or (auto_fill='today' and kind<>'date') then
      auto_fill='none';
    end if;
    -- v2.5.2: a sub-category list that depends on an earlier select field (dependsOn + optionMap)
    dep=nullif(btrim(coalesce(field->>'dependsOn','')),'');
    omap=null;
    if dep is not null then
      select f into parent from jsonb_array_elements(result) f where f->>'id'=dep;
      if parent is null or parent->>'type' not in ('select','radio') or kind<>'select' then
        raise exception 'Sub-category list for % must follow a single-choice field.', label;
      end if;
      omap=coalesce(field->'optionMap','{}');
      if jsonb_typeof(omap)<>'object' then raise exception 'Check the sub-category lists for %.', label; end if;
      for k,lst in select * from jsonb_each(omap) loop
        if not (parent->'options' @> jsonb_build_array(k)) then
          raise exception 'Sub-category list "%" does not match any % option. Rename or remove it.', k, parent->>'label';
        end if;
        if jsonb_typeof(lst)<>'array' or jsonb_array_length(lst)>400
           or exists(select 1 from jsonb_array_elements(lst) c where jsonb_typeof(c)<>'string' or length(btrim(c#>>'{}')) not between 1 and 300)
           or (select count(distinct btrim(value)) from jsonb_array_elements_text(lst))<>jsonb_array_length(lst) then
          raise exception 'Check the sub-category list for "%" (1-400 different lines).', k;
        end if;
      end loop;
      omap=(select coalesce(jsonb_object_agg(key,value),'{}') from jsonb_each(omap) where jsonb_array_length(value)>0);
      choices='[]'; auto_fill='';
    end if;
    result=result||jsonb_build_array(jsonb_build_object('id',field_id,'label',label,'type',kind,
      'help',left(coalesce(field->>'help',''),2000),'required',case when dep is null then coalesce((field->>'required')::boolean,false) else false end,
      'autoFill',auto_fill,'options',choices)
      ||case when dep is null then '{}'::jsonb else jsonb_build_object('dependsOn',dep,'optionMap',omap) end);
  end loop;
  return result;
end
$function$;

CREATE OR REPLACE FUNCTION wlf_private.form_values(form jsonb, vals jsonb, identity_name text, submitted_on date, previous jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare f jsonb; x jsonb; txt text; field_id text; kind text; auto_fill text; choices jsonb; result jsonb='{}'; allowed jsonb;
begin
  if jsonb_typeof(vals) is distinct from 'object' or octet_length(vals::text)>64000 then
    raise exception 'Invalid or oversized submission.';
  end if;
  for f in select value from jsonb_array_elements(form->'fields') loop
    field_id=f->>'id'; kind=f->>'type'; choices=coalesce(f->'options','[]');
    auto_fill=coalesce(f->>'autoFill','');
    if coalesce(f->>'dependsOn','')<>'' then
      allowed=f->'optionMap'->(result->>(f->>'dependsOn'));
      x=coalesce(vals->field_id,'""');
      if jsonb_typeof(x) not in ('string','number') then raise exception 'Invalid field: %.',f->>'label'; end if;
      txt=btrim(x#>>'{}');
      if jsonb_typeof(allowed)='array' and jsonb_array_length(allowed)>0 then
        if txt='' then raise exception 'Required: %.',f->>'label'; end if;
        if not (allowed @> jsonb_build_array(txt)) then raise exception 'Invalid choice: %.',f->>'label'; end if;
        result=result||jsonb_build_object(field_id,txt);
      else
        result=result||jsonb_build_object(field_id,'');
      end if;
      continue;
    end if;
    if auto_fill='name' and kind in ('text','textarea') then
      x=coalesce(previous->field_id,to_jsonb(split_part(coalesce(identity_name,''),chr(31),1)));
    elsif auto_fill='empid' and kind in ('text','textarea') then
      x=coalesce(previous->field_id,to_jsonb(split_part(coalesce(identity_name,''),chr(31),2)));
    elsif (auto_fill='identity' or (auto_fill='' and wlf_private.field_role(f)='identity'))
        and kind in ('text','textarea') then
      x=coalesce(previous->field_id,to_jsonb(case when position(chr(31) in coalesce(identity_name,''))>0
        then split_part(identity_name,chr(31),1)||case when split_part(identity_name,chr(31),2)<>'' then ' - '||split_part(identity_name,chr(31),2) else '' end
        else identity_name end));
    elsif (auto_fill='today' or (auto_fill='' and field_id='submitted_date')) and kind='date' then
      x=coalesce(previous->field_id,to_jsonb(to_char(submitted_on,'YYYY-MM-DD')));
    elsif kind='multi' or (kind='checkbox' and jsonb_array_length(choices)>0) then
      x=coalesce(vals->field_id,'[]');
      if jsonb_typeof(x)<>'array' or jsonb_array_length(x)>100 then
        raise exception 'Invalid multiple choice: %.', f->>'label';
      end if;
    elsif kind='checkbox' then
      x=coalesce(vals->field_id,'false');
      if jsonb_typeof(x)<>'boolean' then raise exception 'Invalid checkbox: %.', f->>'label'; end if;
    else
      x=coalesce(vals->field_id,'""');
      if jsonb_typeof(x) not in ('string','number') then raise exception 'Invalid field: %.',f->>'label'; end if;
      txt=btrim(x#>>'{}');
      if length(txt)>4000 then raise exception 'Field text too long: %.', f->>'label'; end if;
      if txt<>'' and kind='number' and txt !~ '^[-+]?[0-9]+([.][0-9]+)?$' then
        raise exception 'Enter a number for %.', f->>'label';
      end if;
      if txt<>'' and kind='date' and (txt !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or to_char(txt::date,'YYYY-MM-DD')<>txt) then
        raise exception 'Invalid date: %.', f->>'label';
      end if;
      x=to_jsonb(txt);
    end if;
    if coalesce((f->>'required')::boolean,false) and (x is null or x in ('""','[]','false','null')) then
      raise exception 'Required: %.',f->>'label';
    end if;
    if jsonb_array_length(choices)>0 and exists(
        select 1 from jsonb_array_elements(case when jsonb_typeof(x)='array' then x else jsonb_build_array(x) end) a
        where a<>'""' and not(choices @> jsonb_build_array(a)) and not wlf_private.other_choice(choices,a)) then
      raise exception 'Invalid choice: %.',f->>'label';
    end if;
    result=result||jsonb_build_object(field_id,x);
  end loop;
  return result;
end
$function$;

-- ---------------------------------------------------------------- support forms
do $forms$
declare
  cats jsonb := '["MOT drive Error", "NICE3000+ drive error", "NICE900 door drive error", "NBSL-G220 door drive error", "AVR related issue", "MOT parameters issue", "NICE3000+ parameters issue", "UPS related problem", "ARD related problem", "Cartop board related problem", "CPC/Call card related problem", "COP display issue", "MOT compatible COP display customization", "NICE3000+ compatible COP display customization", "MOT compatible LOP issue", "NICE3000+ compatible LOP issue", "MOT compatible transom display issue", "NICE3000+ compatible transom display issue", "Traction machine related problem", "Encoder problem", "Vibration", "Rollback/jarking", "Bumping", "Braking resistor related problem", "Intercom set issue", "Light issue", "MOT Transformer issue", "NICE3000+ transformer issue", "Limit Switch", "Centra load cell issue", "Micro switch issue", "Proximity sensor issue", "Battery issue", "Cross flow fan issue", "Possible hardware issue", "Others"]';
  sub jsonb := '{"id": "problem_sub", "label": "Problem Sub-Category", "type": "select", "required": false, "autoFill": "", "options": [], "help": "Opens a list for the first five problem categories (drive and door errors, AVR).", "dependsOn": "problem_category", "optionMap": {"MOT drive Error": ["Er01", "Er02", "Er03", "Er04", "Er05", "Er06", "Er07", "Er08", "Er09", "Er10", "Er11", "Er12", "Er13", "Er14", "Er15", "Er16", "Er17", "Er18", "Er19", "Er20", "Er21", "Er22", "Er23", "Er24", "Er25", "Er26", "Er27", "Er28", "Er29", "Er30", "Er31", "Er32", "Er33", "Er34", "Er35", "Er36", "Er37", "Er38", "Er39", "Er40", "Er41", "Er42", "Er43", "Er44", "Er45", "Er47", "Er48", "Er49", "Er50", "Er51", "Er52", "Er53", "Er54", "Er55", "Er56", "Er57", "Er58", "Er59", "Er60", "Er61", "Er62", "Er63", "Er65", "Er66", "Er71", "Er72", "Er73", "Er74", "Er75", "Er76", "Er79", "Er80", "Er81", "Er82", "Er83", "Er84", "Er85", "Er86", "Er87", "Er89", "Er90", "Er91", "Er92", "Er93", "Er94", "Er95", "Er96", "Er97", "Er98", "Er99", "Er100", "Er101", "Er102", "Er104", "Er108", "Er110", "Er111", "Er112", "Er113", "Er114"], "NICE3000+ drive error": ["Err02", "Err03", "Err04", "Err05", "Err06", "Err07", "Err08", "Err09", "Err10", "Err11", "Err12", "Err13", "Err14", "Err15 · Sub 1", "Err15 · Sub 2", "Err16 · Sub 1", "Err16 · Sub 2", "Err16 · Sub 3", "Err17 · Sub 1", "Err17 · Sub 2", "Err17 · Sub 3", "Err18", "Err19 · Sub 1", "Err19 · Sub 5", "Err19 · Sub 8", "Err19 · Sub 9", "Err19 · Sub 12", "Err20 · Sub 1", "Err20 · Sub 2", "Err20 · Sub 3", "Err20 · Sub 4", "Err20 · Sub 5", "Err20 · Sub 7", "Err20 · Sub 8", "Err20 · Sub 9", "Err20 · Sub 12", "Err20 · Sub 13", "Err20 · Sub 14", "Err20 · Sub 15", "Err20 · Sub 19", "Err20 · Sub 55", "Err21 · Sub 2", "Err21 · Sub 3", "Err22 · Sub 101", "Err22 · Sub 102", "Err22 · Sub 103", "Err23 · Sub 1", "Err23 · Sub 2", "Err23 · Sub 3", "Err23 · Sub 4", "Err24 · Sub 101", "Err25 · Sub 101", "Err25 · Sub 102", "Err25 · Sub 103", "Err26 · Sub 101", "Err27", "Err28", "Err29 · Sub 101", "Err29 · Sub 102", "Err30 · Sub 101", "Err30 · Sub 102", "Err31", "Err32", "Err33 · Sub 101", "Err33 · Sub 102", "Err33 · Sub 103", "Err33 · Sub 104", "Err33 · Sub 105", "Err33 · Sub 106", "Err34", "Err35 · Sub 101", "Err35 · Sub 102", "Err35 · Sub 103", "Err35 · Sub 104", "Err35 · Sub 105", "Err35 · Sub 106", "Err35 · Sub 107", "Err35 · Sub 108", "Err35 · Sub 109", "Err35 · Sub 110", "Err35 · Sub 111", "Err35 · Sub 112", "Err35 · Sub 113", "Err35 · Sub 114", "Err35 · Sub 115", "Err36 · Sub 101", "Err36 · Sub 102", "Err36 · Sub 103", "Err36 · Sub 104", "Err36 · Sub 105", "Err37 · Sub 101", "Err37 · Sub 102", "Err37 · Sub 103", "Err37 · Sub 104", "Err37 · Sub 105", "Err37 · Sub 106", "Err37 · Sub 107", "Err37 · Sub 108", "Err37 · Sub 109", "Err38 · Sub 101", "Err38 · Sub 102", "Err38 · Sub 103", "Err38 · Sub 104", "Err38 · Sub 105", "Err38 · Sub 106", "Err38 · Sub 107", "Err39 · Sub 101", "Err40", "Err41 · Sub 101", "Err42 · Sub 101", "Err42 · Sub 102", "Err43 · Sub 101", "Err44 · Sub 101", "Err45 · Sub 101", "Err45 · Sub 102", "Err45 · Sub 103", "Err45 · Sub 106", "Err46 · Sub 101", "Err46 · Sub 102", "Err47 · Sub 101", "Err47 · Sub 102", "Err47 · Sub 103", "Err47 · Sub 106", "Err48 · Sub 101", "Err49 · Sub 101", "Err50 · Sub 101", "Err50 · Sub 102", "Err51 · Sub 101", "Err52 · Sub 101", "Err53 · Sub 101", "Err53 · Sub 102", "Err53 · Sub 104", "Err53 · Sub 105", "Err53 · Sub 106", "Err53 · Sub 107", "Err54 · Sub 102", "Err55 · Sub 101", "Err56 · Sub 101", "Err56 · Sub 102", "Err56 · Sub 103", "Err56 · Sub 104", "Err57 · Sub 101", "Err57 · Sub 102", "Err57 · Sub 103", "Err58 · Sub 101", "Err58 · Sub 102", "Err59", "Err60", "Err61", "Err62 · Sub 101", "Err63", "Err64 · Sub 101", "Err65", "Err66", "Err74 · Sub 1", "Err94 · Sub 103", "Err94 · Sub 104"], "NICE900 door drive error": ["Er02", "Er03", "Er04", "Er05", "Er06", "Er07", "Er09", "Er10", "Er11", "Er13", "Er14", "Er16", "Er18", "Er19", "Er20", "Er26", "Er27", "Er28", "Er30", "Er31", "Er32", "Er33"], "NBSL-G220 door drive error": ["E01.0", "E02.0", "E02.1", "E02.2", "E03.0", "E04.0", "E04.1", "E04.2", "E05.0", "E06.0", "E07.0", "E08.0", "E09.0", "E10.0", "E11.0", "E12.0", "E13.0", "E14.0", "E15.0", "E16.0", "E17.0", "E18.0", "E19.0", "E19.1", "E20.0", "E21.0"], "AVR related issue": ["15 KVA", "20 KVA", "30 KVA", "40 KVA", "60 KVA", "80 KVA", "100 KVA", "120 KVA"]}}';
  t text; f jsonb; nf jsonb; pos integer;
begin
  foreach t in array array['commissioning','aftersales','production','qc','maintenance'] loop
    select schema->'fields' into f from public.wlf_forms where category=t;
    if f is null or not exists(select 1 from jsonb_array_elements(f) x where x->>'id'='problem_category') then continue; end if;
    -- already done (and maybe edited by Super Admin since): leave it alone
    if exists(select 1 from jsonb_array_elements(f) x where x->>'id'='problem_sub') then continue; end if;
    select o::integer into pos from jsonb_array_elements(f) with ordinality z(x,o) where x->>'id'='problem_category';
    nf := (select jsonb_agg(y order by k) from (
            select case when x->>'id'='problem_category' then jsonb_set(x,'{options}',cats) else x end y, o::numeric k
              from jsonb_array_elements(f) with ordinality z(x,o)
            union all select sub, pos+0.5) w);
    nf := wlf_private.form_fields(nf);
    update public.wlf_forms set schema=jsonb_set(schema,'{fields}',nf), revision=revision+1 where category=t;
  end loop;
end $forms$;

-- ---------------------------------------------------------------- Damage Demand receive per team
do $cat$ begin
  if to_regprocedure('wlf_private.catalog_before_v252()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v252;
  end if;
end $cat$;
create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(e order by o, s),'[]') from (
    select e, o, 0 s from jsonb_array_elements(wlf_private.catalog_before_v252()) with ordinality x(e,o) where e->>'key'<>'damage:receive'
    union all
    select jsonb_build_object('key','damage:receive:'||t.k,'label','Receive demands · '||t.n,'group',coalesce(e->>'group','Damage Demand')), o, t.s
      from jsonb_array_elements(wlf_private.catalog_before_v252()) with ordinality x(e,o),
           (values ('commissioning','Commissioning',1),('aftersales','After Sales',2),('installation','Installation',3),('maintenance','Factory Maintenance',4)) t(k,n,s)
     where e->>'key'='damage:receive') z
$$;
update public.wlf_profiles set
  permissions=array(select distinct k from unnest(array_remove(permissions,'damage:receive')
    ||array['damage:receive:commissioning','damage:receive:aftersales','damage:receive:installation','damage:receive:maintenance']) k order by k),
  access_revision=access_revision+1
 where 'damage:receive'=any(permissions) and auth_user_id is not null;

-- ---------------------------------------------------------------- Request access: required fields
create or replace function wlf_private.new_user() returns trigger
language plpgsql security definer set search_path='' as $$
declare
  meta jsonb := coalesce(new.raw_user_meta_data,'{}'::jsonb);
  sec text := nullif(btrim(coalesce(meta->>'section','')),'');
  emp text := nullif(btrim(coalesce(meta->>'employeeId','')),'');
  nm text := nullif(btrim(coalesce(meta->>'name','')),'');
begin
  -- v2.5.2: a request from the app's Request access form must carry Name, ID and Section.
  -- (Accounts added by an administrator in the Supabase dashboard have no such form data.)
  if meta ? 'employeeId' or meta ? 'section' then
    if nm is null or emp is null or sec is null then
      raise exception 'Fill in Name, Employee ID and Section.';
    end if;
    if emp !~ '^[A-Za-z0-9][A-Za-z0-9 ./_-]{0,29}$' then raise exception 'Enter a valid Employee ID (letters or digits, up to 30).'; end if;
    if not (sec = any(wlf_private.sections())) then raise exception 'Choose a section from the list.'; end if;
  end if;
  if sec is not null and not (sec = any(wlf_private.sections())) then sec := null; end if;
  if emp is not null and emp !~ '^[A-Za-z0-9][A-Za-z0-9 ./_-]{0,29}$' then emp := null; end if;
  insert into public.wlf_profiles(id,auth_user_id,email,name,employee_id,section,role) values(
    new.id,new.id,lower(new.email),
    left(coalesce(nm,split_part(new.email,'@',1)),120),
    emp, sec, wlf_private.role_for(sec));
  return new;
end
$$;

-- ---------------------------------------------------------------- RPC layer
do $layer$ begin
  if to_regprocedure('wlf_private.rpc_before_v252(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v252;
  end if;
end $layer$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}');
  u public.wlf_profiles;
  d wlf_private.damage_demands;
  result jsonb;
begin
  u := wlf_private.me();
  if u.id is null or u.status is distinct from 'Approved' then
    raise exception 'SESSION_EXPIRED: Account is pending approval or inactive';
  end if;

  if a='getMyForwarded' then
    return coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'reference',r.reference,'category',r.category,
        'project',coalesce(r.values->>'project',''),'lift',coalesce(r.values->>'lift',''),
        'forwardedBy',coalesce(wlf_private.person_label(fh.actor),''),'comment',coalesce(fh.comment,''),
        'forwardedAt',coalesce(fh.at,r.updated_at)) order by coalesce(fh.at,r.updated_at) desc)
      from public.wlf_requests r
      left join lateral (select h.actor,h.comment,h.at from public.wlf_history h
                          where h.request_id=r.id and h.action='forward' order by h.at desc, h.id desc limit 1) fh on true
      where r.assigned_to=u.id and r.status='Forwarded' and r.deleted_at is null),'[]'::jsonb);

  elsif a='receiveDamageDemand' then
    -- v2.5.2: receive only for the teams this user may receive for
    select * into d from wlf_private.damage_demands where request_id=nullif(p->>'id','')::uuid;
    if not found then raise exception 'Damage demand not found.'; end if;
    if not (u.role='Super Admin' or ('damage:demand'=any(u.permissions) and ('damage:receive:'||d.category)=any(u.permissions))) then
      raise exception 'You do not have Receive access for this team''s demands.';
    end if;
    update wlf_private.damage_demands set received_at=now(),received_by=u.id,received_name=u.name
      where request_id=d.request_id and received_at is null returning * into d;
    if not found then
      select * into d from wlf_private.damage_demands where request_id=nullif(p->>'id','')::uuid;
      if d.received_by is distinct from u.id then raise exception 'Already received by Dispatch. Refresh the list.'; end if;
    end if;
    return wlf_private.damage_demand_detail(d);
  end if;

  result := wlf_private.rpc_before_v252(a,args);

  if a='getDamageDemands' and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('teamPending',(select coalesce(jsonb_object_agg(category,n),'{}'::jsonb)
      from (select category,count(*) n from wlf_private.damage_demands where received_at is null group by category) z));
  elsif a in ('getSession','getAppContext') then
    result := result||jsonb_build_object('build','2.5.2','problemSubCategories',true,'damageReceiveByTeam',true);
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v252(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
revoke all on function wlf_private.catalog_before_v252() from public, anon, authenticated;

notify pgrst, 'reload schema';
commit;

-- ---------------------------------------------------------------- check
select
  (select count(*) from public.wlf_forms f, jsonb_array_elements(f.schema->'fields') x where x->>'id'='problem_sub')=5 as problem_sub_category_ready,
  (select count(*) from public.wlf_forms f, jsonb_array_elements(f.schema->'fields') x
     where x->>'id'='problem_category' and x->'options' @> '["MOT drive Error","Others"]')=5 as problem_categories_ready,
  (select count(*) from jsonb_array_elements(wlf_private.catalog()) x where x->>'key' like 'damage:receive:%')=4
    and not exists(select 1 from public.wlf_profiles where 'damage:receive'=any(permissions) and auth_user_id is not null) as damage_receive_by_team_ready,
  to_regprocedure('wlf_private.rpc_before_v252(text,jsonb)') is not null as v252_ready;


-- ==================== UPDATE_V253.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.5.3
--  * Recycle bin (Super Admin): everything deleted in the app can be
--    restored or deleted permanently; "Empty bin" removes all of it.
--  * Announcements (Super Admin -> chosen sections): My Profile card,
--    red count and push notification; read receipts.
--  * Usage Dashboard: last 30 days of the user activity log; Super Admin
--    deletes older log rows after downloading them (nothing automatic).
--  * Management Dashboard and "My activity" in My Profile.
-- Run in Supabase > SQL Editor after v2.5.2 (UPDATE_V252.sql). Safe to run
-- twice. Back up first. If an RLS warning appears, choose "Run without RLS".
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v252(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V252.sql (v2.5.2) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- recycle bin
create table if not exists wlf_private.recycle_bin(
  id bigint generated always as identity primary key,
  kind text not null check (kind in ('request','ri-entry','project','task','troubleshooting','document','doc-category','doc-folder','announcement')),
  ref text not null,
  label text not null default '',
  detail text not null default '',
  payload jsonb,
  deleted_by uuid,
  deleted_at timestamptz not null default now()
);
create unique index if not exists recycle_bin_kind_ref on wlf_private.recycle_bin(kind,ref);
create table if not exists wlf_private.purge_log(
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid,
  what text not null,
  counts jsonb not null default '{}'
);
alter table wlf_private.recycle_bin enable row level security;
alter table wlf_private.purge_log enable row level security;
revoke all on wlf_private.recycle_bin, wlf_private.purge_log from public, anon, authenticated;

create or replace function wlf_private.bin_add(p_kind text, p_ref text, p_label text, p_detail text, p_payload jsonb, p_actor uuid)
returns void language sql security definer set search_path='' as $$
  insert into wlf_private.recycle_bin(kind,ref,label,detail,payload,deleted_by)
  values(p_kind,p_ref,left(coalesce(p_label,''),300),left(coalesce(p_detail,''),300),p_payload,p_actor)
  on conflict (kind,ref) do update set label=excluded.label,detail=excluded.detail,payload=excluded.payload,
    deleted_by=excluded.deleted_by,deleted_at=now()
$$;

create or replace function wlf_private.ri_entry_title(e public.wlf_ri_entries) returns text
language sql stable security definer set search_path='' as $$
  select coalesce(nullif(btrim(coalesce(e.values->>'subject',e.values->>'problem',e.values->>'project','')),''),'Entry')
$$;

-- items that were already deleted before v2.5.3 (who deleted them is not known)
insert into wlf_private.recycle_bin(kind,ref,label,detail,deleted_by,deleted_at)
select 'request',r.id::text,r.reference,initcap(replace(r.category,'-',' '))||coalesce(' · '||nullif(r.values->>'project',''),''),
  (select h.actor from public.wlf_history h where h.request_id=r.id and h.action='delete' order by h.at desc limit 1), r.deleted_at
from public.wlf_requests r where r.deleted_at is not null
on conflict (kind,ref) do nothing;
insert into wlf_private.recycle_bin(kind,ref,label,detail,deleted_at)
select 'ri-entry',e.id::text,left(wlf_private.ri_entry_title(e),200),coalesce(c.name,e.category)||' · '||e.author_name,e.deleted_at
from public.wlf_ri_entries e left join public.wlf_ri_categories c on c.id=e.category where e.deleted_at is not null
on conflict (kind,ref) do nothing;
insert into wlf_private.recycle_bin(kind,ref,label,detail,deleted_at)
select 'project',p.id::text,coalesce(p.data->>'name','Project'),coalesce(p.data->>'status',''),p.deleted_at
from public.wlf_ri_projects p where p.deleted_at is not null
on conflict (kind,ref) do nothing;
insert into wlf_private.recycle_bin(kind,ref,label,detail)
select 'troubleshooting',t.id,coalesce(nullif(t.content->>'code',''),t.content->>'category',t.id),t.controller
from public.wlf_troubleshooting t where t.deleted
on conflict (kind,ref) do nothing;

-- ---------------------------------------------------------------- announcements
create table if not exists wlf_private.announcements(
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(btrim(title)) between 1 and 150),
  body text not null default '' check (length(body)<=4000),
  sections text[] not null default '{}',
  expires_on date,
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  revision integer not null default 1
);
create table if not exists wlf_private.announcement_reads(
  announcement uuid not null references wlf_private.announcements(id) on delete cascade,
  profile uuid not null references public.wlf_profiles(id) on delete cascade,
  read_at timestamptz not null default now(),
  primary key(announcement,profile)
);
alter table wlf_private.announcements enable row level security;
alter table wlf_private.announcement_reads enable row level security;
revoke all on wlf_private.announcements, wlf_private.announcement_reads from public, anon, authenticated;

create or replace function wlf_private.announcement_for(a wlf_private.announcements, u public.wlf_profiles) returns boolean
language sql stable security definer set search_path='' as $$
  select (cardinality(a.sections)=0 or coalesce(u.section,'')=any(a.sections) )
     and (a.expires_on is null or a.expires_on>=(now() at time zone 'Asia/Dhaka')::date)
$$;

-- ---------------------------------------------------------------- usage statistics: last 30 days
-- (counts and the Usage Dashboard show the last 30 days only)
create or replace function wlf_private.usage_stats()returns jsonb language plpgsql stable security definer set search_path=''as $$
declare u public.wlf_profiles;topics text[];out jsonb;base text[]=array['Login','Component Selection','Travel Time Calculation','Power Calculation','Speed & Slip Calculation','Motor Power Justification','Energy Bill Calculation','Solar Sizing Calculation'];begin
 u=wlf_private.me();if u.status is distinct from 'Approved' or u.role not in('Super Admin','Admin','R&I')then raise exception 'Permission denied';end if;
 topics=base||coalesce((select array_agg(action order by action)from(select distinct action from public.wlf_usage where at>=now()-interval '30 days' and(u.role in('Super Admin','Admin')or actor=u.id)and not(action=any(base)))x),'{}'::text[]);
 with grouped as materialized(select actor,action,count(*)n,max(at)last_at from public.wlf_usage where at>=now()-interval '30 days' and(u.role in('Super Admin','Admin')or actor=u.id) group by actor,action),
 people as(select p.id,p.email,p.name,p.role from public.wlf_profiles p where(u.role in('Super Admin','Admin')or p.id=u.id)and(p.status='Approved'or exists(select 1 from grouped g where g.actor=p.id))),
 rows as(select p.email,p.name,p.role,coalesce((select sum(g.n)from grouped g where g.actor=p.id),0)total,
 coalesce((select max(g.last_at)::text from grouped g where g.actor=p.id),'-')last_active,
 (select jsonb_agg(coalesce(g.n,0)order by t.ord)from unnest(topics)with ordinality t(action,ord)left join grouped g on g.action=t.action and g.actor=p.id)counts from people p)
 select jsonb_build_object('topics',topics,'rows',coalesce((select jsonb_agg(jsonb_build_object('email',email,'name',name,'role',role,'total',total,'lastActive',last_active,'counts',counts)order by total desc)from rows),'[]'),'totals',(select jsonb_agg(n order by ord)from(select t.ord,coalesce(sum(g.n),0)n from unnest(topics)with ordinality t(action,ord)left join grouped g on g.action=t.action group by t.ord)x),'totalEvents',coalesce((select sum(n)from grouped),0))into out;return out;
end$$;

-- ---------------------------------------------------------------- shared date range (Dhaka days)
create or replace function wlf_private.period(p jsonb, out d_from date, out d_to date, out t_from timestamptz, out t_to timestamptz)
language plpgsql stable set search_path='' as $$
begin
  d_from := coalesce(nullif(p->>'from','')::date, date_trunc('month', now() at time zone 'Asia/Dhaka')::date);
  d_to := coalesce(nullif(p->>'to','')::date, (now() at time zone 'Asia/Dhaka')::date);
  if d_from>d_to then raise exception 'From date must be on or before To date.'; end if;
  if d_to-d_from>3660 then raise exception 'Choose a date range of up to 10 years.'; end if;
  t_from := d_from::timestamp at time zone 'Asia/Dhaka';
  t_to := (d_to+1)::timestamp at time zone 'Asia/Dhaka';
end
$$;

-- month keys of the last 12 months (oldest first), Dhaka time
create or replace function wlf_private.last_months() returns table(i integer, mon timestamp, label text)
language sql stable set search_path='' as $$
  select g, date_trunc('month', now() at time zone 'Asia/Dhaka') - make_interval(months=>11-g),
    to_char(date_trunc('month', now() at time zone 'Asia/Dhaka') - make_interval(months=>11-g),'Mon YY')
  from generate_series(0,11) g
$$;

-- ---------------------------------------------------------------- recycle bin actions (Super Admin)
create or replace function wlf_private.recycle_api(a text, p jsonb, u public.wlf_profiles) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  b wlf_private.recycle_bin;
  x jsonb;
  ids bigint[];
  counts jsonb := '{}';
  n integer;
  proj public.wlf_ri_projects;
  everything boolean := coalesce(p->>'all','')='true';
begin
  if u.role is distinct from 'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
  -- forget rows whose item is gone or was brought back some other way
  delete from wlf_private.recycle_bin r where
       (r.kind='request' and not exists(select 1 from public.wlf_requests q where q.id::text=r.ref and q.deleted_at is not null))
    or (r.kind='ri-entry' and not exists(select 1 from public.wlf_ri_entries q where q.id::text=r.ref and q.deleted_at is not null))
    or (r.kind='project' and not exists(select 1 from public.wlf_ri_projects q where q.id::text=r.ref and q.deleted_at is not null))
    or (r.kind='troubleshooting' and not exists(select 1 from public.wlf_troubleshooting q where q.id=r.ref and q.deleted));

  if a='getRecycleBin' then
    return jsonb_build_object(
      'items',coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'kind',r.kind,'label',r.label,'detail',r.detail,
          'deletedBy',coalesce(wlf_private.person_label(r.deleted_by),''),'deletedAt',r.deleted_at) order by r.deleted_at desc, r.id desc)
        from wlf_private.recycle_bin r),'[]'::jsonb),
      'purges',coalesce((select jsonb_agg(jsonb_build_object('at',l.at,'by',coalesce(wlf_private.person_label(l.actor),''),
          'what',l.what,'counts',l.counts) order by l.at desc, l.id desc)
        from (select * from wlf_private.purge_log order by at desc, id desc limit 30) l),'[]'::jsonb));

  elsif a='restoreRecycleItem' then
    select * into b from wlf_private.recycle_bin where id=nullif(p->>'id','')::bigint for update;
    if not found then raise exception 'This item is no longer in the recycle bin. Refresh the list.'; end if;
    x := b.payload;
    begin
      if b.kind='request' then
        update public.wlf_requests set deleted_at=null, revision=revision+1, updated_at=now() where id=b.ref::uuid;
        insert into public.wlf_history(request_id,actor,action,comment) values(b.ref::uuid,u.id,'restore','Restored from the recycle bin');
      elsif b.kind='ri-entry' then
        update public.wlf_ri_entries set deleted_at=null, revision=revision+1, updated_at=now() where id=b.ref::uuid;
      elsif b.kind='project' then
        update public.wlf_ri_projects set deleted_at=null, revision=revision+1, updated_at=now() where id=b.ref::uuid;
      elsif b.kind='task' then
        select * into proj from public.wlf_ri_projects where id=(x->>'project')::uuid for update;
        if not found then raise exception 'The project of this task no longer exists. Delete the task permanently instead.'; end if;
        if proj.deleted_at is not null then raise exception 'Restore the project "%" first.', proj.data->>'name'; end if;
        if not exists(select 1 from jsonb_array_elements(proj.data->'tasks') t where t->>'id'=x->'task'->>'id') then
          if jsonb_array_length(proj.data->'tasks')>=150 then raise exception 'This project already has 150 tasks.'; end if;
          update public.wlf_ri_projects set data=jsonb_set(data,'{tasks}',(data->'tasks')||jsonb_build_array(x->'task')),
            revision=revision+1, updated_at=now() where id=proj.id;
        end if;
      elsif b.kind='troubleshooting' then
        update public.wlf_troubleshooting set deleted=false, revision=revision+1,
          content=jsonb_set(content,'{revision}',to_jsonb(revision+1)) where id=b.ref;
      elsif b.kind='document' then
        if not exists(select 1 from public.wlf_document_categories where id=(x->>'category')::uuid) then
          raise exception 'Its sub menu was deleted. Restore the sub menu first.';
        end if;
        if not exists(select 1 from public.wlf_document_folders where id=nullif(x->>'folder','')::uuid) then
          x := x||jsonb_build_object('folder',null);
        end if;
        insert into public.wlf_documents select * from jsonb_populate_record(null::public.wlf_documents,x) on conflict (id) do nothing;
      elsif b.kind='doc-folder' then
        if not exists(select 1 from public.wlf_document_categories where id=(x->>'category')::uuid) then
          raise exception 'Its sub menu was deleted. Restore the sub menu first.';
        end if;
        if not exists(select 1 from public.wlf_document_folders where id=nullif(x->>'parent','')::uuid) then
          x := x||jsonb_build_object('parent',null);
        end if;
        insert into public.wlf_document_folders select * from jsonb_populate_record(null::public.wlf_document_folders,x) on conflict (id) do nothing;
      elsif b.kind='doc-category' then
        insert into public.wlf_document_categories select * from jsonb_populate_record(null::public.wlf_document_categories,x->'category') on conflict (id) do nothing;
        loop  -- parents first
          insert into public.wlf_document_folders
          select r.* from jsonb_populate_recordset(null::public.wlf_document_folders,coalesce(x->'folders','[]')) r
          where not exists(select 1 from public.wlf_document_folders z where z.id=r.id)
            and (r.parent is null or exists(select 1 from public.wlf_document_folders z where z.id=r.parent));
          get diagnostics n = row_count;
          exit when n=0;
        end loop;
        insert into public.wlf_documents select r.* from jsonb_populate_recordset(null::public.wlf_documents,coalesce(x->'documents','[]')) r
          on conflict (id) do nothing;
      elsif b.kind='announcement' then
        insert into wlf_private.announcements select * from jsonb_populate_record(null::wlf_private.announcements,x) on conflict (id) do nothing;
      end if;
    exception when unique_violation then
      raise exception 'Cannot restore "%": another item with the same name or code exists now. Rename or delete that one first.', b.label;
    end;
    delete from wlf_private.recycle_bin where id=b.id;
    return jsonb_build_object('restored',b.kind,'label',b.label);

  elsif a='purgeRecycleItems' then
    if everything then
      if p->>'confirm' is distinct from 'DELETE' then raise exception 'Type DELETE to empty the recycle bin.'; end if;
      select array_agg(id) into ids from wlf_private.recycle_bin;
    else
      if jsonb_typeof(p->'ids') is distinct from 'array' or jsonb_array_length(p->'ids') not between 1 and 1000 then
        raise exception 'Select the items to delete.';
      end if;
      select array_agg(r.id) into ids from wlf_private.recycle_bin r
        where r.id::text in (select jsonb_array_elements_text(p->'ids'));
    end if;
    if ids is null then raise exception 'Nothing to delete. Refresh the list.'; end if;
    for b in select * from wlf_private.recycle_bin where id=any(ids) order by id for update loop
      if b.kind='request' then
        if exists(select 1 from public.wlf_requests where id=b.ref::uuid and deleted_at is not null) then
          insert into wlf_private.archived_operations select o.actor,o.mutation_id,o.request_id
            from public.wlf_operations o where o.request_id=b.ref::uuid on conflict do nothing;
          delete from public.wlf_operations where request_id=b.ref::uuid;
          delete from public.wlf_history where request_id=b.ref::uuid;
          delete from wlf_private.damage_demands where request_id=b.ref::uuid;
          delete from public.wlf_requests where id=b.ref::uuid;
        end if;
      elsif b.kind='ri-entry' then
        if exists(select 1 from public.wlf_ri_entries where id=b.ref::uuid and deleted_at is not null) then
          insert into wlf_private.ri_entry_archive(id) values(b.ref::uuid) on conflict do nothing;
          delete from public.wlf_ri_entries where id=b.ref::uuid;
        end if;
      elsif b.kind='project' then
        delete from public.wlf_ri_projects where id=b.ref::uuid and deleted_at is not null;
      elsif b.kind='troubleshooting' then
        delete from public.wlf_troubleshooting where id=b.ref and deleted;
      end if;  -- tasks, documents, sub menus, folders, announcements live only in the bin row
      counts := counts||jsonb_build_object(b.kind,coalesce((counts->>b.kind)::integer,0)+1);
    end loop;
    delete from wlf_private.recycle_bin where id=any(ids);
    insert into wlf_private.purge_log(actor,what,counts)
      values(u.id,case when everything then 'Empty bin' else 'Delete permanently' end,counts);
    return jsonb_build_object('deleted',cardinality(ids),'counts',counts);
  end if;
  raise exception 'Unsupported recycle bin action';
end
$$;

-- ---------------------------------------------------------------- announcements
create or replace function wlf_private.announcement_targets(a wlf_private.announcements) returns setof uuid
language sql stable security definer set search_path='' as $$
  select p.id from public.wlf_profiles p
  where p.status='Approved' and p.auth_user_id is not null and wlf_private.announcement_for(a,p)
$$;

create or replace function wlf_private.announcement_api(a text, p jsonb, u public.wlf_profiles) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  x wlf_private.announcements;
  v_title text := btrim(coalesce(p->>'title',''));
  v_body text := btrim(coalesce(p->>'body',''));
  v_sections text[];
  v_exp date;
  v_target uuid;
  fresh boolean := false;
begin
  if a='getAnnouncements' then
    return jsonb_build_object('items',coalesce((select jsonb_agg(jsonb_build_object('id',z.id,'title',z.title,'body',z.body,
        'at',z.created_at,'updatedAt',z.updated_at,'expiresOn',z.expires_on,'by',coalesce(wlf_private.person_label(z.created_by),''),
        'read',r.read_at is not null) order by (r.read_at is null) desc, z.created_at desc)
      from wlf_private.announcements z
      left join wlf_private.announcement_reads r on r.announcement=z.id and r.profile=u.id
      where wlf_private.announcement_for(z,u)),'[]'::jsonb));

  elsif a='markAnnouncementRead' then
    select * into x from wlf_private.announcements where id=nullif(p->>'id','')::uuid;
    if found and wlf_private.announcement_for(x,u) then
      insert into wlf_private.announcement_reads(announcement,profile) values(x.id,u.id) on conflict do nothing;
    end if;
    return jsonb_build_object('unread',(select count(*) from wlf_private.announcements z where wlf_private.announcement_for(z,u)
      and not exists(select 1 from wlf_private.announcement_reads r where r.announcement=z.id and r.profile=u.id)));
  end if;

  if u.role is distinct from 'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;

  if a='getAnnouncementAdmin' then
    return jsonb_build_object('sections',to_jsonb(wlf_private.sections()),
      'items',coalesce((select jsonb_agg(jsonb_build_object('id',z.id,'title',z.title,'body',z.body,'sections',to_jsonb(z.sections),
        'expiresOn',z.expires_on,'at',z.created_at,'updatedAt',z.updated_at,'revision',z.revision,
        'by',coalesce(wlf_private.person_label(z.created_by),''),
        'active',z.expires_on is null or z.expires_on>=(now() at time zone 'Asia/Dhaka')::date,
        'targets',(select count(*) from wlf_private.announcement_targets(z) g where g is distinct from z.created_by),
        'reads',(select count(*) from wlf_private.announcement_reads r where r.announcement=z.id and r.profile is distinct from z.created_by
                   and r.profile in (select wlf_private.announcement_targets(z))),
        'readers',coalesce((select jsonb_agg(wlf_private.person_label(r.profile) order by r.read_at desc)
                   from wlf_private.announcement_reads r where r.announcement=z.id and r.profile is distinct from z.created_by
                   and r.profile in (select wlf_private.announcement_targets(z))),'[]'::jsonb))
        order by z.created_at desc)
      from wlf_private.announcements z),'[]'::jsonb));

  elsif a='saveAnnouncement' then
    if length(v_title) not between 1 and 150 then raise exception 'Enter a title (1-150 characters).'; end if;
    if length(v_body)>4000 then raise exception 'The message can be up to 4000 characters.'; end if;
    if jsonb_typeof(coalesce(p->'sections','[]')) is distinct from 'array' then raise exception 'Choose the sections.'; end if;
    select coalesce(array_agg(distinct s order by s),'{}') into v_sections from jsonb_array_elements_text(coalesce(p->'sections','[]')) s;
    if not (v_sections <@ wlf_private.sections()) then raise exception 'Unknown section in the list.'; end if;
    if coalesce((p->>'allSections')::boolean,false) then v_sections := '{}';
    elsif cardinality(v_sections)=0 then raise exception 'Tick at least one section, or All sections.'; end if;
    v_exp := nullif(p->>'expiresOn','')::date;
    if coalesce(p->>'id','')='' then
      if v_exp<(now() at time zone 'Asia/Dhaka')::date then raise exception 'The end date has already passed.'; end if;
      insert into wlf_private.announcements(title,body,sections,expires_on,created_by)
        values(v_title,v_body,v_sections,v_exp,u.id) returning * into x;
      fresh := true;
    else
      select * into x from wlf_private.announcements where id=(p->>'id')::uuid for update;
      if not found then raise exception 'Announcement not found. Refresh the list.'; end if;
      if x.revision is distinct from (p->>'revision')::integer then raise exception 'CONFLICT: Announcement changed. Refresh the list.'; end if;
      update wlf_private.announcements set title=v_title,body=v_body,sections=v_sections,expires_on=v_exp,
        updated_at=now(),revision=revision+1 where id=x.id returning * into x;
      if coalesce((p->>'resend')::boolean,false) then
        delete from wlf_private.announcement_reads where announcement=x.id;
        fresh := true;
      end if;
    end if;
    if fresh then
      insert into wlf_private.announcement_reads(announcement,profile) values(x.id,u.id) on conflict do nothing;
      for v_target in select * from wlf_private.announcement_targets(x) loop
        if v_target<>u.id then
          perform wlf_private.push_enqueue(v_target,'Announcement: '||x.title,coalesce(nullif(left(x.body,200),''),'Open My Profile to read it.'),'./#account');
        end if;
      end loop;
    end if;
    return to_jsonb(x);

  elsif a='deleteAnnouncement' then
    select * into x from wlf_private.announcements where id=nullif(p->>'id','')::uuid for update;
    if not found then raise exception 'Announcement not found. Refresh the list.'; end if;
    perform wlf_private.bin_add('announcement',x.id::text,x.title,
      case when cardinality(x.sections)=0 then 'All sections' else array_to_string(x.sections,', ') end,to_jsonb(x),u.id);
    delete from wlf_private.announcements where id=x.id;
    return jsonb_build_object('deleted',true);
  end if;
  raise exception 'Unsupported announcement action';
end
$$;

-- ---------------------------------------------------------------- usage log (Usage Dashboard)
create or replace function wlf_private.usage_log_api(a text, p jsonb, u public.wlf_profiles) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  cutoff timestamptz := now()-interval '30 days';
  member uuid;
  off integer := greatest(0,coalesce(nullif(p->>'offset','')::integer,0));
  before_at timestamptz;
  n bigint;
begin
  if u.role not in ('Super Admin','Admin','R&I') then raise exception 'Permission denied'; end if;
  if a='getUsageLog' then
    member := case when u.role in ('Super Admin','Admin') then nullif(p->>'member','')::uuid else u.id end;
    return jsonb_build_object(
      'since',cutoff,
      'total',(select count(*) from public.wlf_usage l where l.at>=cutoff and (member is null or l.actor=member)),
      'rows',coalesce((select jsonb_agg(jsonb_build_object('id',l.id,'at',l.at,'who',coalesce(wlf_private.person_label(l.actor),''),
          'action',l.action,'details',coalesce(l.details,'')) order by l.at desc, l.id desc)
        from (select * from public.wlf_usage l where l.at>=cutoff and (member is null or l.actor=member)
              order by l.at desc, l.id desc limit 200 offset off) l),'[]'::jsonb),
      'people',case when u.role in ('Super Admin','Admin') then coalesce((select jsonb_agg(jsonb_build_object('id',x.actor,'name',x.name) order by x.name)
          from (select distinct l.actor, wlf_private.person_label(l.actor) name from public.wlf_usage l where l.at>=cutoff) x),'[]'::jsonb) end,
      'old',case when u.role='Super Admin' then (select jsonb_build_object('count',count(*),'oldest',min(l.at))
          from public.wlf_usage l where l.at<cutoff) end);
  end if;
  if u.role is distinct from 'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
  before_at := least(coalesce(nullif(p->>'before','')::timestamptz,cutoff),cutoff);
  if a='exportOldUsageLog' then
    return jsonb_build_object('before',before_at,'rows',coalesce((select jsonb_agg(jsonb_build_object('id',l.id,'at',l.at,
        'who',coalesce(wlf_private.person_label(l.actor),''),'action',l.action,'details',coalesce(l.details,'')) order by l.id)
      from (select * from public.wlf_usage l where l.at<before_at and l.id>coalesce(nullif(p->>'afterId','')::bigint,0)
            order by l.id limit 5000) l),'[]'::jsonb));
  elsif a='purgeUsageLog' then
    if p->>'confirm' is distinct from 'DELETE' then raise exception 'Type DELETE to remove the old log.'; end if;
    delete from public.wlf_usage where at<before_at;
    get diagnostics n = row_count;
    insert into wlf_private.purge_log(actor,what,counts) values(u.id,'Usage log older than 30 days',jsonb_build_object('usage-log',n));
    return jsonb_build_object('deleted',n);
  end if;
  raise exception 'Unsupported usage log action';
end
$$;

-- ---------------------------------------------------------------- My Profile > My activity (own work only)
create or replace function wlf_private.my_activity(p jsonb, u public.wlf_profiles) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare pr record;
begin
  select * into pr from wlf_private.period(p);
  return jsonb_build_object('from',pr.d_from,'to',pr.d_to,
    'supportCreated',coalesce((select jsonb_agg(jsonb_build_object('team',z.category,'total',z.n,'solved',z.solved,'open',z.open) order by z.category)
      from (select r.category,count(*) n,count(*) filter(where r.status='Solved') solved,
              count(*) filter(where r.status in ('Pending','Received','Forwarded')) open
            from public.wlf_requests r where r.created_by=u.id and r.deleted_at is null
              and r.created_at>=pr.t_from and r.created_at<pr.t_to group by r.category) z),'[]'::jsonb),
    'supportWork',coalesce((select jsonb_agg(jsonb_build_object('team',z.category,'received',z.rec,'forwarded',z.fwd,
          'solved',z.sol,'notSolved',z.ns) order by z.category)
      from (select r.category,count(*) filter(where h.action='receive') rec,count(*) filter(where h.action='forward') fwd,
              count(*) filter(where h.action='solve') sol,count(*) filter(where h.action='notSolved') ns
            from public.wlf_history h join public.wlf_requests r on r.id=h.request_id and r.deleted_at is null
            where h.actor=u.id and h.at>=pr.t_from and h.at<pr.t_to and h.action in ('receive','forward','solve','notSolved')
            group by r.category) z),'[]'::jsonb),
    'ri',coalesce((select jsonb_agg(jsonb_build_object('form',z.name,'section',z.section,'total',z.n) order by z.section,z.position,z.name)
      from (select c.name,c.section,c.position,count(*) n from public.wlf_ri_entries e join public.wlf_ri_categories c on c.id=e.category
            where e.owner=u.id and e.deleted_at is null and e.created_at>=pr.t_from and e.created_at<pr.t_to
            group by c.id,c.name,c.section,c.position) z),'[]'::jsonb),
    'projects',(select jsonb_build_object(
        'led',count(*) filter(where q.data->>'lead'=u.id::text),
        'collaborating',count(*) filter(where q.data->'collaborators' ? u.id::text))
      from public.wlf_ri_projects q where q.deleted_at is null),
    'tasks',(select coalesce(jsonb_object_agg(z.status,z.n),'{}'::jsonb) from (
      select t->>'status' status,count(*) n from public.wlf_ri_projects q cross join jsonb_array_elements(q.data->'tasks') t
      where q.deleted_at is null and t->>'owner'=u.id::text group by 1) z),
    'damage',jsonb_build_object(
      'confirmed',(select count(*) from wlf_private.damage_demands d where d.confirmed_by=u.id and d.created_at>=pr.t_from and d.created_at<pr.t_to),
      'received',(select count(*) from wlf_private.damage_demands d where d.received_by=u.id and d.received_at>=pr.t_from and d.received_at<pr.t_to)),
    'qms',(select coalesce(jsonb_object_agg(z.status,z.n),'{}'::jsonb) from (
      select q.status,count(*) n from wlf_private.qms_components q where q.owner=u.id
        and q.created_at>=pr.t_from and q.created_at<pr.t_to group by 1) z),
    'tools',coalesce((select jsonb_agg(jsonb_build_object('action',z.action,'n',z.n) order by z.n desc,z.action)
      from (select l.action,count(*) n from public.wlf_usage l where l.actor=u.id and l.at>=pr.t_from and l.at<pr.t_to
            group by l.action order by 2 desc limit 25) z),'[]'::jsonb));
end
$$;

-- ---------------------------------------------------------------- Management Dashboard
create or replace function wlf_private.management_dashboard(p jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare pr record; m0 timestamptz;
begin
  if not wlf_private.ri_enabled('workspace:dashboard') then raise exception 'Dashboard access required'; end if;
  select * into pr from wlf_private.period(p);
  m0 := (select min(mon) from wlf_private.last_months()) at time zone 'Asia/Dhaka';
  return jsonb_build_object('from',pr.d_from,'to',pr.d_to,
    'months',(select jsonb_agg(label order by i) from wlf_private.last_months()),
    -- 1. R&I Team Activity: each form, who did how many
    'ri',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'form',c.name,'section',c.section,'total',x.total,'people',x.people)
        order by c.section,c.position,c.name)
      from public.wlf_ri_categories c
      cross join lateral (select count(*) total,
          coalesce((select jsonb_agg(jsonb_build_object('name',y.name,'n',y.n) order by y.n desc,y.name)
            from (select wlf_private.person_label(e.owner) name,count(*) n from public.wlf_ri_entries e
                  where e.category=c.id and e.deleted_at is null and e.created_at>=pr.t_from and e.created_at<pr.t_to
                  group by e.owner) y),'[]'::jsonb) people
        from public.wlf_ri_entries e where e.category=c.id and e.deleted_at is null
          and e.created_at>=pr.t_from and e.created_at<pr.t_to) x
      where c.active or x.total>0),'[]'::jsonb),
    -- 2. R&I Project Manager: all current projects
    'projects',jsonb_build_object(
      'statuses',(select coalesce(jsonb_object_agg(s,n),'{}'::jsonb) from (select data->>'status' s,count(*) n
        from public.wlf_ri_projects where deleted_at is null group by 1) z),
      'tasks',(select coalesce(jsonb_object_agg(s,n),'{}'::jsonb) from (select t->>'status' s,count(*) n
        from public.wlf_ri_projects q cross join jsonb_array_elements(q.data->'tasks') t where q.deleted_at is null group by 1) z),
      'startedInPeriod',(select count(*) from public.wlf_ri_projects where deleted_at is null
        and nullif(data->>'start','')::date between pr.d_from and pr.d_to),
      'leads',coalesce((select jsonb_agg(jsonb_build_object('name',l.name,'total',l.total,'statuses',l.st) order by l.total desc,l.name)
        from (select wlf_private.person_label(lead) name,sum(n) total,jsonb_object_agg(status,n) st
              from (select nullif(data->>'lead','')::uuid lead,data->>'status' status,count(*) n
                    from public.wlf_ri_projects where deleted_at is null group by 1,2) a group by lead) l),'[]'::jsonb),
      'list',coalesce((select jsonb_agg(jsonb_build_object('name',q.data->>'name','lead',wlf_private.person_label(nullif(q.data->>'lead','')::uuid),
          'status',q.data->>'status','end',q.data->>'end','tasks',jsonb_array_length(q.data->'tasks'),
          'progress',(select round(avg((t->>'progress')::numeric)) from jsonb_array_elements(q.data->'tasks') t))
          order by q.data->>'status', q.data->>'end')
        from (select * from public.wlf_ri_projects where deleted_at is null order by updated_at desc limit 300) q),'[]'::jsonb)),
    -- 3. Technical Support
    'support',jsonb_build_object(
      'teams',coalesce((select jsonb_agg(jsonb_build_object('team',z.category,'total',z.n,'solved',z.sol,'notSolved',z.ns,'open',z.op) order by z.category)
        from (select category,count(*) n,count(*) filter(where status='Solved') sol,count(*) filter(where status='Not Solved') ns,
                count(*) filter(where status in ('Pending','Received','Forwarded')) op
              from public.wlf_requests where deleted_at is null and created_at>=pr.t_from and created_at<pr.t_to group by category) z),'[]'::jsonb),
      'people',coalesce((select jsonb_agg(jsonb_build_object('name',wlf_private.person_label(z.actor),'received',z.rec,'forwarded',z.fwd,
          'solved',z.sol,'notSolved',z.ns) order by z.sol desc,z.rec desc)
        from (select h.actor,count(*) filter(where h.action='receive') rec,count(*) filter(where h.action='forward') fwd,
                count(*) filter(where h.action='solve') sol,count(*) filter(where h.action='notSolved') ns
              from public.wlf_history h join public.wlf_requests r on r.id=h.request_id and r.deleted_at is null
              where h.at>=pr.t_from and h.at<pr.t_to and h.action in ('receive','forward','solve','notSolved') group by h.actor) z),'[]'::jsonb),
      'curve',coalesce((select jsonb_object_agg(c.category,(select jsonb_agg(coalesce((select count(*) from public.wlf_requests r
            where r.category=c.category and r.deleted_at is null
              and date_trunc('month',r.created_at at time zone 'Asia/Dhaka')=m.mon),0) order by m.i)
          from wlf_private.last_months() m))
        from (select distinct category from public.wlf_requests where deleted_at is null and created_at>=m0) c),'{}'::jsonb)),
    -- 4. Damage Demand
    'damage',jsonb_build_object(
      'teams',coalesce((select jsonb_agg(jsonb_build_object('team',z.category,'total',z.n,'pending',z.pen,'received',z.rec,'quantity',z.qty) order by z.category)
        from (select category,count(*) n,count(*) filter(where received_at is null) pen,count(*) filter(where received_at is not null) rec,sum(quantity) qty
              from wlf_private.damage_demands where created_at>=pr.t_from and created_at<pr.t_to group by category) z),'[]'::jsonb),
      'top',coalesce((select jsonb_agg(jsonb_build_object('item',z.item,'quantity',z.qty,'demands',z.n) order by z.qty desc,z.item)
        from (select item_name item,sum(quantity) qty,count(*) n from wlf_private.damage_demands
              where created_at>=pr.t_from and created_at<pr.t_to group by item_name order by 2 desc,1 limit 10) z),'[]'::jsonb),
      'curve',coalesce((select jsonb_object_agg(c.category,(select jsonb_agg(coalesce((select count(*) from wlf_private.damage_demands d
            where d.category=c.category and date_trunc('month',d.created_at at time zone 'Asia/Dhaka')=m.mon),0) order by m.i)
          from wlf_private.last_months() m))
        from (select distinct category from wlf_private.damage_demands where created_at>=m0) c),'{}'::jsonb)),
    -- 5. QMS
    'qms',jsonb_build_object(
      'statuses',(select coalesce(jsonb_object_agg(status,n),'{}'::jsonb) from (select status,count(*) n from wlf_private.qms_components
        where created_at>=pr.t_from and created_at<pr.t_to group by 1) z),
      'quantity',(select coalesce(sum(quantity),0) from wlf_private.qms_components where created_at>=pr.t_from and created_at<pr.t_to),
      'people',coalesce((select jsonb_agg(jsonb_build_object('name',wlf_private.person_label(z.owner),'n',z.n) order by z.n desc)
        from (select owner,count(*) n from wlf_private.qms_components where created_at>=pr.t_from and created_at<pr.t_to group by 1) z),'[]'::jsonb)),
    -- 6. Supplier claim
    'supplier',jsonb_build_object('comingSoon',true));
end
$$;

-- ---------------------------------------------------------------- RPC layer
do $layer$ begin
  if to_regprocedure('wlf_private.rpc_before_v253(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v253;
  end if;
end $layer$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}');
  u public.wlf_profiles;
  result jsonb;
  x jsonb;
  old_tasks jsonb;
  proj public.wlf_ri_projects;
  req public.wlf_requests;
  ent public.wlf_ri_entries;
  tb public.wlf_troubleshooting;
  doc public.wlf_documents;
  cat public.wlf_document_categories;
  fol public.wlf_document_folders;
  v_payload jsonb;
begin
  u := wlf_private.me();
  if u.id is null or u.status is distinct from 'Approved' then
    raise exception 'SESSION_EXPIRED: Account is pending approval or inactive';
  end if;
  if octet_length(args::text)>100000 then raise exception 'Request too large'; end if;

  if a in ('getRecycleBin','restoreRecycleItem','purgeRecycleItems') then
    return wlf_private.recycle_api(a,p,u);
  elsif a in ('getAnnouncements','markAnnouncementRead','getAnnouncementAdmin','saveAnnouncement','deleteAnnouncement') then
    return wlf_private.announcement_api(a,p,u);
  elsif a in ('getUsageLog','exportOldUsageLog','purgeUsageLog') then
    return wlf_private.usage_log_api(a,p,u);
  elsif a='getMyActivity' then
    return wlf_private.my_activity(p,u);
  elsif a='getManagementDashboard' then
    return wlf_private.management_dashboard(p);
  elsif a='getNavBadges' then
    return jsonb_build_object(
      'forwarded',case when u.role in ('R&I','Super Admin') then (select count(*) from public.wlf_requests r
        where r.assigned_to=u.id and r.status='Forwarded' and r.deleted_at is null) else 0 end,
      'announcements',(select count(*) from wlf_private.announcements z where wlf_private.announcement_for(z,u)
        and not exists(select 1 from wlf_private.announcement_reads r where r.announcement=z.id and r.profile=u.id)),
      'damagePending',case when u.role='Super Admin' or 'damage:demand'=any(u.permissions) then
        (select count(*) from wlf_private.damage_demands where received_at is null) end);

  -- capture what is about to be deleted, so it can go to the recycle bin
  elsif a='saveRiProject' then
    select * into proj from public.wlf_ri_projects where id=nullif(p->>'id','')::uuid;
    old_tasks := coalesce(proj.data->'tasks','[]');
  elsif a='deleteDocument' then
    select * into doc from public.wlf_documents where id=nullif(p->>'id','')::uuid;
  elsif a='deleteDocumentFolder' then
    select * into fol from public.wlf_document_folders where id=nullif(p->>'id','')::uuid;
  elsif a='deleteDocumentCategory' then
    select * into cat from public.wlf_document_categories where id=nullif(p->>'id','')::uuid;
    v_payload := jsonb_build_object('category',to_jsonb(cat),
      'folders',coalesce((select jsonb_agg(to_jsonb(f)) from public.wlf_document_folders f where f.category=cat.id),'[]'::jsonb),
      'documents',coalesce((select jsonb_agg(to_jsonb(d)) from public.wlf_documents d where d.category=cat.id),'[]'::jsonb));
  end if;

  result := wlf_private.rpc_before_v253(a,args);

  if a='saveRiProject' and proj.id is not null then
    for x in select t from jsonb_array_elements(old_tasks) t
      where not exists(select 1 from public.wlf_ri_projects q cross join jsonb_array_elements(q.data->'tasks') n
                        where q.id=proj.id and n->>'id'=t->>'id') loop
      perform wlf_private.bin_add('task',x->>'id',x->>'name','Task of project: '||coalesce(proj.data->>'name',''),
        jsonb_build_object('project',proj.id,'task',x),u.id);
    end loop;
  elsif a='deleteRiProject' then
    select * into proj from public.wlf_ri_projects where id=nullif(p->>'id','')::uuid and deleted_at is not null;
    if found then
      perform wlf_private.bin_add('project',proj.id::text,coalesce(proj.data->>'name','Project'),
        coalesce(proj.data->>'status','')||' · Lead: '||coalesce(wlf_private.person_label(nullif(proj.data->>'lead','')::uuid),''),null,u.id);
    end if;
  elsif a='deleteSupportRequest' then
    select * into req from public.wlf_requests where id=nullif(p->>'id','')::uuid and deleted_at is not null;
    if found then
      perform wlf_private.bin_add('request',req.id::text,req.reference,
        initcap(replace(req.category,'-',' '))||' support'||coalesce(' · '||nullif(req.values->>'project',''),'')
          ||' · '||req.status||' · by '||coalesce(wlf_private.person_label(req.created_by),''),null,u.id);
    end if;
  elsif a='deleteRiEntry' then
    select * into ent from public.wlf_ri_entries where id=nullif(p->>'id','')::uuid and deleted_at is not null;
    if found then
      perform wlf_private.bin_add('ri-entry',ent.id::text,wlf_private.ri_entry_title(ent),
        coalesce((select name from public.wlf_ri_categories where id=ent.category),ent.category)||' · '||ent.author_name,null,u.id);
    end if;
  elsif a='deleteTroubleshootingEntry' then
    select * into tb from public.wlf_troubleshooting where id=args->>0 and deleted;
    if found then
      perform wlf_private.bin_add('troubleshooting',tb.id,coalesce(nullif(tb.content->>'code',''),tb.content->>'category',tb.id),
        'Troubleshooting · '||tb.controller,null,u.id);
    end if;
  elsif a='deleteDocument' and doc.id is not null then
    perform wlf_private.bin_add('document',doc.id::text,doc.name,
      'Document link · '||coalesce((select name from public.wlf_document_categories where id=doc.category),''),to_jsonb(doc),u.id);
  elsif a='deleteDocumentFolder' and fol.id is not null then
    perform wlf_private.bin_add('doc-folder',fol.id::text,fol.name,
      'Folder · '||coalesce((select name from public.wlf_document_categories where id=fol.category),''),to_jsonb(fol),u.id);
  elsif a='deleteDocumentCategory' and cat.id is not null then
    perform wlf_private.bin_add('doc-category',cat.id::text,cat.name,
      'Document sub menu · '||jsonb_array_length(v_payload->'documents')||' links, '||jsonb_array_length(v_payload->'folders')||' folders',
      v_payload,u.id);
  elsif a in ('getSession','getAppContext') then
    result := result||jsonb_build_object('build','2.5.3','recycleBin',true,'announcements',true,'managementDashboard',true);
  end if;
  return result;
end
$$;

-- ---------------------------------------------------------------- grants
revoke all on function wlf_private.rpc_before_v253(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
revoke all on function wlf_private.bin_add(text,text,text,text,jsonb,uuid) from public, anon, authenticated;
revoke all on function wlf_private.ri_entry_title(public.wlf_ri_entries) from public, anon, authenticated;
revoke all on function wlf_private.announcement_for(wlf_private.announcements,public.wlf_profiles) from public, anon, authenticated;
revoke all on function wlf_private.announcement_targets(wlf_private.announcements) from public, anon, authenticated;
revoke all on function wlf_private.period(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.last_months() from public, anon, authenticated;
revoke all on function wlf_private.recycle_api(text,jsonb,public.wlf_profiles) from public, anon, authenticated;
revoke all on function wlf_private.announcement_api(text,jsonb,public.wlf_profiles) from public, anon, authenticated;
revoke all on function wlf_private.usage_log_api(text,jsonb,public.wlf_profiles) from public, anon, authenticated;
revoke all on function wlf_private.my_activity(jsonb,public.wlf_profiles) from public, anon, authenticated;
revoke all on function wlf_private.management_dashboard(jsonb) from public, anon, authenticated;

notify pgrst, 'reload schema';
commit;

-- ---------------------------------------------------------------- check
select
  to_regclass('wlf_private.recycle_bin') is not null and to_regclass('wlf_private.purge_log') is not null as recycle_bin_ready,
  (select count(*) from wlf_private.recycle_bin) as items_in_recycle_bin,
  to_regclass('wlf_private.announcements') is not null as announcements_ready,
  to_regprocedure('wlf_private.management_dashboard(jsonb)') is not null as management_dashboard_ready,
  to_regprocedure('wlf_private.rpc_before_v253(text,jsonb)') is not null as v253_ready;


-- ==================== UPDATE_V254.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.5.4
--  * Technical support: when any team submits a new support request, the
--    approved users of section "R&I Electrical" get a push notification
--    (same mechanism as the new access request message for Super Admin).
--  * Supplier Claim: two Yes/No fields on every Damage Demand
--    ("Supplier Claim" and "Supplier Confirmed"). They have NO effect on the
--    demand's own Pending/Received status. When Supplier Confirmed = Yes
--    the item appears in the new "Supplier Claim" menu as Pending, and
--    becomes Received when the goods physically arrive.
--  * Four new permissions, given user by user by the Super Admin:
--    supplier:view, supplier:claim, supplier:confirm, supplier:receive.
-- Run in Supabase > SQL Editor after v2.5.3 (UPDATE_V253.sql). Safe to run
-- twice. Back up first. If an RLS warning appears, choose "Run without RLS".
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v253(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V253.sql (v2.5.3) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- columns
alter table wlf_private.damage_demands
  add column if not exists claim_at timestamptz,
  add column if not exists claim_by uuid,
  add column if not exists claim_name text,
  add column if not exists claim_supplier text,
  add column if not exists claim_date date,
  add column if not exists claim_note text,
  add column if not exists confirm_at timestamptz,
  add column if not exists confirm_by uuid,
  add column if not exists confirm_name text,
  add column if not exists sc_received_at timestamptz,
  add column if not exists sc_received_by uuid,
  add column if not exists sc_received_name text;
create index if not exists damage_demands_supplier_idx on wlf_private.damage_demands(confirm_at desc)
  where confirm_at is not null;

-- ---------------------------------------------------------------- permissions in the access screen
do $cat$ begin
  if to_regprocedure('wlf_private.catalog_before_v254()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v254;
  end if;
end $cat$;
create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.catalog_before_v254() || jsonb_build_array(
    jsonb_build_object('key','supplier:view','label','See the Supplier Claim menu','group','Supplier Claim'),
    jsonb_build_object('key','supplier:claim','label','Set "Supplier Claim" = Yes on a Damage Demand','group','Supplier Claim'),
    jsonb_build_object('key','supplier:confirm','label','Set "Supplier Confirmed" = Yes on a Damage Demand','group','Supplier Claim'),
    jsonb_build_object('key','supplier:receive','label','Mark Supplier Claim goods as Received','group','Supplier Claim'))
$$;

-- ---------------------------------------------------------------- demand rows carry the two Yes/No fields
create or replace function wlf_private.damage_demand_row(d wlf_private.damage_demands)
returns jsonb language sql stable set search_path='' as $$
  select jsonb_build_object(
    'id',d.request_id,'number',d.demand_no,'reference','DD-'||d.demand_no,
    'category',d.category,'requestReference',d.request_reference,'requesterName',d.requester_name,
    'project',d.project,'lift',d.lift_id,'controllers',d.controllers,'problemCategories',d.problem_categories,
    'itemName',d.item_name,'itemCode',d.item_code,'itemSpec',d.item_spec,'quantity',d.quantity,
    'status',case when d.received_at is null then 'Pending' else 'Received' end,
    'createdAt',d.created_at,'receivedAt',d.received_at,'receivedBy',d.received_name,
    'confirmedBy',d.confirmed_name,'durationMinutes',d.duration_minutes,
    'supplierClaim',d.claim_at is not null,
    'supplierConfirmed',d.confirm_at is not null,
    'supplier',jsonb_build_object('name',coalesce(d.claim_supplier,''),'date',d.claim_date,'note',coalesce(d.claim_note,''),
      'claimAt',d.claim_at,'claimBy',d.claim_name,'confirmAt',d.confirm_at,'confirmBy',d.confirm_name,
      'receivedAt',d.sc_received_at,'receivedBy',d.sc_received_name,
      'status',case when d.confirm_at is null then null when d.sc_received_at is null then 'Pending' else 'Received' end)
  )
$$;

-- ---------------------------------------------------------------- push: new support request -> R&I Electrical
create or replace function wlf_private.push_new_support_request() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  -- only freshly submitted requests (a request restored from the recycle bin keeps its old created_at)
  if new.status='Pending' and new.deleted_at is null and new.created_at>now()-interval '2 minutes' then
    perform wlf_private.push_enqueue(p.id,'New technical support request',
      coalesce(new.reference,'')
        ||case when coalesce(new.values->>'project','')<>'' then ' · '||(new.values->>'project') else '' end
        ||' · '||initcap(replace(coalesce(new.category,''),'-',' ')),
      './')
    from public.wlf_profiles p
    where p.section='R&I Electrical' and p.status='Approved' and p.auth_user_id is not null
      and p.id<>new.created_by;
  end if;
  return new;
end
$$;
drop trigger if exists wlf_push_new_support_request on public.wlf_requests;
create trigger wlf_push_new_support_request after insert on public.wlf_requests
  for each row execute function wlf_private.push_new_support_request();

-- ---------------------------------------------------------------- RPC layer
do $layer$ begin
  if to_regprocedure('wlf_private.rpc_before_v254(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v254;
  end if;
end $layer$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}');
  u public.wlf_profiles;
  d wlf_private.damage_demands;
  sup text;
  st text;
  lim integer;
  result jsonb;
begin
  u := wlf_private.me();
  if u.id is null or u.status is distinct from 'Approved' then
    raise exception 'SESSION_EXPIRED: Account is pending approval or inactive';
  end if;

  if a='markSupplierClaim' then
    if not (u.role='Super Admin' or 'supplier:claim'=any(u.permissions)) then
      raise exception 'You do not have Supplier Claim access.';
    end if;
    sup := btrim(coalesce(p->>'supplier',''));
    if length(sup) not between 1 and 120 then raise exception 'Enter the supplier name (up to 120 characters).'; end if;
    if length(coalesce(p->>'note',''))>500 then raise exception 'Note is too long (500 characters at most).'; end if;
    select * into d from wlf_private.damage_demands where request_id=nullif(p->>'id','')::uuid for update;
    if not found then raise exception 'Damage demand not found.'; end if;
    if d.claim_at is not null then raise exception 'Supplier Claim is already Yes for this demand. Refresh the list.'; end if;
    update wlf_private.damage_demands set claim_at=now(),claim_by=u.id,claim_name=u.name,claim_supplier=sup,
        claim_date=coalesce(nullif(p->>'date','')::date,(now() at time zone 'Asia/Dhaka')::date),
        claim_note=btrim(coalesce(p->>'note',''))
      where request_id=d.request_id returning * into d;
    return wlf_private.damage_demand_detail(d);

  elsif a='confirmSupplierClaim' then
    if not (u.role='Super Admin' or 'supplier:confirm'=any(u.permissions)) then
      raise exception 'You do not have Supplier Confirmed access.';
    end if;
    select * into d from wlf_private.damage_demands where request_id=nullif(p->>'id','')::uuid for update;
    if not found then raise exception 'Damage demand not found.'; end if;
    if d.claim_at is null then raise exception 'Set Supplier Claim = Yes first.'; end if;
    if d.confirm_at is not null then raise exception 'Supplier Confirmed is already Yes. Refresh the list.'; end if;
    update wlf_private.damage_demands set confirm_at=now(),confirm_by=u.id,confirm_name=u.name
      where request_id=d.request_id returning * into d;
    return wlf_private.damage_demand_detail(d);

  elsif a='cancelSupplierClaim' then
    -- Super Admin only: undo a wrong Yes. Not possible once the goods are Received.
    if u.role<>'Super Admin' then raise exception 'Only the Super Admin can cancel a Supplier Claim.'; end if;
    st := coalesce(p->>'step','');
    if st not in ('claim','confirm') then raise exception 'Choose which step to cancel.'; end if;
    select * into d from wlf_private.damage_demands where request_id=nullif(p->>'id','')::uuid for update;
    if not found then raise exception 'Damage demand not found.'; end if;
    if d.sc_received_at is not null then raise exception 'Goods are already Received. This can no longer be cancelled.'; end if;
    if st='confirm' then
      update wlf_private.damage_demands set confirm_at=null,confirm_by=null,confirm_name=null
        where request_id=d.request_id returning * into d;
    else
      update wlf_private.damage_demands set claim_at=null,claim_by=null,claim_name=null,claim_supplier=null,claim_date=null,claim_note=null,
          confirm_at=null,confirm_by=null,confirm_name=null
        where request_id=d.request_id returning * into d;
    end if;
    return wlf_private.damage_demand_detail(d);

  elsif a='receiveSupplierClaim' then
    if not (u.role='Super Admin' or 'supplier:receive'=any(u.permissions)) then
      raise exception 'You do not have Supplier Claim Receive access.';
    end if;
    select * into d from wlf_private.damage_demands where request_id=nullif(p->>'id','')::uuid for update;
    if not found then raise exception 'Damage demand not found.'; end if;
    if d.confirm_at is null then raise exception 'Supplier Confirmed is not Yes for this demand.'; end if;
    if d.sc_received_at is not null then raise exception 'Already received. Refresh the list.'; end if;
    update wlf_private.damage_demands set sc_received_at=now(),sc_received_by=u.id,sc_received_name=u.name
      where request_id=d.request_id returning * into d;
    return wlf_private.damage_demand_detail(d);

  elsif a='getSupplierClaims' then
    if not (u.role='Super Admin' or 'supplier:view'=any(u.permissions) or 'supplier:receive'=any(u.permissions)) then
      raise exception 'You do not have access to the Supplier Claim menu.';
    end if;
    st := coalesce(nullif(p->>'status',''),'Pending');
    if st not in ('Pending','Received','All') then raise exception 'Unknown status filter.'; end if;
    lim := least(greatest(coalesce(nullif(p->>'limit','')::integer,200),1),500);
    return jsonb_build_object(
      'pending',(select count(*) from wlf_private.damage_demands x where x.confirm_at is not null and x.sc_received_at is null),
      'received',(select count(*) from wlf_private.damage_demands x where x.sc_received_at is not null),
      'canReceive',(u.role='Super Admin' or 'supplier:receive'=any(u.permissions)),
      'canCancel',(u.role='Super Admin'),
      'items',coalesce((select jsonb_agg(wlf_private.damage_demand_detail(z) order by z.confirm_at desc) from (
          select * from wlf_private.damage_demands x
           where x.confirm_at is not null
             and (st='All' or (st='Pending' and x.sc_received_at is null) or (st='Received' and x.sc_received_at is not null))
           order by x.confirm_at desc limit lim) z),'[]'::jsonb));
  end if;

  result := wlf_private.rpc_before_v254(a,args);

  if a='getNavBadges' and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('supplierPending',
      case when u.role='Super Admin' or 'supplier:view'=any(u.permissions) or 'supplier:receive'=any(u.permissions) then
        (select count(*) from wlf_private.damage_demands x where x.confirm_at is not null and x.sc_received_at is null) end);
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('build','2.5.4','supplierClaim',true);
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v254(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.catalog_before_v254() from public, anon, authenticated;
revoke all on function wlf_private.push_new_support_request() from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;

-- ---------------------------------------------------------------- check
select
  (select count(*) from jsonb_array_elements(wlf_private.catalog()) x where x->>'key' like 'supplier:%')=4 as supplier_permissions_ready,
  (select count(*) from information_schema.columns where table_schema='wlf_private' and table_name='damage_demands'
     and column_name in ('claim_at','confirm_at','sc_received_at'))=3 as supplier_columns_ready,
  exists(select 1 from pg_trigger where tgname='wlf_push_new_support_request') as support_push_ready,
  to_regprocedure('wlf_private.rpc_before_v254(text,jsonb)') is not null as v254_ready;


-- ==================== UPDATE_V255.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.5.5
--  * Supplier Claim: optional claim reference number (e.g. Arkel ST...),
--    entered when "Supplier Accepted Claim" is saved and editable until the
--    goods are Received; Super Admin can undo a Received (back to Pending).
--  * Troubleshooting: new controller MOTCUBE with "Error Solution"
--    (61 codes, English + Bangla) and the sub option "Permanent Error
--    Clearing". Super Admin can edit, add and delete like MOT / NICE3000+.
-- Run in Supabase > SQL Editor after v2.5.4 (UPDATE_V254.sql). Safe to run
-- twice (your edits to MOTCUBE entries are never overwritten).
-- Back up first. If an RLS warning appears, choose "Run without RLS".
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v254(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V254.sql (v2.5.4) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- supplier claim columns
alter table wlf_private.damage_demands
  add column if not exists claim_ref text,
  add column if not exists sc_undo_at timestamptz,
  add column if not exists sc_undo_name text;

create or replace function wlf_private.damage_demand_row(d wlf_private.damage_demands)
returns jsonb language sql stable set search_path='' as $$
  select jsonb_build_object(
    'id',d.request_id,'number',d.demand_no,'reference','DD-'||d.demand_no,
    'category',d.category,'requestReference',d.request_reference,'requesterName',d.requester_name,
    'project',d.project,'lift',d.lift_id,'controllers',d.controllers,'problemCategories',d.problem_categories,
    'itemName',d.item_name,'itemCode',d.item_code,'itemSpec',d.item_spec,'quantity',d.quantity,
    'status',case when d.received_at is null then 'Pending' else 'Received' end,
    'createdAt',d.created_at,'receivedAt',d.received_at,'receivedBy',d.received_name,
    'confirmedBy',d.confirmed_name,'durationMinutes',d.duration_minutes,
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

-- ---------------------------------------------------------------- MOTCUBE: permission tick in User Management
do $o$ begin
  if to_regprocedure('wlf_private.options_before_v255()') is null then
    alter function wlf_private.options() rename to options_before_v255;
  end if;
end $o$;
create or replace function wlf_private.options() returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.options_before_v255() || '[{"id":"group-motcube-error","controller":"MOTCUBE","kind":"error"}]'::jsonb
$$;

-- ---------------------------------------------------------------- RPC layer
do $layer$ begin
  if to_regprocedure('wlf_private.rpc_before_v255(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v255;
  end if;
end $layer$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}');
  u public.wlf_profiles;
  d wlf_private.damage_demands;
  tr public.wlf_troubleshooting;
  ref text;
  st text;
  act text;
  rev integer;
  v jsonb;
  opt_key text;
  result jsonb;
begin
  u := wlf_private.me();
  if u.id is null or u.status is distinct from 'Approved' then
    raise exception 'SESSION_EXPIRED: Account is pending approval or inactive';
  end if;

  -- ------------------------------------------------ Supplier Claim
  if a='confirmSupplierClaim' then
    if not (u.role='Super Admin' or 'supplier:confirm'=any(u.permissions)) then
      raise exception 'You do not have Supplier Confirmed access.';
    end if;
    ref := nullif(btrim(coalesce(p->>'reference','')),'');
    if length(coalesce(ref,''))>60 then raise exception 'Claim reference is too long (60 characters at most).'; end if;
    select * into d from wlf_private.damage_demands where request_id=nullif(p->>'id','')::uuid for update;
    if not found then raise exception 'Damage demand not found.'; end if;
    if d.claim_at is null then raise exception 'Mark "Claim Sent to Supplier" first.'; end if;
    if d.confirm_at is not null then raise exception 'Supplier Confirmed is already Yes. Refresh the list.'; end if;
    update wlf_private.damage_demands set confirm_at=now(),confirm_by=u.id,confirm_name=u.name,claim_ref=ref
      where request_id=d.request_id returning * into d;
    return wlf_private.damage_demand_detail(d);

  elsif a='saveSupplierReference' then
    if not (u.role='Super Admin' or 'supplier:confirm'=any(u.permissions)) then
      raise exception 'You do not have Supplier Confirmed access.';
    end if;
    ref := nullif(btrim(coalesce(p->>'reference','')),'');
    if length(coalesce(ref,''))>60 then raise exception 'Claim reference is too long (60 characters at most).'; end if;
    select * into d from wlf_private.damage_demands where request_id=nullif(p->>'id','')::uuid for update;
    if not found then raise exception 'Damage demand not found.'; end if;
    if d.confirm_at is null then raise exception 'Supplier Confirmed is not Yes for this demand.'; end if;
    if d.sc_received_at is not null then raise exception 'Goods are already Received. The reference can no longer be changed.'; end if;
    update wlf_private.damage_demands set claim_ref=ref where request_id=d.request_id returning * into d;
    return wlf_private.damage_demand_detail(d);

  elsif a='cancelSupplierClaim' then
    -- Super Admin only: undo a wrong Yes. Goods must not be Received (undo that first).
    if u.role<>'Super Admin' then raise exception 'Only the Super Admin can cancel a Supplier Claim.'; end if;
    st := coalesce(p->>'step','');
    if st not in ('claim','confirm') then raise exception 'Choose which step to cancel.'; end if;
    select * into d from wlf_private.damage_demands where request_id=nullif(p->>'id','')::uuid for update;
    if not found then raise exception 'Damage demand not found.'; end if;
    if d.sc_received_at is not null then raise exception 'Goods are already Received. Use "Undo Received" first.'; end if;
    if st='confirm' then
      update wlf_private.damage_demands set confirm_at=null,confirm_by=null,confirm_name=null,claim_ref=null
        where request_id=d.request_id returning * into d;
    else
      update wlf_private.damage_demands set claim_at=null,claim_by=null,claim_name=null,claim_supplier=null,claim_date=null,claim_note=null,
          confirm_at=null,confirm_by=null,confirm_name=null,claim_ref=null
        where request_id=d.request_id returning * into d;
    end if;
    return wlf_private.damage_demand_detail(d);

  elsif a='undoSupplierReceive' then
    if u.role<>'Super Admin' then raise exception 'Only the Super Admin can undo Received.'; end if;
    select * into d from wlf_private.damage_demands where request_id=nullif(p->>'id','')::uuid for update;
    if not found then raise exception 'Damage demand not found.'; end if;
    if d.sc_received_at is null then raise exception 'This Supplier Claim is not Received.'; end if;
    update wlf_private.damage_demands set sc_received_at=null,sc_received_by=null,sc_received_name=null,
        sc_undo_at=now(),sc_undo_name=u.name
      where request_id=d.request_id returning * into d;
    return wlf_private.damage_demand_detail(d);

  -- ------------------------------------------------ Troubleshooting: MOTCUBE
  elsif a='saveTroubleshootingEntry' and (p->>'controller')='MOTCUBE' then
    if u.role<>'Super Admin' then raise exception 'Permission denied'; end if;
    if coalesce(p->>'id','')!~'^[-a-zA-Z0-9]{6,100}$' or length(p::text)>40000 then raise exception 'Invalid troubleshooting entry'; end if;
    if p->>'kind'='procedure' then
      if coalesce(btrim(p->>'category'),'')='' then raise exception 'Subcategory name required'; end if;
      opt_key := 'procedure:'||lower(regexp_replace(p->>'category','[^a-zA-Z0-9ঀ-৿]+','','g'));
    else
      if coalesce(p->>'code','')!~'^H[0-9]+$' or coalesce(p->>'description','')='' then raise exception 'Code and description required'; end if;
      opt_key := p->>'code';
    end if;
    select * into tr from public.wlf_troubleshooting where id=p->>'id' for update;
    if found and not tr.deleted and coalesce(p->>'mutationId','')<>'' and tr.content->>'mutationId'=p->>'mutationId'
       and (tr.content-'revision'-'updatedAt'-'updatedBy')=(p-'revision'-'updatedAt'-'updatedBy') then
      return tr.content;
    end if;
    if found and (tr.deleted or tr.revision<>coalesce((p->>'revision')::integer,0)) then raise exception 'TB_CONFLICT: Entry changed'; end if;
    rev := coalesce(tr.revision,0)+1;
    v := p||jsonb_build_object('revision',rev,'updatedAt',now(),'updatedBy',u.email);
    insert into public.wlf_troubleshooting(id,controller,option_key,content,revision)
      values(p->>'id','MOTCUBE',opt_key,v,rev)
      on conflict(id) do update set content=excluded.content,revision=excluded.revision,controller=excluded.controller,option_key=excluded.option_key;
    return v;

  elsif a='logAction' and coalesce(args->>0,'') ~ '^Troubleshooting / MOTCUBE / .{1,180}$' then
    act := left(args->>0,220);
    if not exists(select 1 from public.wlf_troubleshooting t
        where not t.deleted and t.controller='MOTCUBE'
          and (case when t.content->>'kind'='procedure' then t.content->>'category' else 'Error Solution' end)=split_part(act,' / ',3)
          and (u.role<>'User' or (case when t.content->>'kind'='procedure' then 'tb:option:'||t.id else 'tb:MOTCUBE:error' end)=any(u.permissions))) then
      raise exception 'Permission denied';
    end if;
    insert into public.wlf_usage(actor,action,details) values(u.id,act,left(coalesce(args->>1,''),300));
    return 'true'::jsonb;
  end if;

  result := wlf_private.rpc_before_v255(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('build','2.5.5','motcube',true);
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v255(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.options_before_v255() from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

-- ---------------------------------------------------------------- MOTCUBE data (English + Bangla)
-- Inserted only when missing: anything you edit later is kept if this file is run again.
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h1','MOTCUBE','H1',$j${"id": "motcube-h1", "controller": "MOTCUBE", "kind": "error", "code": "H1", "description": "Fail to lock door. 140 signal is missed", "conditions": "After the door close command, signal 140 is still OFF within the time set in parameter \"7.9: DELAY BEFORE DOOR CLOSING RETRY\".", "solution": ["Increase the time value if it is set too low.", "Check the safety circuit."], "subcodes": [], "fields": [], "category": "", "parameters": ["7.9: DELAY BEFORE DOOR CLOSING RETRY"], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Door lock হয়নি। 140 signal পাওয়া যায়নি", "conditions": "Door close command দেওয়ার পর \"7.9: DELAY BEFORE DOOR CLOSING RETRY\" parameter-এ দেওয়া সময়ের মধ্যে 140 signal OFF থেকে গেলে এই error আসে।", "solution": ["সময়ের মান খুব কম দেওয়া থাকলে সেটা বাড়ান।", "Safety circuit check করুন।"], "src": {"d": "cd90b555", "c": "95f99043", "s": "102e50ec"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h2','MOTCUBE','H2',$j${"id": "motcube-h2", "controller": "MOTCUBE", "kind": "error", "code": "H2", "description": "Floor to floor max travel time elapsed", "conditions": "The car could not reach a new floor within the time set in parameter \"2.8: MAXIMUM TRAVEL TIME BETWEEN FLOORS\".", "solution": ["Increase the time value if it is set too low.", "If the value is already enough, check the ML1-ML2 signals while the car is moving."], "subcodes": [], "fields": [], "category": "", "parameters": ["2.8: MAXIMUM TRAVEL TIME BETWEEN FLOORS"], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Floor to floor সর্বোচ্চ travel time পার হয়ে গেছে", "conditions": "\"2.8: MAXIMUM TRAVEL TIME BETWEEN FLOORS\" parameter-এ দেওয়া সময়ের মধ্যে car নতুন floor-এ পৌঁছাতে না পারলে এই error আসে।", "solution": ["সময়ের মান কম দেওয়া থাকলে বাড়ান।", "মান যথেষ্ট থাকলে car চলার সময় ML1-ML2 signal check করুন।"], "src": {"d": "642244cf", "c": "c5ad5139", "s": "9477965f"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h3','MOTCUBE','H3',$j${"id": "motcube-h3", "controller": "MOTCUBE", "kind": "error", "code": "H3", "description": "Door is not closed for a long time", "conditions": "The door could not be closed (140 signal is OFF) within the time set in parameter \"7.7: DOOR OPEN ERROR\". The system goes to out of service.", "solution": ["Set the time long enough so that the error is not raised unnecessarily.", "If the error still appears although the doors are closed, check the door contacts and the 140 signal on the controller board."], "subcodes": [], "fields": [], "category": "", "parameters": ["7.7: DOOR OPEN ERROR"], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Door অনেকক্ষণ ধরে close হচ্ছে না", "conditions": "\"7.7: DOOR OPEN ERROR\" parameter-এ দেওয়া সময়ের মধ্যে door close না হলে (140 signal OFF) এই error আসে এবং system out of service-এ চলে যায়।", "solution": ["অপ্রয়োজনে error না আসার জন্য সময়ের মান যথেষ্ট রাখুন।", "Door বন্ধ থাকার পরও error আসলে door contacts এবং controller board-এর 140 signal check করুন।"], "src": {"d": "9c179e61", "c": "fab86a9e", "s": "17f4e246"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h4','MOTCUBE','H4',$j${"id": "motcube-h4", "controller": "MOTCUBE", "kind": "error", "code": "H4", "description": "Car can't hold. Please check motor parameters", "conditions": "During auto tuning, the motor turned more than a certain value.", "solution": ["Check the motor parameters."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Car hold করতে পারছে না। Motor parameters check করুন", "conditions": "Auto tuning-এর সময় motor নির্দিষ্ট মানের বেশি ঘুরে গেলে এই error আসে।", "solution": ["Motor parameters check করুন।"], "src": {"d": "7c7ec08e", "c": "1c2a3cb8", "s": "3f0c7e0d"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h5','MOTCUBE','H5',$j${"id": "motcube-h5", "controller": "MOTCUBE", "kind": "error", "code": "H5", "description": "Both limit switches UP & DOWN are open", "conditions": "Both limit switches are in OFF position at the same time. Under normal circumstances one of them can be OFF, but at least one of them must be ON. According to the manual, if the car is at the bottom floor 818 is ON, and if the car is at the top floor 817 is ON.", "solution": ["Check the magnetic switches, the magnets and their order."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "UP ও DOWN দুটি limit switch-ই open", "conditions": "দুটি limit switch একই সময়ে OFF position-এ থাকলে এই error আসে। স্বাভাবিক অবস্থায় একটি OFF থাকতে পারে, কিন্তু অন্তত একটি ON থাকতে হবে। Manual অনুযায়ী car bottom floor-এ থাকলে 818 ON এবং top floor-এ থাকলে 817 ON থাকে।", "solution": ["Magnetic switch, magnet এবং তাদের order (বসানোর ক্রম) check করুন।"], "src": {"d": "ffad802a", "c": "bef12e08", "s": "e3a19741"}}, "sourceNote": "Source manual inconsistency: H5 says 818 is ON at the bottom floor and 817 at the top floor, while H6/H7 say 818 is the top-floor and 817 the bottom-floor magnet. Verify on site before relying on H5 wording. / Source manual-এ অসঙ্গতি: H5-এ বলা আছে bottom floor-এ 818 ও top floor-এ 817 ON থাকে, কিন্তু H6/H7 অনুযায়ী 818 top floor ও 817 bottom floor-এর magnet। H5-এর বক্তব্য site-এ যাচাই করে নিন।"}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h6','MOTCUBE','H6',$j${"id": "motcube-h6", "controller": "MOTCUBE", "kind": "error", "code": "H6", "description": "Top limit switch cuts off while running down", "conditions": "818 magnets are used at the top floor, and the 818 signal can turn OFF only while going in the up direction. If it turns OFF while going down, this error is raised.", "solution": ["Make sure the red and white side of the round magnets are put in the correct order."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Down চলার সময় top limit switch cut off হয়েছে", "conditions": "Top floor-এ 818 magnet ব্যবহার হয় এবং 818 signal শুধু up direction-এ যাওয়ার সময় OFF হতে পারে। Down যাওয়ার সময় OFF হলে এই error আসে।", "solution": ["Round magnet-এর red ও white side সঠিক order-এ বসানো আছে কিনা নিশ্চিত করুন।"], "src": {"d": "964d72d7", "c": "85c1eed5", "s": "75ae33d1"}}, "sourceNote": "Source manual uses 'red and white side' of the round magnets in H6/H7 but 'red and black side' in the installation section; the installation section (red/black) is likely correct. / H6/H7-এ round magnet-এর 'red and white side' লেখা আছে, কিন্তু installation section-এ 'red and black side'; সম্ভবত installation section (red/black) সঠিক।"}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h7','MOTCUBE','H7',$j${"id": "motcube-h7", "controller": "MOTCUBE", "kind": "error", "code": "H7", "description": "Bottom limit switch cuts off while running up", "conditions": "817 magnets are used at the bottom floor, and the 817 signal can turn OFF only while going in the down direction. If it turns OFF while going up, this error is raised.", "solution": ["Make sure the red and white side of the round magnets are put in the correct order."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Up চলার সময় bottom limit switch cut off হয়েছে", "conditions": "Bottom floor-এ 817 magnet ব্যবহার হয় এবং 817 signal শুধু down direction-এ যাওয়ার সময় OFF হতে পারে। Up যাওয়ার সময় OFF হলে এই error আসে।", "solution": ["Round magnet-এর red ও white side সঠিক order-এ বসানো আছে কিনা নিশ্চিত করুন।"], "src": {"d": "5bd4866e", "c": "cccd5cc5", "s": "75ae33d1"}}, "sourceNote": "Source manual uses 'red and white side' of the round magnets in H6/H7 but 'red and black side' in the installation section; the installation section (red/black) is likely correct. / H6/H7-এ round magnet-এর 'red and white side' লেখা আছে, কিন্তু installation section-এ 'red and black side'; সম্ভবত installation section (red/black) সঠিক।"}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h8','MOTCUBE','H8',$j${"id": "motcube-h8", "controller": "MOTCUBE", "kind": "error", "code": "H8", "description": "Low DC bus voltage", "conditions": "The mains supply is lower than the working voltage.", "solution": ["Check the mains supply at the L1, L2, L3 inputs."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "DC bus voltage কম", "conditions": "Mains supply working voltage-এর চেয়ে কম হলে এই error আসে।", "solution": ["L1, L2, L3 input-এ mains supply check করুন।"], "src": {"d": "77aaf3a4", "c": "29164c0b", "s": "383c8b3a"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h9','MOTCUBE','H9',$j${"id": "motcube-h9", "controller": "MOTCUBE", "kind": "error", "code": "H9", "description": "High DC bus voltage", "conditions": "The DC-bus voltage is higher than the limit voltage. This happens when the mains supply rises above a certain value.", "solution": ["Check the mains supply at the L1, L2, L3 inputs. Phase to phase voltage should not be more than 440V.", "Check the brake resistor connections."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "DC bus voltage বেশি", "conditions": "DC-bus voltage limit voltage-এর চেয়ে বেশি হলে এই error আসে। Mains supply একটি নির্দিষ্ট মানের উপরে উঠলে এটি হয়।", "solution": ["L1, L2, L3 input-এ mains supply check করুন। Phase to phase voltage 440V-এর বেশি হওয়া উচিত নয়।", "Brake resistor-এর connection check করুন।"], "src": {"d": "8e57fa70", "c": "4f848cf0", "s": "6991ddbe"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h10','MOTCUBE','H10',$j${"id": "motcube-h10", "controller": "MOTCUBE", "kind": "error", "code": "H10", "description": "KRC check back error", "conditions": "The brake position is monitored over the KRC input. The KRC signal does not behave as expected.", "solution": ["Check the KRC signal on MOTCUBE. While the car is standing still it should be 24V. When the car starts moving, the signal should be cut."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "KRC check back error", "conditions": "Brake-এর position KRC input দিয়ে monitor করা হয়। KRC signal প্রত্যাশিত অবস্থায় না থাকলে এই error আসে।", "solution": ["MOTCUBE-এর KRC signal check করুন। Car দাঁড়িয়ে থাকার সময় এটি 24V থাকা উচিত। Car চলা শুরু করলে signal cut হওয়া উচিত।"], "src": {"d": "1ee788c4", "c": "827afafe", "s": "e48c8172"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h11','MOTCUBE','H11',$j${"id": "motcube-h11", "controller": "MOTCUBE", "kind": "error", "code": "H11", "description": "ML1 & ML2 signals short circuit to each other", "conditions": "ML1 and ML2 signals must turn ON with a small time difference between them. They are not allowed to turn ON or OFF at the same time. If this happens, this error is raised.", "solution": ["Check the distance of the magnetic switches. It should be 5 cm.", "The distance from the magnetic switch to the door zone ribbon magnet should be 1-2 cm.", "The common of the magnetic switches should be connected to MLO.", "Check the ML1 and ML2 order."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "ML1 ও ML2 signal পরস্পর short circuit", "conditions": "ML1 ও ML2 signal-এর মধ্যে সামান্য সময়ের ব্যবধানে ON হওয়া উচিত। দুটি একই সময়ে ON বা OFF হওয়া গ্রহণযোগ্য নয়। এমন হলে এই error আসে।", "solution": ["Magnetic switch-দের মধ্যে দূরত্ব check করুন। এটি 5 cm হওয়া উচিত।", "Magnetic switch থেকে door zone ribbon magnet-এর দূরত্ব 1-2 cm হওয়া উচিত।", "Magnetic switch-দের common MLO-তে connect থাকতে হবে।", "ML1 ও ML2-এর order check করুন।"], "src": {"d": "afb845be", "c": "a394e9c2", "s": "c213aedd"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h12','MOTCUBE','H12',$j${"id": "motcube-h12", "controller": "MOTCUBE", "kind": "error", "code": "H12", "description": "Door bridging relays SR1 & SR3 don't pick up", "conditions": "Door bridging relays SR1 and SR3 do not pick up.", "solution": ["Check ML1-ML2."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Door bridging relay SR1 ও SR3 pick up করছে না", "conditions": "Door bridging relay SR1 ও SR3 pick up করছে না।", "solution": ["ML1-ML2 check করুন।"], "src": {"d": "39fcad41", "c": "8270ef14", "s": "65206f33"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h13','MOTCUBE','H13',$j${"id": "motcube-h13", "controller": "MOTCUBE", "kind": "error", "code": "H13", "description": "Door bridging relays SR1 or SR3 don't drop", "conditions": "Door bridging relay SR1 or SR3 does not drop.", "solution": ["Check ML1-ML2."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Door bridging relay SR1 বা SR3 drop করছে না", "conditions": "Door bridging relay SR1 বা SR3 drop করছে না।", "solution": ["ML1-ML2 check করুন।"], "src": {"d": "511b9aa3", "c": "9045375a", "s": "65206f33"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h14','MOTCUBE','H14',$j${"id": "motcube-h14", "controller": "MOTCUBE", "kind": "error", "code": "H14", "description": "Door bridging disabled but 140P signal still exists", "conditions": "The 140P signal is still ON after the door bridging is terminated.", "solution": ["Make sure there is no bridge in the safety circuit.", "The connections must be done correctly as shown in the electrical diagram."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Door bridging disabled কিন্তু 140P signal এখনও আছে", "conditions": "Door bridging শেষ হওয়ার পরও 140P signal ON থাকলে এই error আসে।", "solution": ["Safety circuit-এ কোনো bridge নেই তা নিশ্চিত করুন।", "Electrical diagram অনুযায়ী connection সঠিকভাবে করা আছে কিনা দেখুন।"], "src": {"d": "60ca5577", "c": "8a415176", "s": "a900e37c"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h15','MOTCUBE','H15',$j${"id": "motcube-h15", "controller": "MOTCUBE", "kind": "error", "code": "H15", "description": "L1, L2, L3 mains power supply failure", "conditions": "The required voltage could not be read from the L1-L2-L3 inputs.", "solution": ["Measure the phase to phase AC voltages directly on the device.", "If the error is still given although each measurement is correct, the device may be broken down."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "L1, L2, L3 mains power supply failure", "conditions": "L1-L2-L3 input থেকে প্রয়োজনীয় voltage read করা না গেলে এই error আসে।", "solution": ["Device-এর উপরে সরাসরি phase to phase AC voltage measure করুন।", "সব measurement ঠিক থাকার পরও error আসলে device নষ্ট হয়ে থাকতে পারে।"], "src": {"d": "d5f412df", "c": "66886a20", "s": "8a474908"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h16','MOTCUBE','H16',$j${"id": "motcube-h16", "controller": "MOTCUBE", "kind": "error", "code": "H16", "description": "Motor can not spin in evacuation mode", "conditions": "The motor could not be moved during evacuation.", "solution": ["UPS power must be enough.", "Check that the batteries are full."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Evacuation mode-এ motor ঘুরছে না", "conditions": "Evacuation-এর সময় motor নড়াতে না পারলে এই error আসে।", "solution": ["UPS power যথেষ্ট থাকতে হবে।", "Battery full আছে কিনা check করুন।"], "src": {"d": "5ed1d4ce", "c": "aaa17619", "s": "301ca0ec"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h17','MOTCUBE','H17',$j${"id": "motcube-h17", "controller": "MOTCUBE", "kind": "error", "code": "H17", "description": "PTC signal open. Motor over heated", "conditions": "The motor PTC value is above the threshold level.", "solution": ["When parameter \"5.24: PTC TEMPERATURE MONITORING\" is set to \"ENABLED\", check the PTC circuit. In this way, find the component that opens the serial PTC circuit."], "subcodes": [], "fields": [], "category": "", "parameters": ["5.24: PTC TEMPERATURE MONITORING"], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "PTC signal open। Motor over heated", "conditions": "Motor PTC value threshold level-এর উপরে গেলে এই error আসে।", "solution": ["\"5.24: PTC TEMPERATURE MONITORING\" parameter \"ENABLED\" থাকলে PTC circuit check করুন। এভাবে serial PTC circuit যে component open করছে সেটি খুঁজে বের করুন।"], "src": {"d": "8de0be56", "c": "ce398a34", "s": "43149781"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h18','MOTCUBE','H18',$j${"id": "motcube-h18", "controller": "MOTCUBE", "kind": "error", "code": "H18", "description": "DIP switch configuration error", "conditions": "The DIP switch configuration is wrong.", "solution": ["Contact the R&I team when you come across this error."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": true, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "DIP switch configuration error", "conditions": "DIP switch configuration ভুল থাকলে এই error আসে।", "solution": ["এই error আসলে R&I team-এর সাথে যোগাযোগ করুন।"], "src": {"d": "3bdbfe2c", "c": "8258ad62", "s": "62f047a0"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h19','MOTCUBE','H19',$j${"id": "motcube-h19", "controller": "MOTCUBE", "kind": "error", "code": "H19", "description": "Same group ID name used on controllers", "conditions": "The ID numbers of the lifts in the group are entered as the same in the parameter menu.", "solution": ["Select the \"2.21: GROUP IDENTITY\" parameter correctly. If one is selected as Controller-A, the other one must be Controller-B."], "subcodes": [], "fields": [], "category": "", "parameters": ["2.21: GROUP IDENTITY"], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Controller-দের একই Group ID name ব্যবহার করা হয়েছে", "conditions": "Group-এর lift-গুলোর ID number parameter menu-তে একই দেওয়া হলে এই error আসে।", "solution": ["\"2.21: GROUP IDENTITY\" parameter সঠিকভাবে select করুন। একটি Controller-A হলে অন্যটি অবশ্যই Controller-B হতে হবে।"], "src": {"d": "e137e993", "c": "051c7714", "s": "802e77b2"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h21','MOTCUBE','H21',$j${"id": "motcube-h21", "controller": "MOTCUBE", "kind": "error", "code": "H21", "description": "Drive over current error", "conditions": "The current value is over the nominal current value.", "solution": ["The power of the device may have been selected too low for the motor. Check that the capacity of the device is suitable for the motor.", "If this error is raised in open loop, adjust the \"5.17: MOTOR V/F MIDDLE VOLTAGE\" and \"5.19: MOTOR V/F MINIMUM VOLTAGE\" parameters that were calculated during auto tune.", "If it works correctly in open loop but not in closed loop, there may be a problem with the encoder. Check the encoder direction, connections, supply and mounting."], "subcodes": [], "fields": [], "category": "", "parameters": ["5.17: MOTOR V/F MIDDLE VOLTAGE", "5.19: MOTOR V/F MINIMUM VOLTAGE"], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Drive over current error", "conditions": "Current value nominal current value-এর চেয়ে বেশি হলে এই error আসে।", "solution": ["Motor-এর তুলনায় device-এর power কম select করা হয়ে থাকতে পারে। Device-এর capacity motor-এর জন্য উপযুক্ত কিনা check করুন।", "Open loop-এ এই error আসলে auto tune-এর সময় calculate হওয়া \"5.17: MOTOR V/F MIDDLE VOLTAGE\" ও \"5.19: MOTOR V/F MINIMUM VOLTAGE\" parameter ঠিকভাবে adjust করুন।", "Open loop-এ ঠিকভাবে চললেও closed loop-এ না চললে encoder-এ সমস্যা থাকতে পারে। Encoder direction, connection, supply ও mounting check করুন।"], "src": {"d": "e73e63f6", "c": "0fa13125", "s": "d6737118"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h22','MOTCUBE','H22',$j${"id": "motcube-h22", "controller": "MOTCUBE", "kind": "error", "code": "H22", "description": "Service time overflow", "conditions": "If parameter \"2.39: MAINTENANCE TIME CONTROL\" is set to \"ENABLED\", this error is raised after the maintenance time is over. It is a permanent error and the lift will be blocked until the permanent error clearing procedure is applied.", "solution": ["Increase the \"2.40: MAINTENANCE TIME\" parameter.", "Re-arrange the date (dd/mm/yy hh:mm).", "Apply the permanent error clearing procedure (see Permanent Error Clearing section)."], "subcodes": [], "fields": [], "category": "", "parameters": ["2.39: MAINTENANCE TIME CONTROL", "2.40: MAINTENANCE TIME"], "permanent": true, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Service time overflow", "conditions": "\"2.39: MAINTENANCE TIME CONTROL\" parameter \"ENABLED\" থাকলে maintenance time শেষ হওয়ার পর এই error আসে। এটি একটি permanent error; permanent error clearing procedure না করা পর্যন্ত lift block থাকবে।", "solution": ["\"2.40: MAINTENANCE TIME\" parameter-এর মান বাড়ান।", "Date আবার ঠিক করুন (dd/mm/yy hh:mm)।", "Permanent error clearing procedure করুন (Permanent Error Clearing section দেখুন)।"], "src": {"d": "7c4c178d", "c": "b2a21407", "s": "c36eee72"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h23','MOTCUBE','H23',$j${"id": "motcube-h23", "controller": "MOTCUBE", "kind": "error", "code": "H23", "description": "Over speed error", "conditions": "The car speed is above the nominal value.", "solution": ["Check the encoder connections.", "Check the motor parameters.", "The load balance of the lift must be correct. Check it by adding half load inside the car.", "The Speed-PID gain parameters under \"6: PID SETTINGS\" may be adjusted.", "Check the safety circuit. If the safety circuit suddenly turns OFF while the car is moving, the car may speed up."], "subcodes": [], "fields": [], "category": "", "parameters": ["6: PID SETTINGS"], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Over speed error", "conditions": "Car speed nominal value-এর চেয়ে বেশি হলে এই error আসে।", "solution": ["Encoder connection check করুন।", "Motor parameters check করুন।", "Lift-এর load balance সঠিক হতে হবে। Car-এর ভিতরে half load দিয়ে load balance check করুন।", "\"6: PID SETTINGS\"-এর অধীনে Speed-PID gain parameter adjust করতে হতে পারে।", "Safety circuit check করুন। Car চলার সময় হঠাৎ safety circuit OFF হলে car-এর speed বেড়ে যেতে পারে।"], "src": {"d": "6ddc2b54", "c": "0b2374d4", "s": "83257cf3"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h24','MOTCUBE','H24',$j${"id": "motcube-h24", "controller": "MOTCUBE", "kind": "error", "code": "H24", "description": "UCM detection error", "conditions": "While the car is waiting at the floor level with its doors open, it moves out of the door zone magnet. It is a permanent error and the lift will be blocked until the permanent error clearing procedure is applied.", "solution": ["Check the ML1-ML2 magnetic switches.", "Apply the permanent error clearing procedure (see Permanent Error Clearing section)."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": true, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "UCM detection error", "conditions": "Car floor level-এ door open অবস্থায় দাঁড়িয়ে থাকার সময় door zone magnet থেকে বেরিয়ে গেলে এই error আসে। এটি একটি permanent error; permanent error clearing procedure না করা পর্যন্ত lift block থাকবে।", "solution": ["ML1-ML2 magnetic switch check করুন।", "Permanent error clearing procedure করুন (Permanent Error Clearing section দেখুন)।"], "src": {"d": "a484e311", "c": "ef590704", "s": "52606a73"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h25','MOTCUBE','H25',$j${"id": "motcube-h25", "controller": "MOTCUBE", "kind": "error", "code": "H25", "description": "EN signal does not exist", "conditions": "In systems with a synchronous motor, the \"EN\" signal does not turn ON when the motor starts moving.", "solution": ["After the move command, the \"EN\" input on MOTCUBE should be 24V. While stopping, that signal should be cut."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "EN signal নেই", "conditions": "Synchronous motor-যুক্ত system-এ motor চলা শুরু করার সময় \"EN\" signal ON না হলে এই error আসে।", "solution": ["Move command-এর পর MOTCUBE-এর \"EN\" input 24V হওয়া উচিত। থামার সময় signal cut হওয়া উচিত।"], "src": {"d": "a6979661", "c": "fbc9562c", "s": "693c77d4"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h26','MOTCUBE','H26',$j${"id": "motcube-h26", "controller": "MOTCUBE", "kind": "error", "code": "H26", "description": "Brake check back error", "conditions": "When the motor brake is in stop position there is no 24V signal on the input, or there is still a 24V signal when the car starts moving. In synchronous motors, the brake microswitches are monitored over MOTCUBE. When \"5.23: MECHANICAL BRAKE MONITORING\" is \"ENABLED\", there should be a 24V signal on the monitoring input when the car stops, and the signal must be cut while the car is moving. If the same error is repeated 2 times, it becomes a permanent error and the lift will be blocked until the permanent error clearing procedure is applied.", "solution": ["Check the brake microswitch connections.", "Apply the permanent error clearing procedure if it has become permanent (see Permanent Error Clearing section)."], "subcodes": [], "fields": [], "category": "", "parameters": ["5.23: MECHANICAL BRAKE MONITORING"], "permanent": true, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Brake check back error", "conditions": "Motor brake stop position-এ থাকার সময় input-এ 24V signal না থাকলে, অথবা car চলা শুরু করার সময়ও 24V signal থাকলে এই error আসে। Synchronous motor-এ brake microswitch MOTCUBE দিয়ে monitor করা হয়। \"5.23: MECHANICAL BRAKE MONITORING\" \"ENABLED\" থাকলে car থামলে monitoring input-এ 24V থাকতে হবে এবং car চলার সময় signal cut হতে হবে। একই error 2 বার আসলে এটি permanent error হয়ে যায় এবং permanent error clearing procedure না করা পর্যন্ত lift block থাকবে।", "solution": ["Brake microswitch connection check করুন।", "Error permanent হয়ে গেলে permanent error clearing procedure করুন (Permanent Error Clearing section দেখুন)।"], "src": {"d": "5e5e1e0d", "c": "2f0850c9", "s": "3e0f9be8"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h27','MOTCUBE','H27',$j${"id": "motcube-h27", "controller": "MOTCUBE", "kind": "error", "code": "H27", "description": "DC bus voltage exceeded critical level", "conditions": "The DC bus level has reached critical values.", "solution": ["Check the L1, L2, L3 mains supply.", "Check the brake resistor and its connections."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "DC bus voltage critical level ছাড়িয়ে গেছে", "conditions": "DC bus level critical মানে পৌঁছালে এই error আসে।", "solution": ["L1, L2, L3 mains supply check করুন।", "Brake resistor ও তার connection check করুন।"], "src": {"d": "fc0f662e", "c": "ec97901a", "s": "7d779a1c"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h28','MOTCUBE','H28',$j${"id": "motcube-h28", "controller": "MOTCUBE", "kind": "error", "code": "H28", "description": "Door safety circuits are bridged", "conditions": "The \"DOOR OPEN\" relay is activated by the controller when the car stops at the floor level. If the safety circuit (130-140) is not cut after this relay is activated, this error is raised. It is a permanent error and the lift will be blocked until the permanent error clearing procedure is applied.", "solution": ["Check the safety circuit. When the doors are opened, the safety circuit signals should be cut.", "Apply the permanent error clearing procedure (see Permanent Error Clearing section)."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": true, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Door safety circuit bridge করা আছে", "conditions": "Car floor level-এ থামলে controller \"DOOR OPEN\" relay activate করে। এই relay activate হওয়ার পরও safety circuit (130-140) cut না হলে এই error আসে। এটি একটি permanent error; permanent error clearing procedure না করা পর্যন্ত lift block থাকবে।", "solution": ["Safety circuit check করুন। Door খুললে safety circuit signal cut হতে হবে।", "Permanent error clearing procedure করুন (Permanent Error Clearing section দেখুন)।"], "src": {"d": "afaad384", "c": "62a08ceb", "s": "c4e0d824"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h29','MOTCUBE','H29',$j${"id": "motcube-h29", "controller": "MOTCUBE", "kind": "error", "code": "H29", "description": "Low speed error", "conditions": "The car speed is lower than the nominal value. The motor cannot reach the desired speed.", "solution": ["Check the motor parameters and the encoder connections.", "Check the load balance by adding half load inside the car.", "Adjust the speed PID gains under \"6: PID SETTINGS\".", "In asynchronous machines, if there is no error in open loop operation, check the encoder and the ENCI board connections."], "subcodes": [], "fields": [], "category": "", "parameters": ["6: PID SETTINGS"], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Low speed error", "conditions": "Car speed nominal value-এর চেয়ে কম হলে এই error আসে। Motor প্রয়োজনীয় speed-এ পৌঁছাতে পারছে না।", "solution": ["Motor parameters ও encoder connection check করুন।", "Car-এর ভিতরে half load দিয়ে load balance check করুন।", "\"6: PID SETTINGS\"-এর speed PID gain adjust করুন।", "Asynchronous machine-এ open loop operation-এ error না থাকলে encoder ও ENCI board-এর connection check করুন।"], "src": {"d": "daf0d2ca", "c": "f07cf355", "s": "0a4cc7cf"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h30','MOTCUBE','H30',$j${"id": "motcube-h30", "controller": "MOTCUBE", "kind": "error", "code": "H30", "description": "ML1, ML2 signal sequence in reverse", "conditions": "While the car is moving up, ML1 signal is activated first, or while the car is moving down, ML2 signal is activated first. It is a permanent error and the lift will be blocked until the permanent error clearing procedure is applied.", "solution": ["Check the connections of the magnetic switches.", "Apply the permanent error clearing procedure (see Permanent Error Clearing section)."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": true, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "ML1, ML2 signal sequence উল্টো", "conditions": "Car up direction-এ চলার সময় প্রথমে ML1 signal activate হলে, অথবা down direction-এ চলার সময় প্রথমে ML2 signal activate হলে এই error আসে। এটি একটি permanent error; permanent error clearing procedure না করা পর্যন্ত lift block থাকবে।", "solution": ["Magnetic switch-এর connection check করুন।", "Permanent error clearing procedure করুন (Permanent Error Clearing section দেখুন)।"], "src": {"d": "e6b0796c", "c": "148fd700", "s": "0cf60314"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h31','MOTCUBE','H31',$j${"id": "motcube-h31", "controller": "MOTCUBE", "kind": "error", "code": "H31", "description": "Counted door zone number is wrong", "conditions": "During shaft learning, the number of ribbon magnets in the shaft is not the same as the number of floors parameter.", "solution": ["Check the \"2.3: NUMBER OF FLOORS\" parameter.", "Check the number of 30 cm ribbon magnets in the shaft."], "subcodes": [], "fields": [], "category": "", "parameters": ["2.3: NUMBER OF FLOORS"], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Count করা door zone সংখ্যা ভুল", "conditions": "Shaft learning-এর সময় shaft-এর ribbon magnet সংখ্যা number of floors parameter-এর সাথে না মিললে এই error আসে।", "solution": ["\"2.3: NUMBER OF FLOORS\" parameter check করুন।", "Shaft-এ 30 cm ribbon magnet-এর সংখ্যা check করুন।"], "src": {"d": "0bd198fd", "c": "18edb665", "s": "8ee98fcc"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h32','MOTCUBE','H32',$j${"id": "motcube-h32", "controller": "MOTCUBE", "kind": "error", "code": "H32", "description": "817/818 switch activated in wrong direction", "conditions": "While the car is moving up, the 817 signal turns from ON to OFF, or while the car is moving down, the 818 signal turns from ON to OFF.", "solution": ["If the error occurs during up movement, check 817. If it occurs during down movement, check 818.", "There may be a cut or short circuit in the 817, 818 signals.", "There may be a problem with the 817, 818 connection cables.", "Check the motor direction by giving up and down moves in inspection mode."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "817/818 switch ভুল direction-এ activate হয়েছে", "conditions": "Car up direction-এ চলার সময় 817 signal ON থেকে OFF হলে, অথবা down direction-এ চলার সময় 818 signal ON থেকে OFF হলে এই error আসে।", "solution": ["Up যাওয়ার সময় error আসলে 817 check করুন। Down যাওয়ার সময় error আসলে 818 check করুন।", "817, 818 signal-এ cut বা short circuit থাকতে পারে।", "817, 818 connection cable-এ সমস্যা থাকতে পারে।", "Inspection mode-এ up ও down move দিয়ে motor direction check করুন।"], "src": {"d": "b413054f", "c": "c64259ac", "s": "2a5738a6"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h33','MOTCUBE','H33',$j${"id": "motcube-h33", "controller": "MOTCUBE", "kind": "error", "code": "H33", "description": "Shaft encoder direction reverse", "conditions": "The shaft encoder direction is reversed.", "solution": ["Check the shaft encoder connections."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Shaft encoder direction উল্টো", "conditions": "Shaft encoder-এর direction উল্টো হলে এই error আসে।", "solution": ["Shaft encoder connection check করুন।"], "src": {"d": "570cd166", "c": "628642df", "s": "d173d36d"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h34','MOTCUBE','H34',$j${"id": "motcube-h34", "controller": "MOTCUBE", "kind": "error", "code": "H34", "description": "No encoder signal", "conditions": "No encoder signal is detected.", "solution": ["Check the encoder connections."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Encoder signal নেই", "conditions": "Encoder signal পাওয়া না গেলে এই error আসে।", "solution": ["Encoder connection check করুন।"], "src": {"d": "43ea7b4c", "c": "b782c2ec", "s": "1149c575"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h35','MOTCUBE','H35',$j${"id": "motcube-h35", "controller": "MOTCUBE", "kind": "error", "code": "H35", "description": "Speed governor monitoring error", "conditions": "The position of the overspeed governor is monitored over the normally closed contact on MOTCUBE, and an unexpected signal position is detected.", "solution": ["When \"2.10: OSG COIL CONTROL\" is \"ENABLED\", check the \"SGC\" monitor input. While the car is moving there should be no signal here. While standing still there should be 24V."], "subcodes": [], "fields": [], "category": "", "parameters": ["2.10: OSG COIL CONTROL"], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Speed governor monitoring error", "conditions": "Overspeed governor-এর position MOTCUBE-এর normally closed contact দিয়ে monitor করা হয়। অপ্রত্যাশিত signal position পাওয়া গেলে এই error আসে।", "solution": ["\"2.10: OSG COIL CONTROL\" \"ENABLED\" থাকলে \"SGC\" monitor input check করুন। Car চলার সময় এখানে কোনো signal থাকা উচিত নয়। Car দাঁড়িয়ে থাকলে 24V থাকা উচিত।"], "src": {"d": "7a739a1c", "c": "1b2be85e", "s": "1f1becb6"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h36','MOTCUBE','H36',$j${"id": "motcube-h36", "controller": "MOTCUBE", "kind": "error", "code": "H36", "description": "IPM error, transistor short circuit", "conditions": "There may be a short circuit in the power unit inside the motor driver. This error may be given when the car stops suddenly.", "solution": ["The device itself may be faulty. Contact the R&I team if the error persists."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": true, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "IPM error, transistor short circuit", "conditions": "Motor driver-এর ভিতরের power unit-এ short circuit থাকতে পারে। Car হঠাৎ থেমে গেলে এই error আসতে পারে।", "solution": ["Device নিজেই faulty হতে পারে। Error থেকে গেলে R&I team-এর সাথে যোগাযোগ করুন।"], "src": {"d": "1acc777b", "c": "aa5b4555", "s": "39ad4e1a"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h37','MOTCUBE','H37',$j${"id": "motcube-h37", "controller": "MOTCUBE", "kind": "error", "code": "H37", "description": "IPM error, drive supply under voltage", "conditions": "There may be a problem with the IPM supply circuit inside the motor driver.", "solution": ["Contact the R&I team if the error persists."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": true, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "IPM error, drive supply under voltage", "conditions": "Motor driver-এর ভিতরের IPM supply circuit-এ সমস্যা থাকতে পারে।", "solution": ["Error থেকে গেলে R&I team-এর সাথে যোগাযোগ করুন।"], "src": {"d": "c4301204", "c": "c5a21040", "s": "89c845cd"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h38','MOTCUBE','H38',$j${"id": "motcube-h38", "controller": "MOTCUBE", "kind": "error", "code": "H38", "description": "IPM error, IPM over heated", "conditions": "The temperature of the power unit inside the motor driver has increased too much.", "solution": ["Make sure the device is selected correctly according to the motor."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "IPM error, IPM over heated", "conditions": "Motor driver-এর ভিতরের power unit-এর temperature অতিরিক্ত বেড়ে গেলে এই error আসে।", "solution": ["Motor অনুযায়ী device সঠিকভাবে select করা হয়েছে কিনা নিশ্চিত করুন।"], "src": {"d": "3ee65c18", "c": "b522a49c", "s": "5512827c"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h39','MOTCUBE','H39',$j${"id": "motcube-h39", "controller": "MOTCUBE", "kind": "error", "code": "H39", "description": "Motor encoder direction wrong", "conditions": "The encoder connections have been made reversed.", "solution": ["Change the encoder direction from the menu.", "For synchronous machines, when the encoder direction is changed, a new auto tune process must be performed."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Motor encoder direction ভুল", "conditions": "Encoder connection উল্টো করা হলে এই error আসে।", "solution": ["Menu থেকে encoder direction পরিবর্তন করুন।", "Synchronous machine-এ encoder direction পরিবর্তন করলে নতুন করে auto tune করতে হবে।"], "src": {"d": "33db6818", "c": "06857688", "s": "fe2b00d8"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h40','MOTCUBE','H40',$j${"id": "motcube-h40", "controller": "MOTCUBE", "kind": "error", "code": "H40", "description": "Firmware of MDC is invalid", "conditions": "The MDC firmware is invalid.", "solution": ["The MDC firmware needs to be updated."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "MDC-এর firmware invalid", "conditions": "MDC firmware invalid হলে এই error আসে।", "solution": ["MDC firmware update করতে হবে।"], "src": {"d": "22be7ef4", "c": "4a488fc6", "s": "15f75d91"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h41','MOTCUBE','H41',$j${"id": "motcube-h41", "controller": "MOTCUBE", "kind": "error", "code": "H41", "description": "No communication with FX-Cube. Check connection and firmware", "conditions": "The device could not communicate with the car top FX-Cube board.", "solution": ["The FX-Cube firmware needs to be updated.", "During installation, if the inspection box is not connected, make sure the operation mode parameter is selected correctly."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "FX-Cube-এর সাথে communication নেই। Connection ও firmware check করুন", "conditions": "Device car top-এর FX-Cube board-এর সাথে communicate করতে না পারলে এই error আসে।", "solution": ["FX-Cube firmware update করতে হবে।", "Installation-এর সময় inspection box connect না থাকলে operation mode parameter সঠিকভাবে select করুন।"], "src": {"d": "c11c3b50", "c": "6a2c188b", "s": "dac14818"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h42','MOTCUBE','H42',$j${"id": "motcube-h42", "controller": "MOTCUBE", "kind": "error", "code": "H42", "description": "No communication with ENCA encoder board", "conditions": "The device could not communicate with the ENCA board.", "solution": ["Check the cable between ENCA and MOTCUBE.", "The LEDs on the ENCA board should change their position for correct operation.", "There may be a problem with the encoder type selected from the menu, or with the encoder supply."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "ENCA encoder board-এর সাথে communication নেই", "conditions": "Device ENCA board-এর সাথে communicate করতে না পারলে এই error আসে।", "solution": ["ENCA ও MOTCUBE-এর মধ্যে cable check করুন।", "সঠিকভাবে কাজ করার জন্য ENCA board-এর LED-গুলো position পরিবর্তন করতে থাকা উচিত।", "Menu থেকে select করা encoder type অথবা encoder supply-তে সমস্যা থাকতে পারে।"], "src": {"d": "0ac8494d", "c": "867b4a7d", "s": "fd0d7df7"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h43','MOTCUBE','H43',$j${"id": "motcube-h43", "controller": "MOTCUBE", "kind": "error", "code": "H43", "description": "Serial connection error with absolute encoder", "conditions": "There is a serial connection error between the absolute encoder and the encoder board.", "solution": ["Check the connection between the encoder and the encoder board.", "Check the encoder type selected from the menu."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Absolute encoder-এর সাথে serial connection error", "conditions": "Absolute encoder ও encoder board-এর মধ্যে serial connection error হলে এই error আসে।", "solution": ["Encoder ও encoder board-এর মধ্যে connection check করুন।", "Menu থেকে select করা encoder type check করুন।"], "src": {"d": "85e4d0da", "c": "ec644dc8", "s": "ee3459ed"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h44','MOTCUBE','H44',$j${"id": "motcube-h44", "controller": "MOTCUBE", "kind": "error", "code": "H44", "description": "Serial connection error with MDC", "conditions": "The communication cable between MDC and LCB does not exist or is disconnected.", "solution": ["Check the communication cable."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "MDC-এর সাথে serial connection error", "conditions": "MDC ও LCB-এর মধ্যে communication cable না থাকলে বা খুলে গেলে এই error আসে।", "solution": ["Communication cable check করুন।"], "src": {"d": "b69b3e25", "c": "69ab138c", "s": "a871d5a9"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h45','MOTCUBE','H45',$j${"id": "motcube-h45", "controller": "MOTCUBE", "kind": "error", "code": "H45", "description": "L1, L2, L3 phase order failure", "conditions": "When \"2.32: PHASE ORDER CONTROL\" is set to \"ENABLED\", there is a problem with the phase sequence.", "solution": ["Replace the L1 or L3 phase with the L2 phase."], "subcodes": [], "fields": [], "category": "", "parameters": ["2.32: PHASE ORDER CONTROL"], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "L1, L2, L3 phase order failure", "conditions": "\"2.32: PHASE ORDER CONTROL\" \"ENABLED\" থাকলে phase sequence-এ সমস্যা থাকলে এই error আসে।", "solution": ["L1 বা L3 phase-কে L2 phase-এর সাথে বদল করুন।"], "src": {"d": "5f6e213a", "c": "4edd9ae9", "s": "c3b5e54e"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h46','MOTCUBE','H46',$j${"id": "motcube-h46", "controller": "MOTCUBE", "kind": "error", "code": "H46", "description": "Low motor current", "conditions": "The motor current is lower than the nominal value.", "solution": ["Motor terminals may be open circuit. There may be a problem with the motor windings.", "Check the 3-phase windings and earth. The resistance between the phase windings should be the same. There should be high resistance between each phase winding and earth."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Motor current কম", "conditions": "Motor current nominal value-এর চেয়ে কম হলে এই error আসে।", "solution": ["Motor terminal open circuit থাকতে পারে। Motor winding-এ সমস্যা থাকতে পারে।", "3-phase winding ও earth check করুন। Phase winding-দের মধ্যে resistance একই হওয়া উচিত। প্রতিটি phase winding ও earth-এর মধ্যে resistance বেশি হওয়া উচিত।"], "src": {"d": "e747bdcd", "c": "64d2b78a", "s": "d6cfc1db"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h47','MOTCUBE','H47',$j${"id": "motcube-h47", "controller": "MOTCUBE", "kind": "error", "code": "H47", "description": "3-phase detected in mono-phase mode", "conditions": "When \"2.33: MONO PHASE REDUCED SPEED MODE\" is set to \"ENABLED\", a 3-phase supply is connected to the device input.", "solution": ["When a 3-phase input is connected to the device, set this parameter to \"DISABLED\"."], "subcodes": [], "fields": [], "category": "", "parameters": ["2.33: MONO PHASE REDUCED SPEED MODE"], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Mono-phase mode-এ 3-phase detect হয়েছে", "conditions": "\"2.33: MONO PHASE REDUCED SPEED MODE\" \"ENABLED\" থাকা অবস্থায় device input-এ 3-phase connect থাকলে এই error আসে।", "solution": ["Device-এ 3-phase input connect থাকলে এই parameter \"DISABLED\" করুন।"], "src": {"d": "087239cd", "c": "64fda451", "s": "893a3e46"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h48','MOTCUBE','H48',$j${"id": "motcube-h48", "controller": "MOTCUBE", "kind": "error", "code": "H48", "description": "Number of floors of all lifts in the group must be same", "conditions": "The \"2.3: NUMBER OF FLOORS\" parameter of the devices in the group operation is not entered the same.", "solution": ["When the lifts have a different number of floors, set the number of floors parameter the same and adjust the missing floor from top or bottom parameters (\"2.22\" and \"2.23\") correctly."], "subcodes": [], "fields": [], "category": "", "parameters": ["2.3: NUMBER OF FLOORS", "2.22", "2.23"], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Group-এর সব lift-এর floor সংখ্যা একই হতে হবে", "conditions": "Group operation-এর device-গুলোর \"2.3: NUMBER OF FLOORS\" parameter একই না হলে এই error আসে।", "solution": ["Lift-দের floor সংখ্যা আলাদা হলে number of floors parameter একই রাখুন এবং top বা bottom থেকে missing floor-এর parameter (\"2.22\" ও \"2.23\") সঠিকভাবে adjust করুন।"], "src": {"d": "15ef6929", "c": "8102fd9d", "s": "1a5353cf"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h49','MOTCUBE','H49',$j${"id": "motcube-h49", "controller": "MOTCUBE", "kind": "error", "code": "H49", "description": "Door bridging enabled but 140P signal does not exist", "conditions": "Door bridging is enabled but the 140P signal is not present.", "solution": ["Check the SR1 and SR3 relays activated by the ML1 and ML2 signals."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Door bridging enabled কিন্তু 140P signal নেই", "conditions": "Door bridging enabled থাকলেও 140P signal না থাকলে এই error আসে।", "solution": ["ML1 ও ML2 signal দিয়ে activate হওয়া SR1 ও SR3 relay check করুন।"], "src": {"d": "941a0d03", "c": "7f7f8e91", "s": "7105f72f"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h50','MOTCUBE','H50',$j${"id": "motcube-h50", "controller": "MOTCUBE", "kind": "error", "code": "H50", "description": "Earthquake sensor activated", "conditions": "The earthquake input (DEP) is active. It is a permanent error and the lift will be blocked until the permanent error clearing procedure is applied.", "solution": ["Check the assigned DEP input from the programmable inputs.", "Apply the permanent error clearing procedure (see Permanent Error Clearing section)."], "subcodes": [], "fields": [], "category": "", "parameters": ["DEP input (programmable inputs)"], "permanent": true, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Earthquake sensor activated", "conditions": "Earthquake input (DEP) active হলে এই error আসে। এটি একটি permanent error; permanent error clearing procedure না করা পর্যন্ত lift block থাকবে।", "solution": ["Programmable input থেকে assign করা DEP input check করুন।", "Permanent error clearing procedure করুন (Permanent Error Clearing section দেখুন)।"], "src": {"d": "e63047cd", "c": "3b766643", "s": "be018165"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h51','MOTCUBE','H51',$j${"id": "motcube-h51", "controller": "MOTCUBE", "kind": "error", "code": "H51", "description": "Door limit switch fault", "conditions": "When \"7.24: DOOR LIMIT SWITCHES\" is set to \"DOOR OPEN AND CLOSE LIMITS CONNECTED\", the door limit switches do not work correctly.", "solution": ["Set the parameter correctly. If the limit switches are not used, select \"NOT USED\".", "Or make the limit switch connections correctly."], "subcodes": [], "fields": [], "category": "", "parameters": ["7.24: DOOR LIMIT SWITCHES"], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Door limit switch fault", "conditions": "\"7.24: DOOR LIMIT SWITCHES\" \"DOOR OPEN AND CLOSE LIMITS CONNECTED\" থাকা অবস্থায় door limit switch ঠিকভাবে কাজ না করলে এই error আসে।", "solution": ["Parameter সঠিকভাবে set করুন। Limit switch ব্যবহার না করা হলে \"NOT USED\" select করুন।", "অথবা limit switch connection সঠিকভাবে করুন।"], "src": {"d": "a70f44a0", "c": "ca2bad04", "s": "d56abbee"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h52','MOTCUBE','H52',$j${"id": "motcube-h52", "controller": "MOTCUBE", "kind": "error", "code": "H52", "description": "Door contacts bridged", "conditions": "When \"7.25: DOOR CONTACTS BRIDGE CONTROL\" is \"ENABLED\", a test detects short circuit of the door contacts. If an unexpected case occurs during this test, this error is raised.", "solution": ["Check the door type and the safety circuit connections."], "subcodes": [], "fields": [], "category": "", "parameters": ["7.25: DOOR CONTACTS BRIDGE CONTROL"], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Door contacts bridge করা আছে", "conditions": "\"7.25: DOOR CONTACTS BRIDGE CONTROL\" \"ENABLED\" থাকলে door contact-এর short circuit detect করার একটি test হয়। এই test-এর সময় অপ্রত্যাশিত কিছু ঘটলে এই error আসে।", "solution": ["Door type ও safety circuit connection check করুন।"], "src": {"d": "d458fe01", "c": "0f30a957", "s": "3ca2264a"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h53','MOTCUBE','H53',$j${"id": "motcube-h53", "controller": "MOTCUBE", "kind": "error", "code": "H53", "description": "Bypass socket connection wrong", "conditions": "When \"7.26: DOOR BY-PASSING SOCKET\" is \"ENABLED\", the bypass socket on the LCB board has a problem, the cable is connected to a wrong place, or no cable is connected.", "solution": ["Normally there should be a bridge cable only in the socket labelled NORMAL. The other sockets should be empty."], "subcodes": [], "fields": [], "category": "", "parameters": ["7.26: DOOR BY-PASSING SOCKET"], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Bypass socket connection ভুল", "conditions": "\"7.26: DOOR BY-PASSING SOCKET\" \"ENABLED\" থাকলে LCB board-এর bypass socket-এ সমস্যা থাকলে, cable ভুল জায়গায় লাগানো থাকলে, বা কোনো cable না থাকলে এই error আসে।", "solution": ["স্বাভাবিক অবস্থায় শুধু NORMAL লেখা socket-এ bridge cable থাকবে। বাকি socket ফাঁকা থাকবে।"], "src": {"d": "c5d0d2af", "c": "7bc284ff", "s": "ddb67d97"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h54','MOTCUBE','H54',$j${"id": "motcube-h54", "controller": "MOTCUBE", "kind": "error", "code": "H54", "description": "Maximum allowed speed exceeded with bridged door", "conditions": "During door pre-opening or re-leveling, the car speed is more than the value entered in parameter \"7.27: BRIDGED DOOR ALLOWED MAX SPEED\".", "solution": ["Check the \"7.27: BRIDGED DOOR ALLOWED MAX SPEED\" parameter and the car speed during pre-opening or re-leveling."], "subcodes": [], "fields": [], "category": "", "parameters": ["7.27: BRIDGED DOOR ALLOWED MAX SPEED"], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Bridged door অবস্থায় সর্বোচ্চ অনুমোদিত speed ছাড়িয়ে গেছে", "conditions": "Door pre-opening বা re-leveling-এর সময় car speed \"7.27: BRIDGED DOOR ALLOWED MAX SPEED\" parameter-এ দেওয়া মানের চেয়ে বেশি হলে এই error আসে।", "solution": ["\"7.27: BRIDGED DOOR ALLOWED MAX SPEED\" parameter এবং pre-opening বা re-leveling-এর সময় car speed check করুন।"], "src": {"d": "08936828", "c": "f0281ee4", "s": "a24e9ddc"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h55','MOTCUBE','H55',$j${"id": "motcube-h55", "controller": "MOTCUBE", "kind": "error", "code": "H55", "description": "Reached direction changing limit", "conditions": "If parameter \"2.41: DIRECTION CHANGING LIMIT\" is set to a value other than 0, this error is raised when the number of direction changes reaches the entered value. It is a permanent error.", "solution": ["Enter the statistics screen and reset the number of direction changes by pressing the ENTER key on \"1. DIRECTION CHANGING NUMBER\".", "After resetting the statistics, also clear the permanent error (see Permanent Error Clearing section)."], "subcodes": [], "fields": [], "category": "", "parameters": ["2.41: DIRECTION CHANGING LIMIT"], "permanent": true, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Direction changing limit-এ পৌঁছেছে", "conditions": "\"2.41: DIRECTION CHANGING LIMIT\" parameter 0 ছাড়া অন্য মানে set থাকলে, direction change-এর সংখ্যা সেই মানে পৌঁছালে এই error আসে। এটি একটি permanent error।", "solution": ["Statistics screen-এ গিয়ে \"1. DIRECTION CHANGING NUMBER\"-এ ENTER key চেপে direction change-এর সংখ্যা reset করুন।", "Statistics reset করার পর permanent error-ও clear করুন (Permanent Error Clearing section দেখুন)।"], "src": {"d": "d9bd174a", "c": "18ccec62", "s": "dcea289b"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h56','MOTCUBE','H56',$j${"id": "motcube-h56", "controller": "MOTCUBE", "kind": "error", "code": "H56", "description": "Shaft input detected", "conditions": "If parameter \"2.30: SHAFT INPUT PROTECTION\" is \"ENABLED\", this error is raised when the \"(SPRn) SHAFT ENTRY PROTECTION FLOOR-n\" signal is received from a floor other than the floor where the car is located. It is a permanent error.", "solution": ["Clear the permanent error (see Permanent Error Clearing section)."], "subcodes": [], "fields": [], "category": "", "parameters": ["2.30: SHAFT INPUT PROTECTION"], "permanent": true, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Shaft input detect হয়েছে", "conditions": "\"2.30: SHAFT INPUT PROTECTION\" parameter \"ENABLED\" থাকলে, car যে floor-এ আছে সেটি ছাড়া অন্য কোনো floor থেকে \"(SPRn) SHAFT ENTRY PROTECTION FLOOR-n\" signal এলে এই error আসে। এটি একটি permanent error।", "solution": ["Permanent error clear করুন (Permanent Error Clearing section দেখুন)।"], "src": {"d": "f10380f7", "c": "b7deedf7", "s": "c00430f9"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h57','MOTCUBE','H57',$j${"id": "motcube-h57", "controller": "MOTCUBE", "kind": "error", "code": "H57", "description": "120 was OFF during movement", "conditions": "The 120 signal is OFF while the car is moving.", "solution": ["Check the safety circuit and the 120 signal."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Movement-এর সময় 120 OFF হয়েছে", "conditions": "Car চলার সময় 120 signal OFF হলে এই error আসে।", "solution": ["Safety circuit ও 120 signal check করুন।"], "src": {"d": "5fea8f1a", "c": "e9dd3f3a", "s": "df201bfc"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h58','MOTCUBE','H58',$j${"id": "motcube-h58", "controller": "MOTCUBE", "kind": "error", "code": "H58", "description": "130 was OFF during movement", "conditions": "The 130 signal is OFF while the car is moving.", "solution": ["Check the safety circuit and the 130 signal."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Movement-এর সময় 130 OFF হয়েছে", "conditions": "Car চলার সময় 130 signal OFF হলে এই error আসে।", "solution": ["Safety circuit ও 130 signal check করুন।"], "src": {"d": "8ea06421", "c": "6c45e347", "s": "47e3b5c9"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h59','MOTCUBE','H59',$j${"id": "motcube-h59", "controller": "MOTCUBE", "kind": "error", "code": "H59", "description": "135 was OFF during movement", "conditions": "The 135 signal is OFF while the car is moving (except for door pre-opening and re-leveling).", "solution": ["Check the safety circuit and the 135 signal."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Movement-এর সময় 135 OFF হয়েছে", "conditions": "Car চলার সময় 135 signal OFF হলে এই error আসে (door pre-opening ও re-leveling ছাড়া)।", "solution": ["Safety circuit ও 135 signal check করুন।"], "src": {"d": "a074ec98", "c": "92d75718", "s": "bdd8d066"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h60','MOTCUBE','H60',$j${"id": "motcube-h60", "controller": "MOTCUBE", "kind": "error", "code": "H60", "description": "140 was OFF during movement", "conditions": "The 140 signal is OFF while the car is moving (except for door pre-opening and re-leveling).", "solution": ["Check the safety circuit and the 140 signal."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Movement-এর সময় 140 OFF হয়েছে", "conditions": "Car চলার সময় 140 signal OFF হলে এই error আসে (door pre-opening ও re-leveling ছাড়া)।", "solution": ["Safety circuit ও 140 signal check করুন।"], "src": {"d": "fe064998", "c": "077cdda8", "s": "214e4c02"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h61','MOTCUBE','H61',$j${"id": "motcube-h61", "controller": "MOTCUBE", "kind": "error", "code": "H61", "description": "140P was OFF during movement", "conditions": "The 140P signal is OFF while the car is moving.", "solution": ["Check the safety circuit and the 140P signal."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": false, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Movement-এর সময় 140P OFF হয়েছে", "conditions": "Car চলার সময় 140P signal OFF হলে এই error আসে।", "solution": ["Safety circuit ও 140P signal check করুন।"], "src": {"d": "d0aaa218", "c": "07cb9f66", "s": "1de00930"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-h62','MOTCUBE','H62',$j${"id": "motcube-h62", "controller": "MOTCUBE", "kind": "error", "code": "H62", "description": "Installation activation required", "conditions": "Installation activation of MOTCUBE must be performed one time. If it is not done, the lift gives this error after 1 hour of normal operation. This error does not occur in inspection or recall mode.", "solution": ["Perform the installation activation of MOTCUBE. If you do not know the procedure, contact the R&I team."], "subcodes": [], "fields": [], "category": "", "parameters": [], "permanent": false, "contactRni": true, "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1, "bn": {"description": "Installation activation প্রয়োজন", "conditions": "MOTCUBE-এর installation activation একবার করতে হয়। না করলে normal operation-এ 1 ঘণ্টা পর lift এই error দেয়। Inspection বা recall mode-এ এই error আসে না।", "solution": ["MOTCUBE-এর installation activation করুন। Procedure জানা না থাকলে R&I team-এর সাথে যোগাযোগ করুন।"], "src": {"d": "5311f086", "c": "ed3645dd", "s": "bc245eab"}}}$j$::jsonb,1) on conflict do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('motcube-permanent-error-clearing','MOTCUBE','procedure:permanenterrorclearing',$j${"id": "motcube-permanent-error-clearing", "controller": "MOTCUBE", "kind": "procedure", "code": "", "description": "How to clear a permanent error (H22, H24, H26, H28, H30, H50, H55, H56) / Permanent error মোছার নিয়ম", "conditions": "", "solution": [], "subcodes": [], "fields": [{"label": "Step 1 / ধাপ 1", "text": "At the main menu (while waiting), press the \"RIGHT\" button until the \"PERMANENT ERROR\" screen appears.\nMain menu-তে (waiting অবস্থায়) \"RIGHT\" button চাপতে থাকুন যতক্ষণ \"PERMANENT ERROR\" screen না আসে।"}, {"label": "Step 2 / ধাপ 2", "text": "Press the \"UP\" and \"DOWN\" buttons together to clear the permanent error.\n\"UP\" ও \"DOWN\" button একসাথে চেপে permanent error clear করুন।"}, {"label": "Step 3 / ধাপ 3", "text": "Switch the lift to inspection mode and then back to normal mode using the inspection hand terminal.\nInspection hand terminal দিয়ে lift-কে inspection mode-এ নিয়ে আবার normal mode-এ ফিরিয়ে আনুন।"}], "category": "Permanent Error Clearing", "source": {"manual": "MOTCUBE Quick Installation Guide", "version": "V1.02 / July 2020", "file": "MOTCUBE_error_codes_en.json", "pages": []}, "revision": 1}$j$::jsonb,1) on conflict do nothing;

notify pgrst, 'reload schema';
commit;

-- ---------------------------------------------------------------- check
select
  (select count(*) from public.wlf_troubleshooting where controller='MOTCUBE' and not deleted and content->>'kind'='error')>=1 as motcube_codes_ready,
  (select count(*) from public.wlf_troubleshooting where controller='MOTCUBE' and not deleted and content->>'kind'='error') as motcube_error_codes,
  (select count(*) from jsonb_array_elements(wlf_private.catalog()) x where x->>'key'='tb:MOTCUBE:error')=1 as motcube_permission_ready,
  exists(select 1 from information_schema.columns where table_schema='wlf_private' and table_name='damage_demands' and column_name='claim_ref') as supplier_reference_ready,
  to_regprocedure('wlf_private.rpc_before_v255(text,jsonb)') is not null as v255_ready;
