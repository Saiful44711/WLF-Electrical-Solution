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
