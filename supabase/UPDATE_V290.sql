-- =====================================================================
-- WLF Electrical Solution v2.9.0
--   * Technical Support, every section: new status "Under Observation" (the solution is recorded and the
--     request is watched; it is not "being worked on now" and not in the R&I WORKING NOW line). It is closed
--     later as Solved or Not Solved.
--   * New Technical Support section "Sales" with its own form (Super Admin manages its fields like every
--     other section), statuses Solved, Not Solved, Hold, Cancelled and Keep Pending (plus Under Observation),
--     Duration (min) and a solution statement on every result, Sales Wing and Support Category filters.
--     It has no link to Damage Demand, Supplier Claim, QMS or the Hardware Database.
--   * Admin Panel: each R&I user carries flags for R&I Team Activity and R&I Project Manager access, so those
--     dashboards list only users who have that access (a user with access and no work shows 0).
--   * Admin Panel QMS: delivery share per category (MOT / NICE3000+ controller, COP, LOP, Transom, other
--     components, paid feature, AVR) for every Hardware Database model, matched by section and control system.
-- Needs UPDATE_V289.sql. Safe to run more than once. Existing requests and forms are not changed.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v289(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V289.sql (v2.8.9) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- 1. statuses
do $c$ declare k record; begin
  for k in select conname from pg_constraint where conrelid='public.wlf_requests'::regclass and contype='c'
           and pg_get_constraintdef(oid) like '%status%' loop
    execute format('alter table public.wlf_requests drop constraint %I',k.conname);
  end loop;
  alter table public.wlf_requests add constraint wlf_requests_status_v290
    check (status in ('Pending','Received','Forwarded','Not Solved','Solved','Under Observation','Hold','Cancelled'));
end $c$;

-- a request in one of these is not counted as unsolved (Under Observation waits only for the final word)
create or replace function wlf_private.support_closed(st text) returns boolean
language sql immutable set search_path='' as $$
  select st in ('Solved','Cancelled','Under Observation')
$$;

-- ---------------------------------------------------------------- 2. Sales section
create or replace function wlf_private.support_teams()
returns table (id text, title text, sort_order integer)
language sql immutable set search_path='' as $$
  values ('commissioning','Commissioning Team Support Request',1),
         ('aftersales','After Sales Team Support Request',2),
         ('production','Production Team Support Request',3),
         ('maintenance','Factory Maintenance Team Support Request',4),
         ('qc','QC Team Support Request',5),
         ('installation','Installation Team Support Request',6),
         ('sales','Sales Team Support Request',7)
$$;

create or replace function wlf_private.team_section(team text) returns text
language sql immutable set search_path='' as $$
  select case team when 'commissioning' then 'Commissioning' when 'aftersales' then 'After Sales'
    when 'installation' then 'Installation' when 'production' then 'Production'
    when 'qc' then 'QM' when 'maintenance' then 'Factory Maintenance' when 'sales' then 'Sales' end
$$;

alter table public.wlf_forms drop constraint if exists wlf_forms_category_check;
alter table public.wlf_forms add constraint wlf_forms_category_check
  check (category in ('commissioning','aftersales','production','maintenance','qc','installation','sales'));

-- the first Sales form; afterwards the Super Admin adds, removes or changes fields in "Manage form fields"
insert into public.wlf_forms(category,schema)
select 'sales', jsonb_build_object('title','Sales Team Support Request','fields',wlf_private.form_fields($f$[
  {"id":"date","label":"Date","type":"date","required":true,"autoFill":"today","help":"","options":[]},
  {"id":"login_name","label":"Name","type":"text","required":true,"autoFill":"name","help":"","options":[]},
  {"id":"login_id","label":"ID","type":"text","required":true,"autoFill":"empid","help":"","options":[]},
  {"id":"project","label":"Project Name","type":"text","required":true,"autoFill":"","help":"","options":[]},
  {"id":"lift","label":"Lift ID","type":"text","required":false,"autoFill":"","help":"Optional.","options":[]},
  {"id":"sales_wing","label":"Sales Wing","type":"select","required":true,"autoFill":"","help":"","options":["General Sales","Tender Sales","CSD"]},
  {"id":"sales_category","label":"Support Category","type":"select","required":true,"autoFill":"","help":"","options":["Development idea","Technical support","Technical Meeting","Physical Meeting","Client Briefing","Testing tower visit","Layout","Others"]},
  {"id":"problem","label":"Details","type":"textarea","required":false,"autoFill":"","help":"What do you need from R&I?","options":[]}
]$f$::jsonb))
on conflict (category) do nothing;

-- ---------------------------------------------------------------- 3. counts: Solved, Cancelled and Under Observation are not unsolved
create or replace function wlf_private.summary()
returns jsonb language sql stable security definer set search_path='' as $$
  with me as (
    select p.id,p.role,p.status,p.permissions from public.wlf_profiles p where p.id=auth.uid()
  ), grouped as (
    select r.category,r.status,count(*) n from public.wlf_requests r cross join me
    where r.deleted_at is null and me.status='Approved'
      and (me.role='Super Admin' or ('support:'||r.category||':request')=any(me.permissions))
      and (me.role<>'User' or r.created_by=me.id)
    group by r.category,r.status
  ), counts as (
    select c.id,
      coalesce(sum(g.n) filter(where g.status='Pending'),0) pending,
      coalesce(sum(g.n) filter(where not wlf_private.support_closed(g.status)),0) open,
      coalesce(jsonb_object_agg(g.status,g.n) filter(where g.status is not null),'{}') statuses
    from wlf_private.support_teams() c left join grouped g on c.id=g.category group by c.id
  ), own as (
    select category,count(*) n from public.wlf_requests
    where created_by=auth.uid() and deleted_at is null and not wlf_private.support_closed(status)
    group by category
  )
  select jsonb_build_object('pending',jsonb_object_agg(id,pending),'open',jsonb_object_agg(id,open),
    'statuses',jsonb_object_agg(id,statuses),'version',clock_timestamp(),'user',wlf_private.safe_user(wlf_private.me()),
    'mine',coalesce((select sum(n) from own),0)::int,
    'mineByTeam',coalesce((select jsonb_object_agg(category,n) from own),'{}'::jsonb))
  from counts
$$;

create or replace function wlf_private.support_overview()
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not wlf_private.approved() then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
  if not exists(select 1 from wlf_private.support_teams() t where wlf_private.team(t.id)) then
    return jsonb_build_object('sections','{}'::jsonb);
  end if;
  return jsonb_build_object('sections',coalesce((
    select jsonb_object_agg(t.id,jsonb_build_object(
      'unsolved',(select count(*) from public.wlf_requests r where r.category=t.id and r.deleted_at is null and not wlf_private.support_closed(r.status)),
      'working',(select count(*) from public.wlf_requests r where r.category=t.id and r.deleted_at is null and r.status='Received')))
    from wlf_private.support_teams() t),'{}'::jsonb));
end
$$;

-- R&I WORKING NOW: only Received requests (Under Observation and Hold are not shown); Sales shows its Support Category
create or replace function wlf_private.support_activity()
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not wlf_private.approved() then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
  if not exists(select 1 from wlf_private.support_teams() t where wlf_private.team(t.id)) then
    return jsonb_build_object('items','[]'::jsonb);
  end if;
  return jsonb_build_object('items',coalesce((select jsonb_agg(x order by x->>'receivedAt') from (
    select jsonb_build_object(
      'id',r.id,'category',r.category,
      'section',replace(replace(t.title,' Team Support Request',''),' Support Request',''),
      'requester',coalesce(nullif(wlf_private.person_label(r.created_by),''),'—'),
      'project',coalesce(wlf_private.field_display(r.form_schema,r.values,'project'),''),
      'lift',coalesce(wlf_private.field_display(r.form_schema,r.values,'lift'),''),
      'problem',coalesce((select nullif(btrim(case jsonb_typeof(r.values->(f->>'id')) when 'array'
                    then (select string_agg(z,', ') from jsonb_array_elements_text(r.values->(f->>'id')) z)
                    else r.values->>(f->>'id') end),'')
                  from jsonb_array_elements(coalesce(r.form_schema->'fields','[]'::jsonb)) f
                  where lower(btrim(f->>'label')) in ('problem category','support category') limit 1),''),
      'engineer',coalesce(nullif(wlf_private.person_label(r.assigned_to),''),'—'),
      'receivedAt',coalesce((select max(h.at) from public.wlf_history h where h.request_id=r.id and h.action='receive'),r.updated_at)
    ) x
    from public.wlf_requests r
    join wlf_private.support_teams() t on t.id=r.category
    where r.deleted_at is null and r.status='Received' and wlf_private.team(r.category)
    order by r.updated_at desc limit 200) s),'[]'::jsonb));
end
$$;

-- an account that is closed returns its open work to the queue; Solved and Cancelled stay closed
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
      where assigned_to=old.id and deleted_at is null and status not in ('Solved','Cancelled') returning id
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

-- the requester hears about every result, the new ones included
create or replace function wlf_private.push_support_result() returns trigger
language plpgsql security definer set search_path='' as $$
declare
  actor uuid := auth.uid();
  who text;
  info text;
begin
  if new.deleted_at is not null or new.status is not distinct from old.status then return new; end if;
  if new.status not in ('Solved','Not Solved','Forwarded','Under Observation','Hold','Cancelled') then return new; end if;
  if actor is not distinct from new.created_by then return new; end if;
  select coalesce(nullif(p.name,''),p.email) into who from public.wlf_profiles p
    where p.id = case when new.status='Forwarded' then new.assigned_to else actor end;
  info := coalesce(new.reference,'')
    ||case when coalesce(new.values->>'project','')<>'' then ' · '||(new.values->>'project') else '' end
    ||case when who is not null then (case when new.status='Forwarded' then ' · forwarded to ' else ' · by ' end)||who else '' end;
  perform wlf_private.push_enqueue(new.created_by,
    case new.status when 'Solved' then 'Your support request was solved'
                    when 'Not Solved' then 'Your support request was marked not solved'
                    when 'Under Observation' then 'Your support request is under observation'
                    when 'Hold' then 'Your support request is on hold'
                    when 'Cancelled' then 'Your support request was cancelled'
                    else 'Your support request was forwarded' end,
    info, './');
  return new;
end
$$;

-- ---------------------------------------------------------------- 4. Under Observation, Hold, Cancel and receiving such a request again
create or replace function wlf_private.support_state(p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  u public.wlf_profiles = wlf_private.me(); r public.wlf_requests; receipt public.wlf_operations;
  op text = p->>'mutationId'; act text = p->>'action';
  cmt text = btrim(left(coalesce(p->>'comment',''),6000)); rv jsonb = p->'review'; nxt text;
begin
  if u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED'; end if;
  if coalesce(op,'') !~ '^[-a-zA-Z0-9]{12,100}$' then raise exception 'Invalid operation ID'; end if;
  perform pg_advisory_xact_lock(hashtextextended(u.id::text||op,0));
  select * into receipt from public.wlf_operations where actor=u.id and mutation_id=op;
  if found then
    if receipt.action<>'transitionSupportRequest' or receipt.payload<>p then raise exception 'Operation ID reused with different data'; end if;
    select * into r from public.wlf_requests where id=receipt.request_id and deleted_at is null and wlf_private.visible(category,created_by);
    if not found then raise exception 'Request no longer available'; end if;
    return jsonb_build_object('id',r.id,'revision',r.revision,'status',r.status,'duplicate',true,
      'ticket',wlf_private.damage_support_ticket(wlf_private.ticket(r)),'summary',wlf_private.summary());
  end if;
  select * into r from public.wlf_requests where id=nullif(p->>'id','')::uuid and deleted_at is null for update;
  if not found or not wlf_private.visible(r.category,r.created_by) then raise exception 'Request not found'; end if;
  if r.revision is distinct from (p->>'revision')::integer then raise exception 'CONFLICT: Request changed. Refresh and review.'; end if;
  if u.role<>'R&I' then raise exception 'Permission denied or request closed'; end if;
  if r.assigned_to is distinct from u.id then raise exception 'Only the assigned R&I user can update this request.'; end if;
  if act='receive' then
    if r.status not in ('Under Observation','Hold') then raise exception 'Request already assigned'; end if;
    nxt := 'Received';
  else
    if act='observe' then
      if r.status<>'Received' then raise exception 'Receive this request before putting it under observation.'; end if;
      nxt := 'Under Observation';
    elsif act='hold' then
      if r.category<>'sales' then raise exception 'Hold is used in the Sales section only.'; end if;
      if r.status<>'Received' then raise exception 'Receive this request before putting it on hold.'; end if;
      nxt := 'Hold';
    elsif act='cancel' then
      if r.category<>'sales' then raise exception 'Cancel is used in the Sales section only.'; end if;
      if r.status not in ('Received','Hold','Under Observation') then raise exception 'Receive this request before cancelling it.'; end if;
      nxt := 'Cancelled';
    else
      raise exception 'Invalid transition';
    end if;
    if cmt='' then raise exception 'Write the solution statement or reason first.'; end if;
    if jsonb_typeof(rv) is distinct from 'object' or btrim(coalesce(rv->>'durationMinutes',''))='' then
      raise exception 'Enter the Duration (min) first.';
    end if;
  end if;
  update public.wlf_requests set status=nxt, revision=revision+1, updated_at=now(),
         solution=case when act='observe' then cmt else solution end
   where id=r.id returning * into r;
  if act<>'receive' then
    perform wlf_private.save_support_review(r.id, case when r.category='sales' then rv-'hardwareIssue' else rv end);
  end if;
  insert into public.wlf_history(request_id,actor,action,comment,to_user) values(r.id,u.id,act,cmt,r.assigned_to);
  insert into public.wlf_operations(actor,mutation_id,action,request_id,payload) values(u.id,op,'transitionSupportRequest',r.id,p);
  select * into r from public.wlf_requests where id=r.id;
  return jsonb_build_object('id',r.id,'revision',r.revision,'status',r.status,
    'ticket',wlf_private.damage_support_ticket(wlf_private.ticket(r)),'summary',wlf_private.summary());
end
$$;

-- ---------------------------------------------------------------- 5. Sales filters: Sales Wing and Support Category
do $r$ begin
  if to_regprocedure('wlf_private.support_facets_before_v290(text)') is null then
    alter function wlf_private.support_facets(text) rename to support_facets_before_v290;
  end if;
  if to_regprocedure('wlf_private.filtered_before_v290(jsonb)') is null then
    alter function wlf_private.filtered(jsonb) rename to filtered_before_v290;
  end if;
end $r$;

create or replace function wlf_private.support_facets(team text)
returns jsonb language sql stable security definer set search_path='' as $$
  select wlf_private.support_facets_before_v290(team) || case when team='sales' then jsonb_build_object(
    'salesWing',coalesce((select jsonb_agg(o.choice order by o.ord)
                from public.wlf_forms w
                cross join lateral jsonb_array_elements(w.schema->'fields') fld
                cross join lateral jsonb_array_elements_text(coalesce(fld->'options','[]'::jsonb)) with ordinality o(choice,ord)
               where w.category=team and wlf_private.team(team) and fld->>'id'='sales_wing'),'[]'::jsonb),
    'salesCategory',coalesce((select jsonb_agg(o.choice order by o.ord)
                from public.wlf_forms w
                cross join lateral jsonb_array_elements(w.schema->'fields') fld
                cross join lateral jsonb_array_elements_text(coalesce(fld->'options','[]'::jsonb)) with ordinality o(choice,ord)
               where w.category=team and wlf_private.team(team) and fld->>'id'='sales_category'),'[]'::jsonb))
  else '{}'::jsonb end
$$;

create or replace function wlf_private.filtered(f jsonb)
returns setof public.wlf_requests language sql stable security definer set search_path='' as $$
  select r.* from wlf_private.filtered_before_v290(f) r
  where (coalesce(f->>'salesWing','')='' or lower(btrim(coalesce(r.values->>'sales_wing','')))=lower(btrim(f->>'salesWing')))
    and (coalesce(f->>'salesCategory','')='' or lower(btrim(coalesce(r.values->>'sales_category','')))=lower(btrim(f->>'salesCategory'))
         or lower(btrim(coalesce(r.values->>'sales_category',''))) like lower(btrim(f->>'salesCategory'))||':%')
  order by r.updated_at desc, r.id
$$;

-- ---------------------------------------------------------------- 6. Admin Panel: R&I access flags per user
do $r$ begin
  if to_regprocedure('wlf_private.admin_panel_before_v290(jsonb)') is null then
    alter function wlf_private.admin_panel(jsonb) rename to admin_panel_before_v290;
  end if;
end $r$;

create or replace function wlf_private.admin_panel(p jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare r jsonb := wlf_private.admin_panel_before_v290(p);
begin
  if jsonb_typeof(r->'users')<>'array' then return r; end if;
  return jsonb_set(r,'{users}',coalesce((
    select jsonb_agg(x || jsonb_build_object(
             'riActivity',wlf_private.ri_has((x->>'id')::uuid,'ri:activity'),
             'riProjects',wlf_private.ri_has((x->>'id')::uuid,'ri:projects')) order by o)
      from jsonb_array_elements(r->'users') with ordinality t(x,o)),'[]'::jsonb));
end
$$;

-- ---------------------------------------------------------------- 7. Admin Panel QMS: delivery share per category
do $r$ begin
  if to_regprocedure('wlf_private.admin_insights_before_v290(jsonb)') is null then
    alter function wlf_private.admin_insights(jsonb) rename to admin_insights_before_v290;
  end if;
end $r$;

create or replace function wlf_private.qms_breakdown(p jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare pr record; all_lifts boolean;
begin
  select * into pr from wlf_private.period(p);
  all_lifts := coalesce(p->>'qmsScope','')='all';
  return coalesce((
    with lifts as (
      select l.id, lower(btrim(l.project)) proj, coalesce(nullif(btrim(l.system),''),'') sys,
             coalesce(nullif(btrim(l.controller_model),''),'') controller, l.parts
        from wlf_private.qms_lifts l
       where l.deleted_at is null and not exists(select 1 from wlf_private.qms_lift_extra x where x.lift_id=l.id and x.is_test)
         and (all_lifts or (l.created_at>=pr.t_from and l.created_at<pr.t_to))),
    cats(key,label,sys,kind,model,ord) as (values
      ('mot-controller','MOT control system','MOT','controller',null::text,1),
      ('nice-controller','NICE3000+ control system','NICE3000+','controller',null,2),
      ('mot-cop','MOT COP','MOT','item','COP',3),
      ('nice-cop','NICE3000+ COP','NICE3000+','item','COP',4),
      ('mot-lop','MOT LOP','MOT','item','LOP',5),
      ('nice-lop','NICE3000+ LOP','NICE3000+','item','LOP',6),
      ('mot-transom','MOT Transom','MOT','item','Transom',7),
      ('nice-transom','NICE3000+ Transom','NICE3000+','item','Transom',8),
      ('mot-other','MOT other components','MOT','item','Other components',9),
      ('nice-other','NICE3000+ other components','NICE3000+','item','Other components',10),
      ('mot-paid','MOT paid feature','MOT','item','Paid feature',11),
      ('nice-paid','NICE3000+ paid feature','NICE3000+','item','Paid feature',12),
      ('avr','AVR','AVR','avr',null,13)),
    used as (
      -- the controller of each lift
      select case l.sys when 'MOT' then 'mot-controller' else 'nice-controller' end key, l.controller name, ''::text code, l.id lift, l.proj
        from lifts l where l.controller<>'' and l.sys in ('MOT','NICE3000+')
      union all
      -- COP, LOP, Transom, other components and paid features, by the section they were picked in and their control system
      select (case e->>'system' when 'MOT' then 'mot-' else 'nice-' end)||
             (case e->>'model' when 'COP' then 'cop' when 'LOP' then 'lop' when 'Transom' then 'transom'
                               when 'Other components' then 'other' else 'paid' end),
             btrim(coalesce(e->>'hardware','')), btrim(coalesce(e->>'code','')), l.id, l.proj
        from lifts l cross join lateral jsonb_array_elements(wlf_private.qms_parts_open(l.parts)) e
       where e->>'system' in ('MOT','NICE3000+') and e->>'section' in ('cop','lop','transom','other','paid')
         and e->>'model' in ('COP','LOP','Transom','Other components','Paid feature')
         and btrim(coalesce(e->>'hardware',''))<>'' and coalesce(e->>'hardware','') !~* 'travel'
      union all
      -- AVR model (an AVR model has many rows of its own: the lift is counted once)
      select 'avr', btrim(coalesce(e->>'model','')), '', l.id, l.proj
        from lifts l cross join lateral jsonb_array_elements(wlf_private.qms_parts_open(l.parts)) e
       where e->>'section'='avr' and btrim(coalesce(e->>'model',''))<>''),
    catalogue as (
      select c.key, h.model name, ''::text code
        from cats c join (select distinct system, model from wlf_private.hw_catalogue where deleted_at is null) h on h.system=c.sys
       where c.kind in ('controller','avr')
         and h.model not in ('COP','COP Faceplate','LOP','Transom','Other components','Paid feature')
      union
      select c.key, btrim(h.hardware), coalesce(btrim(h.item_code),'')
        from cats c join wlf_private.hw_catalogue h on h.system=c.sys and h.model=c.model and h.deleted_at is null
       where c.kind='item' and btrim(coalesce(h.hardware,''))<>''
         and not (c.model='Other components' and h.hardware ~* 'travel')),
    rows_all as (
      select key, name, code from catalogue
      union
      select key, name, code from used),
    base as (
      select c.key,
             (select count(*) from lifts l where c.kind='avr' or l.sys=c.sys) lifts,
             (select count(distinct l.proj) from lifts l where c.kind='avr' or l.sys=c.sys) projects
        from cats c),
    counted as (
      select r.key, r.name, r.code,
             (select count(distinct u.lift) from used u where u.key=r.key and u.name=r.name and u.code=r.code) lifts,
             (select count(distinct u.proj) from used u where u.key=r.key and u.name=r.name and u.code=r.code) projects
        from rows_all r)
    select jsonb_agg(jsonb_build_object('key',c.key,'label',c.label,'system',c.sys,
             'baseLifts',b.lifts,'baseProjects',b.projects,
             'models',coalesce((select jsonb_agg(jsonb_build_object('name',k.name,'code',k.code,'lifts',k.lifts,'projects',k.projects,
                         'pctLifts',case when b.lifts>0 then round(k.lifts*100.0/b.lifts,1) else 0 end,
                         'pctProjects',case when b.projects>0 then round(k.projects*100.0/b.projects,1) else 0 end)
                       order by coalesce(substring(k.name from '[0-9]+(?:\.[0-9]+)?')::numeric, 999999), lower(k.name), k.code)
                  from counted k where k.key=c.key),'[]'::jsonb))
           order by c.ord)
      from cats c join base b on b.key=c.key),'[]'::jsonb);
end
$$;

create or replace function wlf_private.admin_insights(p jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare r jsonb := wlf_private.admin_insights_before_v290(p);
begin
  if jsonb_typeof(r->'qms')='object' then
    r := jsonb_set(r,'{qms,breakdown}',wlf_private.qms_breakdown(p));
  end if;
  return r;
end
$$;

revoke all on function wlf_private.support_closed(text), wlf_private.support_state(jsonb),
  wlf_private.support_facets_before_v290(text), wlf_private.support_facets(text),
  wlf_private.filtered_before_v290(jsonb), wlf_private.filtered(jsonb),
  wlf_private.admin_panel_before_v290(jsonb), wlf_private.admin_panel(jsonb),
  wlf_private.admin_insights_before_v290(jsonb), wlf_private.admin_insights(jsonb), wlf_private.qms_breakdown(jsonb)
  from public, anon, authenticated;

-- ---------------------------------------------------------------- 8. RPC wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v290(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v290;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  result jsonb;
  p jsonb := coalesce(args->0,'{}'::jsonb);
  me public.wlf_profiles := wlf_private.me();
  req public.wlf_requests;
  sales_solve boolean := false;
begin
  if a='transitionSupportRequest' and jsonb_typeof(p)='object'
     and coalesce(p->>'id','') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    select * into req from public.wlf_requests where id=(p->>'id')::uuid and deleted_at is null;
    if found then
      -- the new results, and receiving an Under Observation or Hold request again, have their own path
      if p->>'action' in ('observe','hold','cancel')
         or (p->>'action'='receive' and req.status in ('Under Observation','Hold')) then
        return wlf_private.support_state(p);
      end if;
      -- Solved / Not Solved after Under Observation or Hold: the usual path, as if the request were in hand
      if p->>'action' in ('solve','notSolved') and req.status in ('Under Observation','Hold')
         and req.assigned_to is not distinct from me.id and me.role='R&I'
         and req.revision is not distinct from nullif(p->>'revision','')::integer then
        update public.wlf_requests set status='Received' where id=req.id;
      end if;
      -- Sales: Duration (min) and a solution statement on every result; there is no Hardware Issue question
      if req.category='sales' and p->>'action' in ('solve','notSolved') then
        if btrim(coalesce(p->>'comment',''))='' then raise exception 'Write the solution statement or reason first.'; end if;
        if jsonb_typeof(p->'review') is distinct from 'object' or btrim(coalesce(p->'review'->>'durationMinutes',''))='' then
          raise exception 'Enter the Duration (min) first.';
        end if;
        if p->>'action'='solve' then
          args := jsonb_set(args,'{0,review,hardwareIssue}','false'::jsonb);
          sales_solve := true;
        end if;
      end if;
    end if;
  end if;

  result := wlf_private.rpc_before_v290(a,args);

  if sales_solve and jsonb_typeof(result)='object' and not coalesce((result->>'duplicate')::boolean,false) then
    update public.wlf_requests set hardware_issue=null where id=req.id and category='sales';
    if jsonb_typeof(result->'ticket')='object' then
      result := jsonb_set(result,'{ticket,hardwareIssue}','null'::jsonb);
    end if;
  end if;

  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.9.0');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v290(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v290(text,jsonb)') is not null as v290_ready,
       exists(select 1 from public.wlf_forms where category='sales') as sales_ready,
       exists(select 1 from pg_constraint where conname='wlf_requests_status_v290') as observation_ready,
       to_regprocedure('wlf_private.qms_breakdown(jsonb)') is not null as qms_breakdown_ready;
