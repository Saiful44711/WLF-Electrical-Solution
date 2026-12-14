-- WLF Electrical Solution v3.4.0 - fresh install, part 4 of 4.
-- Only for a NEW, EMPTY Supabase project. Paste the whole file in SQL Editor > New query > Run.
-- Run part 1, then 2, then 3, then 4, in that order, each once.


-- ==================== UPDATE_V290.sql ====================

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


-- ==================== UPDATE_V291.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.9.1
--   * Technical Support: two new access ticks for every section, set by the Super Admin per user:
--       - "see all request status (cards only)": the user sees the request cards of that section
--         (reference, status, project, lift, problem line, who submitted, when, who has it, working time).
--         No solution, hardware, history or action buttons.
--       - "download filtered report": the user downloads the same filtered Excel / PDF report that R&I uses,
--         for that section only.
--     Users without these ticks cannot see other people's requests or download reports.
--     R&I users and the Super Admin keep their current full access.
--   * Factory Maintenance support request: Warranty / Non-warranty choice is mandatory (new radio field).
--   * Admin Panel QMS: NICE3000+ rows sort by kW (7.5 before 11); a total row with 0 lifts shows 0 %.
--   * Re-runnable: each step checks whether it has already been applied.
-- =====================================================================
begin;

-- ---------------------------------------------------------------- 1. access catalog: the two new ticks per section
do $r$ begin
  if to_regprocedure('wlf_private.catalog_before_v291()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v291;
  end if;
end $r$;

create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.catalog_before_v291() || coalesce((
    select jsonb_agg(z.item order by z.so, z.o) from (
      select jsonb_build_object('key','support:'||t.id||':status','label',replace(t.title,' Support Request','')||' · see all request status (cards only)','group','Technical Support') item,
             t.sort_order so, 1 o
        from wlf_private.support_teams() t
      union all
      select jsonb_build_object('key','support:'||t.id||':report','label',replace(t.title,' Support Request','')||' · download filtered report','group','Technical Support'),
             t.sort_order, 2
        from wlf_private.support_teams() t
    ) z), '[]'::jsonb)
$$;

-- ---------------------------------------------------------------- 2. status cards for holders of the status tick
create or replace function wlf_private.support_cards(p jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  u public.wlf_profiles := wlf_private.me();
  c text := coalesce(p->>'category','');
  st text := btrim(coalesce(p->>'status',''));
  q text := lower(btrim(coalesce(p->>'query','')));
  total integer; out jsonb;
begin
  if u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
  if not exists(select 1 from wlf_private.support_teams() t where t.id=c) then raise exception 'Unknown support section'; end if;
  if u.role='User' and not wlf_private.can('support:'||c||':status') then raise exception 'Permission denied'; end if;
  select count(*) into total from public.wlf_requests r
   where r.category=c and r.deleted_at is null and (st='' or r.status=st)
     and (q='' or strpos(lower(r.reference||' '||coalesce(r.values->>'project','')||' '||coalesce(r.values->>'lift','')||' '||coalesce(r.values->>'problem','')),q)>0);
  select coalesce(jsonb_agg(z.x order by z.ua desc, z.rid), '[]'::jsonb) into out from (
    select jsonb_build_object('id',r.id,'reference',r.reference,'category',r.category,'status',r.status,
        'project',coalesce(r.values->>'project',''),'lift',coalesce(r.values->>'lift',''),'problem',coalesce(r.values->>'problem',''),
        'requester',coalesce((select coalesce(w.name,'')||' ('||coalesce(w.employee_id,'')||')' from public.wlf_profiles w where w.id=r.created_by),''),
        'assignedTo',coalesce((select coalesce(w.name,'')||' ('||coalesce(w.employee_id,'')||')' from public.wlf_profiles w where w.id=r.assigned_to),''),
        'submittedAt',r.created_at,'updatedAt',r.updated_at,'mine',r.created_by=u.id,
        'receivedAt',(select max(h.at) from public.wlf_history h where h.request_id=r.id and h.action='receive')) x,
      r.updated_at ua, r.id rid
      from public.wlf_requests r
     where r.category=c and r.deleted_at is null and (st='' or r.status=st)
       and (q='' or strpos(lower(r.reference||' '||coalesce(r.values->>'project','')||' '||coalesce(r.values->>'lift','')||' '||coalesce(r.values->>'problem','')),q)>0)
     order by r.updated_at desc, r.id
     limit 300) z;
  return jsonb_build_object('cards',out,'total',total,
    'forms',(select coalesce(jsonb_object_agg(w.category, w.schema||jsonb_build_object('revision',w.revision)),'{}'::jsonb) from public.wlf_forms w where w.category=c));
end
$$;

-- ---------------------------------------------------------------- 3a. the report rows for a section holder: the same filters as R&I's report, for every user of the section
create or replace function wlf_private.support_report_rows(f jsonb) returns setof wlf_requests
language sql stable security definer set search_path='' as $$
 select r.* from public.wlf_requests r
 where r.deleted_at is null
 and(coalesce(f->>'category','')='' or r.category=f->>'category')
 and(coalesce(f->>'status','')='' or r.status=f->>'status')
 and(coalesce(f->>'assignee','')='' or r.assigned_to=(select id from public.wlf_profiles where email=f->>'assignee'))
 and(coalesce(f->>'engineer','')='' or case when f->>'dateBasis'='solved' or f->>'status'='Solved' then r.solved_by=(select id from public.wlf_profiles where email=f->>'engineer') else exists(select 1 from public.wlf_history h join public.wlf_profiles p on p.id=h.actor where h.request_id=r.id and p.email=f->>'engineer' and h.action in ('receive','solve','forward','notSolved','pending')) end)
 and(coalesce(f->>'from','')='' or (case when f->>'dateBasis'='solved' then r.solved_at else r.created_at end at time zone 'Asia/Dhaka')::date >= (f->>'from')::date)
 and(coalesce(f->>'to','')='' or (case when f->>'dateBasis'='solved' then r.solved_at else r.created_at end at time zone 'Asia/Dhaka')::date <= (f->>'to')::date)
 and(coalesce(f->>'query','')='' or position(lower(left(f->>'query',200)) in lower(r.search_text||' '||r.reference||' '||r.id||' '||r.solution))>0)
 and(coalesce(f->>'controller','')='' or exists(select 1 from wlf_private.field_choices(r.form_schema,r.values,'controller') x where lower(x)=lower(btrim(f->>'controller'))))
 and(coalesce(f->>'sub','')='' or exists(select 1 from wlf_private.field_choices(r.form_schema,r.values,'sub') x where lower(x)=lower(btrim(f->>'sub'))))
 and(coalesce(f->>'area','')='' or lower(btrim(coalesce(r.values->>'area','')))=lower(btrim(f->>'area')))
 and(coalesce(f->>'salesWing','')='' or lower(btrim(coalesce(r.values->>'sales_wing','')))=lower(btrim(f->>'salesWing')))
 and(coalesce(f->>'salesCategory','')='' or lower(btrim(coalesce(r.values->>'sales_category','')))=lower(btrim(f->>'salesCategory'))
     or lower(btrim(coalesce(r.values->>'sales_category',''))) like lower(btrim(f->>'salesCategory'))||':%')
 order by r.updated_at desc, r.id
$$;

-- ---------------------------------------------------------------- 3. filtered report for holders of the report tick (not R&I)
create or replace function wlf_private.support_report_user(p jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  c text := coalesce(p->>'category','');
  lim integer := 25;
  offst integer := greatest(0,coalesce(nullif(p->>'cursor','')::integer,0));
  total integer; arr jsonb;
begin
  if (wlf_private.me()).status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
  if not wlf_private.can('support:'||c||':report') then raise exception 'Permission denied'; end if;
  if coalesce(p->>'from','')<>'' and coalesce(p->>'to','')<>'' and (p->>'from')::date>(p->>'to')::date then raise exception 'Invalid date range'; end if;
  select count(*) into total from wlf_private.support_report_rows(p) f where f.category=c;
  select coalesce(jsonb_agg(wlf_private.ticket(x,true)||jsonb_build_object('durationMinutes',x.duration_minutes,'hardwareIssue',x.hardware_issue) order by x.updated_at desc, x.id),'[]'::jsonb)
    into arr
    from (select * from wlf_private.support_report_rows(p) f where f.category=c limit lim offset offst) x;
  return jsonb_build_object('tickets',arr,'total',total,'cursor',offst::text,
    'nextCursor',case when offst+lim<total then (offst+lim)::text else '' end);
end
$$;

-- ---------------------------------------------------------------- 4. section list: status or report tick also opens the section
create or replace function wlf_private.workspace_sections(own boolean)
returns table(section text, label text)
language sql stable set search_path='' as $$
  select v.section,v.label from (values
    ('support','Technical Support',exists(select 1 from wlf_private.support_teams() t
        where wlf_private.team(t.id) or wlf_private.can('support:'||t.id||':status') or wlf_private.can('support:'||t.id||':report'))),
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
    ('documents','Documents Links',wlf_private.can('documents:view'))
  ) v(section,label,allowed) where v.allowed
$$;

-- ---------------------------------------------------------------- 5. RPC wrapper: new actions, then the previous chain
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v291(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v291;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  me public.wlf_profiles := wlf_private.me();
  result jsonb;
begin
  -- v2.9.1: status cards and filtered reports for the section ticks; R&I and the Super Admin use the chain below
  if a='getSupportCards' and jsonb_typeof(p)='object' then return wlf_private.support_cards(p); end if;
  if a='getSupportReport' and me.role='User' and jsonb_typeof(p)='object' then return wlf_private.support_report_user(p); end if;

  result := wlf_private.rpc_before_v291(a,args);

  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.9.1');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.catalog_before_v291() from public, anon, authenticated;
revoke all on function wlf_private.support_cards(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.support_report_user(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc_before_v291(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

-- ---------------------------------------------------------------- 6. Factory Maintenance: Warranty / Non-warranty is mandatory
update public.wlf_forms set revision=revision+1,
  schema=jsonb_set(schema,'{fields}',(
    select jsonb_agg(z.f order by z.o) from (
      select f, o::numeric o from jsonb_array_elements(schema->'fields') with ordinality q(f,o)
      union all
      select jsonb_build_object('id','warranty_status','help','','type','radio','label','Warranty / Non-warranty',
                                'options',jsonb_build_array('Warranty','Non-warranty'),'autoFill','','required',true),
             (select min(q2.o)::numeric from jsonb_array_elements(schema->'fields') with ordinality q2(f,o) where q2.f->>'id'='controller') - 0.5
    ) z))
 where category='maintenance'
   and exists(select 1 from jsonb_array_elements(schema->'fields') f where f->>'id'='controller')
   and not exists(select 1 from jsonb_array_elements(schema->'fields') f where f->>'id'='warranty_status');

-- ---------------------------------------------------------------- 7. Admin Panel QMS: sort by kW, and the QMS breakdown with the sort fix
CREATE OR REPLACE FUNCTION wlf_private.qms_breakdown(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
                       order by coalesce(substring(lower(k.name) from '([0-9]+(?:\.[0-9]+)?)\s*kw')::numeric, substring(k.name from '[0-9]+(?:\.[0-9]+)?')::numeric, 999999), lower(k.name), k.code)
                  from counted k where k.key=c.key),'[]'::jsonb))
           order by c.ord)
      from cats c join base b on b.key=c.key),'[]'::jsonb);
end
$function$;

-- ---------------------------------------------------------------- 8. finish
notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v291(text,jsonb)') is not null as v291_ready,
       exists(select 1 from pg_proc where proname='support_report_user') as report_ready,
       exists(select 1 from jsonb_array_elements(wlf_private.catalog()) x where x->>'key' like 'support:%:status') as status_tick_ready,
       exists(select 1 from public.wlf_forms w, jsonb_array_elements(w.schema->'fields') f where w.category='maintenance' and f->>'id'='warranty_status') as warranty_ready;


-- ==================== UPDATE_V292.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.9.2
--   * Damage Demand can hold several items. Each item moves on its own (or several together):
--       Pending (demand not received) -> In Process (demand received) -> Sent to Site
--       -> Receive at Factory (the damaged item is back; it goes to Damage Repair as Pending)
--       -> Repaired -> In Warranty Store (given to the Warranty Support Store for reuse)
--       or Pending -> Wasted (Damage Waste).
--   * New access ticks (Super Admin sets them per user): Send to Site, Receive at Factory, Damage Repair view,
--     Repair Receive, Send to Warranty Store, Waste, Damage Waste view.
--   * Super Admin can undo every step (one step back each time) and undo "Receive demand".
--     Every step and every undo is kept in the item history (who and when).
--   * Damage Repair and Damage Waste lists with filters and totals (sent, back at factory, repaired, given to
--     the store, wasted) and a component breakdown.
--   * Existing demands keep their data: each becomes a demand with one item
--     (Pending if not received, In Process if received).
--   * Fix: restoring a deleted damage demand from the Recycle bin failed; it works now (with its items).
--   * Re-runnable: each step checks whether it has already been applied.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v291(text,jsonb)') is null then
    raise exception 'apply UPDATE_V291.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 0. fix: a damage demand restored from the Recycle bin keeps its number
-- (the number column refused the old value, so the restore failed)
alter table wlf_private.damage_demands alter column demand_no set generated by default;

-- ---------------------------------------------------------------- 1. items and their history
create table if not exists wlf_private.damage_items (
  id uuid primary key default gen_random_uuid(),
  demand_id uuid not null,
  position integer not null check (position between 1 and 30),
  created_at timestamptz not null default now(),
  item_name text not null check (length(item_name) between 1 and 180),
  item_code text not null default '' check (length(item_code) <= 120),
  item_spec text not null default '' check (length(item_spec) <= 240),
  quantity integer not null check (quantity between 1 and 999999),
  catalog_id uuid,
  component_model text,
  supplier text,
  brand text,
  item_price numeric(14,2),
  stage text not null default 'Demand'
    check (stage in ('Demand','In Process','Sent to Site','Repair Pending','Repaired','In Warranty Store','Wasted')),
  sent_at timestamptz, sent_by uuid, sent_name text,
  factory_at timestamptz, factory_by uuid, factory_name text,
  repaired_at timestamptz, repaired_by uuid, repaired_name text,
  store_at timestamptz, store_by uuid, store_name text,
  wasted_at timestamptz, wasted_by uuid, wasted_name text,
  unique (demand_id, position)
);
alter table wlf_private.damage_items enable row level security;
revoke all on wlf_private.damage_items from public, anon, authenticated;
create index if not exists wlf_damage_items_demand_idx on wlf_private.damage_items(demand_id);
create index if not exists wlf_damage_items_stage_idx on wlf_private.damage_items(stage);

create table if not exists wlf_private.damage_item_events (
  id bigint generated always as identity primary key,
  item_id uuid not null,
  demand_id uuid not null,
  action text not null,
  from_stage text not null,
  to_stage text not null,
  actor uuid not null,
  actor_name text not null,
  at timestamptz not null default now(),
  undone_at timestamptz,
  undone_name text
);
alter table wlf_private.damage_item_events enable row level security;
revoke all on wlf_private.damage_item_events from public, anon, authenticated;
create index if not exists wlf_damage_item_events_item_idx on wlf_private.damage_item_events(item_id, id desc);
create index if not exists wlf_damage_item_events_demand_idx on wlf_private.damage_item_events(demand_id);

-- existing demands: one item each
insert into wlf_private.damage_items(demand_id,position,created_at,item_name,item_code,item_spec,quantity,catalog_id,component_model,supplier,brand,item_price,stage)
select d.request_id,1,d.created_at,d.item_name,coalesce(d.item_code,''),coalesce(d.item_spec,''),d.quantity,d.catalog_id,d.component_model,d.supplier,d.brand,d.item_price,
       case when d.received_at is null then 'Demand' else 'In Process' end
  from wlf_private.damage_demands d
 where not exists (select 1 from wlf_private.damage_items i where i.demand_id=d.request_id);

-- ---------------------------------------------------------------- 2. helpers
create or replace function wlf_private.damage_action_label(a text) returns text
language sql immutable set search_path='' as $$
  select case a when 'send' then 'Send to Site' when 'factory' then 'Receive at Factory' when 'repair' then 'Repair Receive'
    when 'store' then 'Send to Warranty Store' when 'waste' then 'Waste' when 'undo' then 'Undo'
    when 'undo receive' then 'Undo Receive demand' else a end
$$;

create or replace function wlf_private.damage_item_json(i wlf_private.damage_items) returns jsonb
language sql stable set search_path='' as $$
  select jsonb_build_object(
    'id',i.id,'position',i.position,'itemName',i.item_name,'itemCode',i.item_code,'itemSpec',i.item_spec,
    'quantity',i.quantity,'itemPrice',i.item_price,'supplier',coalesce(i.supplier,''),'stage',i.stage,
    'sentAt',i.sent_at,'sentBy',i.sent_name,'factoryAt',i.factory_at,'factoryBy',i.factory_name,
    'repairedAt',i.repaired_at,'repairedBy',i.repaired_name,'storeAt',i.store_at,'storeBy',i.store_name,
    'wastedAt',i.wasted_at,'wastedBy',i.wasted_name,
    'lastStep',(select jsonb_build_object('action',e.action,'label',wlf_private.damage_action_label(e.action),'at',e.at,'by',e.actor_name)
                  from wlf_private.damage_item_events e
                 where e.item_id=i.id and e.undone_at is null and e.action in ('send','factory','repair','store','waste')
                 order by e.id desc limit 1))
$$;

create or replace function wlf_private.damage_flow_status(d wlf_private.damage_demands) returns text
language sql stable set search_path='' as $$
  select case
    when d.received_at is null then 'Pending'
    when not exists (select 1 from wlf_private.damage_items i where i.demand_id=d.request_id) then 'In Process'
    when not exists (select 1 from wlf_private.damage_items i where i.demand_id=d.request_id
                      and i.stage not in ('Repair Pending','Repaired','In Warranty Store','Wasted')) then 'Returned to Factory'
    when not exists (select 1 from wlf_private.damage_items i where i.demand_id=d.request_id
                      and i.stage in ('Demand','In Process')) then 'Sent to Site'
    when exists (select 1 from wlf_private.damage_items i where i.demand_id=d.request_id
                  and i.stage not in ('Demand','In Process')) then 'Partly sent'
    else 'In Process' end
$$;

-- the list row keeps every earlier field and adds the items and the flow status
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
    'flow',wlf_private.damage_flow_status(d),
    'items',coalesce((select jsonb_agg(wlf_private.damage_item_json(i) order by i.position)
                        from wlf_private.damage_items i where i.demand_id=d.request_id),
             jsonb_build_array(jsonb_build_object('id',null,'position',1,'itemName',d.item_name,'itemCode',d.item_code,
               'itemSpec',d.item_spec,'quantity',d.quantity,'itemPrice',d.item_price,'supplier',coalesce(d.supplier,''),
               'stage',case when d.received_at is null then 'Demand' else 'In Process' end)))
  )
$$;

-- an older demand restored from the Recycle bin may have no items yet
create or replace function wlf_private.damage_ensure_items(d wlf_private.damage_demands) returns void
language plpgsql security definer set search_path='' as $$
begin
  if d.request_id is null then return; end if;
  -- items left from an earlier demand of the same request (deleted, then raised again) are removed
  delete from wlf_private.damage_items i where i.demand_id=d.request_id and i.created_at<d.created_at
    and not exists (select 1 from wlf_private.damage_items j where j.demand_id=d.request_id and j.created_at>=d.created_at);
  if not exists (select 1 from wlf_private.damage_items i where i.demand_id=d.request_id) then
    insert into wlf_private.damage_items(demand_id,position,created_at,item_name,item_code,item_spec,quantity,catalog_id,component_model,supplier,brand,item_price,stage)
    values (d.request_id,1,d.created_at,d.item_name,coalesce(d.item_code,''),coalesce(d.item_spec,''),d.quantity,d.catalog_id,d.component_model,
            d.supplier,d.brand,d.item_price,case when d.received_at is null then 'Demand' else 'In Process' end);
  end if;
end
$$;

create or replace function wlf_private.damage_demand_full(did uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare d wlf_private.damage_demands;
begin
  select * into d from wlf_private.damage_demands where request_id=did;
  if not found then return null; end if;
  perform wlf_private.damage_ensure_items(d);
  return wlf_private.damage_demand_detail(d) || jsonb_build_object('flowHistory',coalesce((
    select jsonb_agg(jsonb_build_object('item',i.item_name,'position',i.position,'action',e.action,
      'label',wlf_private.damage_action_label(e.action),'from',e.from_stage,'to',e.to_stage,'by',e.actor_name,'at',e.at,
      'undoneAt',e.undone_at,'undoneBy',e.undone_name) order by e.id desc)
    from wlf_private.damage_item_events e join wlf_private.damage_items i on i.id=e.item_id
    where e.demand_id=did),'[]'::jsonb));
end
$$;

-- one extra item of a new demand: from the Hardware Database or typed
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
    'quantity',q::integer,'catalogId',c.id,'model',c.model,'supplier',coalesce(c.supplier,y->>'supplierName'),'brand',c.brand,'price',c.value);
end
$$;

-- ---------------------------------------------------------------- 3. the item steps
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
    ('waste','Repair Pending','Wasted','damage:waste')) v(a,f,t,k) where v.a=act;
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
      wasted_name=case when act='waste' then u.name else wasted_name end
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
   where item_id=it.id and undone_at is null and action in ('send','factory','repair','store','waste') order by id desc limit 1;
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
    wasted_name=case when e.action='waste' then null else wasted_name end
   where id=it.id;
  update wlf_private.damage_item_events set undone_at=now(),undone_name=u.name where id=e.id;
  insert into wlf_private.damage_item_events(item_id,demand_id,action,from_stage,to_stage,actor,actor_name)
    values (it.id,it.demand_id,'undo',e.to_stage,e.from_stage,u.id,u.name);
  return jsonb_build_object('undone',wlf_private.damage_action_label(e.action),'stage',e.from_stage,
    'demands',jsonb_build_array(wlf_private.damage_demand_full(it.demand_id)));
end
$$;

-- Super Admin: undo "Receive demand" while no item has moved on
create or replace function wlf_private.damage_receive_undo(p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  u public.wlf_profiles := wlf_private.me();
  d wlf_private.damage_demands;
begin
  if u.role is distinct from 'Super Admin' or u.status is distinct from 'Approved' then raise exception 'Only the Super Admin can undo a receive.'; end if;
  select * into d from wlf_private.damage_demands where request_id=nullif(p->>'id','')::uuid for update;
  if not found then raise exception 'Damage demand not found. Refresh the list.'; end if;
  if d.received_at is null then raise exception 'This demand is already Pending.'; end if;
  perform wlf_private.damage_ensure_items(d);
  if exists (select 1 from wlf_private.damage_items where demand_id=d.request_id and stage<>'In Process') then
    raise exception 'Undo the item steps first (Send to Site and later). Then undo the receive.';
  end if;
  insert into wlf_private.damage_item_events(item_id,demand_id,action,from_stage,to_stage,actor,actor_name)
    select i.id,i.demand_id,'undo receive','In Process','Demand',u.id,u.name||' (received by '||coalesce(d.received_name,'')||')'
      from wlf_private.damage_items i where i.demand_id=d.request_id;
  update wlf_private.damage_items set stage='Demand' where demand_id=d.request_id;
  update wlf_private.damage_demands set received_at=null,received_by=null,received_name=null,received_comment=null
   where request_id=d.request_id;
  return wlf_private.damage_demand_full(d.request_id);
end
$$;

-- ---------------------------------------------------------------- 4. Damage Repair and Damage Waste lists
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
    if not (sup or u.permissions && array['damage:waste:view','damage:waste']) then
      raise exception 'Damage Waste access required. Ask the Super Admin.';
    end if;
    stages := array['Wasted'];
  else
    raise exception 'Unknown list.';
  end if;
  if f>t then raise exception 'From date must be on or before To date.'; end if;
  t_from := coalesce(f::timestamp at time zone 'Asia/Dhaka','-infinity'::timestamptz);
  t_to := coalesce((t+1)::timestamp at time zone 'Asia/Dhaka','infinity'::timestamptz);

  with base as materialized (
    select i.*, d.demand_no, d.category, d.project, d.lift_id, d.request_reference
      from wlf_private.damage_items i join wlf_private.damage_demands d on d.request_id=i.demand_id
     where (cat='' or d.category=cat)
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
      coalesce(sum(quantity) filter (where stage='Wasted' and wasted_at>=t_from and wasted_at<t_to),0) wasted
      from base group by lower(item_name)
  )
  select jsonb_build_object(
    'rows',coalesce((select jsonb_agg(wlf_private.damage_item_json(x) || jsonb_build_object(
          'demandId',z.demand_id,'reference','DD-'||z.demand_no,'category',z.category,'project',z.project,'lift',z.lift_id,
          'requestReference',z.request_reference)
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
      'wasted',(select coalesce(sum(quantity),0) from base where stage='Wasted' and wasted_at>=t_from and wasted_at<t_to),
      'wastedDemands',(select count(distinct demand_id) from base where stage='Wasted' and wasted_at>=t_from and wasted_at<t_to)),
    'components',coalesce((select jsonb_agg(to_jsonb(c) order by c.received desc, c.wasted desc, lower(c.component)) from comps c
                            where c.received>0 or c.wasted>0 or c.repaired>0),'[]'::jsonb),
    'componentOptions',coalesce((select jsonb_agg(x order by lower(x)) from (select min(i.item_name) x from wlf_private.damage_items i
                            where i.stage in ('Repair Pending','Repaired','In Warranty Store','Wasted') group by lower(i.item_name)) o),'[]'::jsonb),
    'can',jsonb_build_object('repair',sup or 'damage:repair'=any(u.permissions),'store',sup or 'damage:store'=any(u.permissions),
                             'waste',sup or 'damage:waste'=any(u.permissions),'undo',sup)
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
    select dmd.request_id from wlf_private.damage_demands dmd
    where (from_date is null or dmd.created_at >= from_date::timestamp at time zone 'Asia/Dhaka')
      and (to_date is null or dmd.created_at < (to_date+1)::timestamp at time zone 'Asia/Dhaka')
      and (coalesce(p->>'category','')='' or dmd.category=p->>'category')
      and (coalesce(p->>'status','')='' or p->>'status'=case when dmd.received_at is null then 'Pending' else 'Received' end)
      and position(lower(left(btrim(coalesce(p->>'lift','')),200)) in lower(dmd.lift_id))>0
      and position(lower(left(btrim(coalesce(p->>'project','')),200)) in lower(dmd.project))>0
      and wlf_private.damage_filter_choice(dmd.controllers,p->>'controller')
      and wlf_private.damage_filter_choice(dmd.problem_categories,p->>'problemCategory')
      and wlf_private.damage_filter_choice(array[dmd.item_name],p->>'component')
  ), its as (
    select i.item_name, i.quantity, i.demand_id from wlf_private.damage_items i join dm on dm.request_id=i.demand_id
  ), tot as (select coalesce(sum(quantity),0) units from its),
  comps as (select min(item_name) component, sum(quantity) units, count(distinct demand_id) demands from its group by lower(item_name))
  select jsonb_build_object('units',tot.units,'components',coalesce((select jsonb_agg(jsonb_build_object(
      'label',c.component,'units',c.units,'demands',c.demands,'percentage',round(c.units*100.0/nullif(tot.units,0),2))
      order by c.units desc, lower(c.component)) from comps c),'[]'::jsonb))
  into result from tot;
  return result;
end
$$;

-- ---------------------------------------------------------------- 5. access catalog: the new ticks
do $r$ begin
  if to_regprocedure('wlf_private.catalog_before_v292()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v292;
  end if;
end $r$;

create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.catalog_before_v292() || '[
    {"key":"damage:send","label":"Send to Site (demand items)","group":"Damage Demand"},
    {"key":"damage:factory","label":"Receive at Factory (damaged items back from site)","group":"Damage Demand"},
    {"key":"damage:repair:view","label":"Damage Repair · see the list and dashboard","group":"Damage Repair"},
    {"key":"damage:repair","label":"Damage Repair · Repair Receive","group":"Damage Repair"},
    {"key":"damage:store","label":"Damage Repair · Send to Warranty Store","group":"Damage Repair"},
    {"key":"damage:waste","label":"Damage Repair · Waste","group":"Damage Repair"},
    {"key":"damage:waste:view","label":"Damage Waste · see the list and dashboard","group":"Damage Waste"}
  ]'::jsonb
$$;

-- ---------------------------------------------------------------- 6. RPC wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v292(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v292;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  u public.wlf_profiles;
  result jsonb;
  extra jsonb;
  prepared jsonb := '[]'::jsonb;
  x jsonb;
  n integer := 1;
  d wlf_private.damage_demands;
begin
  if a in ('damageItemStep','undoDamageItem','undoDamageReceive','getDamageFlow','getDamageFlowReport') then
    if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid request.'; end if;
    if a='damageItemStep' then return wlf_private.damage_item_act(p); end if;
    if a='undoDamageItem' then return wlf_private.damage_item_undo(p); end if;
    if a='undoDamageReceive' then return wlf_private.damage_receive_undo(p); end if;
    if a='getDamageFlow' then return wlf_private.damage_flow(p,false); end if;
    return wlf_private.damage_flow(p,true);
  end if;

  if a='createDamageDemand' and jsonb_typeof(p)='object' then
    extra := coalesce(p->'extraItems','[]'::jsonb);
    if jsonb_typeof(extra) is distinct from 'array' then raise exception 'Invalid item list.'; end if;
    if jsonb_array_length(extra)>29 then raise exception 'A demand can have up to 30 items.'; end if;
    for x in select value from jsonb_array_elements(extra) loop
      n := n+1;
      prepared := prepared || jsonb_build_array(wlf_private.damage_item_prepare(x,n));
    end loop;
    result := wlf_private.rpc_before_v292(a,args);
    select * into d from wlf_private.damage_demands where request_id=nullif(p->>'id','')::uuid;
    if found and not exists (select 1 from wlf_private.damage_items i where i.demand_id=d.request_id and i.created_at>=d.created_at) then
      perform wlf_private.damage_ensure_items(d);
      insert into wlf_private.damage_items(demand_id,position,created_at,item_name,item_code,item_spec,quantity,catalog_id,component_model,supplier,brand,item_price,stage)
      select d.request_id,1+o::integer,d.created_at,y->>'itemName',y->>'itemCode',y->>'itemSpec',(y->>'quantity')::integer,
             nullif(y->>'catalogId','')::uuid,y->>'model',y->>'supplier',y->>'brand',nullif(y->>'price','')::numeric,'Demand'
        from jsonb_array_elements(prepared) with ordinality z(y,o);
    end if;
    return result;
  end if;

  if a='getDamageDemand' and jsonb_typeof(p)='object' then
    result := wlf_private.rpc_before_v292(a,args);
    return coalesce(wlf_private.damage_demand_full((result->>'id')::uuid),result);
  end if;

  result := wlf_private.rpc_before_v292(a,args);

  if a='receiveDamageDemand' and jsonb_typeof(result)='object' and nullif(result->>'id','') is not null then
    select * into d from wlf_private.damage_demands where request_id=(result->>'id')::uuid;
    if found and d.received_at is not null then
      perform wlf_private.damage_ensure_items(d);
      update wlf_private.damage_items set stage='In Process' where demand_id=d.request_id and stage='Demand';
      result := wlf_private.damage_demand_full(d.request_id);
    end if;
  elsif a='getDamageDashboard' and jsonb_typeof(result)='object' and result ? 'components' then
    result := result || wlf_private.damage_item_stats(p - 'status');
  elsif a='getDamageReport' and jsonb_typeof(result)='object' and result ? 'components' then
    result := result || wlf_private.damage_item_stats(p);
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.9.2','damageFlow',true);
  end if;
  return result;
end
$$;

revoke all on function wlf_private.damage_action_label(text) from public, anon, authenticated;
revoke all on function wlf_private.damage_item_json(wlf_private.damage_items) from public, anon, authenticated;
revoke all on function wlf_private.damage_flow_status(wlf_private.damage_demands) from public, anon, authenticated;
revoke all on function wlf_private.damage_ensure_items(wlf_private.damage_demands) from public, anon, authenticated;
revoke all on function wlf_private.damage_demand_full(uuid) from public, anon, authenticated;
revoke all on function wlf_private.damage_item_prepare(jsonb,integer) from public, anon, authenticated;
revoke all on function wlf_private.damage_item_act(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.damage_item_undo(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.damage_receive_undo(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.damage_flow(jsonb,boolean) from public, anon, authenticated;
revoke all on function wlf_private.damage_item_stats(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.catalog_before_v292() from public, anon, authenticated;
revoke all on function wlf_private.rpc_before_v292(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

commit;

select to_regprocedure('wlf_private.rpc_before_v292(text,jsonb)') is not null as v292_ready,
       (select count(*) from wlf_private.damage_demands d where not exists (select 1 from wlf_private.damage_items i where i.demand_id=d.request_id)) = 0 as items_ready,
       exists (select 1 from jsonb_array_elements(wlf_private.catalog()) x where x->>'key'='damage:factory') as ticks_ready;


-- ==================== UPDATE_V293.sql ====================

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


-- ==================== UPDATE_V294.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.9.4
--   * Technical Support cards: Pending first (oldest first), then In Process (Received / Forwarded), Hold,
--     Under Observation; Solved, Not Solved and Cancelled move to the bottom (newest change first).
--   * Damage Repair / Damage Waste red counts: an item of a deleted demand is no longer counted.
--   * Monthly Damage Demand report and the Excel backup carry every item of a demand
--     (item status, warranty status, price).
--   * System status: database size, file storage size and the largest tables (Super Admin).
--   * Super Admin action log: deletes, restores, undo, imports, settings and access changes in one list.
--   * "Claim Sent to Supplier" is now "Supplier Claimed" in the access list.
--   * Row Level Security on the online-presence table (extra safety; it was never reachable from a browser).
--   * Every earlier record keeps its data. Re-runnable.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v293(text,jsonb)') is null then
    raise exception 'apply UPDATE_V293.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. presence: Row Level Security
alter table wlf_private.presence enable row level security;
revoke all on table wlf_private.presence from public, anon, authenticated;

-- ---------------------------------------------------------------- 2. Technical Support: open requests first
do $r$ begin
  if to_regprocedure('wlf_private.filtered_before_v294(jsonb)') is null then
    alter function wlf_private.filtered(jsonb) rename to filtered_before_v294;
  end if;
end $r$;

create or replace function wlf_private.support_rank(st text) returns integer
language sql immutable set search_path='' as $$
  select case st when 'Pending' then 0 when 'Received' then 1 when 'Forwarded' then 1 when 'Hold' then 2
                 when 'Under Observation' then 3 when 'Solved' then 4 when 'Not Solved' then 4 else 5 end
$$;

-- the list of the Technical Support page asks for {order:'open'}; reports keep the newest change first
create or replace function wlf_private.filtered(f jsonb)
returns setof public.wlf_requests language sql stable security definer set search_path='' as $$
  select r.* from wlf_private.filtered_before_v294(f) r
  order by case when f->>'order'='open' then wlf_private.support_rank(r.status) else 0 end,
           case when f->>'order'='open' and r.status='Pending' then r.created_at end asc nulls last,
           r.updated_at desc, r.id
$$;

-- ---------------------------------------------------------------- 3. monthly Damage Demand report: every item
do $r$ begin
  if to_regprocedure('wlf_private.report_data_before_v294(text,date)') is null then
    alter function wlf_private.report_data(text,date) rename to report_data_before_v294;
  end if;
end $r$;

create or replace function wlf_private.damage_items_export(rid uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(jsonb_build_object('position',i.position,'item',i.item_name,'code',i.item_code,'spec',i.item_spec,
      'supplier',coalesce(i.supplier,''),'brand',coalesce(i.brand,''),'model',coalesce(i.component_model,''),'price',i.item_price,
      'quantity',i.quantity,'stage',i.stage,'sentAt',i.sent_at,'factoryAt',i.factory_at,'repairedAt',i.repaired_at,
      'storeAt',i.store_at,'wastedAt',i.wasted_at,'wasteDoneAt',i.waste_done_at) order by i.position),'[]'::jsonb)
  from wlf_private.damage_items i where i.demand_id=rid
$$;

create or replace function wlf_private.report_data(kind text, mon date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare out jsonb;
begin
  out := wlf_private.report_data_before_v294(kind,mon);
  if kind='damage' and jsonb_typeof(out->'records')='array' then
    out := jsonb_set(out,'{records}',coalesce((
      select jsonb_agg(case when d.request_id is null then r
               else r||jsonb_build_object('items',wlf_private.damage_items_export(d.request_id),
                 'warranty',wlf_private.damage_warranty(d.form_values),'flow',wlf_private.damage_flow_status(d),
                 'price',d.item_price) end order by o)
        from jsonb_array_elements(out->'records') with ordinality t(r,o)
        left join wlf_private.damage_demands d on 'DD-'||d.demand_no=r->>'reference'),'[]'::jsonb));
  end if;
  return out;
end
$$;

-- ---------------------------------------------------------------- 4. Excel backup of Damage Demand / Supplier Claim: every item
do $r$ begin
  if to_regprocedure('public.wlf_excel_admin_before_v294(text,uuid,jsonb)') is null then
    alter function public.wlf_excel_admin(text,uuid,jsonb) rename to wlf_excel_admin_before_v294;
  end if;
end $r$;

create or replace function public.wlf_excel_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare out jsonb;
begin
  out := public.wlf_excel_admin_before_v294(action,actor,payload);
  -- the items are added beside the stored demand; the fingerprint and the restore read only "demand"
  if jsonb_typeof(out)='object' and out->>'kind' in ('damage','claim') and jsonb_typeof(out->'records')='array' then
    out := jsonb_set(out,'{records}',coalesce((
      select jsonb_agg(r||jsonb_build_object('items',wlf_private.damage_items_export((r->>'id')::uuid),
               'warranty',wlf_private.damage_warranty(r->'demand'->'form_values')) order by o)
        from jsonb_array_elements(out->'records') with ordinality t(r,o)),'[]'::jsonb));
  end if;
  return out;
end
$$;
alter function public.wlf_excel_admin(text,uuid,jsonb) set jit = 'off';

-- ---------------------------------------------------------------- 5. Super Admin action log
create table if not exists wlf_private.admin_log(
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid,
  actor_name text not null default '',
  action text not null,
  detail jsonb not null default '{}'::jsonb
);
create index if not exists admin_log_at_idx on wlf_private.admin_log(at desc);
alter table wlf_private.admin_log enable row level security;
revoke all on wlf_private.admin_log from public, anon, authenticated;

-- only these keys of a request are kept (never a password, a token or form text)
create or replace function wlf_private.admin_log_detail(p jsonb, result jsonb) returns jsonb
language sql immutable set search_path='' as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id',left(p->>'id',80),'ids',case when jsonb_typeof(p->'ids')='array' then jsonb_array_length(p->'ids') end,
    'email',left(p->>'email',160),'reference',left(coalesce(p->>'reference',result->>'reference'),80),
    'system',left(p->>'system',80),'model',left(p->>'model',120),
    'name',left(coalesce(p->>'name',p->>'title'),160),'category',left(p->>'category',80),'kind',left(p->>'kind',80),
    'from',left(p->>'from',20),'to',left(p->>'to',20),
    'yellowDays',p->>'yellowDays','redDays',p->>'redDays',
    'rows',case when jsonb_typeof(p->'rows')='array' then jsonb_array_length(p->'rows') end,
    'removed',coalesce(result->>'removed',result->>'deleted',result->>'restored',result->>'purged'),
    'undone',result->>'undone'))
$$;

-- ---------------------------------------------------------------- 6. database size (Super Admin)
create or replace function wlf_private.db_size() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare files bigint := null; nfiles bigint := null;
begin
  if to_regclass('storage.objects') is not null then
    execute 'select coalesce(sum((metadata->>''size'')::bigint),0), count(*) from storage.objects' into files, nfiles;
  end if;
  return jsonb_build_object(
    'database',pg_database_size(current_database()),
    'files',files,'fileCount',nfiles,
    'tables',(select coalesce(jsonb_agg(jsonb_build_object('name',t.n,'bytes',t.b,'rows',t.r) order by t.b desc),'[]'::jsonb) from (
       select c.relname n, pg_total_relation_size(c.oid) b, greatest(c.reltuples,0)::bigint r
         from pg_class c join pg_namespace s on s.oid=c.relnamespace
        where c.relkind='r' and s.nspname in ('public','wlf_private')
        order by pg_total_relation_size(c.oid) desc limit 8) t));
end
$$;

-- ---------------------------------------------------------------- 7. access list: Supplier Claimed
do $r$ begin
  if to_regprocedure('wlf_private.catalog_before_v294()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v294;
  end if;
end $r$;

create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(case when e->>'key'='supplier:claim' then jsonb_set(e,'{label}','"Mark \"Supplier Claimed\" on a Damage Demand"'::jsonb) else e end order by o),'[]'::jsonb)
    from jsonb_array_elements(wlf_private.catalog_before_v294()) with ordinality t(e,o)
$$;

-- ---------------------------------------------------------------- 8. RPC wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v294(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v294;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  u public.wlf_profiles;
  result jsonb;
  days integer;
begin
  if a in ('getDbSize','getAdminLog') then
    u := wlf_private.me();
    if u.role is distinct from 'Super Admin' or u.status is distinct from 'Approved' then raise exception 'Permission denied: Super Admin only'; end if;
    if a='getDbSize' then return wlf_private.db_size(); end if;
    days := case when coalesce(p->>'days','') ~ '^[0-9]{1,3}$' then least(366,greatest(1,(p->>'days')::integer)) else 30 end;
    return jsonb_build_object('days',days,'rows',coalesce((select jsonb_agg(z.x order by z.at desc) from (
      select l.at, jsonb_build_object('at',l.at,'by',coalesce(nullif(wlf_private.person_label(l.actor),''),l.actor_name,''),
               'action',l.action,'detail',l.detail) x
        from wlf_private.admin_log l where l.at>=now()-make_interval(days=>days)
      union all
      select l.at, jsonb_build_object('at',l.at,'by',case when l.actor is null then '' else coalesce(wlf_private.person_label(l.actor),'') end,
               'action','saveAppUserAccess','detail',jsonb_build_object('user',coalesce(wlf_private.person_label(l.target),''),'changes',l.changes)) x
        from wlf_private.access_log l where l.at>=now()-make_interval(days=>days)
      order by 1 desc limit 500) z),'[]'::jsonb));
  end if;

  if a in ('deleteDocumentCategory','deleteDocument','deleteDocumentFolder','resetAppUserPassword','deleteSupportRequest','saveSupportSchema',
           'deleteRiEntry','deleteRiProject','deleteDamageDemand','undoDamageItem','undoDamageReceive','clearClientErrors','deleteCatalogueRow',
           'renameCatalogueModel','deleteCatalogueModel','importCatalogue','deleteQmsLift','deleteQmsField','saveSupportAging','deleteAnnouncement',
           'restoreRecycleItem','purgeRecycleItems','purgeUsageLog','purgeUsageRange','undoSupplierReceive','adminImportData','adminImportComponents') then
    u := wlf_private.me();
  end if;

  result := wlf_private.rpc_before_v294(a,args);

  if u.id is not null and u.role='Super Admin' then
    insert into wlf_private.admin_log(actor,actor_name,action,detail)
      values(u.id,coalesce(u.name,''),a,wlf_private.admin_log_detail(p,case when jsonb_typeof(result)='object' then result else '{}'::jsonb end));
    delete from wlf_private.admin_log where at<now()-interval '400 days';
  end if;

  if a='getNavBadges' and jsonb_typeof(result)='object' then
    -- an item counts only while its demand exists (a deleted demand keeps its items for the Recycle bin / Excel restore)
    if result->>'repairPending' is not null then
      result := result||jsonb_build_object('repairPending',(select count(*) from wlf_private.damage_items i
        join wlf_private.damage_demands d on d.request_id=i.demand_id where i.stage='Repair Pending'));
    end if;
    if result->>'wastePending' is not null then
      result := result||jsonb_build_object('wastePending',(select count(*) from wlf_private.damage_items i
        join wlf_private.damage_demands d on d.request_id=i.demand_id where i.stage='Wasted'));
    end if;
  elsif a='getSupportCards' and jsonb_typeof(result->'cards')='array' then
    result := jsonb_set(result,'{cards}',coalesce((select jsonb_agg(c order by wlf_private.support_rank(c->>'status'),
        case when c->>'status'='Pending' then c->>'submittedAt' end asc nulls last, c->>'updatedAt' desc, o)
      from jsonb_array_elements(result->'cards') with ordinality t(c,o)),'[]'::jsonb));
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.9.4');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.support_rank(text), wlf_private.filtered(jsonb), wlf_private.filtered_before_v294(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.damage_items_export(uuid), wlf_private.report_data(text,date), wlf_private.report_data_before_v294(text,date) from public, anon, authenticated;
revoke all on function public.wlf_excel_admin_before_v294(text,uuid,jsonb), public.wlf_excel_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_excel_admin(text,uuid,jsonb) to service_role;
revoke all on function wlf_private.admin_log_detail(jsonb,jsonb), wlf_private.db_size() from public, anon, authenticated;
revoke all on function wlf_private.catalog_before_v294() from public, anon, authenticated;
revoke all on function wlf_private.rpc_before_v294(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

commit;

select to_regprocedure('wlf_private.rpc_before_v294(text,jsonb)') is not null as v294_ready,
       (select relrowsecurity from pg_class where oid='wlf_private.presence'::regclass) as presence_protected,
       to_regclass('wlf_private.admin_log') is not null as admin_log_ready;


-- ==================== UPDATE_V295.sql ====================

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


-- ==================== UPDATE_V296.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.9.6
--   * Support forms: Sales "Problem" sub-category list gets "Customer Complaint"; the Installation
--     Problem Sub-Category now depends on Problem Category (Electrical / Mechanical lists).
--   * Waiting for site data (every Technical Support section): the assigned R&I engineer starts a wait,
--     the requester is notified; "Site data sent" (requester) or "Site data received" (R&I) ends it.
--     Each wait is kept, so the waiting time adds up and the working time leaves it out.
--   * Chat inside a support request (requester, R&I, Super Admin) with photos in the private Storage
--     bucket "support-chat". No push for chat: an unread count on the card. Chat is never in a report.
--     Super Admin: backup / delete the chat of one request or of a period (Storage & Backup).
--   * Super Admin action log keeps 7 days; search a user to see their access and its change history.
--   * Usage Dashboard: search the activity log by user ID or name.
--   * Every earlier record keeps its data. Re-runnable.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v295(text,jsonb)') is null then
    raise exception 'apply UPDATE_V295.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. form lists
do $f$
declare
  fs jsonb; nf jsonb; cat_id text; sub_id text; parent jsonb; elec text; mech text; newmap jsonb := '{}'::jsonb;
  elec_list jsonb := '["Motor related issue","Vibration","Bumping","Electrical layout","Slow speed issue","SDB requirement","Others"]';
  mech_list jsonb := '["Aesthetic","Steel Rope","Motor related issue","Door related issue","Others"]';
begin
  -- Installation: Problem Sub-Category follows Problem Category
  select schema->'fields' into fs from public.wlf_forms where category='installation';
  if fs is not null then
    select f into parent from jsonb_array_elements(fs) f
      where lower(btrim(f->>'label'))='problem category' and f->>'type' in ('select','radio') limit 1;
    cat_id := parent->>'id';
    select f->>'id' into sub_id from jsonb_array_elements(fs) with ordinality x(f,o)
      where f->>'type'='select' and f->>'id' is distinct from cat_id
        and (f->>'id'='sub' or lower(f->>'label') like '%sub%categor%')
      order by (f->>'id'='sub') desc, o limit 1;
    if cat_id is not null and sub_id is not null then
      select o into elec from jsonb_array_elements_text(parent->'options') o where lower(btrim(o))='electrical' limit 1;
      select o into mech from jsonb_array_elements_text(parent->'options') o where lower(btrim(o))='mechanical' limit 1;
      if elec is not null then newmap := newmap||jsonb_build_object(elec,elec_list); end if;
      if mech is not null then newmap := newmap||jsonb_build_object(mech,mech_list); end if;
      if newmap<>'{}'::jsonb then
        select jsonb_agg(case when f->>'id'=sub_id then
                 (f-'options'-'optionMap'-'dependsOn')||jsonb_build_object('options','[]'::jsonb,'dependsOn',cat_id,
                   'optionMap',coalesce(case when f->>'dependsOn'=cat_id then f->'optionMap' end,'{}'::jsonb)||newmap)
               else f end order by o)
          into nf from jsonb_array_elements(fs) with ordinality x(f,o);
        nf := wlf_private.form_fields(nf);
        if nf is distinct from fs then
          update public.wlf_forms set schema=jsonb_set(schema,'{fields}',nf), revision=revision+1 where category='installation';
        end if;
      end if;
    end if;
  end if;

  -- Sales: "Customer Complaint" in every "Problem" sub-category list (before "Others" when there is one)
  select schema->'fields' into fs from public.wlf_forms where category='sales';
  if fs is not null then
    select jsonb_agg(case
        when jsonb_typeof(f->'optionMap')='object' and exists(select 1 from jsonb_object_keys(f->'optionMap') k where lower(btrim(k)) like 'problem%') then
          f||jsonb_build_object('optionMap',(select jsonb_object_agg(k,
              case when lower(btrim(k)) like 'problem%' and not exists(select 1 from jsonb_array_elements_text(v) z where lower(btrim(z))='customer complaint')
                   then (select coalesce(jsonb_agg(z order by n),'[]'::jsonb) from (
                           select z, case when lower(btrim(z)) in ('others','other') then 2*i+1 else 2*i end n
                             from jsonb_array_elements_text(v) with ordinality y(z,i)
                           union all
                           select 'Customer Complaint', coalesce((select 2*min(i) from jsonb_array_elements_text(v) with ordinality y(z,i) where lower(btrim(z)) in ('others','other')),2*jsonb_array_length(v)+2)
                         ) q)
                   else v end) from jsonb_each(f->'optionMap') e(k,v)))
        when coalesce(f->>'dependsOn','')='' and f->>'type' in ('select','multi','radio') and lower(f->>'label') like '%problem%'
             and not exists(select 1 from jsonb_array_elements_text(f->'options') z where lower(btrim(z))='customer complaint') then
          f||jsonb_build_object('options',(f->'options')||'["Customer Complaint"]'::jsonb)
        else f end order by o)
      into nf from jsonb_array_elements(fs) with ordinality x(f,o);
    nf := wlf_private.form_fields(nf);
    if nf is distinct from fs then
      update public.wlf_forms set schema=jsonb_set(schema,'{fields}',nf), revision=revision+1 where category='sales';
    else
      raise notice 'Sales form: no "Problem" sub-category list found; add "Customer Complaint" in Manage form fields.';
    end if;
  end if;
end $f$;

-- ---------------------------------------------------------------- 2. waiting for site data
create table if not exists wlf_private.site_waits(
  id bigint generated always as identity primary key,
  request_id uuid not null references public.wlf_requests(id) on delete cascade,
  started_at timestamptz not null default now(),
  started_by uuid,
  note text not null default '',
  ended_at timestamptz,
  ended_by uuid,
  end_kind text
);
create index if not exists site_waits_request_idx on wlf_private.site_waits(request_id, started_at);
create unique index if not exists site_waits_open_idx on wlf_private.site_waits(request_id) where ended_at is null;
alter table wlf_private.site_waits enable row level security;
revoke all on wlf_private.site_waits from public, anon, authenticated;

-- the timers of one request: received at, the running wait (if any) and the waiting seconds that are already closed
create or replace function wlf_private.site_wait(r public.wlf_requests) returns jsonb
language sql stable security definer set search_path='' as $$
  with rec as (select coalesce((select max(h.at) from public.wlf_history h where h.request_id=r.id and h.action='receive'),r.updated_at) at),
  w as (select * from wlf_private.site_waits s where s.request_id=r.id)
  select case when not exists(select 1 from w) and r.status<>'Received' then null else jsonb_strip_nulls(jsonb_build_object(
    'receivedAt',case when r.status='Received' then (select at from rec) end,
    'since',(select started_at from w where ended_at is null),
    'note',(select nullif(note,'') from w where ended_at is null),
    'requester',coalesce(nullif(wlf_private.person_label(r.created_by),''),'—'),
    'requesterEmail',(select email from public.wlf_profiles where id=r.created_by),
    'count',(select count(*) from w),
    'seconds',(select coalesce(sum(extract(epoch from ended_at-started_at)),0)::bigint from w where ended_at is not null),
    'secondsSinceReceive',(select coalesce(sum(extract(epoch from ended_at-greatest(started_at,(select at from rec)))),0)::bigint
                             from w where ended_at is not null and ended_at>(select at from rec))
  )) end
$$;

-- ---------------------------------------------------------------- 3. chat inside a support request
create table if not exists wlf_private.support_chat(
  id bigint generated always as identity primary key,
  request_id uuid not null references public.wlf_requests(id) on delete cascade,
  author uuid,
  author_name text not null default '',
  body text not null default '' check (length(body)<=2000),
  photo text check (photo is null or length(photo)<=300),
  photo_w integer, photo_h integer, photo_bytes integer,
  at timestamptz not null default now()
);
create index if not exists support_chat_request_idx on wlf_private.support_chat(request_id, id);
create index if not exists support_chat_at_idx on wlf_private.support_chat(at);
alter table wlf_private.support_chat enable row level security;
revoke all on wlf_private.support_chat from public, anon, authenticated;

create table if not exists wlf_private.support_chat_reads(
  profile uuid not null,
  request_id uuid not null references public.wlf_requests(id) on delete cascade,
  last_id bigint not null default 0,
  primary key(profile, request_id)
);
alter table wlf_private.support_chat_reads enable row level security;
revoke all on wlf_private.support_chat_reads from public, anon, authenticated;

-- who may read and write the chat of a request: Super Admin, the requester, the assigned user and R&I users of that section
create or replace function wlf_private.chat_can(rid uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.wlf_requests r join public.wlf_profiles p on p.id=auth.uid()
    where r.id=rid and r.deleted_at is null and p.status='Approved'
      and (p.role='Super Admin' or r.created_by=p.id or r.assigned_to=p.id
           or (p.role='R&I' and wlf_private.visible(r.category,r.created_by))))
$$;
-- Storage path: <request id>/<uploader id>/<file>.jpg
create or replace function wlf_private.chat_path_ok(path text) returns boolean
language sql stable security definer set search_path='' as $$
  select case when split_part(coalesce(path,''),'/',1) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
              then wlf_private.chat_can(split_part(path,'/',1)::uuid) else false end
$$;
revoke all on function wlf_private.chat_path_ok(text) from public, anon;
grant execute on function wlf_private.chat_path_ok(text) to authenticated;

create or replace function wlf_private.chat_unread(rid uuid, viewer uuid) returns integer
language sql stable security definer set search_path='' as $$
  select count(*)::integer from wlf_private.support_chat c
   where c.request_id=rid and c.author is distinct from viewer
     and c.id>coalesce((select last_id from wlf_private.support_chat_reads x where x.profile=viewer and x.request_id=rid),0)
$$;

create or replace function wlf_private.chat_row(c wlf_private.support_chat, viewer uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_strip_nulls(jsonb_build_object('id',c.id,'at',c.at,
    'by',coalesce(nullif(wlf_private.person_label(c.author),''),nullif(c.author_name,''),'—'),
    'mine',c.author is not distinct from viewer,'text',nullif(c.body,''),
    'photo',case when c.photo is not null then jsonb_build_object('path',c.photo,'w',c.photo_w,'h',c.photo_h,'bytes',c.photo_bytes) end))
$$;

-- the private Storage bucket and its rules (skipped where Supabase Storage is not installed, e.g. a local test database)
do $s$ begin
  if to_regclass('storage.buckets') is not null and to_regclass('storage.objects') is not null then
    insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
    values('support-chat','support-chat',false,1048576,array['image/jpeg','image/webp','image/png'])
    on conflict (id) do update set public=false, file_size_limit=1048576, allowed_mime_types=array['image/jpeg','image/webp','image/png'];
    execute 'drop policy if exists wlf_chat_read on storage.objects';
    execute 'drop policy if exists wlf_chat_upload on storage.objects';
    execute 'drop policy if exists wlf_chat_delete on storage.objects';
    execute $p$create policy wlf_chat_read on storage.objects for select to authenticated
      using (bucket_id='support-chat' and wlf_private.chat_path_ok(name))$p$;
    execute $p$create policy wlf_chat_upload on storage.objects for insert to authenticated
      with check (bucket_id='support-chat' and split_part(name,'/',2)=(select auth.uid())::text and wlf_private.chat_path_ok(name))$p$;
    execute $p$create policy wlf_chat_delete on storage.objects for delete to authenticated
      using (bucket_id='support-chat' and (split_part(name,'/',2)=(select auth.uid())::text or (select wlf_private.super())))$p$;
  end if;
end $s$;

-- ---------------------------------------------------------------- 4. annotate a ticket / card with the timers and the unread chat count
create or replace function wlf_private.v296_note(t jsonb, viewer uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare r public.wlf_requests; w jsonb; can boolean;
begin
  if jsonb_typeof(t) is distinct from 'object' or coalesce(t->>'id','') !~* '^[0-9a-f-]{36}$' then return t; end if;
  select * into r from public.wlf_requests where id=(t->>'id')::uuid;
  if not found then return t; end if;
  w := wlf_private.site_wait(r);
  if w is not null then t := t||jsonb_build_object('siteWait',w); end if;
  can := exists(select 1 from public.wlf_profiles p where p.id=viewer and p.status='Approved'
                and (p.role in ('Super Admin','R&I') or r.created_by=p.id or r.assigned_to=p.id));
  if can then
    t := t||jsonb_build_object('chatUnread',wlf_private.chat_unread(r.id,viewer),
                               'chatCount',(select count(*) from wlf_private.support_chat c where c.request_id=r.id));
  end if;
  return t;
end
$$;

-- ---------------------------------------------------------------- 5. RPC wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v296(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v296;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  u public.wlf_profiles;
  result jsonb;
  r public.wlf_requests;
  w wlf_private.site_waits;
  c wlf_private.support_chat;
  pr record;
  n bigint; np bigint;
  txt text; ph jsonb; rid uuid; step text; who text; info text; q text;
  ids uuid[];
begin
  if a in ('siteData','getSupportChat','sendSupportChat','deleteSupportChat','getChatExport','countChat','purgeChat','findUserAccess','getAdminLog')
     or (a='getUsageLog' and btrim(coalesce(p->>'q',''))<>'') then
    if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid request.'; end if;
    u := wlf_private.me();
    if u.id is null or u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
  end if;

  -- ---- waiting for site data
  if a='siteData' then
    step := p->>'step';
    select * into r from public.wlf_requests where id=nullif(p->>'id','')::uuid and deleted_at is null for update;
    if not found or not wlf_private.visible(r.category,r.created_by) then raise exception 'Request not found'; end if;
    select * into w from wlf_private.site_waits where request_id=r.id and ended_at is null;
    if step='wait' then
      if u.role<>'R&I' or r.assigned_to is distinct from u.id then raise exception 'Only the assigned R&I user can ask for site data.'; end if;
      if r.status<>'Received' then raise exception 'Receive this request first.'; end if;
      if w.id is not null then raise exception 'Already waiting for site data.'; end if;
      txt := btrim(left(coalesce(p->>'note',''),1000));
      insert into wlf_private.site_waits(request_id,started_by,note) values(r.id,u.id,txt);
      insert into public.wlf_history(request_id,actor,action,comment,to_user) values(r.id,u.id,'siteWait',txt,r.created_by);
      info := coalesce(r.reference,'')||case when coalesce(r.values->>'project','')<>'' then ' · '||(r.values->>'project') else '' end
              ||' · by '||coalesce(nullif(u.name,''),u.email)||case when txt<>'' then ' · '||txt else '' end;
      perform wlf_private.push_enqueue(r.created_by,'Site data needed for your support request',info,'./');
    elsif step in ('sent','received') then
      if w.id is null then raise exception 'This request is not waiting for site data.'; end if;
      if step='sent' and not (r.created_by=u.id or u.role='Super Admin') then raise exception 'Only the requester can send the site data.'; end if;
      if step='received' and not ((u.role='R&I' and r.assigned_to=u.id) or u.role='Super Admin') then raise exception 'Only the assigned R&I user can mark the site data received.'; end if;
      update wlf_private.site_waits set ended_at=now(), ended_by=u.id, end_kind=step where id=w.id;
      txt := btrim(left(coalesce(p->>'note',''),1000));
      insert into public.wlf_history(request_id,actor,action,comment,to_user)
        values(r.id,u.id,case when step='sent' then 'siteDataSent' else 'siteDataReceived' end,txt,r.assigned_to);
      if step='sent' and r.assigned_to is not null and r.assigned_to<>u.id then
        info := coalesce(r.reference,'')||case when coalesce(r.values->>'project','')<>'' then ' · '||(r.values->>'project') else '' end
                ||' · from '||coalesce(nullif(u.name,''),u.email)||case when txt<>'' then ' · '||txt else '' end;
        perform wlf_private.push_enqueue(r.assigned_to,'Site data sent',info,'./');
      end if;
    else
      raise exception 'Invalid step';
    end if;
    return jsonb_build_object('id',r.id,'ticket',wlf_private.v296_note(wlf_private.damage_support_ticket(wlf_private.ticket(r))
             ||jsonb_build_object('isTest',r.is_test),u.id));
  end if;

  -- ---- chat
  if a='getSupportChat' then
    rid := nullif(p->>'id','')::uuid;
    if not wlf_private.chat_can(rid) then raise exception 'Chat is not available for this request.'; end if;
    select max(id) into n from wlf_private.support_chat where request_id=rid;
    if n is not null then
      insert into wlf_private.support_chat_reads(profile,request_id,last_id) values(u.id,rid,n)
      on conflict (profile,request_id) do update set last_id=greatest(wlf_private.support_chat_reads.last_id,excluded.last_id);
    end if;
    return jsonb_build_object('id',rid,'super',u.role='Super Admin','me',u.id,
      'items',coalesce((select jsonb_agg(wlf_private.chat_row(x,u.id) order by x.id)
        from (select * from wlf_private.support_chat where request_id=rid order by id desc limit 300) x),'[]'::jsonb));
  end if;
  if a='sendSupportChat' then
    rid := nullif(p->>'id','')::uuid;
    if not wlf_private.chat_can(rid) then raise exception 'Chat is not available for this request.'; end if;
    txt := btrim(left(coalesce(p->>'text',''),2000));
    ph := case when jsonb_typeof(p->'photo')='object' then p->'photo' end;
    if ph is not null and (coalesce(ph->>'path','') !~ ('^'||rid::text||'/'||u.id::text||'/[A-Za-z0-9_-]{8,80}\.(jpg|jpeg|webp|png)$')) then
      raise exception 'Invalid photo.';
    end if;
    if txt='' and ph is null then raise exception 'Write a message or add a photo.'; end if;
    if (select count(*) from wlf_private.support_chat where author=u.id and at>now()-interval '1 minute')>=30 then
      raise exception 'Too many messages. Wait a minute.';
    end if;
    insert into wlf_private.support_chat(request_id,author,author_name,body,photo,photo_w,photo_h,photo_bytes)
    values(rid,u.id,coalesce(nullif(u.name,''),u.email),txt,ph->>'path',
           case when coalesce(ph->>'w','') ~ '^[0-9]{1,5}$' then (ph->>'w')::integer end,
           case when coalesce(ph->>'h','') ~ '^[0-9]{1,5}$' then (ph->>'h')::integer end,
           case when coalesce(ph->>'bytes','') ~ '^[0-9]{1,8}$' then (ph->>'bytes')::integer end)
    returning * into c;
    insert into wlf_private.support_chat_reads(profile,request_id,last_id) values(u.id,rid,c.id)
    on conflict (profile,request_id) do update set last_id=greatest(wlf_private.support_chat_reads.last_id,excluded.last_id);
    return wlf_private.chat_row(c,u.id);
  end if;
  if a='deleteSupportChat' then
    select * into c from wlf_private.support_chat where id=nullif(p->>'msgId','')::bigint;
    if not found then return jsonb_build_object('deleted',0); end if;
    if not (c.author=u.id or u.role='Super Admin') then raise exception 'Only the sender or the Super Admin can delete this.'; end if;
    delete from wlf_private.support_chat where id=c.id;
    if u.role='Super Admin' and c.author is distinct from u.id then
      insert into wlf_private.admin_log(actor,actor_name,action,detail) values(u.id,coalesce(u.name,''),'deleteSupportChat',
        jsonb_build_object('reference',(select reference from public.wlf_requests where id=c.request_id),'photo',c.photo is not null));
    end if;
    return jsonb_build_object('deleted',1,'photo',c.photo);
  end if;
  if a in ('getChatExport','countChat','purgeChat') then
    if u.role<>'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
    rid := nullif(p->>'requestId','')::uuid;
    if rid is null then select * into pr from wlf_private.period(p);
    else select null::date d_from, null::date d_to, null::timestamptz t_from, null::timestamptz t_to into pr; end if;
    if a='countChat' then
      select count(*), count(photo) into n, np from wlf_private.support_chat x
       where (rid is not null and x.request_id=rid) or (rid is null and x.at>=pr.t_from and x.at<pr.t_to);
      return jsonb_build_object('from',pr.d_from,'to',pr.d_to,'messages',n,'photos',np,
        'requests',(select count(distinct request_id) from wlf_private.support_chat x
          where (rid is not null and x.request_id=rid) or (rid is null and x.at>=pr.t_from and x.at<pr.t_to)));
    end if;
    if a='getChatExport' then
      return jsonb_build_object('from',pr.d_from,'to',pr.d_to,'rows',coalesce((select jsonb_agg(jsonb_build_object(
          'id',x.id,'at',x.at,'reference',q2.reference,'section',q2.category,
          'project',coalesce(wlf_private.field_display(q2.form_schema,q2.values,'project'),''),
          'by',coalesce(nullif(wlf_private.person_label(x.author),''),x.author_name),'text',x.body,'photo',x.photo) order by x.id)
        from (select * from wlf_private.support_chat x
               where ((rid is not null and x.request_id=rid) or (rid is null and x.at>=pr.t_from and x.at<pr.t_to))
                 and x.id>coalesce(nullif(p->>'afterId','')::bigint,0)
               order by x.id limit 2000) x
        join public.wlf_requests q2 on q2.id=x.request_id),'[]'::jsonb));
    end if;
    -- purgeChat: the client has already removed the photos from Storage (and saved the backup, when chosen)
    if p->>'confirm' is distinct from 'DELETE' then raise exception 'Type DELETE to remove the chat.'; end if;
    with gone as (delete from wlf_private.support_chat x
       where (rid is not null and x.request_id=rid) or (rid is null and x.at>=pr.t_from and x.at<pr.t_to) returning photo)
    select count(*), count(photo) into n, np from gone;
    insert into wlf_private.admin_log(actor,actor_name,action,detail) values(u.id,coalesce(u.name,''),'purgeChat',
      jsonb_strip_nulls(jsonb_build_object('reference',(select reference from public.wlf_requests where id=rid),
        'from',pr.d_from,'to',pr.d_to,'messages',n,'photos',np,'backup',coalesce((p->>'backup')::boolean,false))));
    return jsonb_build_object('deleted',n,'photos',np);
  end if;

  -- ---- Super Admin action log: 7 days; user access search
  if a in ('getAdminLog','findUserAccess') then
    if u.role<>'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
    delete from wlf_private.admin_log where at<now()-interval '7 days';
    if a='getAdminLog' then
      return jsonb_build_object('days',7,'rows',coalesce((select jsonb_agg(z.x order by z.at desc) from (
        select l.at, jsonb_build_object('at',l.at,'by',coalesce(nullif(wlf_private.person_label(l.actor),''),l.actor_name,''),
                 'action',l.action,'detail',l.detail) x
          from wlf_private.admin_log l where l.at>=now()-interval '7 days'
        union all
        select l.at, jsonb_build_object('at',l.at,'by',case when l.actor is null then '' else coalesce(wlf_private.person_label(l.actor),'') end,
                 'action','saveAppUserAccess','detail',jsonb_build_object('user',coalesce(wlf_private.person_label(l.target),''),'changes',l.changes)) x
          from wlf_private.access_log l where l.at>=now()-interval '7 days'
        order by 1 desc limit 500) z),'[]'::jsonb));
    end if;
    q := lower(btrim(left(coalesce(p->>'q',''),80)));
    if length(q)<2 then raise exception 'Type at least 2 letters of the ID or name.'; end if;
    return jsonb_build_object('labels',(select jsonb_object_agg(e->>'key',e->>'label') from jsonb_array_elements(wlf_private.catalog()) e where e ? 'key'),
      'users',coalesce((select jsonb_agg(jsonb_build_object(
        'name',x.name,'empId',coalesce(x.employee_id,''),'email',x.email,'section',coalesce(x.section,''),'role',x.role,'status',x.status,
        'permissions',coalesce((select jsonb_agg(coalesce((select e->>'label' from jsonb_array_elements(wlf_private.catalog()) e where e->>'key'=k limit 1),k) order by k)
                                from unnest(x.permissions) k),'[]'::jsonb),
        'history',coalesce((select jsonb_agg(jsonb_build_object('at',l.at,
              'by',case when l.actor is null then '' else coalesce(wlf_private.person_label(l.actor),'') end,'changes',l.changes) order by l.at desc, l.id desc)
            from (select * from wlf_private.access_log l where l.target=x.id order by at desc, id desc limit 100) l),'[]'::jsonb))
        order by x.name)
      from (select * from public.wlf_profiles x
             where x.email not like 'deleted/%'
               and (lower(coalesce(x.employee_id,'')) like '%'||q||'%' or lower(coalesce(x.name,'')) like '%'||q||'%' or lower(x.email) like '%'||q||'%')
             order by x.name limit 10) x),'[]'::jsonb));
  end if;

  -- ---- Usage Dashboard: search by user ID or name
  if a='getUsageLog' and btrim(coalesce(p->>'q',''))<>'' then
    result := wlf_private.rpc_before_v296(a,jsonb_build_array(p-'q'));   -- the usual access check and the people list
    q := lower(btrim(left(p->>'q',80)));
    select array_agg(x.id) into ids from public.wlf_profiles x
     where lower(coalesce(x.employee_id,'')) like '%'||q||'%' or lower(coalesce(x.name,'')) like '%'||q||'%' or lower(x.email) like '%'||q||'%';
    ids := coalesce(ids,'{}');
    return result||jsonb_build_object('q',q,
      'total',(select count(*) from public.wlf_usage l where l.at>=now()-interval '7 days' and l.actor=any(ids)),
      'rows',coalesce((select jsonb_agg(jsonb_build_object('id',l.id,'at',l.at,'who',coalesce(wlf_private.person_label(l.actor),''),
          'action',l.action,'details',coalesce(l.details,'')) order by l.at desc, l.id desc)
        from (select * from public.wlf_usage l where l.at>=now()-interval '7 days' and l.actor=any(ids)
              order by l.at desc, l.id desc limit 200 offset greatest(0,coalesce(nullif(p->>'offset','')::integer,0))) l),'[]'::jsonb));
  end if;

  result := wlf_private.rpc_before_v296(a,args);

  -- a request that leaves "In process" ends its running wait
  if a in ('transitionSupportRequest','returnSupportRequest','deleteSupportRequest') and coalesce(p->>'id','') ~* '^[0-9a-f-]{36}$' then
    update wlf_private.site_waits s set ended_at=now(), ended_by=auth.uid(), end_kind='closed'
     where s.request_id=(p->>'id')::uuid and s.ended_at is null
       and not exists(select 1 from public.wlf_requests q2 where q2.id=s.request_id and q2.status='Received' and q2.deleted_at is null);
  end if;

  if a in ('getSupportWorkspace','getSupportCards','getSupportRequest','transitionSupportRequest','editSupportRequest','getSupportActivity','getSession','getAppContext') then
    u := coalesce(u,wlf_private.me());
  end if;
  if a='getSupportWorkspace' and jsonb_typeof(result->'tickets')='array' then
    result := jsonb_set(result,'{tickets}',coalesce((select jsonb_agg(wlf_private.v296_note(t,u.id) order by o)
      from jsonb_array_elements(result->'tickets') with ordinality x(t,o)),'[]'::jsonb));
  elsif a='getSupportCards' and jsonb_typeof(result->'cards')='array' then
    result := jsonb_set(result,'{cards}',coalesce((select jsonb_agg(wlf_private.v296_note(t,u.id) order by o)
      from jsonb_array_elements(result->'cards') with ordinality x(t,o)),'[]'::jsonb));
  elsif a in ('getSupportRequest','transitionSupportRequest','editSupportRequest') and jsonb_typeof(result)='object' then
    if result ? 'reference' and result ? 'id' then
      result := wlf_private.v296_note(result,u.id);
    elsif jsonb_typeof(result->'ticket')='object' then
      result := jsonb_set(result,'{ticket}',wlf_private.v296_note(result->'ticket',u.id));
    end if;
  elsif a='getSupportActivity' and jsonb_typeof(result->'items')='array' then
    result := jsonb_set(result,'{items}',coalesce((select jsonb_agg(case when s.id is null then t
        else t||jsonb_build_object('waitSince',s.started_at) end order by o)
      from jsonb_array_elements(result->'items') with ordinality x(t,o)
      left join wlf_private.site_waits s on s.request_id::text=t->>'id' and s.ended_at is null),'[]'::jsonb));
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.9.6');
    if u.role='Super Admin' and a='getSession' then delete from wlf_private.admin_log where at<now()-interval '7 days'; end if;
  end if;
  return result;
end
$$;

revoke all on function wlf_private.site_wait(public.wlf_requests), wlf_private.v296_note(jsonb,uuid) from public, anon, authenticated;
revoke all on function wlf_private.chat_can(uuid), wlf_private.chat_unread(uuid,uuid), wlf_private.chat_row(wlf_private.support_chat,uuid) from public, anon, authenticated;
revoke all on function wlf_private.rpc_before_v296(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

-- the action log keeps 7 days from now on
delete from wlf_private.admin_log where at<now()-interval '7 days';

commit;

select to_regprocedure('wlf_private.rpc_before_v296(text,jsonb)') is not null as v296_ready,
       to_regclass('wlf_private.site_waits') is not null as site_wait_ready,
       to_regclass('wlf_private.support_chat') is not null as chat_ready,
       exists (select 1 from pg_policies where schemaname='storage' and policyname='wlf_chat_upload') as photo_storage_ready;


-- ==================== UPDATE_V297.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.9.7
--   * New access tick "chat:delete": the Super Admin can let a user back up and delete, or delete,
--     the chat (text and photos) of one support request — only requests whose chat that user can open.
--     The period backup / delete in Storage & Backup stays Super Admin only.
--     A delete by a tick holder is written in the Super Admin action log with their name.
--   * A chat message with a photo is deleted only after the server sees that the photo is gone from
--     Storage (Storage does not report a refused delete).
--   * Backup and delete removes only the messages that were backed up; a message whose photo is still
--     in Storage is kept.
--   * Super Admin: find and clean chat photos that belong to no message (an upload whose message failed).
--   * The server time goes with the support lists, so the timers do not follow a wrong phone clock.
--   * Monthly chat backup (Super Admin switch): once a month the chat of closed requests up to the end of the
--     last month is saved in Google Drive (Support Chat Backup › Chat / Photos, named by month), then deleted.
--   * Every earlier record keeps its data. Re-runnable.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v296(text,jsonb)') is null then
    raise exception 'apply UPDATE_V296.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. access list
do $r$ begin
  if to_regprocedure('wlf_private.catalog_before_v297()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v297;
  end if;
end $r$;

create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.catalog_before_v297()
      || '[{"key":"chat:delete","label":"Support chat · Backup and delete / Delete the chat and photos of a request (only requests whose chat the user can open)","group":"Technical Support"}]'::jsonb
$$;

-- ---------------------------------------------------------------- 2. who may delete the whole chat of a request
create or replace function wlf_private.chat_purge_ok(rid uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select rid is not null and (wlf_private.super() or (wlf_private.can('chat:delete') and wlf_private.chat_can(rid)))
$$;

create or replace function wlf_private.chat_del_path_ok(path text) returns boolean
language sql stable security definer set search_path='' as $$
  select case when split_part(coalesce(path,''),'/',1) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
              then wlf_private.chat_purge_ok(split_part(path,'/',1)::uuid) else false end
$$;
revoke all on function wlf_private.chat_del_path_ok(text) from public, anon;
grant execute on function wlf_private.chat_del_path_ok(text) to authenticated;

-- which of these chat photos are still in Storage (none where Supabase Storage is not installed)
create or replace function wlf_private.chat_photos_left(paths text[]) returns text[]
language plpgsql stable security definer set search_path='' as $$
declare left_ text[];
begin
  if paths is null or cardinality(paths)=0 or to_regclass('storage.objects') is null then return '{}'; end if;
  execute 'select coalesce(array_agg(o.name),''{}'') from storage.objects o where o.bucket_id=''support-chat'' and o.name=any($1)'
    into left_ using paths;
  return left_;
end
$$;

-- Storage: the uploader, the Super Admin, or a "chat:delete" holder for a request whose chat they can open
do $s$ begin
  if to_regclass('storage.objects') is not null then
    execute 'drop policy if exists wlf_chat_delete on storage.objects';
    execute $p$create policy wlf_chat_delete on storage.objects for delete to authenticated
      using (bucket_id='support-chat' and (split_part(name,'/',2)=(select auth.uid())::text or (select wlf_private.super())
             or wlf_private.chat_del_path_ok(name)))$p$;
  end if;
end $s$;

-- ---------------------------------------------------------------- 3. RPC wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v297(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v297;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  u public.wlf_profiles;
  result jsonb;
  c wlf_private.support_chat;
  pr record;
  n bigint; np bigint; nk bigint;
  rid uuid;
  only_ids bigint[];
  scope_ids bigint[];
  scope_photos text[];
  left_ text[];
  orphan jsonb;
begin
  if a in ('deleteSupportChat','getChatExport','countChat','purgeChat','chatOrphans') then
    if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid request.'; end if;
    u := wlf_private.me();
    if u.id is null or u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
  end if;

  -- ---- one message: the sender or the Super Admin; a photo must be gone from Storage first
  if a='deleteSupportChat' then
    select * into c from wlf_private.support_chat where id=nullif(p->>'msgId','')::bigint for update;
    if not found then return jsonb_build_object('deleted',0); end if;
    if not (c.author=u.id or u.role='Super Admin') then raise exception 'Only the sender or the Super Admin can delete this.'; end if;
    if c.photo is not null and cardinality(wlf_private.chat_photos_left(array[c.photo]))>0 then
      raise exception 'The photo could not be deleted from Storage. Nothing was deleted. Try again.';
    end if;
    delete from wlf_private.support_chat where id=c.id;
    if c.author is distinct from u.id then
      insert into wlf_private.admin_log(actor,actor_name,action,detail) values(u.id,coalesce(u.name,''),'deleteSupportChat',
        jsonb_build_object('reference',(select reference from public.wlf_requests where id=c.request_id),'photo',c.photo is not null));
    end if;
    return jsonb_build_object('deleted',1,'photo',c.photo);
  end if;

  -- ---- the chat of one request (Super Admin or a "chat:delete" holder) or of a period (Super Admin)
  if a in ('getChatExport','countChat','purgeChat') then
    rid := nullif(p->>'requestId','')::uuid;
    if rid is null then
      if u.role<>'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
      select * into pr from wlf_private.period(p);
    else
      if not wlf_private.chat_purge_ok(rid) then raise exception 'Permission denied: you cannot delete the chat of this request.'; end if;
      select null::date d_from, null::date d_to, null::timestamptz t_from, null::timestamptz t_to into pr;
    end if;
    if a='countChat' then
      select count(*), count(photo) into n, np from wlf_private.support_chat x
       where (rid is not null and x.request_id=rid) or (rid is null and x.at>=pr.t_from and x.at<pr.t_to);
      return jsonb_build_object('from',pr.d_from,'to',pr.d_to,'messages',n,'photos',np,
        'requests',(select count(distinct request_id) from wlf_private.support_chat x
          where (rid is not null and x.request_id=rid) or (rid is null and x.at>=pr.t_from and x.at<pr.t_to)));
    end if;
    if a='getChatExport' then
      return jsonb_build_object('from',pr.d_from,'to',pr.d_to,'rows',coalesce((select jsonb_agg(jsonb_build_object(
          'id',x.id,'at',x.at,'reference',q2.reference,'section',q2.category,
          'project',coalesce(wlf_private.field_display(q2.form_schema,q2.values,'project'),''),
          'by',coalesce(nullif(wlf_private.person_label(x.author),''),x.author_name),'text',x.body,'photo',x.photo) order by x.id)
        from (select * from wlf_private.support_chat x
               where ((rid is not null and x.request_id=rid) or (rid is null and x.at>=pr.t_from and x.at<pr.t_to))
                 and x.id>coalesce(nullif(p->>'afterId','')::bigint,0)
               order by x.id limit 2000) x
        join public.wlf_requests q2 on q2.id=x.request_id),'[]'::jsonb));
    end if;
    -- purgeChat: only the messages the client backed up / read ("ids"), and never one whose photo is still in Storage
    if p->>'confirm' is distinct from 'DELETE' then raise exception 'Type DELETE to remove the chat.'; end if;
    if jsonb_typeof(p->'ids')='array' then
      select coalesce(array_agg(v::bigint),'{}') into only_ids from jsonb_array_elements_text(p->'ids') v where v ~ '^[0-9]{1,18}$';
    end if;
    select coalesce(array_agg(x.id),'{}'), coalesce(array_agg(x.photo) filter (where x.photo is not null),'{}') into scope_ids, scope_photos
      from wlf_private.support_chat x
     where ((rid is not null and x.request_id=rid) or (rid is null and x.at>=pr.t_from and x.at<pr.t_to))
       and (only_ids is null or x.id=any(only_ids));
    left_ := wlf_private.chat_photos_left(scope_photos);
    with gone as (delete from wlf_private.support_chat x
       where x.id=any(scope_ids) and (x.photo is null or not x.photo=any(left_)) returning photo)
    select count(*), count(photo) into n, np from gone;
    nk := cardinality(scope_ids)-n;
    if n>0 or nk>0 then
      insert into wlf_private.admin_log(actor,actor_name,action,detail) values(u.id,coalesce(u.name,''),'purgeChat',
        jsonb_strip_nulls(jsonb_build_object('reference',(select reference from public.wlf_requests where id=rid),
          'from',pr.d_from,'to',pr.d_to,'messages',n,'photos',np,'kept',nullif(nk,0),'backup',coalesce((p->>'backup')::boolean,false),
          'role',u.role)));
    end if;
    return jsonb_build_object('deleted',n,'photos',np,'kept',nk);
  end if;

  -- ---- Super Admin: chat photos in Storage that belong to no message (older than one hour)
  if a='chatOrphans' then
    if u.role<>'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
    if to_regclass('storage.objects') is null then return jsonb_build_object('storage',false,'count',0,'bytes',0,'paths','[]'::jsonb); end if;
    execute $q$
      with o as (select o.name, coalesce((o.metadata->>'size')::bigint,0) b from storage.objects o
                  where o.bucket_id='support-chat' and o.created_at<now()-interval '1 hour'
                    and not exists(select 1 from wlf_private.support_chat c where c.photo=o.name))
      select jsonb_build_object('storage',true,'count',(select count(*) from o),'bytes',(select coalesce(sum(b),0) from o),
        'paths',coalesce((select jsonb_agg(name) from (select name from o order by name limit 1000) z),'[]'::jsonb))$q$
      into orphan;
    if coalesce((p->>'cleaned')::integer,0)>0 then
      insert into wlf_private.admin_log(actor,actor_name,action,detail) values(u.id,coalesce(u.name,''),'chatOrphans',
        jsonb_build_object('photos',(p->>'cleaned')::integer,'left',orphan->'count'));
    end if;
    return orphan;
  end if;

  result := wlf_private.rpc_before_v297(a,args);

  if a='getSupportChat' and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('purge',wlf_private.chat_purge_ok(nullif(p->>'id','')::uuid),'serverNow',now());
  elsif a in ('getSupportWorkspace','getSupportCards','getSupportActivity','siteData') and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('serverNow',now());
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('build','2.9.7','serverNow',now());
  end if;
  return result;
end
$$;

revoke all on function wlf_private.chat_purge_ok(uuid), wlf_private.chat_photos_left(text[]) from public, anon, authenticated;
revoke all on function wlf_private.catalog_before_v297() from public, anon, authenticated;
revoke all on function wlf_private.rpc_before_v297(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

-- ---------------------------------------------------------------- 4. monthly chat backup to Google Drive, then delete
-- Once a month (the schedule of the monthly reports, 02:00-05:00 Bangladesh time) the server saves the chat of the
-- previous months as Excel (Drive: Support Chat Backup › Chat › "Chat <Month YYYY>.xlsx") and the photos
-- (Support Chat Backup › Photos › "<Month YYYY>"), then deletes them. Chat of a request that is still open
-- (Pending / In process) stays until that request is closed; it goes with a later month.
alter table wlf_private.report_settings add column if not exists chat_enabled boolean not null default false;

create table if not exists wlf_private.chat_backup_runs(
  id uuid primary key default gen_random_uuid(),
  month date not null,
  cutoff timestamptz not null,
  status text not null default 'photos' check (status in ('photos','excel','delete','done')),
  source text not null default 'schedule' check (source in ('schedule','manual')),
  actor uuid,
  messages integer not null default 0,
  photos integer not null default 0,
  photos_saved integer not null default 0,
  photos_missing integer not null default 0,
  excel_file_id text, excel_name text, photos_folder_id text,
  deleted integer not null default 0, kept integer not null default 0,
  last_error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  done_at timestamptz
);
create index if not exists chat_backup_runs_month_idx on wlf_private.chat_backup_runs(month, created_at);
create unique index if not exists chat_backup_runs_open_idx on wlf_private.chat_backup_runs((true)) where status<>'done';
alter table wlf_private.chat_backup_runs enable row level security;
revoke all on wlf_private.chat_backup_runs from public, anon, authenticated;

create table if not exists wlf_private.chat_backup_items(
  run uuid not null references wlf_private.chat_backup_runs(id) on delete cascade,
  msg_id bigint not null,
  photo text,
  file_id text,
  missing boolean not null default false,
  primary key(run, msg_id)
);
alter table wlf_private.chat_backup_items enable row level security;
revoke all on wlf_private.chat_backup_items from public, anon, authenticated;

create or replace function wlf_private.chat_run_json(r wlf_private.chat_backup_runs) returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_build_object('id',r.id,'month',to_char(r.month,'YYYY-MM'),'cutoff',r.cutoff,'status',r.status,'source',r.source,
    'messages',r.messages,'photos',r.photos,'photosSaved',r.photos_saved,'photosMissing',r.photos_missing,
    'excelFileId',r.excel_file_id,'excelName',r.excel_name,'photosFolderId',r.photos_folder_id,
    'deleted',r.deleted,'kept',r.kept,'lastError',r.last_error,'createdAt',r.created_at,'doneAt',r.done_at,
    'by',case when r.actor is null then '' else coalesce(wlf_private.person_label(r.actor),'') end)
$$;

create or replace function public.wlf_chat_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  s wlf_private.report_settings; r wlf_private.chat_backup_runs; mon date; cut timestamptz; who uuid;
  n integer; np integer; left_ text[]; photos_ text[];
begin
  select * into s from wlf_private.report_settings where id=1;
  if actor is null then
    if s.token is null or payload->>'token' is distinct from s.token then raise exception 'Monthly chat backup is not allowed'; end if;
    if not coalesce(s.chat_enabled,false) then
      if action='pending' then return jsonb_build_object('run',null,'off',true); end if;
      raise exception 'Monthly chat backup is not allowed';
    end if;
    if action not in ('pending','photos','photoSaved','rows','excelSaved','photoPaths','purge','error') then raise exception 'Not allowed for the schedule'; end if;
    who := s.updated_by;
  elsif not exists(select 1 from public.wlf_profiles where id=actor and status='Approved' and role='Super Admin') then
    raise exception 'Super Admin only';
  else
    who := actor;
  end if;
  if nullif(payload->>'run','') is not null then
    select * into r from wlf_private.chat_backup_runs where id=(payload->>'run')::uuid;
    if not found then raise exception 'Chat backup run not found'; end if;
  end if;

  if action='history' then
    return coalesce((select jsonb_agg(wlf_private.chat_run_json(x) order by x.created_at desc)
      from (select * from wlf_private.chat_backup_runs order by created_at desc limit 24) x),'[]'::jsonb);
  elsif action='pending' then
    -- the run still going on, else a new run for the last month (the schedule makes one per month; a Super Admin any time)
    select * into r from wlf_private.chat_backup_runs where status<>'done';
    if found then return jsonb_build_object('run',wlf_private.chat_run_json(r)); end if;
    mon := wlf_private.report_last_month();
    if actor is null and exists(select 1 from wlf_private.chat_backup_runs where month=mon) then return jsonb_build_object('run',null); end if;
    cut := ((mon + interval '1 month')::timestamp at time zone 'Asia/Dhaka');
    insert into wlf_private.chat_backup_runs(month,cutoff,source,actor) values(mon,cut,case when actor is null then 'schedule' else 'manual' end,who)
      returning * into r;
    insert into wlf_private.chat_backup_items(run,msg_id,photo)
      select r.id, c.id, c.photo from wlf_private.support_chat c join public.wlf_requests q on q.id=c.request_id
       where c.at<cut and (q.deleted_at is not null or q.status in ('Solved','Not Solved'));
    select count(*), count(photo) into n, np from wlf_private.chat_backup_items where run=r.id;
    update wlf_private.chat_backup_runs set messages=n, photos=np,
           status=case when n=0 then 'done' when np=0 then 'excel' else 'photos' end,
           done_at=case when n=0 then now() end, updated_at=now()
     where id=r.id returning * into r;
    return jsonb_build_object('run',wlf_private.chat_run_json(r));
  elsif action='photos' then
    return jsonb_build_object('run',wlf_private.chat_run_json(r),'items',coalesce((select jsonb_agg(jsonb_build_object('id',i.msg_id,'photo',i.photo,
        'name',regexp_replace(coalesce(q.reference,'request'),'[^A-Za-z0-9_-]+','-','g')||'_'||i.msg_id||'.jpg') order by i.msg_id)
      from (select * from wlf_private.chat_backup_items i where i.run=r.id and i.photo is not null and i.file_id is null and not i.missing
             order by i.msg_id limit greatest(1,least(500,coalesce((payload->>'limit')::integer,200)))) i
      left join wlf_private.support_chat c on c.id=i.msg_id
      left join public.wlf_requests q on q.id=c.request_id),'[]'::jsonb));
  elsif action='photoSaved' then
    if r.status<>'photos' then raise exception 'This run is not saving photos.'; end if;
    if coalesce((payload->>'missing')::boolean,false) then
      update wlf_private.chat_backup_items set missing=true where run=r.id and msg_id=(payload->>'msgId')::bigint and file_id is null;
    else
      if coalesce(payload->>'fileId','') !~ '^[-a-zA-Z0-9_]{5,200}$' then raise exception 'Photo receipt rejected'; end if;
      update wlf_private.chat_backup_items set file_id=payload->>'fileId' where run=r.id and msg_id=(payload->>'msgId')::bigint;
    end if;
    update wlf_private.chat_backup_runs x set photos_saved=(select count(*) from wlf_private.chat_backup_items where run=r.id and file_id is not null),
           photos_missing=(select count(*) from wlf_private.chat_backup_items where run=r.id and missing),
           photos_folder_id=coalesce(nullif(payload->>'folderId',''),photos_folder_id), updated_at=now(), last_error=null
     where x.id=r.id returning * into r;
    if not exists(select 1 from wlf_private.chat_backup_items where run=r.id and photo is not null and file_id is null and not missing) then
      update wlf_private.chat_backup_runs set status='excel', updated_at=now() where id=r.id returning * into r;
    end if;
    return jsonb_build_object('run',wlf_private.chat_run_json(r));
  elsif action='rows' then
    return jsonb_build_object('run',wlf_private.chat_run_json(r),'rows',coalesce((select jsonb_agg(jsonb_build_object(
        'id',c.id,'at',c.at,'reference',q.reference,'section',q.category,
        'project',coalesce(wlf_private.field_display(q.form_schema,q.values,'project'),''),
        'by',coalesce(nullif(wlf_private.person_label(c.author),''),c.author_name),'text',c.body,
        'photo',case when i.photo is null then '' when i.missing then '(photo was missing)'
                     else regexp_replace(coalesce(q.reference,'request'),'[^A-Za-z0-9_-]+','-','g')||'_'||c.id||'.jpg' end) order by c.id)
      from wlf_private.chat_backup_items i join wlf_private.support_chat c on c.id=i.msg_id join public.wlf_requests q on q.id=c.request_id
      where i.run=r.id),'[]'::jsonb));
  elsif action='excelSaved' then
    if r.status<>'excel' then raise exception 'This run is not saving the Excel file.'; end if;
    if coalesce(payload->>'fileId','') !~ '^[-a-zA-Z0-9_]{5,200}$' or coalesce(payload->>'sha256','') !~ '^[a-f0-9]{64}$' then raise exception 'Excel receipt rejected'; end if;
    update wlf_private.chat_backup_runs set status='delete', excel_file_id=payload->>'fileId', excel_name=left(coalesce(payload->>'name',''),200),
           updated_at=now(), last_error=null where id=r.id returning * into r;
    return jsonb_build_object('run',wlf_private.chat_run_json(r));
  elsif action='photoPaths' then
    if r.status<>'delete' then raise exception 'This run is not deleting yet.'; end if;
    return jsonb_build_object('paths',coalesce((select jsonb_agg(i.photo) from wlf_private.chat_backup_items i
      where i.run=r.id and i.photo is not null and exists(select 1 from wlf_private.support_chat c where c.id=i.msg_id)),'[]'::jsonb));
  elsif action='purge' then
    -- only the messages of this run that are in the Excel file, and never one whose photo is still in Storage
    if r.status<>'delete' or r.excel_file_id is null then raise exception 'This run is not deleting yet.'; end if;
    select coalesce(array_agg(i.photo) filter (where i.photo is not null),'{}') into photos_ from wlf_private.chat_backup_items i where i.run=r.id;
    left_ := wlf_private.chat_photos_left(photos_);
    with gone as (delete from wlf_private.support_chat c using wlf_private.chat_backup_items i
       where i.run=r.id and c.id=i.msg_id and (c.photo is null or not c.photo=any(left_)) returning c.photo)
    select count(*), count(photo) into n, np from gone;
    update wlf_private.chat_backup_runs set status='done', deleted=n,
           kept=(select count(*) from wlf_private.chat_backup_items i join wlf_private.support_chat c on c.id=i.msg_id where i.run=r.id),
           done_at=now(), updated_at=now(), last_error=null where id=r.id returning * into r;
    insert into wlf_private.admin_log(actor,actor_name,action,detail) values(who,coalesce((select name from public.wlf_profiles where id=who),''),'chatMonthly',
      jsonb_strip_nulls(jsonb_build_object('month',to_char(r.month,'YYYY-MM'),'messages',n,'photos',np,'kept',nullif(r.kept,0),
        'source',r.source,'file',r.excel_name)));
    return jsonb_build_object('run',wlf_private.chat_run_json(r));
  elsif action='error' then
    update wlf_private.chat_backup_runs set last_error=left(coalesce(payload->>'error',''),500), updated_at=now() where id=r.id returning * into r;
    return jsonb_build_object('run',wlf_private.chat_run_json(r));
  end if;
  raise exception 'Unsupported chat backup action';
end
$$;
revoke all on function public.wlf_chat_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_chat_admin(text,uuid,jsonb) to service_role;
revoke all on function wlf_private.chat_run_json(wlf_private.chat_backup_runs) from public, anon, authenticated;

-- the schedule switch knows the chat backup too (payload.chat); the schedule runs while any of the three is on
do $r$ begin
  if to_regprocedure('public.wlf_report_admin_before_v297(text,uuid,jsonb)') is null then
    alter function public.wlf_report_admin(text,uuid,jsonb) rename to wlf_report_admin_before_v297;
  end if;
end $r$;

create or replace function public.wlf_report_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare s wlf_private.report_settings; out jsonb; job_url text; cmd text; on_now boolean; bk boolean; ch boolean;
begin
  select * into s from wlf_private.report_settings where id=1;
  if action='schedule' then
    if actor is null or not exists(select 1 from public.wlf_profiles where id=actor and status='Approved' and role='Super Admin') then
      raise exception 'Super Admin only';
    end if;
    on_now := coalesce((payload->>'enable')::boolean, s.enabled);
    bk := coalesce((payload->>'backup')::boolean, s.backup_enabled);
    ch := coalesce((payload->>'chat')::boolean, s.chat_enabled);
    if on_now or bk or ch then
      if to_regnamespace('cron') is null or to_regnamespace('net') is null then
        raise exception 'Turn on the extensions pg_cron and pg_net first (Supabase: Database > Extensions), then try again.';
      end if;
      job_url := payload->>'url';
      if coalesce(job_url,'') !~ '^https://[a-z0-9-]+\.supabase\.co/functions/v1/wlf-maintenance$' then raise exception 'Schedule address rejected'; end if;
      update wlf_private.report_settings set enabled=on_now, backup_enabled=bk, chat_enabled=ch,
             token=coalesce(token,encode(extensions.gen_random_bytes(24),'hex')),updated_at=now(),updated_by=actor,last_error=null
        where id=1 returning * into s;
      cmd := format('select net.http_post(url:=%L, headers:=jsonb_build_object(%L,%L,%L,%L), body:=jsonb_build_object(%L,%L,%L,jsonb_build_object(%L,%L)), timeout_milliseconds:=120000)',
        job_url,'Content-Type','application/json','x-wlf-cron',s.token,'action','monthlyReports','payload','token',s.token);
      execute 'select cron.schedule($1,$2,$3)' using 'wlf-monthly-reports','0 20-23 * * *',cmd;
    else
      update wlf_private.report_settings set enabled=false,backup_enabled=false,chat_enabled=false,token=null,updated_at=now(),updated_by=actor where id=1;
      if to_regnamespace('cron') is not null then
        execute 'select cron.unschedule(jobid) from cron.job where jobname=$1' using 'wlf-monthly-reports';
      end if;
    end if;
    select * into s from wlf_private.report_settings where id=1;
    return jsonb_build_object('enabled',s.enabled,'backupEnabled',s.backup_enabled,'chatEnabled',s.chat_enabled);
  end if;
  -- the schedule with only the chat backup on: nothing to make for reports / Excel backups
  if actor is null and coalesce(s.chat_enabled,false) and not (coalesce(s.enabled,false) or coalesce(s.backup_enabled,false)) then
    if s.token is null or payload->>'token' is distinct from s.token then raise exception 'Monthly report schedule is not allowed'; end if;
    if action='pending' then
      return jsonb_build_object('month',to_char(wlf_private.report_last_month(),'YYYY-MM'),'kinds','[]'::jsonb,'backups','[]'::jsonb,
        'from',wlf_private.report_last_month(),'to',(wlf_private.report_last_month() + interval '1 month' - interval '1 day')::date);
    elsif action='checked' then
      update wlf_private.report_settings set last_check=now(),last_error=nullif(left(coalesce(payload->>'error',''),500),'') where id=1;
      return 'true';
    end if;
    raise exception 'Not allowed for the schedule';
  end if;
  out := public.wlf_report_admin_before_v297(action,actor,payload);
  if action='status' and jsonb_typeof(out)='object' then
    out := out||jsonb_build_object('chatEnabled',coalesce(s.chat_enabled,false),'build','2.9.7');
  end if;
  return out;
end
$$;
alter function public.wlf_report_admin(text,uuid,jsonb) set jit = 'off';
revoke all on function public.wlf_report_admin_before_v297(text,uuid,jsonb) from public, anon, authenticated, service_role;
revoke all on function public.wlf_report_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_report_admin(text,uuid,jsonb) to service_role;

commit;

select to_regprocedure('wlf_private.rpc_before_v297(text,jsonb)') is not null as v297_ready,
       exists (select 1 from jsonb_array_elements(wlf_private.catalog()) e where e->>'key'='chat:delete') as chat_tick_ready,
       exists (select 1 from pg_policies where schemaname='storage' and policyname='wlf_chat_delete'
               and qual like '%chat_del_path_ok%') as photo_delete_rule_ready,
       to_regprocedure('public.wlf_chat_admin(text,uuid,jsonb)') is not null as monthly_chat_ready;


-- ==================== UPDATE_V298.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.9.8
--   * QMS Input drafts: a lift can be entered in parts (for example during the Q3 checks).
--     "Save draft" keeps what is entered so far; anyone with the QMS Input tick can open the draft
--     and continue. Only one draft per Lift ID. A draft is not a lift record: it gets no serial
--     number and is not in QMS Data, the dashboards, Excel or the backups.
--   * "Save lift record" (the final submit) gives the one serial number and removes the draft.
--   * Drafts older than 30 days are marked red; the Super Admin can delete a draft (action log).
--   * Draft saves keep no history. After the final submit every edit is recorded as before.
--   * Every earlier record keeps its data. Re-runnable.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v297(text,jsonb)') is null then
    raise exception 'apply UPDATE_V297.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. drafts
create table if not exists wlf_private.qms_drafts(
  id uuid primary key default gen_random_uuid(),
  lift_key text not null unique check (length(lift_key) between 1 and 80),
  lift_id text not null check (length(btrim(lift_id)) between 1 and 80),
  project text not null default '' check (length(project)<=180),
  data jsonb not null default '{}' check (jsonb_typeof(data)='object'),
  serials jsonb not null default '{}' check (jsonb_typeof(serials)='object'),
  created_by uuid,
  created_name text not null default '',
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_name text not null default '',
  updated_at timestamptz not null default now(),
  revision integer not null default 1
);
alter table wlf_private.qms_drafts enable row level security;
revoke all on wlf_private.qms_drafts from public, anon, authenticated;

create or replace function wlf_private.qms_draft_row(d wlf_private.qms_drafts, full_ boolean) returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_build_object('id',d.id,'liftId',d.lift_id,'project',d.project,'revision',d.revision,
      'createdName',d.created_name,'createdAt',d.created_at,'updatedName',d.updated_name,'updatedAt',d.updated_at,
      'ageDays',greatest(0,floor(extract(epoch from now()-d.created_at)/86400))::integer,
      'old',d.created_at < now() - interval '30 days')
    || case when full_ then jsonb_build_object(
      'data',d.data,
      'serials',case when wlf_private.hw_has('qms:serials') then d.serials else '{}'::jsonb end,
      'serialsHidden',not wlf_private.hw_has('qms:serials')) else '{}'::jsonb end
$$;

-- ---------------------------------------------------------------- 2. RPC wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v298(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v298;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  u public.wlf_profiles;
  d wlf_private.qms_drafts;
  other wlf_private.qms_drafts;
  result jsonb;
  lid text; k text; who text; incoming jsonb; kept jsonb; body jsonb;
begin
  if a in ('getQmsDrafts','getQmsDraft','saveQmsDraft','deleteQmsDraft') then
    if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid request.'; end if;
    u := wlf_private.me();
    if u.id is null or u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
    if a='deleteQmsDraft' then
      if u.role is distinct from 'Super Admin' then raise exception 'Only the Super Admin can delete a draft.'; end if;
    elsif not wlf_private.hw_has('qms:components') then
      raise exception 'QMS access required.';
    end if;
    who := coalesce(nullif(u.name,''),u.email,'');

    if a='getQmsDrafts' then
      return jsonb_build_object('rows',coalesce((select jsonb_agg(wlf_private.qms_draft_row(x,false) order by x.updated_at desc)
        from wlf_private.qms_drafts x),'[]'::jsonb),'canDelete',u.role='Super Admin');
    end if;

    if a='getQmsDraft' then
      select * into d from wlf_private.qms_drafts where id=nullif(p->>'id','')::uuid;
      if not found then raise exception 'This draft is no longer there. It may have been submitted or deleted.'; end if;
      return wlf_private.qms_draft_row(d,true);
    end if;

    if a='deleteQmsDraft' then
      delete from wlf_private.qms_drafts where id=nullif(p->>'id','')::uuid returning * into d;
      if not found then raise exception 'This draft is no longer there.'; end if;
      insert into wlf_private.admin_log(actor,actor_name,action,detail)
        values(u.id,who,'deleteQmsDraft',jsonb_build_object('liftId',d.lift_id,'project',d.project,'startedBy',d.created_name));
      return jsonb_build_object('ok',true,'liftId',d.lift_id);
    end if;

    -- saveQmsDraft
    lid := btrim(coalesce(p->>'liftId',''));
    if lid='' then raise exception 'Enter the Lift ID first. A draft is kept per Lift ID.'; end if;
    if length(lid)>80 then raise exception 'The Lift ID is too long.'; end if;
    k := lower(lid);
    body := coalesce(p->'data','{}'::jsonb);
    if jsonb_typeof(body)<>'object' then raise exception 'Invalid draft.'; end if;
    if octet_length(body::text)>300000 then raise exception 'The draft is too large.'; end if;
    incoming := coalesce(body->'serials','{}'::jsonb);
    if jsonb_typeof(incoming)<>'object' then incoming := '{}'; end if;
    incoming := coalesce((select jsonb_object_agg(e.key,left(btrim(e.value#>>'{}'),200)) from jsonb_each(incoming) e
      where jsonb_typeof(e.value)='string' and btrim(e.value#>>'{}')<>''),'{}'::jsonb);
    body := body - 'serials' - 'serialsHidden' - 'draftId' - 'draftRevision' - 'draftInfo';
    if exists(select 1 from wlf_private.qms_lifts q where lower(btrim(q.lift_id))=k and q.deleted_at is null) then
      raise exception 'Lift ID % is already saved as a lift record. Open it in QMS Data to change it.', lid;
    end if;
    if nullif(p->>'id','') is not null then
      select * into d from wlf_private.qms_drafts where id=(p->>'id')::uuid for update;
      if not found then raise exception 'This draft is no longer there. It may have been submitted or deleted. Save it again as a new draft.'; end if;
      if d.revision is distinct from (p->>'revision')::integer then
        raise exception 'CONFLICT: Someone else saved this draft after you opened it. Open the draft again and add your entries.';
      end if;
    end if;
    select * into other from wlf_private.qms_drafts where lift_key=k and (d.id is null or id<>d.id);
    if found then
      raise exception 'DRAFT_EXISTS:%: A draft for Lift ID % already exists (started by %). Open that draft from the list.', other.id, other.lift_id, coalesce(nullif(other.created_name,''),'someone');
    end if;
    -- a user who may not see serial numbers keeps the saved ones; what they type is added
    kept := case when d.id is null then '{}'::jsonb when wlf_private.hw_has('qms:serials') then '{}'::jsonb else d.serials end;
    if d.id is null then
      insert into wlf_private.qms_drafts(lift_key,lift_id,project,data,serials,created_by,created_name,updated_by,updated_name)
        values(k,lid,left(btrim(coalesce(p->>'project','')),180),body,incoming,u.id,who,u.id,who) returning * into d;
    else
      update wlf_private.qms_drafts set lift_key=k,lift_id=lid,project=left(btrim(coalesce(p->>'project','')),180),data=body,
        serials=kept||incoming,updated_by=u.id,updated_name=who,updated_at=now(),revision=revision+1
        where id=d.id returning * into d;
    end if;
    return wlf_private.qms_draft_row(d,false);
  end if;

  -- final submit of a draft: the serial numbers saved in the draft that this user cannot see are put back
  if a='saveQmsLift' and jsonb_typeof(p)='object' and nullif(p->>'draftId','') is not null and not wlf_private.hw_has('qms:serials') then
    select q.serials into kept from wlf_private.qms_drafts q where q.id=(p->>'draftId')::uuid;
    if kept is not null and kept<>'{}'::jsonb then
      args := jsonb_set(args,'{0,serials}',kept||coalesce((select jsonb_object_agg(e.key,e.value) from jsonb_each(coalesce(p->'serials','{}')) e
        where jsonb_typeof(e.value)='string' and btrim(e.value#>>'{}')<>''),'{}'::jsonb));
    end if;
  end if;

  result := wlf_private.rpc_before_v298(a,args);

  if a='saveQmsLift' and jsonb_typeof(result)='object' and result ? 'liftId' then
    -- the lift is a record now: its draft (and any other draft of the same Lift ID) is no longer needed
    delete from wlf_private.qms_drafts where lift_key=lower(btrim(result->>'liftId'))
      or (nullif(p->>'draftId','') is not null and id=(p->>'draftId')::uuid);
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('build','2.9.8');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.qms_draft_row(wlf_private.qms_drafts,boolean) from public, anon, authenticated;
revoke all on function wlf_private.rpc_before_v298(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
alter function wlf_private.rpc(text,jsonb) set jit = 'off';

-- ---------------------------------------------------------------- 3. version on the report status (System status card)
do $r$ begin
  if to_regprocedure('public.wlf_report_admin_before_v298(text,uuid,jsonb)') is null then
    alter function public.wlf_report_admin(text,uuid,jsonb) rename to wlf_report_admin_before_v298;
  end if;
end $r$;

create or replace function public.wlf_report_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare out jsonb;
begin
  out := public.wlf_report_admin_before_v298(action,actor,payload);
  if action='status' and jsonb_typeof(out)='object' then
    out := out||jsonb_build_object('build','2.9.8');
  end if;
  return out;
end
$$;
alter function public.wlf_report_admin(text,uuid,jsonb) set jit = 'off';
revoke all on function public.wlf_report_admin_before_v298(text,uuid,jsonb) from public, anon, authenticated, service_role;
revoke all on function public.wlf_report_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_report_admin(text,uuid,jsonb) to service_role;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v298(text,jsonb)') is not null as v298_ready,
       to_regclass('wlf_private.qms_drafts') is not null as qms_drafts_ready;


-- ==================== UPDATE_V299.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.9.9
--   1. Auto check from Troubleshooting: a support request whose Problem Category is
--      "MOT drive Error", "NICE3000+ drive error" or "MOTCUBE drive error" gets the
--      solution steps of that error (and NICE3000+ subcode) in the chat, one step at a time,
--      in Bangla (English where no current Bangla text exists). The requester answers
--      "OK, next step" or "This fixed it". The request is never closed by itself.
--      The steps are copied when the request is submitted, so later Troubleshooting
--      edits apply to new requests. R&I writing in the chat stops the auto check.
--   2. QMS: a serial number already used in another lift record gives a warning
--      (the user can fix it or save anyway).
--   3. Damage Demand: the items fitted in the lift (QMS record) can be picked; the
--      item's serial number is kept with the demand item.
--   Every earlier record keeps its data. Re-runnable.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v298(text,jsonb)') is null then
    raise exception 'apply UPDATE_V298.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. Troubleshooting text, with the Bangla freshness rule of the app
-- FNV-1a 32-bit over the UTF-8 JSON text, the same as TroubleCore.fp in the browser
create or replace function wlf_private.tb_fp(t text) returns text
language plpgsql immutable set search_path='' as $$
declare b bytea := convert_to(coalesce(t,''),'UTF8'); h bigint := 2166136261; i integer;
begin
  for i in 0..length(b)-1 loop
    h := ((h # get_byte(b,i)) * 16777619) % 4294967296;
  end loop;
  return lpad(to_hex(h),8,'0');
end
$$;

create or replace function wlf_private.tb_json(v jsonb) returns text
language sql immutable set search_path='' as $$
  -- compact JSON like JSON.stringify for strings and (nested) arrays of strings
  select case jsonb_typeof(v)
    when 'string' then to_json(v#>>'{}')::text
    when 'array' then '['||coalesce((select string_agg(wlf_private.tb_json(e),',' order by o) from jsonb_array_elements(v) with ordinality x(e,o)),'')||']'
    when 'null' then '""'
    else coalesce(v::text,'""') end
$$;

create or replace function wlf_private.tb_lines(v jsonb) returns jsonb
language sql immutable set search_path='' as $$
  select coalesce((select jsonb_agg(to_jsonb(left(btrim(e#>>'{}'),1800)) order by o)
    from jsonb_array_elements(case when jsonb_typeof(v)='array' then v else '[]'::jsonb end) with ordinality x(e,o)
    where jsonb_typeof(e)='string' and btrim(e#>>'{}')<>''),'[]'::jsonb)
$$;

-- the steps of one error (and subcode) for the auto check: {code, sub, title, steps:[...]}
create or replace function wlf_private.autocheck_plan(ctl text, code text, sub text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  c jsonb; b jsonb; s_en jsonb; s_bn jsonb; steps jsonb; title text; src jsonb;
begin
  select t.content into c from public.wlf_troubleshooting t
   where t.controller=ctl and not t.deleted and coalesce(t.content->>'kind','')<>'procedure'
     and lower(coalesce(t.content->>'code',t.option_key))=lower(code)
   order by t.id limit 1;
  if c is null then return null; end if;
  b := case when jsonb_typeof(c->'bn')='object' then c->'bn' end;
  src := coalesce(b->'src','{}'::jsonb);
  if nullif(sub,'') is not null then
    select e into s_en from jsonb_array_elements(coalesce(c->'subcodes','[]')) e where e->>'code'=sub limit 1;
    if s_en is null then return null; end if;
    select e into s_bn from jsonb_array_elements(coalesce(b->'subcodes','[]')) e where e->>'code'=sub limit 1;
    -- Bangla only while its English source is unchanged
    if s_bn is not null and jsonb_array_length(wlf_private.tb_lines(s_bn->'solution'))>0
       and (src->'sub'->>sub is null or src->'sub'->>sub = wlf_private.tb_fp(wlf_private.tb_json(jsonb_build_array(coalesce(s_en->>'description',''),coalesce(s_en->'solution','[]')))))
    then steps := wlf_private.tb_lines(s_bn->'solution'); title := coalesce(nullif(s_bn->>'description',''),s_en->>'description');
    else steps := wlf_private.tb_lines(s_en->'solution'); title := s_en->>'description';
    end if;
  else
    if b is not null and jsonb_array_length(wlf_private.tb_lines(b->'solution'))>0
       and (src->>'s' is null or src->>'s' = wlf_private.tb_fp(wlf_private.tb_json(coalesce(c->'solution','[]')))) then
      steps := wlf_private.tb_lines(b->'solution');
    elsif jsonb_array_length(coalesce(c->'checks','[]'))>0 then
      steps := coalesce((select jsonb_agg(to_jsonb(left(btrim(coalesce(k->>'cause','')||case when jsonb_array_length(coalesce(k->'solution','[]'))>0
                  then ' | '||(select string_agg(x#>>'{}',' ' order by o) from jsonb_array_elements(k->'solution') with ordinality y(x,o)) else '' end),1800)) order by n)
               from jsonb_array_elements(c->'checks') with ordinality z(k,n)),'[]'::jsonb);
    else
      steps := wlf_private.tb_lines(c->'solution');
    end if;
    title := case when b is not null and nullif(b->>'description','') is not null
                   and (src->>'d' is null or src->>'d' = wlf_private.tb_fp(wlf_private.tb_json(to_jsonb(coalesce(c->>'description','')))))
                  then b->>'description' else c->>'description' end;
  end if;
  if jsonb_array_length(coalesce(steps,'[]'))=0 then return null; end if;
  return jsonb_build_object('code',coalesce(c->>'code',code),'sub',nullif(sub,''),'title',coalesce(title,''),'steps',steps);
end
$$;

-- ---------------------------------------------------------------- 2. auto check state per request
create table if not exists wlf_private.support_autocheck(
  request_id uuid primary key references public.wlf_requests(id) on delete cascade,
  controller text not null,
  code text not null,
  sub text,
  title text not null default '',
  steps jsonb not null check (jsonb_typeof(steps)='array'),
  step integer not null default 0,
  state text not null default 'run' check (state in ('run','done','fixed','stopped')),
  fixed_step integer,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table wlf_private.support_autocheck enable row level security;
revoke all on wlf_private.support_autocheck from public, anon, authenticated;

create or replace function wlf_private.autocheck_json(a wlf_private.support_autocheck, viewer uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select case when a.request_id is null then null else jsonb_strip_nulls(jsonb_build_object(
    'state',a.state,'step',a.step,'total',jsonb_array_length(a.steps),'code',a.code,'sub',a.sub,'controller',a.controller,
    'fixedStep',a.fixed_step,
    'fixedText',case when a.state='fixed' then a.steps->>a.fixed_step end,
    'canAnswer',a.state='run' and exists(select 1 from public.wlf_requests r where r.id=a.request_id and r.created_by=viewer
                    and r.deleted_at is null and r.status not in ('Solved','Not Solved','Cancelled','Hold','Under Observation')))) end
$$;

create or replace function wlf_private.autocheck_say(rid uuid, txt text) returns void
language sql volatile security definer set search_path='' as $$
  insert into wlf_private.support_chat(request_id,author,author_name,body) values(rid,null,'Auto check (Troubleshooting)',left(txt,2000));
$$;

create or replace function wlf_private.autocheck_notify(r public.wlf_requests, p_title text, p_body text) returns void
language plpgsql volatile security definer set search_path='' as $$
begin
  if r.assigned_to is not null then
    perform wlf_private.push_enqueue(r.assigned_to,p_title,p_body,'./');
  else
    perform wlf_private.push_enqueue(p.id,p_title,p_body,'./') from public.wlf_profiles p
     where p.section='R&I Electrical' and p.status='Approved' and p.auth_user_id is not null and p.id<>r.created_by;
  end if;
end
$$;

-- start the auto check of a freshly submitted request
create or replace function wlf_private.autocheck_start(rid uuid) returns void
language plpgsql volatile security definer set search_path='' as $$
declare r public.wlf_requests; ctl text; raw text; code text; sub text; plan jsonb; n integer;
begin
  select * into r from public.wlf_requests where id=rid and deleted_at is null;
  if not found then return; end if;
  ctl := case coalesce(r.values->>'problem_category','')
           when 'MOT drive Error' then 'MOT' when 'NICE3000+ drive error' then 'NICE3000+' when 'MOTCUBE drive error' then 'MOTCUBE' end;
  if ctl is null then return; end if;
  raw := btrim(coalesce(r.values->>'problem_sub',''));
  if raw='' then return; end if;
  code := btrim(split_part(raw,'·',1));
  sub := nullif(btrim(regexp_replace(split_part(raw,'·',2),'^\s*sub\s*','','i')),'');
  plan := wlf_private.autocheck_plan(ctl,code,sub);
  if plan is null then return; end if;
  n := jsonb_array_length(plan->'steps');
  insert into wlf_private.support_autocheck(request_id,controller,code,sub,title,steps)
    values(r.id,ctl,plan->>'code',plan->>'sub',plan->>'title',plan->'steps')
    on conflict (request_id) do nothing;
  if not found then return; end if;
  perform wlf_private.autocheck_say(r.id, raw||': '||coalesce(nullif(plan->>'title',''),'')||E'\n'
    ||'নিচের '||n||'টি ধাপ একটা একটা করে চেক করুন। প্রতিটা চেক করে বোতাম চাপুন।');
  perform wlf_private.autocheck_say(r.id,'ধাপ 1/'||n||': '||(plan->'steps'->>0));
end
$$;

-- ---------------------------------------------------------------- 3. the ticket / card shows the auto check
do $r$ begin
  if to_regprocedure('wlf_private.v296_note_before_v299(jsonb,uuid)') is null then
    alter function wlf_private.v296_note(jsonb,uuid) rename to v296_note_before_v299;
  end if;
end $r$;
create or replace function wlf_private.v296_note(t jsonb, viewer uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare a wlf_private.support_autocheck;
begin
  t := wlf_private.v296_note_before_v299(t,viewer);
  if jsonb_typeof(t)='object' and coalesce(t->>'id','') ~* '^[0-9a-f-]{36}$' then
    select * into a from wlf_private.support_autocheck where request_id=(t->>'id')::uuid;
    if found then t := t||jsonb_build_object('autoCheck',wlf_private.autocheck_json(a,viewer)); end if;
  end if;
  return t;
end
$$;

-- ---------------------------------------------------------------- 4. QMS: serial numbers already used in another lift
create or replace function wlf_private.qms_serial_clash(p jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  own uuid := nullif(p->>'id','')::uuid;
  old_vals text[] := '{}';
  hits jsonb := '[]'::jsonb;
  labels jsonb := '{"motor":"Motor","encoder":"Encoder","drive":"Drive","ups":"UPS","cartop":"Cartop PCB","cop":"COP PCB","copDisplay":"COP Display","avr":"AVR","battery":"Battery"}';
begin
  if own is not null then
    select coalesce(array_agg(lower(btrim(v))),'{}') into old_vals from (
      select sv v from wlf_private.qms_lifts q, jsonb_each(coalesce(q.serials,'{}')) e, regexp_split_to_table(e.value#>>'{}','\s*[,;\n]\s*') sv where q.id=own and jsonb_typeof(e.value)='string'
      union all select x->>'serial' from wlf_private.qms_lifts q, jsonb_array_elements(case when jsonb_typeof(q.parts)='array' then q.parts else '[]' end) x where q.id=own) s;
  end if;
  with mine(label,val) as (
    select coalesce(labels->>e.key,e.key), btrim(v) from jsonb_each(case when jsonb_typeof(p->'serials')='object' then p->'serials' else '{}' end) e,
           regexp_split_to_table(e.value#>>'{}','\s*[,;\n]\s*') v
     where jsonb_typeof(e.value)='string'
    union all
    select coalesce(nullif(initcap(x->>'section'),''),'Item'), btrim(coalesce(x->>'serial',''))
      from jsonb_array_elements(case when jsonb_typeof(p->'items')='array' then p->'items' else '[]' end) x),
  wanted as (
    select distinct on (lower(val)) label, val from mine
     where length(val)>=4 and lower(val) not in ('n/a','na','nil','none','null','test','not applicable','0000')
       and not (lower(val) = any(old_vals))),
  others as (
    select q.id, q.lift_id, q.project, q.created_at, lower(btrim(sv)) v
      from wlf_private.qms_lifts q, jsonb_each(coalesce(q.serials,'{}')) e, regexp_split_to_table(e.value#>>'{}','\s*[,;\n]\s*') sv
     where q.deleted_at is null and q.id is distinct from own and jsonb_typeof(e.value)='string'
       and not exists(select 1 from wlf_private.qms_lift_extra x where x.lift_id=q.id and x.is_test)
    union all
    select q.id, q.lift_id, q.project, q.created_at, lower(btrim(coalesce(x->>'serial','')))
      from wlf_private.qms_lifts q, jsonb_array_elements(case when jsonb_typeof(q.parts)='array' then q.parts else '[]' end) x
     where q.deleted_at is null and q.id is distinct from own
       and not exists(select 1 from wlf_private.qms_lift_extra y where y.lift_id=q.id and y.is_test))
  select coalesce(jsonb_agg(distinct jsonb_build_object('label',w.label,'serial',w.val,'liftId',o.lift_id,'project',o.project,'savedAt',o.created_at)),'[]'::jsonb)
    into hits from wanted w join others o on o.v=lower(w.val);
  return hits;
end
$$;

-- ---------------------------------------------------------------- 5. Damage Demand: serial number of an item, and the items fitted in the lift
alter table wlf_private.damage_items add column if not exists serial text check (serial is null or length(serial)<=80);

do $r$ begin
  if to_regprocedure('wlf_private.damage_item_json_before_v299(wlf_private.damage_items)') is null then
    alter function wlf_private.damage_item_json(wlf_private.damage_items) rename to damage_item_json_before_v299;
  end if;
end $r$;
create or replace function wlf_private.damage_item_json(i wlf_private.damage_items) returns jsonb
language sql stable set search_path='' as $$
  select wlf_private.damage_item_json_before_v299(i)||case when nullif(i.serial,'') is not null then jsonb_build_object('serial',i.serial) else '{}'::jsonb end
$$;

create or replace function wlf_private.lift_fitted_items(lid text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare q wlf_private.qms_lifts; parts jsonb; sel jsonb; out jsonb := '[]'::jsonb; sn jsonb;
begin
  select * into q from wlf_private.qms_lifts where lower(btrim(lift_id))=lower(btrim(coalesce(lid,''))) and deleted_at is null
   order by created_at desc limit 1;
  if not found then return jsonb_build_object('found',false,'items','[]'::jsonb); end if;
  sn := coalesce(q.serials,'{}'::jsonb);
  parts := wlf_private.qms_parts_open(q.parts);
  sel := wlf_private.qms_sel_open(q.selection);
  if sel is not null and jsonb_typeof(sel)='object' then
    out := out||jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('section','Motor',
      'itemName',coalesce(nullif(concat_ws(' ',nullif(sel#>>'{inputs,brand}',''),nullif(sel#>>'{inputs,model}','')),''),'Motor'),
      'itemSpec',nullif(concat_ws(' · ',nullif(sel#>>'{inputs,capacity}','')||' kg',nullif(sel#>>'{inputs,speed}','')||' m/s'),''),
      'serial',nullif(sn->>'motor',''))));
  end if;
  out := out||coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
      'section',initcap(e->>'section'),'itemName',coalesce(nullif(e->>'name',''),e->>'hardware'),'itemCode',nullif(e->>'code',''),
      'itemSpec',nullif(e->>'spec',''),'brand',nullif(e->>'brand',''),'supplier',nullif(e->>'supplier',''),'model',nullif(e->>'model',''),
      'catalogId',case when exists(select 1 from wlf_private.hw_catalogue c where c.id=nullif(e->>'catalogueId','')::uuid and c.deleted_at is null) then e->>'catalogueId' end,
      'serial',coalesce(nullif(btrim(e->>'serial'),''),case e->>'section' when 'control' then nullif(sn->>'drive','') when 'avr' then nullif(sn->>'avr','') end)))
      order by o) from jsonb_array_elements(parts) with ordinality z(e,o) where e->>'section'<>'paid'),'[]'::jsonb);
  for sel in select jsonb_build_object('section','Serial','itemName',k.label,'serial',sn->>k.key) from (values
      ('encoder','Encoder'),('ups','UPS'),('cartop','Cartop PCB'),('cop','COP PCB'),('copDisplay','COP Display'),('battery','Battery')) k(key,label)
      where nullif(btrim(coalesce(sn->>k.key,'')),'') is not null loop
    out := out||jsonb_build_array(sel);
  end loop;
  return jsonb_build_object('found',true,'liftId',q.lift_id,'project',q.project,'items',out);
end
$$;

-- ---------------------------------------------------------------- 6. RPC wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v299(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v299;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  u public.wlf_profiles;
  r public.wlf_requests;
  ac wlf_private.support_autocheck;
  result jsonb; hits jsonb; ser jsonb; x jsonb;
  n integer; i integer; info text; rid uuid;
begin
  if a in ('autoCheckAnswer','getLiftFittedItems') then
    if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid request.'; end if;
    u := wlf_private.me();
    if u.id is null or u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
  end if;

  -- the requester answers the current auto-check step
  if a='autoCheckAnswer' then
    select * into r from public.wlf_requests where id=nullif(p->>'id','')::uuid and deleted_at is null for update;
    if not found then raise exception 'Request not found'; end if;
    if r.created_by is distinct from u.id then raise exception 'Only the requester answers the auto check.'; end if;
    select * into ac from wlf_private.support_autocheck where request_id=r.id for update;
    if not found then raise exception 'This request has no auto check.'; end if;
    if ac.state<>'run' then raise exception 'The auto check of this request has ended.'; end if;
    if r.status in ('Solved','Not Solved','Cancelled','Hold','Under Observation') then raise exception 'This request is already closed.'; end if;
    if (p->>'step') is distinct from ac.step::text then raise exception 'CONFLICT: This step was already answered. The chat is refreshed.'; end if;
    n := jsonb_array_length(ac.steps);
    info := coalesce(r.reference,'')||case when coalesce(r.values->>'project','')<>'' then ' · '||(r.values->>'project') else '' end
            ||' · '||coalesce(r.values->>'problem_sub','');
    if p->>'answer'='next' then
      insert into wlf_private.support_chat(request_id,author,author_name,body) values(r.id,u.id,coalesce(nullif(u.name,''),u.email),'OK, next step');
      if ac.step+1<n then
        update wlf_private.support_autocheck set step=step+1,updated_at=now() where request_id=r.id returning * into ac;
        perform wlf_private.autocheck_say(r.id,'ধাপ '||(ac.step+1)||'/'||n||': '||(ac.steps->>ac.step));
      else
        update wlf_private.support_autocheck set step=n,state='done',updated_at=now() where request_id=r.id returning * into ac;
        perform wlf_private.autocheck_say(r.id,'সব ধাপ চেক করা হয়েছে। সমস্যা থেকে গেছে, R&I ইঞ্জিনিয়ার দেখবেন।');
        perform wlf_private.autocheck_notify(r,'Auto check finished, not fixed',info);
      end if;
    elsif p->>'answer'='fixed' then
      insert into wlf_private.support_chat(request_id,author,author_name,body) values(r.id,u.id,coalesce(nullif(u.name,''),u.email),'This fixed it');
      update wlf_private.support_autocheck set state='fixed',fixed_step=step,step=step+1,updated_at=now() where request_id=r.id returning * into ac;
      perform wlf_private.autocheck_say(r.id,'ধন্যবাদ। ধাপ '||(ac.fixed_step+1)||'-এ সমাধান হয়েছে বলে R&I-কে জানানো হয়েছে। R&I নিশ্চিত করে রিকুয়েস্ট বন্ধ করবেন।');
      perform wlf_private.autocheck_notify(r,'Auto check: fixed at step '||(ac.fixed_step+1),info);
    else
      raise exception 'Invalid answer.';
    end if;
    insert into wlf_private.support_chat_reads(profile,request_id,last_id)
      values(u.id,r.id,(select max(id) from wlf_private.support_chat where request_id=r.id))
      on conflict (profile,request_id) do update set last_id=excluded.last_id;
    return jsonb_build_object('id',r.id,'autoCheck',wlf_private.autocheck_json(ac,u.id));
  end if;

  -- the items fitted in the lift of a support request (Damage Demand picker)
  if a='getLiftFittedItems' then
    select * into r from public.wlf_requests where id=nullif(p->>'id','')::uuid and deleted_at is null;
    if not found or not wlf_private.visible(r.category,r.created_by) then raise exception 'Request not found'; end if;
    if not (u.role in ('R&I','Super Admin') or wlf_private.ri_enabled('damage:demand')) then raise exception 'Damage Demand access required.'; end if;
    return wlf_private.lift_fitted_items(r.values->>'lift');
  end if;

  -- QMS: warn before a serial number already used in another lift is saved
  if a='saveQmsLift' and jsonb_typeof(p)='object' and coalesce(p->>'allowDuplicateSerial','') is distinct from 'true'
     -- a Lift ID that is already saved gets its own message first
     and not exists(select 1 from wlf_private.qms_lifts q where lower(btrim(q.lift_id))=lower(btrim(coalesce(p->>'liftId','')))
                     and q.deleted_at is null and q.id is distinct from nullif(p->>'id','')::uuid) then
    hits := wlf_private.qms_serial_clash(p);
    if jsonb_array_length(hits)>0 then
      raise exception 'SERIAL_DUPLICATE:%', hits::text;
    end if;
  end if;

  result := wlf_private.rpc_before_v299(a,args);

  if a='createSupportRequest' and jsonb_typeof(result)='object' then
    rid := nullif(coalesce(result#>>'{ticket,id}',result->>'id'),'')::uuid;
    if rid is not null and not exists(select 1 from wlf_private.support_autocheck where request_id=rid) then
      perform wlf_private.autocheck_start(rid);
      if result ? 'ticket' and exists(select 1 from wlf_private.support_autocheck where request_id=rid) then
        result := jsonb_set(result,'{ticket}',wlf_private.v296_note(result->'ticket',(wlf_private.me()).id));
      end if;
    end if;
  elsif a='sendSupportChat' and jsonb_typeof(result)='object' then
    -- R&I (or anyone but the requester) writing in the chat takes over from the auto check
    update wlf_private.support_autocheck c set state='stopped',updated_at=now()
      from public.wlf_requests q
     where c.request_id=q.id and q.id=nullif(p->>'id','')::uuid and c.state='run' and q.created_by is distinct from (wlf_private.me()).id;
  elsif a='getSupportChat' and jsonb_typeof(result)='object' then
    select * into ac from wlf_private.support_autocheck where request_id=nullif(p->>'id','')::uuid;
    if found then
      result := result||jsonb_build_object('autoCheck',wlf_private.autocheck_json(ac,(wlf_private.me()).id));
    end if;
    result := jsonb_set(result,'{items}',coalesce((select jsonb_agg(case when (m->>'id') ~ '^[0-9]+$' and exists(select 1 from wlf_private.support_chat c where c.id=(m->>'id')::bigint and c.author is null)
       then m||'{"auto":true}'::jsonb else m end order by o) from jsonb_array_elements(coalesce(result->'items','[]')) with ordinality z(m,o)),'[]'::jsonb));
  elsif a='createDamageDemand' and jsonb_typeof(p)='object' then
    -- keep the serial number of each item picked from the lift's QMS record
    ser := jsonb_build_array(coalesce(p->>'serial',''))||coalesce((select jsonb_agg(coalesce(e->>'serial','') order by o)
             from jsonb_array_elements(case when jsonb_typeof(p->'extraItems')='array' then p->'extraItems' else '[]' end) with ordinality z(e,o)),'[]'::jsonb);
    i := 0;
    for x in select value from jsonb_array_elements(ser) loop
      i := i+1;
      if nullif(btrim(x#>>'{}'),'') is not null then
        update wlf_private.damage_items set serial=left(btrim(x#>>'{}'),80)
         where demand_id=nullif(p->>'id','')::uuid and position=i and serial is null;
      end if;
    end loop;
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('build','2.9.9');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.tb_fp(text), wlf_private.tb_json(jsonb), wlf_private.tb_lines(jsonb),
  wlf_private.autocheck_plan(text,text,text), wlf_private.autocheck_json(wlf_private.support_autocheck,uuid),
  wlf_private.autocheck_say(uuid,text), wlf_private.autocheck_notify(public.wlf_requests,text,text), wlf_private.autocheck_start(uuid),
  wlf_private.v296_note_before_v299(jsonb,uuid), wlf_private.qms_serial_clash(jsonb), wlf_private.lift_fitted_items(text),
  wlf_private.damage_item_json_before_v299(wlf_private.damage_items), wlf_private.rpc_before_v299(text,jsonb)
  from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
alter function wlf_private.rpc(text,jsonb) set jit = 'off';

-- ---------------------------------------------------------------- 7. version on the report status (System status card)
do $r$ begin
  if to_regprocedure('public.wlf_report_admin_before_v299(text,uuid,jsonb)') is null then
    alter function public.wlf_report_admin(text,uuid,jsonb) rename to wlf_report_admin_before_v299;
  end if;
end $r$;
create or replace function public.wlf_report_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare out jsonb;
begin
  out := public.wlf_report_admin_before_v299(action,actor,payload);
  if action='status' and jsonb_typeof(out)='object' then out := out||jsonb_build_object('build','2.9.9'); end if;
  return out;
end
$$;
alter function public.wlf_report_admin(text,uuid,jsonb) set jit = 'off';
revoke all on function public.wlf_report_admin_before_v299(text,uuid,jsonb) from public, anon, authenticated, service_role;
revoke all on function public.wlf_report_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_report_admin(text,uuid,jsonb) to service_role;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v299(text,jsonb)') is not null as v299_ready,
       to_regclass('wlf_private.support_autocheck') is not null as auto_check_ready,
       (select count(*) from public.wlf_troubleshooting t where not t.deleted and t.controller in ('MOT','NICE3000+','MOTCUBE')
          and coalesce(t.content->>'kind','')<>'procedure') as errors_with_steps;


-- ==================== UPDATE_V300.sql ====================

-- =====================================================================
-- WLF Electrical Solution v3.0.0
--   Problem Analysis (menu under Technical Support): which problems come most, per control system
--   and per section, as a share of the complaints, ranked, with the quantity, the teams they come
--   from, the lifts where the same problem repeats, and the monthly trend. For R&I study and team
--   training. Sections with a control system: Commissioning, After Sales, Factory Maintenance,
--   Production, QC. Test requests and deleted requests are left out.
--   New access tick "support:analysis" (Technical Support group); the Super Admin always sees it.
--   Read only: no data is changed. Re-runnable.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v299(text,jsonb)') is null then
    raise exception 'apply UPDATE_V299.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. access tick
do $r$ begin
  if to_regprocedure('wlf_private.catalog_before_v300()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v300;
  end if;
end $r$;
create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.catalog_before_v300()
      || '[{"key":"support:analysis","label":"Problem Analysis · See the problem share by control system, section and problem (all teams)","group":"Technical Support"}]'::jsonb
$$;

-- ---------------------------------------------------------------- 2. the analysis
create or replace function wlf_private.problem_analysis(p jsonb) returns jsonb
language plpgsql volatile security definer set search_path='' as $$
declare
  sections text[] := array['commissioning','aftersales','maintenance','production','qc'];
  months integer := least(greatest(coalesce(nullif(p->>'months','')::integer,3),1),24);
  d_to date := coalesce(nullif(p->>'to','')::date,(now() at time zone 'Asia/Dhaka')::date);
  d_from date;
  v_ctl text := nullif(btrim(coalesce(p->>'controller','')),'');
  v_sec text := nullif(btrim(coalesce(p->>'section','')),'');
  total integer;
  out jsonb;
begin
  if nullif(p->>'from','') is not null then d_from := (p->>'from')::date;
  else d_from := (date_trunc('month',d_to::timestamp) - make_interval(months => months-1))::date; end if;
  if d_from>d_to then raise exception 'From date is after To date.'; end if;
  if d_to-d_from>800 then raise exception 'Choose a period of up to two years.'; end if;
  if v_sec is not null and not (v_sec = any(sections)) then raise exception 'Invalid section.'; end if;

  create temporary table if not exists _pa(sec text, ctl text, cat text, sub text, lift text, mon text, lift_raw text) on commit drop;
  truncate _pa;
  insert into _pa
  select r.category,
         coalesce(nullif(btrim(r.values->>'controller'),''),'Not given'),
         coalesce(nullif(btrim(r.values->>'problem_category'),''),'Not given'),
         coalesce(nullif(btrim(coalesce(r.values->>'problem_sub',r.values->>'sub')),''),'—'),
         nullif(lower(btrim(r.values->>'lift')),''),
         to_char(r.created_at at time zone 'Asia/Dhaka','YYYY-MM'),
         nullif(btrim(r.values->>'lift'),'')
    from public.wlf_requests r
   where r.deleted_at is null and not coalesce(r.is_test,false)
     and r.category = any(sections)
     and (v_sec is null or r.category=v_sec)
     and (r.created_at at time zone 'Asia/Dhaka')::date between d_from and d_to;
  -- the control systems in the period are listed before the control-system filter
  out := jsonb_build_object('controllers',coalesce((select jsonb_agg(jsonb_build_object('controller',c,'n',n,'pct',round(100.0*n/nullif(t,0),1)) order by n desc, c)
           from (select x0.ctl c, count(*) n, sum(count(*)) over () t from _pa x0 group by x0.ctl) x),'[]'::jsonb));
  if v_ctl is not null then delete from _pa where _pa.ctl is distinct from v_ctl; end if;
  select count(*) into total from _pa;

  out := out || jsonb_build_object(
    'from',d_from,'to',d_to,'months',months,'controller',v_ctl,'section',v_sec,'total',total,
    'sectionTotals',coalesce((select jsonb_object_agg(s,n) from (select _pa.sec s, count(*) n from _pa group by _pa.sec) x),'{}'::jsonb),
    'categories',coalesce((select jsonb_agg(jsonb_build_object(
        'category',c.cat,'n',c.n,'pct',round(100.0*c.n/nullif(total,0),1),
        'sections',(select jsonb_object_agg(s.sec,jsonb_build_object('n',s.n,'pct',round(100.0*s.n/nullif(s.t,0),1)))
                      from (select a.sec, count(*) n, (select count(*) from _pa b where b.sec=a.sec) t from _pa a where a.cat=c.cat group by a.sec) s),
        'controllers',(select jsonb_object_agg(k.ctl,k.n) from (select a.ctl, count(*) n from _pa a where a.cat=c.cat group by a.ctl) k),
        'repeatLifts',(select count(*) from (select a.lift from _pa a where a.cat=c.cat and a.lift is not null group by a.lift having count(*)>1) z),
        'subs',(select jsonb_agg(jsonb_build_object('sub',s.sub,'n',s.n,'pct',round(100.0*s.n/nullif(c.n,0),1),'pctAll',round(100.0*s.n/nullif(total,0),1),
                   'sections',(select jsonb_object_agg(q.sec,q.n) from (select a.sec, count(*) n from _pa a where a.cat=c.cat and a.sub=s.sub group by a.sec) q),
                   'repeatLifts',(select count(*) from (select a.lift from _pa a where a.cat=c.cat and a.sub=s.sub and a.lift is not null group by a.lift having count(*)>1) z),
                   'lifts',(select jsonb_agg(l order by l) from (select min(a.lift_raw) l from _pa a where a.cat=c.cat and a.sub=s.sub and a.lift is not null group by a.lift having count(*)>1 limit 20) w))
                   order by s.n desc, s.sub)
                  from (select a.sub, count(*) n from _pa a where a.cat=c.cat group by a.sub) s))
        order by c.n desc, c.cat)
      from (select _pa.cat, count(*) n from _pa group by _pa.cat) c),'[]'::jsonb),
    'monthly',coalesce((select jsonb_agg(jsonb_build_object('month',m.mon,'n',coalesce(x.n,0)) order by m.mon)
        from (select to_char(g,'YYYY-MM') mon from generate_series(date_trunc('month',d_from::timestamp),date_trunc('month',d_to::timestamp),interval '1 month') g) m
        left join (select _pa.mon, count(*) n from _pa group by _pa.mon) x on x.mon=m.mon),'[]'::jsonb),
    'repeatLifts',(select count(*) from (select y0.lift from _pa y0 where y0.lift is not null group by y0.lift, y0.cat having count(*)>1) z));
  return out;
end
$$;

-- ---------------------------------------------------------------- 3. RPC wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v300(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v300;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  u public.wlf_profiles;
  result jsonb;
begin
  if a='getProblemAnalysis' then
    if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid request.'; end if;
    u := wlf_private.me();
    if u.id is null or u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
    if not wlf_private.can('support:analysis') then raise exception 'Problem Analysis access required.'; end if;
    return wlf_private.problem_analysis(p);
  end if;
  result := wlf_private.rpc_before_v300(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('build','3.0.0');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.problem_analysis(jsonb), wlf_private.catalog_before_v300(), wlf_private.rpc_before_v300(text,jsonb)
  from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
alter function wlf_private.rpc(text,jsonb) set jit = 'off';

-- ---------------------------------------------------------------- 4. version on the report status (System status card)
do $r$ begin
  if to_regprocedure('public.wlf_report_admin_before_v300(text,uuid,jsonb)') is null then
    alter function public.wlf_report_admin(text,uuid,jsonb) rename to wlf_report_admin_before_v300;
  end if;
end $r$;
create or replace function public.wlf_report_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare out jsonb;
begin
  out := public.wlf_report_admin_before_v300(action,actor,payload);
  if action='status' and jsonb_typeof(out)='object' then out := out||jsonb_build_object('build','3.0.0'); end if;
  return out;
end
$$;
alter function public.wlf_report_admin(text,uuid,jsonb) set jit = 'off';
revoke all on function public.wlf_report_admin_before_v300(text,uuid,jsonb) from public, anon, authenticated, service_role;
revoke all on function public.wlf_report_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_report_admin(text,uuid,jsonb) to service_role;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v300(text,jsonb)') is not null as v300_ready,
       exists (select 1 from jsonb_array_elements(wlf_private.catalog()) e where e->>'key'='support:analysis') as analysis_tick_ready;


-- ==================== UPDATE_V310.sql ====================

-- =====================================================================
-- WLF Electrical Solution v3.1.0
--   1. Walton Standard solar calculation (Calculations → Solar): motor-wise solar inverter, battery and
--      panel selection by the Walton standard from the concerned section. The motors come from Components
--      Data, so a motor added or edited there is calculated here too. The standard's values are kept in
--      the database; only the Super Admin can change them (logged in the admin log).
--   2. QMS: a user who may not see serial numbers now sees which serial fields are saved
--      ("Saved ✓ (hidden)") and which are still empty ("Not entered yet"). The numbers stay hidden.
--   Re-runnable. No existing data is changed.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v300(text,jsonb)') is null then
    raise exception 'apply UPDATE_V300.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. Walton Standard values (V1.0, from the concerned section's file)
insert into public.wlf_settings(key,value) values('solar_standard','{
  "name":"Walton Standard V1.0",
  "surgeFactor":1.3,
  "inv1KW":12,"inv1A":18.2,
  "inv2KW":15,"inv2A":22.8,"inv2Max":6,
  "inv1Threshold":10,"inv2Threshold":12,
  "inv1BattLow":2,"inv1BattHigh":3,
  "inv2BattLow":3,"inv2BattHigh":4,
  "batteryV":51.2,"batteryAh":100,
  "sunHours":3,"panelW":615,"efficiency":1
}'::jsonb) on conflict (key) do nothing;

create or replace function wlf_private.solar_standard_clean(p jsonb) returns jsonb
language plpgsql immutable set search_path='' as $$
declare
  spec constant jsonb := '{
    "surgeFactor":[1,3,false],"inv1KW":[1,500,false],"inv1A":[1,2000,false],"inv2KW":[1,500,false],"inv2A":[1,2000,false],
    "inv2Max":[1,50,true],"inv1Threshold":[0.1,500,false],"inv2Threshold":[0.1,500,false],
    "inv1BattLow":[1,50,true],"inv1BattHigh":[1,50,true],"inv2BattLow":[1,50,true],"inv2BattHigh":[1,50,true],
    "batteryV":[1,1500,false],"batteryAh":[1,10000,false],"sunHours":[0.5,12,false],"panelW":[10,2000,false],"efficiency":[0.1,1,false]}'::jsonb;
  k text; r jsonb; v numeric; out jsonb := '{}'::jsonb;
begin
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid standard.'; end if;
  for k, r in select * from jsonb_each(spec) loop
    begin v := (p->>k)::numeric; exception when others then v := null; end;
    if v is null then raise exception 'Enter a number for %.', k; end if;
    if v < (r->>0)::numeric or v > (r->>1)::numeric then raise exception '% must be between % and %.', k, r->>0, r->>1; end if;
    if (r->>2)::boolean and v <> trunc(v) then raise exception '% must be a whole number.', k; end if;
    out := out || jsonb_build_object(k, v);
  end loop;
  if (out->>'inv1A')::numeric >= (out->>'inv2A')::numeric * (out->>'inv2Max')::numeric then
    raise exception 'Inverter 2 × its maximum count must carry more current than one Inverter 1.';
  end if;
  return out || jsonb_build_object('name', left(coalesce(nullif(btrim(p->>'name'),''),'Walton Standard'),80));
end
$$;

-- ---------------------------------------------------------------- 2. QMS: which hidden serial fields hold a value (names only, never the numbers)
create or replace function wlf_private.qms_serials_set(s jsonb) returns jsonb
language sql immutable set search_path='' as $$
  select coalesce((select jsonb_agg(e.key order by e.key) from jsonb_each(coalesce(s,'{}'::jsonb)) e
    where jsonb_typeof(e.value) in ('string','number') and btrim(e.value#>>'{}')<>''),'[]'::jsonb)
$$;

create or replace function wlf_private.qms_draft_row(d wlf_private.qms_drafts, full_ boolean) returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_build_object('id',d.id,'liftId',d.lift_id,'project',d.project,'revision',d.revision,
      'createdName',d.created_name,'createdAt',d.created_at,'updatedName',d.updated_name,'updatedAt',d.updated_at,
      'ageDays',greatest(0,floor(extract(epoch from now()-d.created_at)/86400))::integer,
      'old',d.created_at < now() - interval '30 days')
    || case when full_ then jsonb_build_object(
      'data',d.data,
      'serials',case when wlf_private.hw_has('qms:serials') then d.serials else '{}'::jsonb end,
      'serialsHidden',not wlf_private.hw_has('qms:serials')) else '{}'::jsonb end
    || case when wlf_private.hw_has('qms:serials') then '{}'::jsonb
       else jsonb_build_object('serialsSet',wlf_private.qms_serials_set(d.serials)) end
$$;

do $r$ begin
  if to_regprocedure('wlf_private.qms_lift_view_before_v310(wlf_private.qms_lifts,boolean)') is null then
    alter function wlf_private.qms_lift_view(wlf_private.qms_lifts,boolean) rename to qms_lift_view_before_v310;
  end if;
end $r$;
create or replace function wlf_private.qms_lift_view(r wlf_private.qms_lifts, detailed boolean) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare base jsonb := wlf_private.qms_lift_view_before_v310(r,detailed);
begin
  if detailed and coalesce((base->>'serialsHidden')::boolean,false) then
    base := base || jsonb_build_object('serialsSet',wlf_private.qms_serials_set(r.serials));
  end if;
  return base;
end
$$;

-- ---------------------------------------------------------------- 3. RPC wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v310(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v310;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  u public.wlf_profiles;
  std jsonb;
  result jsonb;
begin
  if a in ('getSolarStandard','saveSolarStandard') then
    u := wlf_private.me();
    if u.id is null or u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
    if a='getSolarStandard' then
      if not wlf_private.can('calc:solar') then raise exception 'Solar calculation access required.'; end if;
      select value into std from public.wlf_settings where key='solar_standard';
      return jsonb_build_object('standard',std,'canEdit',u.role='Super Admin');
    end if;
    if u.role is distinct from 'Super Admin' then raise exception 'Only the Super Admin can change the Walton Standard.'; end if;
    if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid request.'; end if;
    std := wlf_private.solar_standard_clean(p->'standard');
    insert into public.wlf_settings(key,value) values('solar_standard',std)
      on conflict (key) do update set value=excluded.value;
    insert into wlf_private.admin_log(actor,actor_name,action,detail)
      values(u.id,coalesce(nullif(u.name,''),u.email,''),'saveSolarStandard',std);
    return jsonb_build_object('standard',std,'canEdit',true);
  end if;
  result := wlf_private.rpc_before_v310(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('build','3.1.0');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.solar_standard_clean(jsonb), wlf_private.qms_serials_set(jsonb),
  wlf_private.qms_lift_view_before_v310(wlf_private.qms_lifts,boolean), wlf_private.rpc_before_v310(text,jsonb)
  from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
alter function wlf_private.rpc(text,jsonb) set jit = 'off';

-- ---------------------------------------------------------------- 4. version on the report status (System status card)
do $r$ begin
  if to_regprocedure('public.wlf_report_admin_before_v310(text,uuid,jsonb)') is null then
    alter function public.wlf_report_admin(text,uuid,jsonb) rename to wlf_report_admin_before_v310;
  end if;
end $r$;
create or replace function public.wlf_report_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare out jsonb;
begin
  out := public.wlf_report_admin_before_v310(action,actor,payload);
  if action='status' and jsonb_typeof(out)='object' then out := out||jsonb_build_object('build','3.1.0'); end if;
  return out;
end
$$;
alter function public.wlf_report_admin(text,uuid,jsonb) set jit = 'off';
revoke all on function public.wlf_report_admin_before_v310(text,uuid,jsonb) from public, anon, authenticated, service_role;
revoke all on function public.wlf_report_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_report_admin(text,uuid,jsonb) to service_role;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v310(text,jsonb)') is not null as v310_ready,
       (select value->>'name' from public.wlf_settings where key='solar_standard') as solar_standard,
       to_regprocedure('wlf_private.qms_lift_view_before_v310(wlf_private.qms_lifts,boolean)') is not null as qms_serial_status_ready;


-- ==================== UPDATE_V311.sql ====================

-- =====================================================================
-- WLF Electrical Solution v3.1.1
--   Walton Standard solar calculation: battery for a backup time (an addition to the standard).
--   The standard's inverter stays; only the batteries grow when a longer backup is needed. The defaults for the
--   backup inputs are kept with the standard's values and changed only by the Super Admin.
--   Re-runnable. Values already saved by the Super Admin are kept; only the new backup defaults are added.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v310(text,jsonb)') is null then
    raise exception 'apply UPDATE_V310.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. backup defaults next to the standard's values
update public.wlf_settings
   set value = '{"backupHours":4,"backupDuty":15,"auxW":500,"dod":80,"inverterEff":92,"motorEff":90,"driveEff":95}'::jsonb || value
 where key='solar_standard';

create or replace function wlf_private.solar_standard_clean(p jsonb) returns jsonb
language plpgsql immutable set search_path='' as $$
declare
  spec constant jsonb := '{
    "surgeFactor":[1,3,false],"inv1KW":[1,500,false],"inv1A":[1,2000,false],"inv2KW":[1,500,false],"inv2A":[1,2000,false],
    "inv2Max":[1,50,true],"inv1Threshold":[0.1,500,false],"inv2Threshold":[0.1,500,false],
    "inv1BattLow":[1,50,true],"inv1BattHigh":[1,50,true],"inv2BattLow":[1,50,true],"inv2BattHigh":[1,50,true],
    "batteryV":[1,1500,false],"batteryAh":[1,10000,false],"sunHours":[0.5,12,false],"panelW":[10,2000,false],"efficiency":[0.1,1,false],
    "backupHours":[0.5,72,false],"backupDuty":[1,100,false],"auxW":[0,20000,false],"dod":[10,100,false],"inverterEff":[50,100,false],"motorEff":[50,100,false],"driveEff":[50,100,false]}'::jsonb;
  k text; r jsonb; v numeric; out jsonb := '{}'::jsonb;
begin
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid standard.'; end if;
  for k, r in select * from jsonb_each(spec) loop
    begin v := (p->>k)::numeric; exception when others then v := null; end;
    if v is null then raise exception 'Enter a number for %.', k; end if;
    if v < (r->>0)::numeric or v > (r->>1)::numeric then raise exception '% must be between % and %.', k, r->>0, r->>1; end if;
    if (r->>2)::boolean and v <> trunc(v) then raise exception '% must be a whole number.', k; end if;
    out := out || jsonb_build_object(k, v);
  end loop;
  if (out->>'inv1A')::numeric >= (out->>'inv2A')::numeric * (out->>'inv2Max')::numeric then
    raise exception 'Inverter 2 × its maximum count must carry more current than one Inverter 1.';
  end if;
  return out || jsonb_build_object('name', left(coalesce(nullif(btrim(p->>'name'),''),'Walton Standard'),80));
end
$$;

-- ---------------------------------------------------------------- 2. build number
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v311(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v311;
  end if;
end $r$;
create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  result := wlf_private.rpc_before_v311(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('build','3.1.1');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.solar_standard_clean(jsonb), wlf_private.rpc_before_v311(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
alter function wlf_private.rpc(text,jsonb) set jit = 'off';

do $r$ begin
  if to_regprocedure('public.wlf_report_admin_before_v311(text,uuid,jsonb)') is null then
    alter function public.wlf_report_admin(text,uuid,jsonb) rename to wlf_report_admin_before_v311;
  end if;
end $r$;
create or replace function public.wlf_report_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare out jsonb;
begin
  out := public.wlf_report_admin_before_v311(action,actor,payload);
  if action='status' and jsonb_typeof(out)='object' then out := out||jsonb_build_object('build','3.1.1'); end if;
  return out;
end
$$;
alter function public.wlf_report_admin(text,uuid,jsonb) set jit = 'off';
revoke all on function public.wlf_report_admin_before_v311(text,uuid,jsonb) from public, anon, authenticated, service_role;
revoke all on function public.wlf_report_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_report_admin(text,uuid,jsonb) to service_role;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v311(text,jsonb)') is not null as v311_ready,
       (select value ? 'backupHours' from public.wlf_settings where key='solar_standard') as backup_defaults_ready;


-- ==================== UPDATE_V320.sql ====================

-- =====================================================================
-- WLF Electrical Solution v3.2.0
--   Troubleshooting: two new sections, "NICE900 Door Inverter" (22 error codes) and "NBSL G220 Door Inverter"
--   (26 error codes), each in English and Bangla. The Super Admin edits, adds and deletes them like the other
--   controllers, and gives User Management ticks ("NICE900 / Error Solution", "NBSL-G220 / Error Solution").
--   Technical Support: the auto check now also runs for "NICE900 door drive error" and "NBSL-G220 door drive error".
--   NICE900 text: NICE900 User Manual, fault table chapter 7.2. G220: the manual lists the fault names only; the checks
--   were prepared from its commissioning and parameter chapters (noted on every G220 entry).
--   Re-runnable: entries already in the database (and your edits) are never overwritten.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v311(text,jsonb)') is null then
    raise exception 'apply UPDATE_V310.sql and UPDATE_V311.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. User Management ticks
do $o$ begin
  if to_regprocedure('wlf_private.options_before_v320()') is null then
    alter function wlf_private.options() rename to options_before_v320;
  end if;
end $o$;
create or replace function wlf_private.options() returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.options_before_v320()
      || '[{"id":"group-nice900-error","controller":"NICE900","kind":"error"},{"id":"group-g220-error","controller":"NBSL-G220","kind":"error"}]'::jsonb
$$;

-- ---------------------------------------------------------------- 2. auto check for the door drives
create or replace function wlf_private.autocheck_start(rid uuid) returns void
language plpgsql volatile security definer set search_path='' as $$
declare r public.wlf_requests; ctl text; raw text; code text; sub text; plan jsonb; n integer;
begin
  select * into r from public.wlf_requests where id=rid and deleted_at is null;
  if not found then return; end if;
  ctl := case coalesce(r.values->>'problem_category','')
           when 'MOT drive Error' then 'MOT' when 'NICE3000+ drive error' then 'NICE3000+' when 'MOTCUBE drive error' then 'MOTCUBE'
           when 'NICE900 door drive error' then 'NICE900' when 'NBSL-G220 door drive error' then 'NBSL-G220' end;
  if ctl is null then return; end if;
  raw := btrim(coalesce(r.values->>'problem_sub',''));
  if raw='' then return; end if;
  code := btrim(split_part(raw,'·',1));
  sub := nullif(btrim(regexp_replace(split_part(raw,'·',2),'^\s*sub\s*','','i')),'');
  plan := wlf_private.autocheck_plan(ctl,code,sub);
  if plan is null then return; end if;
  n := jsonb_array_length(plan->'steps');
  insert into wlf_private.support_autocheck(request_id,controller,code,sub,title,steps)
    values(r.id,ctl,plan->>'code',plan->>'sub',plan->>'title',plan->'steps')
    on conflict (request_id) do nothing;
  if not found then return; end if;
  perform wlf_private.autocheck_say(r.id, raw||': '||coalesce(nullif(plan->>'title',''),'')||E'\n'
    ||'নিচের '||n||'টি ধাপ একটা একটা করে চেক করুন। প্রতিটা চেক করে বোতাম চাপুন।');
  perform wlf_private.autocheck_say(r.id,'ধাপ 1/'||n||': '||(plan->'steps'->>0));
end
$$;

-- ---------------------------------------------------------------- 3. RPC: save and usage log for the two new sections
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v320(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v320;
  end if;
end $r$;
create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  u public.wlf_profiles;
  tr public.wlf_troubleshooting;
  opt_key text; rev integer; v jsonb; act text; c text; rx text;
  result jsonb;
begin
  if a='saveTroubleshootingEntry' and (p->>'controller') in ('NICE900','NBSL-G220') then
    u := wlf_private.me();
    if u.id is null or u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
    if u.role<>'Super Admin' then raise exception 'Permission denied'; end if;
    if coalesce(p->>'id','')!~'^[-a-zA-Z0-9]{6,100}$' or length(p::text)>40000 then raise exception 'Invalid troubleshooting entry'; end if;
    if p->>'kind'='procedure' then
      if coalesce(btrim(p->>'category'),'')='' then raise exception 'Subcategory name required'; end if;
      opt_key := 'procedure:'||lower(regexp_replace(p->>'category','[^a-zA-Z0-9ঀ-৿]+','','g'));
    else
      rx := case when p->>'controller'='NICE900' then '^Er[0-9]{2}$' else '^E[0-9]{2}\.[0-9]$' end;
      if coalesce(p->>'description','')='' or coalesce(p->>'code','') !~ rx then
        raise exception 'Code and description required';
      end if;
      opt_key := p->>'code';
    end if;
    select * into tr from public.wlf_troubleshooting where id=p->>'id' for update;
    if found and not tr.deleted and coalesce(p->>'mutationId','')<>'' and tr.content->>'mutationId'=p->>'mutationId'
       and (tr.content-'revision'-'updatedAt'-'updatedBy')=(p-'revision'-'updatedAt'-'updatedBy') then
      return tr.content;
    end if;
    if found and (tr.deleted or tr.revision<>coalesce((p->>'revision')::integer,0)) then raise exception 'TB_CONFLICT: Entry changed'; end if;
    if found and tr.controller is distinct from p->>'controller' then raise exception 'Invalid troubleshooting entry'; end if;
    rev := coalesce(tr.revision,0)+1;
    v := p||jsonb_build_object('revision',rev,'updatedAt',now(),'updatedBy',u.email);
    insert into public.wlf_troubleshooting(id,controller,option_key,content,revision)
      values(p->>'id',p->>'controller',opt_key,v,rev)
      on conflict(id) do update set content=excluded.content,revision=excluded.revision,controller=excluded.controller,option_key=excluded.option_key;
    return v;
  end if;
  if a='logAction' and coalesce(args->>0,'') ~ '^Troubleshooting / (NICE900|NBSL-G220) / .{1,180}$' then
    u := wlf_private.me();
    if u.id is null or u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
    act := left(args->>0,220); c := split_part(act,' / ',2);
    if not exists(select 1 from public.wlf_troubleshooting t
        where not t.deleted and t.controller=c
          and (case when t.content->>'kind'='procedure' then t.content->>'category' else 'Error Solution' end)=split_part(act,' / ',3)
          and wlf_private.can(case when t.content->>'kind'='procedure' then 'tb:option:'||t.id else 'tb:'||c||':error' end)) then
      raise exception 'Permission denied';
    end if;
    insert into public.wlf_usage(actor,action,details) values(u.id,act,left(coalesce(args->>1,''),300));
    return 'true'::jsonb;
  end if;
  result := wlf_private.rpc_before_v320(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('build','3.2.0');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.options_before_v320(), wlf_private.rpc_before_v320(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
alter function wlf_private.rpc(text,jsonb) set jit = 'off';

-- ---------------------------------------------------------------- 4. the error codes (English + Bangla)
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er02','NICE900','Er02',$j${"id": "nice900-er02", "controller": "NICE900", "code": "Er02", "description": "Overcurrent during acceleration", "conditions": "", "solution": ["Cause: The main circuit output is grounded or short-circuited.", "Cause: Motor auto-tuning is performed improperly.", "Cause: The load is too heavy.", "Action: Eliminate external faults such as wiring error.", "Action: Perform motor auto-tuning again.", "Action: Reduce the burst load."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [92]}, "revision": 1, "bn": {"description": "ত্বরণের সময় ওভারকারেন্ট", "solution": ["মোটরের আউটপুট তার (U, V, W) আর্থ বা শর্ট হয়েছে কিনা মাপুন। তারের ভুল সংযোগ বা কাটা তার ঠিক করুন।", "মোটরের নেমপ্লেট অনুযায়ী F1-00 থেকে F1-05 আর এনকোডার PPR (F2-14) ঠিক আছে কিনা দেখে মোটর অটো-টিউনিং (F1-16) আবার করুন।", "দরজা ভারী বা আটকে চলছে কিনা দেখুন: গাইড রেল, হ্যাঙ্গার রোলার, সিল। হঠাৎ ভারী লোড কমান।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er03','NICE900','Er03',$j${"id": "nice900-er03", "controller": "NICE900", "code": "Er03", "description": "Overcurrent during deceleration", "conditions": "", "solution": ["Cause: The main circuit output is grounded or short-circuited.", "Cause: Motor auto-tuning is performed improperly.", "Cause: The load is too heavy.", "Cause: The deceleration rate is too short.", "Action: Eliminate external problems such as wiring error.", "Action: Perform motor auto-tuning again.", "Action: Reduce the burst load.", "Action: Modify the related parameters."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [92]}, "revision": 1, "bn": {"description": "গতি কমানোর সময় ওভারকারেন্ট", "solution": ["মোটরের আউটপুট তার (U, V, W) আর্থ বা শর্ট হয়েছে কিনা মাপুন। তারের ভুল সংযোগ বা কাটা তার ঠিক করুন।", "মোটরের নেমপ্লেট অনুযায়ী F1-00 থেকে F1-05 আর এনকোডার PPR (F2-14) ঠিক আছে কিনা দেখে মোটর অটো-টিউনিং (F1-16) আবার করুন।", "দরজা ভারী বা আটকে চলছে কিনা দেখুন: গাইড রেল, হ্যাঙ্গার রোলার, সিল। হঠাৎ ভারী লোড কমান।", "গতি কমানোর সময় খুব কম কিনা দেখুন। দরজা খোলার ডিসিলারেশন (F3-06) আর বন্ধের ডিসিলারেশন (F4-06) সময় একটু বাড়ান।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er04','NICE900','Er04',$j${"id": "nice900-er04", "controller": "NICE900", "code": "Er04", "description": "Overcurrent at constant speed", "conditions": "", "solution": ["Cause: The main circuit output is grounded or short-circuited.", "Cause: Motor auto-tuning is performed improperly.", "Cause: The load is too heavy.", "Cause: Strong interference exists on the encoder.", "Action: Eliminate external problems such as wiring error.", "Action: Perform motor auto-tuning again.", "Action: Reduce the burst load.", "Action: Choose a proper encoder and use a shielded cable for the encoder."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [92]}, "revision": 1, "bn": {"description": "স্থির গতিতে ওভারকারেন্ট", "solution": ["মোটরের আউটপুট তার (U, V, W) আর্থ বা শর্ট হয়েছে কিনা মাপুন। তারের ভুল সংযোগ বা কাটা তার ঠিক করুন।", "মোটরের নেমপ্লেট অনুযায়ী F1-00 থেকে F1-05 আর এনকোডার PPR (F2-14) ঠিক আছে কিনা দেখে মোটর অটো-টিউনিং (F1-16) আবার করুন।", "দরজা ভারী বা আটকে চলছে কিনা দেখুন: গাইড রেল, হ্যাঙ্গার রোলার, সিল। হঠাৎ ভারী লোড কমান।", "এনকোডারের তারে ইন্টারফেয়ারেন্স আছে কিনা দেখুন: শিল্ডেড ক্যাবল ব্যবহার করুন, শিল্ড শুধু কন্ট্রোলারের দিকে আর্থ করুন, পাওয়ার তার থেকে আলাদা ডাক্টে রাখুন।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er05','NICE900','Er05',$j${"id": "nice900-er05", "controller": "NICE900", "code": "Er05", "description": "Overvoltage during acceleration", "conditions": "", "solution": ["Cause: The input voltage is too high.", "Cause: The braking resistance is too large.", "Cause: The acceleration rate is too short.", "Action: Reduce the input voltage.", "Action: Choose a proper brake resistor.", "Action: Modify the related parameters."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [92]}, "revision": 1, "bn": {"description": "ত্বরণের সময় ওভারভোল্টেজ", "solution": ["ইনপুট ভোল্টেজ মাপুন (L–N, সিঙ্গেল ফেজ 220 V, অনুমোদিত −15% থেকে +20%)। বেশি হলে ভোল্টেজ কমানোর ব্যবস্থা করুন।", "রিজেন রেজিস্টর (P, PB) লাগানো আছে কিনা আর মান ঠিক কিনা দেখুন (0.2 kW: ≥250 Ω, 0.4 kW: ≥200 Ω, 0.75 kW: ≥150 Ω, 80 W)। মান বেশি বা ঢিলা সংযোগ হলে ঠিক রেজিস্টর লাগান।", "ত্বরণের সময় খুব কম কিনা দেখুন। খোলার (F3-01, F3-04) আর বন্ধের (F4-01, F4-04) অ্যাক্সেলারেশন সময় একটু বাড়ান।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er06','NICE900','Er06',$j${"id": "nice900-er06", "controller": "NICE900", "code": "Er06", "description": "Overvoltage during deceleration", "conditions": "", "solution": ["Cause: The input voltage is too high.", "Cause: The braking resistance is too large.", "Cause: The deceleration rate is too short.", "Action: Reduce the input voltage.", "Action: Choose a proper brake resistor.", "Action: Modify the related parameters."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [92, 61]}, "revision": 1, "bn": {"description": "গতি কমানোর সময় ওভারভোল্টেজ", "solution": ["ইনপুট ভোল্টেজ মাপুন (L–N, সিঙ্গেল ফেজ 220 V, অনুমোদিত −15% থেকে +20%)। বেশি হলে ভোল্টেজ কমানোর ব্যবস্থা করুন।", "রিজেন রেজিস্টর (P, PB) লাগানো আছে কিনা আর মান ঠিক কিনা দেখুন (0.2 kW: ≥250 Ω, 0.4 kW: ≥200 Ω, 0.75 kW: ≥150 Ω, 80 W)। মান বেশি বা ঢিলা সংযোগ হলে ঠিক রেজিস্টর লাগান।", "গতি কমানোর সময় খুব কম কিনা দেখুন। F3-06 আর F4-06 সময় একটু বাড়ান। ভারী দরজায় Over-excitation gain (F2-11) একটু বাড়ানো যায়।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er07','NICE900','Er07',$j${"id": "nice900-er07", "controller": "NICE900", "code": "Er07", "description": "Overvoltage at constant speed", "conditions": "", "solution": ["Cause: The input voltage is too high.", "Cause: The braking resistance is too large.", "Action: Reduce the input voltage.", "Action: Choose a proper brake resistor."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [92]}, "revision": 1, "bn": {"description": "স্থির গতিতে ওভারভোল্টেজ", "solution": ["ইনপুট ভোল্টেজ মাপুন (L–N, সিঙ্গেল ফেজ 220 V, অনুমোদিত −15% থেকে +20%)। বেশি হলে ভোল্টেজ কমানোর ব্যবস্থা করুন।", "রিজেন রেজিস্টর (P, PB) লাগানো আছে কিনা আর মান ঠিক কিনা দেখুন (0.2 kW: ≥250 Ω, 0.4 kW: ≥200 Ω, 0.75 kW: ≥150 Ω, 80 W)। মান বেশি বা ঢিলা সংযোগ হলে ঠিক রেজিস্টর লাগান।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er09','NICE900','Er09',$j${"id": "nice900-er09", "controller": "NICE900", "code": "Er09", "description": "Undervoltage protection", "conditions": "The controller resets automatically after the voltage becomes normal.", "solution": ["Cause: Instantaneous power failure occurs on the input power supply.", "Cause: The input voltage is too low.", "Cause: The control board is abnormal.", "Action: Eliminate external power supply problems.", "Action: Contact the agent or the vendor."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [92]}, "revision": 1, "bn": {"description": "আন্ডারভোল্টেজ সুরক্ষা", "solution": ["ইনপুট পাওয়ারে মুহূর্তের জন্য বিদ্যুৎ চলে যাচ্ছে কিনা দেখুন: MCB, টার্মিনাল (L, N) ঢিলা কিনা।", "ইনপুট ভোল্টেজ মাপুন। কম হলে বাইরের পাওয়ার সমস্যা ঠিক করুন।", "ভোল্টেজ ঠিক থাকার পরও এলে কন্ট্রোল বোর্ডে সমস্যা। R&I-কে জানান, সরবরাহকারীর সাথে যোগাযোগ করতে হবে।"], "conditions": "ভোল্টেজ স্বাভাবিক হলে কন্ট্রোলার নিজে রিসেট হয়।"}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er10','NICE900','Er10',$j${"id": "nice900-er10", "controller": "NICE900", "code": "Er10", "description": "System overloaded", "conditions": "", "solution": ["Cause: The guide rail of the elevator door is blocked by stuff.", "Cause: The load is too heavy.", "Action: Check the guide rail of the elevator door.", "Action: Reduce the load."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [93]}, "revision": 1, "bn": {"description": "সিস্টেম ওভারলোড", "solution": ["দরজার গাইড রেল ও সিলে কিছু আটকে আছে কিনা দেখুন, পরিষ্কার করুন। হাতে দরজা টেনে দেখুন সহজে চলে কিনা।", "দরজা ভারী বা আটকে চলছে কিনা দেখুন: গাইড রেল, হ্যাঙ্গার রোলার, সিল। হঠাৎ ভারী লোড কমান।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er11','NICE900','Er11',$j${"id": "nice900-er11", "controller": "NICE900", "code": "Er11", "description": "Motor overload", "conditions": "A large setting of F8-14 may cause motor overheat. Use the default value.", "solution": ["Cause: The guide rail of the elevator door is blocked by stuff.", "Cause: The load is too heavy.", "Cause: The value of F8-14 is too small.", "Action: Check the guide rail of the elevator door.", "Action: Reduce the load.", "Action: Set F8-14 to a proper value."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [93, 79]}, "revision": 1, "bn": {"description": "মোটর ওভারলোড", "solution": ["দরজার গাইড রেল ও সিলে কিছু আটকে আছে কিনা দেখুন, পরিষ্কার করুন। হাতে দরজা টেনে দেখুন সহজে চলে কিনা।", "দরজা ভারী বা আটকে চলছে কিনা দেখুন: গাইড রেল, হ্যাঙ্গার রোলার, সিল। হঠাৎ ভারী লোড কমান।"], "conditions": "F8-14 (Overload coefficient) খুব কম কিনা দেখুন। ডিফল্ট 2.00 রাখুন; বেশি দিলে মোটর গরম হতে পারে।"}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er13','NICE900','Er13',$j${"id": "nice900-er13", "controller": "NICE900", "code": "Er13", "description": "Power output phase loss", "conditions": "The controller decelerates and stops.", "solution": ["Cause: The wiring of the main circuit is loose on the output side.", "Cause: The motor is damaged.", "Action: Check the wiring.", "Action: Rectify faults of the motor."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [93]}, "revision": 1, "bn": {"description": "আউটপুট ফেজ লস", "solution": ["কন্ট্রোলারের আউটপুট (U, V, W) আর মোটরের তার ঢিলা বা কাটা কিনা দেখুন, শক্ত করে লাগান।", "মোটরের তিন ফেজের রেজিস্ট্যান্স মেপে দেখুন সমান কিনা। মোটর নষ্ট হলে ঠিক করুন বা বদলান।"], "conditions": "কন্ট্রোলার গতি কমিয়ে থেমে যায়।"}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er14','NICE900','Er14',$j${"id": "nice900-er14", "controller": "NICE900", "code": "Er14", "description": "Module overheat", "conditions": "The controller decelerates and stops, and resets automatically after the temperature becomes normal.", "solution": ["Cause: The ambient temperature is too high.", "Cause: The fan is damaged.", "Cause: The air filter is blocked.", "Action: Reduce the ambient temperature.", "Action: Replace the fan.", "Action: Clear the air filter."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [93]}, "revision": 1, "bn": {"description": "মডিউল অতিরিক্ত গরম", "solution": ["কন্ট্রোলারের আশপাশের তাপমাত্রা বেশি কিনা দেখুন (−10 থেকে 40°C), বাতাস চলাচলের জায়গা রাখুন।", "কুলিং ফ্যান ঘুরছে কিনা দেখুন; নষ্ট হলে বদলান।", "এয়ার ফিল্টার ও হিটসিঙ্কে ধুলা জমে থাকলে পরিষ্কার করুন।"], "conditions": "তাপমাত্রা স্বাভাবিক হলে কন্ট্রোলার নিজে রিসেট হয়।"}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er16','NICE900','Er16',$j${"id": "nice900-er16", "controller": "NICE900", "code": "Er16", "description": "EEPROM fault", "conditions": "", "solution": ["Cause: An EEPROM reading or writing abnormality occurs.", "Action: Contact the agent or vendor."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [93]}, "revision": 1, "bn": {"description": "EEPROM ফল্ট", "solution": ["কন্ট্রোলার বন্ধ করে ১০ মিনিট পর আবার চালু করে দেখুন। আবার এলে কন্ট্রোল বোর্ডের সমস্যা; R&I-কে জানান, সরবরাহকারীর সাথে যোগাযোগ করতে হবে।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er18','NICE900','Er18',$j${"id": "nice900-er18", "controller": "NICE900", "code": "Er18", "description": "Current detection fault", "conditions": "", "solution": ["Cause: The control board is abnormal.", "Action: Contact the agent or vendor."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [93]}, "revision": 1, "bn": {"description": "কারেন্ট ডিটেকশন ফল্ট", "solution": ["কন্ট্রোল বোর্ডের সমস্যা। R&I-কে জানান, সরবরাহকারীর সাথে যোগাযোগ করতে হবে।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er19','NICE900','Er19',$j${"id": "nice900-er19", "controller": "NICE900", "code": "Er19", "description": "Motor auto-tuning timeout", "conditions": "Not reset automatically.", "solution": ["Cause: The motor parameters are incorrectly set.", "Cause: Parameter identification times out.", "Cause: The encoder for the PMSM is abnormal.", "Action: Enter the motor parameters correctly.", "Action: Check the lead wire of the motor.", "Action: Check wiring of the encoder and ensure the PPR is set correctly."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [93, 31]}, "revision": 1, "bn": {"description": "মোটর অটো-টিউনিং টাইমআউট", "solution": ["মোটরের নেমপ্লেট অনুযায়ী F1-00 থেকে F1-05 ঠিক করে দিন।", "মোটরের লিড তার (U, V, W) ঠিকমতো লাগানো আছে কিনা দেখুন।", "এনকোডারের তার (+24V, COM, PGA, PGB, PGZ) আর PPR (F2-14) ঠিক আছে কিনা দেখে আবার অটো-টিউনিং করুন।"], "conditions": "এই ফল্ট নিজে রিসেট হয় না।"}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er20','NICE900','Er20',$j${"id": "nice900-er20", "controller": "NICE900", "code": "Er20", "description": "Encoder fault", "conditions": "", "solution": ["Cause: The encoder model is improper.", "Cause: Wiring of the encoder is incorrect.", "Action: Use an open-collector ABZ phase encoder.", "Action: Eliminate wiring problems. If Er20 is reported during auto-tuning, exchange two of the UVW phases (or encoder phases A and B) and auto-tune again."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [93, 30, 59]}, "revision": 1, "bn": {"description": "এনকোডার ফল্ট", "solution": ["এনকোডারের ধরন ঠিক কিনা দেখুন: open-collector বা push-pull ABZ এনকোডার লাগে।", "এনকোডারের তার ঠিক করুন। শিল্ড শুধু কন্ট্রোলারের দিকে আর্থ করুন।", "অটো-টিউনিংয়ের সময় Er20 এলে মোটরের যেকোনো দুটো ফেজ (U, V, W) অথবা এনকোডারের A ও B বদলে আবার অটো-টিউনিং করুন।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er26','NICE900','Er26',$j${"id": "nice900-er26", "controller": "NICE900", "code": "Er26", "description": "Parameter setting incorrect", "conditions": "Only a prompt, not recorded as a fault.", "solution": ["Cause: F5-01 (Door open time limit) is smaller than the total door open time.", "Cause: F5-02 (Door close time limit) is smaller than the total door close time.", "Cause: During door width auto-tuning, F0-02 is not set to 2 or F0-01 is not set to 1.", "Cause: F0-00 is set to 0 (SVC) when the controller drives a PMSM.", "Action: Set F5-01 larger than the total door open time.", "Action: Set F5-02 larger than the total door close time.", "Action: Set F0-02 to 2 and F0-01 to 1 during door width auto-tuning.", "Action: When F1-00 = 1 (PMSM), set F0-00 = 1 (CLVC)."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [94, 70]}, "revision": 1, "bn": {"description": "প্যারামিটার সেটিং ভুল", "solution": ["F5-01 (Door open time limit) দরজা খুলতে মোট যত সময় লাগে তার চেয়ে বড় দিন।", "F5-02 (Door close time limit) দরজা বন্ধ হতে মোট যত সময় লাগে তার চেয়ে বড় দিন।", "ডোর উইডথ অটো-টিউনিংয়ের সময় F0-02 = 2 আর F0-01 = 1 রাখুন।", "PMSM মোটর হলে (F1-00 = 1) F0-00 = 1 (CLVC) দিন।", "F5-03 (Low speed running time limit) ব্যবহার করলে সেটা দরজা খোলা আর বন্ধের মোট সময়ের সমান বা বেশি দিন।"], "conditions": "এটা শুধু সতর্কবার্তা, ফল্ট রেকর্ডে থাকে না।"}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er27','NICE900','Er27',$j${"id": "nice900-er27", "controller": "NICE900", "code": "Er27", "description": "Door width auto-tuning fault", "conditions": "Not reset automatically.", "solution": ["Cause: The door width obtained through door width auto-tuning is smaller than 20 pulses.", "Cause: Distance control running is performed before door width auto-tuning.", "Action: Check wiring of the encoder and related parameters.", "Action: Check the mechanical system of the door machine.", "Action: Perform door width auto-tuning before starting distance control running."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [94, 35]}, "revision": 1, "bn": {"description": "ডোর উইডথ অটো-টিউনিং ফল্ট", "solution": ["এনকোডারের তার আর প্যারামিটার (F2-14) দেখুন: অটো-টিউনিংয়ে পাওয়া দরজার প্রস্থ ২০ পালসের কম এসেছে।", "দরজার মেকানিক্যাল অংশ দেখুন: বেল্ট, পুলি, রেলে বাধা আছে কিনা।", "Distance control চালানোর আগে ডোর উইডথ অটো-টিউনিং করুন: F0-02 = 2, F6-00 = 1, তারপর OPEN বা CLOSE চাপুন।"], "conditions": "এই ফল্ট নিজে রিসেট হয় না।"}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er28','NICE900','Er28',$j${"id": "nice900-er28", "controller": "NICE900", "code": "Er28", "description": "Door open timeout", "conditions": "The controller can reset automatically.", "solution": ["Cause: The door open limit signal is abnormal or incorrectly set.", "Cause: The wire to the pulse encoder is broken.", "Action: Check the door open limit signal.", "Action: Check wiring of the encoder."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [94, 69]}, "revision": 1, "bn": {"description": "দরজা খোলার সময় শেষ", "solution": ["দরজা খোলার লিমিট সুইচ ও সিগন্যাল (F9-এ সেটিং, NO/NC) ঠিক আছে কিনা দেখুন।", "এনকোডারের তার ছেঁড়া বা ঢিলা কিনা দেখুন।", "দরজা খোলার সময়সীমা F5-01 (ডিফল্ট 30 s) দরজার আসল খোলার সময়ের চেয়ে বড় কিনা দেখুন।"], "conditions": "কন্ট্রোলার নিজে রিসেট হতে পারে।"}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er30','NICE900','Er30',$j${"id": "nice900-er30", "controller": "NICE900", "code": "Er30", "description": "Low speed door open/close timeout", "conditions": "The controller can reset automatically.", "solution": ["Cause: The door open/close limit signal is abnormal or incorrectly set.", "Cause: The wire of the pulse encoder is broken.", "Action: Check the door close limit signal.", "Action: Check wiring of the encoder."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [94, 70]}, "revision": 1, "bn": {"description": "কম গতিতে খোলা/বন্ধের সময় শেষ", "solution": ["দরজা খোলা ও বন্ধের লিমিট সুইচ আর সিগন্যাল ঠিক আছে কিনা দেখুন।", "এনকোডারের তার ছেঁড়া বা ঢিলা কিনা দেখুন।", "F5-03 (Low speed running time limit) দরজার আসল খোলা-বন্ধের সময়ের চেয়ে বড় কিনা দেখুন।"], "conditions": "কন্ট্রোলার নিজে রিসেট হতে পারে।"}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er31','NICE900','Er31',$j${"id": "nice900-er31", "controller": "NICE900", "code": "Er31", "description": "Door open hindered protection", "conditions": "The controller can reset automatically.", "solution": ["Cause: The guide rail of the elevator door is blocked by stuff.", "Cause: The door open hindering parameters are incorrectly set.", "Action: Clear the stuff in the guide rail.", "Action: Set the upper limit of door open torque to a proper value.", "Action: Set F3-11 (Door open hindered judging time) to a proper value."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [94, 64]}, "revision": 1, "bn": {"description": "দরজা খোলায় বাধা", "solution": ["দরজার গাইড রেল ও সিলে কিছু আটকে আছে কিনা দেখুন, পরিষ্কার করুন। হাতে দরজা টেনে দেখুন সহজে চলে কিনা।", "দরজা খোলার বাধার টর্ক F3-09 (ডিফল্ট 80%) ঠিক মান দিন।", "F3-11 (Door open hindered judging time) ঠিক মান দিন।"], "conditions": "কন্ট্রোলার নিজে রিসেট হতে পারে।"}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er32','NICE900','Er32',$j${"id": "nice900-er32", "controller": "NICE900", "code": "Er32", "description": "Speed deviation protection", "conditions": "", "solution": ["Cause: Acceleration or deceleration is too abrupt.", "Cause: The motor angle obtained through auto-tuning is incorrect, causing runaway.", "Cause: The speed deviation setting and time are too small.", "Action: Increase the acceleration or deceleration time.", "Action: Perform angle auto-tuning again.", "Action: Change the value of F5-16 and F5-17."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [95, 72]}, "revision": 1, "bn": {"description": "স্পিড ডেভিয়েশন সুরক্ষা", "solution": ["ত্বরণ বা গতি কমানো খুব হঠাৎ কিনা দেখুন: F3-01, F3-04, F3-06, F4-01, F4-04, F4-06 সময় বাড়ান।", "অটো-টিউনিংয়ে পাওয়া মোটর অ্যাঙ্গেল (F1-14) ভুল হতে পারে: মোটর অটো-টিউনিং আবার করুন, সম্ভব হলে no-load।", "F5-16 (Speed deviation threshold) আর F5-17 (সময়) খুব কম কিনা দেখে ঠিক মান দিন।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('nice900-er33','NICE900','Er33',$j${"id": "nice900-er33", "controller": "NICE900", "code": "Er33", "description": "Door close limit switch abnormal", "conditions": "The controller can run based on the encoder signals and resets automatically when the switch becomes normal.", "solution": ["Cause: The signal is not detected during door close when the limit switch is used in distance control mode.", "Action: Check whether the switch is installed. If not, cancel the input signal setting.", "Action: Check whether wiring of the switch is correct.", "Action: Check whether the switch is damaged."], "subcodes": [], "source": {"manual": "NICE900 Integrated Door Machine Controller User Manual", "version": "V0.0 · Data code 19010269", "file": "Nice_900_door_inverter_new.pdf", "pages": [95]}, "revision": 1, "bn": {"description": "দরজা বন্ধের লিমিট সুইচ অস্বাভাবিক", "solution": ["দরজা বন্ধের লিমিট সুইচ লাগানো আছে কিনা দেখুন। না থাকলে F9-এ সেই ইনপুট সেটিং (13/113) বাতিল করুন।", "সুইচের তার ঠিক আছে কিনা দেখুন।", "সুইচ নষ্ট কিনা দেখুন; নষ্ট হলে বদলান।"], "conditions": "কন্ট্রোলার এনকোডার দিয়ে চলতে পারে; সুইচ ঠিক হলে নিজে রিসেট হয়।"}, "kind": "error", "fields": [], "category": "", "sourceNote": ""}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e01-0','NBSL-G220','E01.0',$j${"id": "g220-e01-0", "controller": "NBSL-G220", "code": "E01.0", "description": "IPM module overcurrent fault", "conditions": "", "solution": ["Check the motor cables U, V, W (CN7) for a short or earth fault; disconnect the controller and test the insulation.", "Check motor data F101–F107 against the nameplate and the encoder pulses F211.", "Repeat the magnetic pole learning: F001 = 3, F005 = 3 (with load, recommended).", "Check that nothing jams the door.", "If it comes back with the motor disconnected, the IPM module may be damaged: contact the supplier through R&I."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [29, 47]}, "revision": 1, "bn": {"description": "IPM মডিউল ওভারকারেন্ট", "solution": ["মোটরের তার U, V, W (CN7) শর্ট বা আর্থ হয়েছে কিনা দেখুন। কন্ট্রোলার খুলে রেখে মোটর ও তারের ইনসুলেশন মাপুন।", "মোটরের নেমপ্লেট অনুযায়ী F101–F107 আর এনকোডার পালস F211 ঠিক আছে কিনা দেখুন।", "ম্যাগনেটিক পোল পজিশন লার্নিং আবার করুন: F001 = 3, তারপর F005 = 3 (লোডসহ, সুপারিশকৃত)। শেষে F001 আগের মানে ফেরত দিন।", "দরজা কোথাও আটকে যাচ্ছে কিনা দেখুন।", "মোটর খুলে রাখার পরও এলে IPM মডিউল নষ্ট হতে পারে। R&I-কে জানান।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e02-0','NBSL-G220','E02.0',$j${"id": "g220-e02-0", "controller": "NBSL-G220", "code": "E02.0", "description": "Overvoltage during acceleration", "conditions": "", "solution": ["Measure the single-phase 220 V input (L, N) and check the MCB and terminals.", "Watch the bus voltage in FA07 while the door runs.", "Lengthen the S-curve acceleration times (open F304–F306, close F404–F406)."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [29, 39, 42]}, "revision": 1, "bn": {"description": "ত্বরণের সময় ওভারভোল্টেজ", "solution": ["ইনপুট ভোল্টেজ (L–N, সিঙ্গেল ফেজ 220 V) মাপুন; MCB আর CN1 টার্মিনাল ঢিলা কিনা দেখুন।", "দরজা চলার সময় FA07-এ বাস ভোল্টেজ দেখুন, ওঠানামা করছে কিনা।", "S-কার্ভ ত্বরণের সময় একটু বাড়ান: খোলা F304–F306, বন্ধ F404–F406।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e02-1','NBSL-G220','E02.1',$j${"id": "g220-e02-1", "controller": "NBSL-G220", "code": "E02.1", "description": "Overvoltage during deceleration", "conditions": "", "solution": ["Measure the single-phase 220 V input (L, N) and check the MCB and terminals.", "Watch the bus voltage in FA07 while the door runs.", "Lengthen the deceleration times (open F309–F311, close F409–F411) and check F606 is not too short.", "For a heavy door, lower the top speed (F307, F407) so that ½·m·v² stays within 10 J, as the manual says."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [29, 40, 42, 45]}, "revision": 1, "bn": {"description": "গতি কমানোর সময় ওভারভোল্টেজ", "solution": ["ইনপুট ভোল্টেজ (L–N, সিঙ্গেল ফেজ 220 V) মাপুন; MCB আর CN1 টার্মিনাল ঢিলা কিনা দেখুন।", "দরজা চলার সময় FA07-এ বাস ভোল্টেজ দেখুন, ওঠানামা করছে কিনা।", "গতি কমানোর সময় বাড়ান: খোলা F309–F311, বন্ধ F409–F411। F606 (abnormal deceleration) খুব কম কিনা দেখুন।", "ভারী দরজায় সর্বোচ্চ গতি (F307, F407) একটু কমান; ম্যানুয়ালের নিয়ম ½·m·v² ≤ 10 J।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e02-2','NBSL-G220','E02.2',$j${"id": "g220-e02-2", "controller": "NBSL-G220", "code": "E02.2", "description": "Overvoltage at constant speed", "conditions": "", "solution": ["Measure the single-phase 220 V input (L, N) and check the MCB and terminals.", "Watch the bus voltage in FA07 while the door runs.", "Check whether heavy loads on the same supply cause voltage spikes."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [29]}, "revision": 1, "bn": {"description": "স্থির গতিতে ওভারভোল্টেজ", "solution": ["ইনপুট ভোল্টেজ (L–N, সিঙ্গেল ফেজ 220 V) মাপুন; MCB আর CN1 টার্মিনাল ঢিলা কিনা দেখুন।", "দরজা চলার সময় FA07-এ বাস ভোল্টেজ দেখুন, ওঠানামা করছে কিনা।", "একই লাইনে ভারী লোড চালু-বন্ধে ভোল্টেজ লাফাচ্ছে কিনা দেখুন।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e03-0','NBSL-G220','E03.0',$j${"id": "g220-e03-0", "controller": "NBSL-G220", "code": "E03.0", "description": "Undervoltage fault", "conditions": "", "solution": ["Measure the single-phase 220 V input (L, N) and check the MCB and terminals.", "Watch the bus voltage in FA07 while the door runs.", "Look for short power cuts or a weak supply; fix the supply."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [29]}, "revision": 1, "bn": {"description": "আন্ডারভোল্টেজ", "solution": ["ইনপুট ভোল্টেজ (L–N, সিঙ্গেল ফেজ 220 V) মাপুন; MCB আর CN1 টার্মিনাল ঢিলা কিনা দেখুন।", "দরজা চলার সময় FA07-এ বাস ভোল্টেজ দেখুন, ওঠানামা করছে কিনা।", "মুহূর্তের জন্য বিদ্যুৎ চলে যাচ্ছে বা ভোল্টেজ কম কিনা দেখুন; সাপ্লাই ঠিক করুন।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e04-0','NBSL-G220','E04.0',$j${"id": "g220-e04-0", "controller": "NBSL-G220", "code": "E04.0", "description": "Overcurrent during acceleration", "conditions": "", "solution": ["Pull the door by hand: it must move freely; clean the sill and guide rail and check the hanger rollers.", "Check the motor cables U, V, W (CN7) for a short or earth fault; disconnect the controller and test the insulation.", "Check motor data F101–F107 against the nameplate and the encoder pulses F211.", "Repeat the magnetic pole learning: F001 = 3, F005 = 3 (with load, recommended).", "Lengthen the acceleration times (F301, F304–F306 / F401, F404–F406); check the opening start torque F303 is not too high."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [29, 39]}, "revision": 1, "bn": {"description": "ত্বরণের সময় ওভারকারেন্ট", "solution": ["হাতে দরজা টেনে দেখুন সহজে চলে কিনা। সিল ও গাইড রেল পরিষ্কার করুন, হ্যাঙ্গার রোলার দেখুন।", "মোটরের তার U, V, W (CN7) শর্ট বা আর্থ হয়েছে কিনা দেখুন। কন্ট্রোলার খুলে রেখে মোটর ও তারের ইনসুলেশন মাপুন।", "মোটরের নেমপ্লেট অনুযায়ী F101–F107 আর এনকোডার পালস F211 ঠিক আছে কিনা দেখুন।", "ম্যাগনেটিক পোল পজিশন লার্নিং আবার করুন: F001 = 3, তারপর F005 = 3 (লোডসহ, সুপারিশকৃত)। শেষে F001 আগের মানে ফেরত দিন।", "ত্বরণের সময় বাড়ান (F301, F304–F306 / F401, F404–F406)। খোলার শুরুর টর্ক F303 বেশি কিনা দেখুন।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e04-1','NBSL-G220','E04.1',$j${"id": "g220-e04-1", "controller": "NBSL-G220", "code": "E04.1", "description": "Overcurrent during deceleration", "conditions": "", "solution": ["Pull the door by hand: it must move freely; clean the sill and guide rail and check the hanger rollers.", "Check the motor cables U, V, W (CN7) for a short or earth fault; disconnect the controller and test the insulation.", "Repeat the magnetic pole learning: F001 = 3, F005 = 3 (with load, recommended).", "Lengthen the deceleration times (F309–F311 / F409–F411)."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [29, 40]}, "revision": 1, "bn": {"description": "গতি কমানোর সময় ওভারকারেন্ট", "solution": ["হাতে দরজা টেনে দেখুন সহজে চলে কিনা। সিল ও গাইড রেল পরিষ্কার করুন, হ্যাঙ্গার রোলার দেখুন।", "মোটরের তার U, V, W (CN7) শর্ট বা আর্থ হয়েছে কিনা দেখুন। কন্ট্রোলার খুলে রেখে মোটর ও তারের ইনসুলেশন মাপুন।", "ম্যাগনেটিক পোল পজিশন লার্নিং আবার করুন: F001 = 3, তারপর F005 = 3 (লোডসহ, সুপারিশকৃত)। শেষে F001 আগের মানে ফেরত দিন।", "গতি কমানোর সময় বাড়ান (F309–F311 / F409–F411)।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e04-2','NBSL-G220','E04.2',$j${"id": "g220-e04-2", "controller": "NBSL-G220", "code": "E04.2", "description": "Overcurrent at constant speed", "conditions": "", "solution": ["Pull the door by hand: it must move freely; clean the sill and guide rail and check the hanger rollers.", "Check the motor cables U, V, W (CN7) for a short or earth fault; disconnect the controller and test the insulation.", "Check the encoder wiring at CN4 (+24V, GND, PG-A, PG-B, PG-Z) and the shield.", "Repeat the magnetic pole learning: F001 = 3, F005 = 3 (with load, recommended)."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [29]}, "revision": 1, "bn": {"description": "স্থির গতিতে ওভারকারেন্ট", "solution": ["হাতে দরজা টেনে দেখুন সহজে চলে কিনা। সিল ও গাইড রেল পরিষ্কার করুন, হ্যাঙ্গার রোলার দেখুন।", "মোটরের তার U, V, W (CN7) শর্ট বা আর্থ হয়েছে কিনা দেখুন। কন্ট্রোলার খুলে রেখে মোটর ও তারের ইনসুলেশন মাপুন।", "এনকোডারের তার CN4-এ (+24V, GND, PG-A, PG-B, PG-Z) ঠিকমতো লাগানো কিনা আর শিল্ড ঠিক আছে কিনা দেখুন।", "ম্যাগনেটিক পোল পজিশন লার্নিং আবার করুন: F001 = 3, তারপর F005 = 3 (লোডসহ, সুপারিশকৃত)। শেষে F001 আগের মানে ফেরত দিন।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e05-0','NBSL-G220','E05.0',$j${"id": "g220-e05-0", "controller": "NBSL-G220", "code": "E05.0", "description": "Motor overheating fault", "conditions": "", "solution": ["Compare the motor temperature FA12 with the limit F114 (default 100 °C).", "Pull the door by hand: it must move freely; clean the sill and guide rail and check the hanger rollers.", "Lower the holding torques F317 and F417 and their times F322 and F420 (999.9 s means held all the time).", "Check the motor temperature sensor wire (TMPD at CN4) and any input set to function 15."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [22, 29, 49]}, "revision": 1, "bn": {"description": "মোটর অতিরিক্ত গরম", "solution": ["মোটরের তাপমাত্রা FA12 দেখুন, সীমা F114 (ডিফল্ট 100 °C) ছুঁয়েছে কিনা।", "হাতে দরজা টেনে দেখুন সহজে চলে কিনা। সিল ও গাইড রেল পরিষ্কার করুন, হ্যাঙ্গার রোলার দেখুন।", "দরজা খোলা ও বন্ধ অবস্থায় ধরে রাখার টর্ক F317, F417 আর সময় F322, F420 কমান (999.9 s মানে সারাক্ষণ টর্ক থাকে)।", "মোটরের তাপমাত্রা সেন্সরের তার (CN4-এর TMPD) আর ইনপুট ফাংশন 15 সেট করা থাকলে সেটা দেখুন।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e06-0','NBSL-G220','E06.0',$j${"id": "g220-e06-0", "controller": "NBSL-G220", "code": "E06.0", "description": "Module overheat fault", "conditions": "", "solution": ["Keep the ambient temperature within −10 to 45 °C with room for air; remove dust.", "Lower the holding torques F317 and F417 if they are high for a long time.", "Pull the door by hand: it must move freely; clean the sill and guide rail and check the hanger rollers."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [6, 29]}, "revision": 1, "bn": {"description": "মডিউল অতিরিক্ত গরম", "solution": ["কন্ট্রোলারের আশপাশের তাপমাত্রা −10 থেকে 45 °C রাখুন, বাতাস চলাচলের জায়গা রাখুন, ধুলা পরিষ্কার করুন।", "ধরে রাখার টর্ক F317, F417 বেশি সময় ধরে বেশি থাকলে কমান।", "হাতে দরজা টেনে দেখুন সহজে চলে কিনা। সিল ও গাইড রেল পরিষ্কার করুন, হ্যাঙ্গার রোলার দেখুন।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e07-0','NBSL-G220','E07.0',$j${"id": "g220-e07-0", "controller": "NBSL-G220", "code": "E07.0", "description": "Motor overload fault", "conditions": "", "solution": ["Pull the door by hand: it must move freely; clean the sill and guide rail and check the hanger rollers.", "Check the motor rated current F103 matches the nameplate.", "Lower the holding torques F317 and F417."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [21, 29]}, "revision": 1, "bn": {"description": "মোটর ওভারলোড", "solution": ["হাতে দরজা টেনে দেখুন সহজে চলে কিনা। সিল ও গাইড রেল পরিষ্কার করুন, হ্যাঙ্গার রোলার দেখুন।", "মোটরের রেটেড কারেন্ট F103 নেমপ্লেটের সাথে মেলে কিনা দেখুন।", "ধরে রাখার টর্ক F317, F417 কমান।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e08-0','NBSL-G220','E08.0',$j${"id": "g220-e08-0", "controller": "NBSL-G220", "code": "E08.0", "description": "Reserved", "conditions": "", "solution": ["The manual marks E08.0 as reserved. Note the values in F916–F921 and contact the supplier through R&I."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [30, 48]}, "revision": 1, "bn": {"description": "সংরক্ষিত কোড", "solution": ["ম্যানুয়ালে E08.0 সংরক্ষিত (ব্যবহার হয় না)। দেখালে F916–F921-এর মান লিখে R&I-কে জানান।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e09-0','NBSL-G220','E09.0',$j${"id": "g220-e09-0", "controller": "NBSL-G220", "code": "E09.0", "description": "Motor overspeed fault", "conditions": "", "solution": ["Open FA16 and pull the door slowly towards open: it must show OPEN; if it shows CLOSE, change F212 (0↔1).", "Check the encoder pulses per revolution F211.", "Repeat the magnetic pole learning: F001 = 3, F005 = 3 (with load, recommended).", "Put the speed loop settings F200–F203 back to the defaults if they were changed."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [30, 13]}, "revision": 1, "bn": {"description": "মোটর ওভারস্পিড", "solution": ["FA16 খুলে দরজা হাতে ধীরে খোলার দিকে টানুন: OPEN দেখাতে হবে। CLOSE দেখালে F212 বদলান (0 থাকলে 1, 1 থাকলে 0)।", "এনকোডারের পালস প্রতি ঘূর্ণন F211 ঠিক আছে কিনা দেখুন।", "ম্যাগনেটিক পোল পজিশন লার্নিং আবার করুন: F001 = 3, তারপর F005 = 3 (লোডসহ, সুপারিশকৃত)। শেষে F001 আগের মানে ফেরত দিন।", "স্পিড লুপ সেটিং F200–F203 বদলানো থাকলে ডিফল্টে ফিরিয়ে দিন।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e10-0','NBSL-G220','E10.0',$j${"id": "g220-e10-0", "controller": "NBSL-G220", "code": "E10.0", "description": "Excessive speed deviation fault", "conditions": "", "solution": ["Pull the door by hand: it must move freely; clean the sill and guide rail and check the hanger rollers.", "Lengthen the acceleration and deceleration times.", "Open FA16 and pull the door slowly towards open: it must show OPEN; if it shows CLOSE, change F212 (0↔1).", "Repeat the magnetic pole learning: F001 = 3, F005 = 3 (with load, recommended)."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [30]}, "revision": 1, "bn": {"description": "স্পিডের অতিরিক্ত বিচ্যুতি", "solution": ["হাতে দরজা টেনে দেখুন সহজে চলে কিনা। সিল ও গাইড রেল পরিষ্কার করুন, হ্যাঙ্গার রোলার দেখুন।", "ত্বরণ ও গতি কমানোর সময় বাড়ান।", "FA16 খুলে দরজা হাতে ধীরে খোলার দিকে টানুন: OPEN দেখাতে হবে। CLOSE দেখালে F212 বদলান (0 থাকলে 1, 1 থাকলে 0)।", "ম্যাগনেটিক পোল পজিশন লার্নিং আবার করুন: F001 = 3, তারপর F005 = 3 (লোডসহ, সুপারিশকৃত)। শেষে F001 আগের মানে ফেরত দিন।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e11-0','NBSL-G220','E11.0',$j${"id": "g220-e11-0", "controller": "NBSL-G220", "code": "E11.0", "description": "Parameter memory failure", "conditions": "", "solution": ["Switch off, wait 5 minutes and switch on again.", "If it stays, note the settings, restore factory values (F613 = 169), enter the motor data again and repeat the pole and door width learning.", "If it comes back, contact the supplier (NBSL) through R&I."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [31, 30]}, "revision": 1, "bn": {"description": "প্যারামিটার মেমরি ফল্ট", "solution": ["বন্ধ করে ৫ মিনিট পর আবার চালু করুন।", "থেকে গেলে আগে সেটিংগুলো লিখে রাখুন, তারপর F613 = 169 দিয়ে ফ্যাক্টরি মান ফেরত আনুন, মোটরের মান আবার দিন, পোল লার্নিং আর ডোর উইডথ লার্নিং আবার করুন।", "আবার এলে R&I-কে জানান; সরবরাহকারীর (NBSL) সাথে যোগাযোগ করতে হবে।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e12-0','NBSL-G220','E12.0',$j${"id": "g220-e12-0", "controller": "NBSL-G220", "code": "E12.0", "description": "Current sampling fault", "conditions": "", "solution": ["Switch off, wait 5 minutes and switch on again.", "Check the motor cables U, V, W (CN7) for a short or earth fault; disconnect the controller and test the insulation.", "If it stays, the control board is faulty: contact the supplier through R&I."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [30]}, "revision": 1, "bn": {"description": "কারেন্ট স্যাম্পলিং ফল্ট", "solution": ["বন্ধ করে ৫ মিনিট পর আবার চালু করুন।", "মোটরের তার U, V, W (CN7) শর্ট বা আর্থ হয়েছে কিনা দেখুন। কন্ট্রোলার খুলে রেখে মোটর ও তারের ইনসুলেশন মাপুন।", "থেকে গেলে কন্ট্রোল বোর্ডের সমস্যা; R&I-কে জানান।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e13-0','NBSL-G220','E13.0',$j${"id": "g220-e13-0", "controller": "NBSL-G220", "code": "E13.0", "description": "Blocked door opening protection", "conditions": "", "solution": ["Pull the door by hand: it must move freely; clean the sill and guide rail and check the hanger rollers.", "Check the door knife picks up the landing door rollers and the landing door lock releases.", "Check the blocking torque F318 (default 130 %) and time F319 (4 s)."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [48, 41]}, "revision": 1, "bn": {"description": "দরজা খোলায় বাধা", "solution": ["হাতে দরজা টেনে দেখুন সহজে চলে কিনা। সিল ও গাইড রেল পরিষ্কার করুন, হ্যাঙ্গার রোলার দেখুন।", "গাড়ির দরজার ডোর নাইফ ল্যান্ডিং দরজার রোলার ঠিকমতো ধরছে কিনা আর ল্যান্ডিং দরজার লক খুলছে কিনা দেখুন।", "খোলার বাধার টর্ক F318 (ডিফল্ট 130%) আর সময় F319 (4 s) ঠিক আছে কিনা দেখুন।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e14-0','NBSL-G220','E14.0',$j${"id": "g220-e14-0", "controller": "NBSL-G220", "code": "E14.0", "description": "Closed door protection (blocked closing)", "conditions": "", "solution": ["Pull the door by hand: it must move freely; clean the sill and guide rail and check the hanger rollers.", "Check the light curtain and safety edge inputs are not stuck active (F7 functions 05, 12, 10, 11).", "Check the closing blocking torque F418 and time F419, and the 150 N settings F427–F429."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [48, 43, 44]}, "revision": 1, "bn": {"description": "দরজা বন্ধে বাধা", "solution": ["হাতে দরজা টেনে দেখুন সহজে চলে কিনা। সিল ও গাইড রেল পরিষ্কার করুন, হ্যাঙ্গার রোলার দেখুন।", "লাইট কার্টেন আর সেফটি এজ সিগন্যাল আটকে আছে কিনা দেখুন (F7-এ ফাংশন 05, 12, 10, 11)।", "বন্ধের বাধার টর্ক F418, সময় F419, আর 150 N সেটিং F427–F429 দেখুন।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e15-0','NBSL-G220','E15.0',$j${"id": "g220-e15-0", "controller": "NBSL-G220", "code": "E15.0", "description": "Door-in-place switch failure", "conditions": "", "solution": ["Check the limit switch wiring and its F7 setting (03/04 normally closed, 07/08 normally open; IN6 = 8 by default). If no switch is fitted, set that input to 0.", "Watch FA26 (OPL) and FA27 (CLL) while the door reaches open and closed.", "If the switch was moved, repeat the door width learning."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [48, 14, 46, 50]}, "revision": 1, "bn": {"description": "দরজার লিমিট সুইচ ফল্ট", "solution": ["লিমিট সুইচের তার আর F7-এ তার সেটিং দেখুন (03/04 NC, 07/08 NO; ডিফল্টে IN6 = 8)। সুইচ না থাকলে সেই ইনপুট 0 করুন।", "দরজা পুরো খোলা ও বন্ধ হওয়ার সময় FA26-এ OPL আর FA27-এ CLL আসে কিনা দেখুন।", "সুইচ সরানো হলে ডোর উইডথ লার্নিং আবার করুন।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e16-0','NBSL-G220','E16.0',$j${"id": "g220-e16-0", "controller": "NBSL-G220", "code": "E16.0", "description": "Door width learning failure", "conditions": "", "solution": ["Pull the door by hand: it must move freely; clean the sill and guide rail and check the hanger rollers.", "Open FA16 and pull the door slowly towards open: it must show OPEN; if it shows CLOSE, change F212 (0↔1).", "Check the learning torque F602 (default 120 %) and speed F600, and the limit input setting in F7.", "Repeat the learning: F001 = 4, then F003 = 1 and ENTER. Afterwards set F001 back to 0 (terminal control)."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [14, 33, 45]}, "revision": 1, "bn": {"description": "ডোর উইডথ লার্নিং ফল্ট", "solution": ["হাতে দরজা টেনে দেখুন সহজে চলে কিনা। সিল ও গাইড রেল পরিষ্কার করুন, হ্যাঙ্গার রোলার দেখুন।", "FA16 খুলে দরজা হাতে ধীরে খোলার দিকে টানুন: OPEN দেখাতে হবে। CLOSE দেখালে F212 বদলান (0 থাকলে 1, 1 থাকলে 0)।", "লার্নিংয়ের টর্ক F602 (ডিফল্ট 120%), গতি F600 আর F7-এ লিমিট ইনপুট সেটিং দেখুন।", "লার্নিং আবার করুন: F001 = 4, তারপর F003 = 1 দিয়ে ENTER। শেষে F001 = 0 (টার্মিনাল কন্ট্রোল) করুন।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e17-0','NBSL-G220','E17.0',$j${"id": "g220-e17-0", "controller": "NBSL-G220", "code": "E17.0", "description": "Output phase failure", "conditions": "", "solution": ["Tighten the motor cables U, V, W at CN7 and at the motor.", "Measure the three motor winding resistances; they must be equal."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [30]}, "revision": 1, "bn": {"description": "আউটপুট ফেজ ফল্ট", "solution": ["মোটরের তার U, V, W (CN7 আর মোটরের দিকে) শক্ত করে লাগান।", "মোটরের তিন ফেজের রেজিস্ট্যান্স মাপুন; তিনটা সমান হতে হবে।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e18-0','NBSL-G220','E18.0',$j${"id": "g220-e18-0", "controller": "NBSL-G220", "code": "E18.0", "description": "Encoder failure", "conditions": "", "solution": ["Check the encoder wiring at CN4 (+24V, GND, PG-A, PG-B, PG-Z) and the shield.", "Check the encoder pulses F211; pull the door by hand and see FA08 count up and down.", "Open FA16 and pull the door slowly towards open: it must show OPEN; if it shows CLOSE, change F212 (0↔1)."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [30, 13, 49]}, "revision": 1, "bn": {"description": "এনকোডার ফল্ট", "solution": ["এনকোডারের তার CN4-এ (+24V, GND, PG-A, PG-B, PG-Z) ঠিকমতো লাগানো কিনা আর শিল্ড ঠিক আছে কিনা দেখুন।", "এনকোডার পালস F211 দেখুন। হাতে দরজা টানলে FA08-এর সংখ্যা বাড়ে-কমে কিনা দেখুন।", "FA16 খুলে দরজা হাতে ধীরে খোলার দিকে টানুন: OPEN দেখাতে হবে। CLOSE দেখালে F212 বদলান (0 থাকলে 1, 1 থাকলে 0)।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e19-0','NBSL-G220','E19.0',$j${"id": "g220-e19-0", "controller": "NBSL-G220", "code": "E19.0", "description": "Static pole position learning fault", "conditions": "", "solution": ["Check motor data F101–F107 against the nameplate and the encoder pulses F211.", "Check the motor cables U, V, W and their order (F001 = 3, F005 = 1: the motor must turn towards open).", "Check the encoder wiring at CN4 (+24V, GND, PG-A, PG-B, PG-Z) and the shield.", "Repeat the magnetic pole learning: F001 = 3, F005 = 3 (with load, recommended)."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [13, 34]}, "revision": 1, "bn": {"description": "স্থির অবস্থায় পোল লার্নিং ফল্ট", "solution": ["মোটরের নেমপ্লেট অনুযায়ী F101–F107 আর এনকোডার পালস F211 ঠিক আছে কিনা দেখুন।", "মোটরের তার আর ক্রম দেখুন: F001 = 3, F005 = 1 দিলে মোটর খোলার দিকে ঘুরতে হবে; না ঘুরলে যেকোনো দুটো ফেজ বদলান।", "এনকোডারের তার CN4-এ (+24V, GND, PG-A, PG-B, PG-Z) ঠিকমতো লাগানো কিনা আর শিল্ড ঠিক আছে কিনা দেখুন।", "ম্যাগনেটিক পোল পজিশন লার্নিং আবার করুন: F001 = 3, তারপর F005 = 3 (লোডসহ, সুপারিশকৃত)। শেষে F001 আগের মানে ফেরত দিন।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e19-1','NBSL-G220','E19.1',$j${"id": "g220-e19-1", "controller": "NBSL-G220", "code": "E19.1", "description": "Rotating pole position learning fault", "conditions": "", "solution": ["For no-load learning (F005 = 2) lift the door knife arm so it does not push the car door.", "Check the encoder Z signal: FA09 must count up as the motor turns.", "Check the encoder wiring at CN4 (+24V, GND, PG-A, PG-B, PG-Z) and the shield.", "Repeat the learning; with software 1.40 (FA31) only F005 = 2 is supported."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [14, 34, 49]}, "revision": 1, "bn": {"description": "ঘূর্ণন অবস্থায় পোল লার্নিং ফল্ট", "solution": ["লোড ছাড়া লার্নিংয়ে (F005 = 2) ডোর নাইফের আর্ম তুলে রাখুন যাতে গাড়ির দরজায় চাপ না পড়ে।", "এনকোডারের Z সিগন্যাল দেখুন: মোটর ঘুরলে FA09 বাড়তে হবে।", "এনকোডারের তার CN4-এ (+24V, GND, PG-A, PG-B, PG-Z) ঠিকমতো লাগানো কিনা আর শিল্ড ঠিক আছে কিনা দেখুন।", "লার্নিং আবার করুন। সফটওয়্যার 1.40 (FA31) হলে শুধু F005 = 2 চলে।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e20-0','NBSL-G220','E20.0',$j${"id": "g220-e20-0", "controller": "NBSL-G220", "code": "E20.0", "description": "Motor parameter learning failure", "conditions": "", "solution": ["Check motor data F101–F107 against the nameplate and the encoder pulses F211.", "Check the motor cables U, V, W (CN7) for a short or earth fault; disconnect the controller and test the insulation.", "Repeat the learning; if it fails again, contact the supplier through R&I."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [30]}, "revision": 1, "bn": {"description": "মোটর প্যারামিটার লার্নিং ফল্ট", "solution": ["মোটরের নেমপ্লেট অনুযায়ী F101–F107 আর এনকোডার পালস F211 ঠিক আছে কিনা দেখুন।", "মোটরের তার U, V, W (CN7) শর্ট বা আর্থ হয়েছে কিনা দেখুন। কন্ট্রোলার খুলে রেখে মোটর ও তারের ইনসুলেশন মাপুন।", "লার্নিং আবার করুন; আবার ব্যর্থ হলে R&I-কে জানান।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;
insert into public.wlf_troubleshooting(id,controller,option_key,content,revision) values('g220-e21-0','NBSL-G220','E21.0',$j${"id": "g220-e21-0", "controller": "NBSL-G220", "code": "E21.0", "description": "485 communication failure", "conditions": "", "solution": ["Only when 485 is in use (F007 = 1). If not used, set F007 = 0 and F001 = 0.", "Check CN5 wiring (MOD+, MOD−, GND) with a shielded twisted pair, shield grounded.", "Check the baud rate F010/F011 and front/rear door F008 match the car top board; switch off and on after a change.", "FA30 must keep counting up while communication works."], "subcodes": [], "source": {"manual": "NSFC01-G220 Door Controller Manual for Permanent Magnet Motor", "version": "V1.2 (Oct 2021)", "file": "NSFC01-G220.pdf", "pages": [15, 34, 35, 51]}, "revision": 1, "bn": {"description": "485 কমিউনিকেশন ফল্ট", "solution": ["শুধু 485 ব্যবহার করলে (F007 = 1) প্রযোজ্য। ব্যবহার না করলে F007 = 0 আর F001 = 0 দিন।", "CN5-এর তার (MOD+, MOD−, GND) শিল্ডেড টুইস্টেড পেয়ার দিয়ে, শিল্ড আর্থ করা কিনা দেখুন।", "বড রেট F010/F011 আর সামনের/পেছনের দরজা F008 কার-টপ বোর্ডের সাথে মেলে কিনা দেখুন; বদলের পর বন্ধ করে আবার চালু করুন।", "কমিউনিকেশন চললে FA30 বাড়তে থাকবে; না বাড়লে সংযোগ নেই।"]}, "kind": "error", "fields": [], "category": "", "sourceNote": "The manual lists the fault names only (F9 group, pages 29–30 and 47–48) and has no troubleshooting table. These checks were prepared from its commissioning and parameter chapters; R&I should confirm them."}$j$::jsonb,1) on conflict (id) do nothing;

-- ---------------------------------------------------------------- 5. version on the report status (System status card)
do $r$ begin
  if to_regprocedure('public.wlf_report_admin_before_v320(text,uuid,jsonb)') is null then
    alter function public.wlf_report_admin(text,uuid,jsonb) rename to wlf_report_admin_before_v320;
  end if;
end $r$;
create or replace function public.wlf_report_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare out jsonb;
begin
  out := public.wlf_report_admin_before_v320(action,actor,payload);
  if action='status' and jsonb_typeof(out)='object' then out := out||jsonb_build_object('build','3.2.0'); end if;
  return out;
end
$$;
alter function public.wlf_report_admin(text,uuid,jsonb) set jit = 'off';
revoke all on function public.wlf_report_admin_before_v320(text,uuid,jsonb) from public, anon, authenticated, service_role;
revoke all on function public.wlf_report_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_report_admin(text,uuid,jsonb) to service_role;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v320(text,jsonb)') is not null as v320_ready,
       (select count(*) from public.wlf_troubleshooting where controller='NICE900' and not deleted) as nice900_errors,
       (select count(*) from public.wlf_troubleshooting where controller='NBSL-G220' and not deleted) as g220_errors;


-- ==================== UPDATE_V330.sql ====================

-- =====================================================================
-- WLF Electrical Solution v3.3.0
--   Technical Support: for a Non-warranty request (After Sales, Factory Maintenance ...) R&I can keep
--   Hardware Issue = Yes without a Damage Demand (the app asks "Raise a Damage Demand?" first).
--   Warranty requests and requests with no warranty answer are unchanged: Yes still needs the demand.
--   QMS: optional "rear side too" ticks for LOP, COP display and Transom display (same model as the front),
--   saved with the lift record and shown on the record and its PDF. They are not in the QR code.
--   Re-runnable.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v320(text,jsonb)') is null then
    raise exception 'apply UPDATE_V310.sql, UPDATE_V311.sql and UPDATE_V320.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. Hardware Issue Yes without a demand (Non-warranty only)
create or replace function wlf_private.save_support_review(request_id uuid, review jsonb)
returns void language plpgsql set search_path='' as $$
declare
  team text;
  vals jsonb;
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
  select r.category, r.values into team, vals from public.wlf_requests r where r.id=request_id;
  select exists(select 1 from wlf_private.damage_demands d where d.request_id=save_support_review.request_id) into has_demand;
  if has_demand and issue is distinct from true then
    raise exception 'Hardware Issue is Yes because a demand already exists.';
  end if;
  if not has_demand and issue and wlf_private.damage_team(team)
     and wlf_private.damage_warranty(vals) is distinct from 'Non-warranty' then
    raise exception 'Submit the Damage Demand before saving Hardware Issue as Yes.';
  end if;
  update public.wlf_requests set duration_minutes=duration,hardware_issue=issue where id=request_id;
end
$$;
revoke all on function wlf_private.save_support_review(uuid,jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------- 2. QMS rear-side acknowledgement
alter table wlf_private.qms_lift_extra add column if not exists rear jsonb not null default '{}'::jsonb;

create or replace function wlf_private.qms_rear_clean(v jsonb) returns jsonb
language sql immutable set search_path='' as $$
  select coalesce((select jsonb_object_agg(k,true) from unnest(array['lop','cop','transom']) k
                    where jsonb_typeof(v)='object' and v->k='true'::jsonb),'{}'::jsonb)
$$;

do $r$ begin
  if to_regprocedure('wlf_private.qms_lift_view_before_v330(wlf_private.qms_lifts,boolean)') is null then
    alter function wlf_private.qms_lift_view(wlf_private.qms_lifts,boolean) rename to qms_lift_view_before_v330;
  end if;
end $r$;
create or replace function wlf_private.qms_lift_view(r wlf_private.qms_lifts, detailed boolean) returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.qms_lift_view_before_v330(r,detailed)
      || jsonb_build_object('rear',coalesce((select e.rear from wlf_private.qms_lift_extra e where e.lift_id=r.id),'{}'::jsonb))
$$;

-- ---------------------------------------------------------------- 3. RPC
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v330(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v330;
  end if;
end $r$;
create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  rear jsonb;
  result jsonb;
begin
  if a='saveQmsLift' and jsonb_typeof(p->'extra')='object' then
    rear := wlf_private.qms_rear_clean(p->'extra'->'rear');
  end if;
  result := wlf_private.rpc_before_v330(a,args);
  if rear is not null and jsonb_typeof(result)='object' and result ? 'id' then
    insert into wlf_private.qms_lift_extra(lift_id,rear) values((result->>'id')::uuid,rear)
      on conflict (lift_id) do update set rear=excluded.rear;
    result := result||jsonb_build_object('rear',rear);
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('build','3.3.0');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.rpc_before_v330(text,jsonb), wlf_private.qms_lift_view_before_v330(wlf_private.qms_lifts,boolean),
  wlf_private.qms_lift_view(wlf_private.qms_lifts,boolean), wlf_private.qms_rear_clean(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

-- ---------------------------------------------------------------- 4. version on the report status (System status card)
do $r$ begin
  if to_regprocedure('public.wlf_report_admin_before_v330(text,uuid,jsonb)') is null then
    alter function public.wlf_report_admin(text,uuid,jsonb) rename to wlf_report_admin_before_v330;
  end if;
end $r$;
create or replace function public.wlf_report_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare out jsonb;
begin
  out := public.wlf_report_admin_before_v330(action,actor,payload);
  if action='status' and jsonb_typeof(out)='object' then out := out||jsonb_build_object('build','3.3.0'); end if;
  return out;
end
$$;
alter function public.wlf_report_admin(text,uuid,jsonb) set jit = 'off';
revoke all on function public.wlf_report_admin_before_v330(text,uuid,jsonb) from public, anon, authenticated, service_role;
revoke all on function public.wlf_report_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_report_admin(text,uuid,jsonb) to service_role;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v330(text,jsonb)') is not null as v330_ready,
       exists(select 1 from information_schema.columns where table_schema='wlf_private' and table_name='qms_lift_extra' and column_name='rear') as qms_rear_ready;


-- ==================== UPDATE_V340.sql ====================

-- =====================================================================
-- WLF Electrical Solution v3.4.0
--   Login page lists every module; User Management gets users by section and a quick access panel
--   (remove / add access, saved through the same server check as before). Old instruction files leave GitHub.
--   This SQL only records the new version number (System status shows 3.4.0). No table changes.
--   Re-runnable.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v330(text,jsonb)') is null then
    raise exception 'apply UPDATE_V330.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. RPC (build number)
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v340(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v340;
  end if;
end $r$;
create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  result jsonb;
begin
  result := wlf_private.rpc_before_v340(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('build','3.4.0');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.rpc_before_v340(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

-- ---------------------------------------------------------------- 2. version on the report status (System status card)
do $r$ begin
  if to_regprocedure('public.wlf_report_admin_before_v340(text,uuid,jsonb)') is null then
    alter function public.wlf_report_admin(text,uuid,jsonb) rename to wlf_report_admin_before_v340;
  end if;
end $r$;
create or replace function public.wlf_report_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare out jsonb;
begin
  out := public.wlf_report_admin_before_v340(action,actor,payload);
  if action='status' and jsonb_typeof(out)='object' then out := out||jsonb_build_object('build','3.4.0'); end if;
  return out;
end
$$;
alter function public.wlf_report_admin(text,uuid,jsonb) set jit = 'off';
revoke all on function public.wlf_report_admin_before_v340(text,uuid,jsonb) from public, anon, authenticated, service_role;
revoke all on function public.wlf_report_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_report_admin(text,uuid,jsonb) to service_role;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v340(text,jsonb)') is not null as v340_ready;


select to_regprocedure('wlf_private.rpc_before_v340(text,jsonb)') is not null as fresh_install_complete;
