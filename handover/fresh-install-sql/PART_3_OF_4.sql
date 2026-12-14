-- WLF Electrical Solution v3.4.0 - fresh install, part 3 of 4.
-- Only for a NEW, EMPTY Supabase project. Paste the whole file in SQL Editor > New query > Run.
-- Run part 1, then 2, then 3, then 4, in that order, each once.


-- ==================== UPDATE_V256.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.5.6
--  * My Profile: "My Activity" removed (server function dropped).
--  * Usage Dashboard: shows the last 7 days (older rows stay until the
--    Super Admin deletes them). Super Admin can delete the activity log for
--    any From-To date range. New permission "Usage Dashboard": only the
--    Super Admin sees it until people are ticked (Admin / R&I no longer
--    see it automatically). Technical Support removed from it.
--  * Component change log: every add / edit / delete of Components Data is
--    recorded (who, when, old and new value). Shown in the Usage Dashboard
--    to people with the "Component change log" tick.
--  * Dashboard: Technical Support and Damage Demand list every team, also
--    teams with no request in the chosen period.
-- Run in Supabase > SQL Editor after v2.5.5 (UPDATE_V255.sql). Safe to run
-- twice. Back up first. If an RLS warning appears, choose "Run without RLS".
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v255(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V255.sql (v2.5.5) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- permissions
do $c$ begin
  if to_regprocedure('wlf_private.catalog_before_v256()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v256;
  end if;
end $c$;
create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce((select jsonb_agg(case x->>'key'
      when 'supplier:claim' then x||'{"label":"Mark \"Claim Sent to Supplier\" on a Damage Demand"}'::jsonb
      when 'supplier:confirm' then x||'{"label":"Mark \"Supplier Accepted Claim\" (and the claim reference)"}'::jsonb
      else x end order by o)
    from jsonb_array_elements(wlf_private.catalog_before_v256()) with ordinality t(x,o)),'[]'::jsonb)
  || jsonb_build_array(
    jsonb_build_object('key','usage:dashboard','label','Usage Dashboard (usage of every user and the activity log)','group','Usage Dashboard'),
    jsonb_build_object('key','components:log','label','Component change log (who added, edited or deleted components)','group','Usage Dashboard'))
$$;

create or replace function wlf_private.usage_allowed_v256(u public.wlf_profiles) returns boolean
language sql stable set search_path='' as $$
  select u.status='Approved' and (u.role='Super Admin' or 'usage:dashboard'=any(u.permissions))
$$;
create or replace function wlf_private.component_log_allowed_v256(u public.wlf_profiles) returns boolean
language sql stable set search_path='' as $$
  select u.status='Approved' and (u.role='Super Admin' or ('usage:dashboard'=any(u.permissions) and 'components:log'=any(u.permissions)))
$$;

-- ---------------------------------------------------------------- My Activity removed
drop function if exists wlf_private.my_activity(jsonb, public.wlf_profiles);

-- ---------------------------------------------------------------- usage statistics: last 7 days
create or replace function wlf_private.usage_stats()returns jsonb language plpgsql stable security definer set search_path=''as $$
declare u public.wlf_profiles;topics text[];out jsonb;base text[]=array['Login','Component Selection','Travel Time Calculation','Power Calculation','Speed & Slip Calculation','Motor Power Justification','Energy Bill Calculation','Solar Sizing Calculation'];begin
 u=wlf_private.me();if not wlf_private.usage_allowed_v256(u) then raise exception 'Permission denied: Usage Dashboard access required';end if;
 topics=base||coalesce((select array_agg(action order by action)from(select distinct action from public.wlf_usage where at>=now()-interval '7 days' and(true or  actor=u.id)and not(action=any(base)))x),'{}'::text[]);
 with grouped as materialized(select actor,action,count(*)n,max(at)last_at from public.wlf_usage where at>=now()-interval '7 days' and(true or  actor=u.id) group by actor,action),
 people as(select p.id,p.email,p.name,p.role from public.wlf_profiles p where(true or  p.id=u.id)and(p.status='Approved'or exists(select 1 from grouped g where g.actor=p.id))),
 rows as(select p.email,p.name,p.role,coalesce((select sum(g.n)from grouped g where g.actor=p.id),0)total,
 coalesce((select max(g.last_at)::text from grouped g where g.actor=p.id),'-')last_active,
 (select jsonb_agg(coalesce(g.n,0)order by t.ord)from unnest(topics)with ordinality t(action,ord)left join grouped g on g.action=t.action and g.actor=p.id)counts from people p)
 select jsonb_build_object('topics',topics,'rows',coalesce((select jsonb_agg(jsonb_build_object('email',email,'name',name,'role',role,'total',total,'lastActive',last_active,'counts',counts)order by total desc)from rows),'[]'),'totals',(select jsonb_agg(n order by ord)from(select t.ord,coalesce(sum(g.n),0)n from unnest(topics)with ordinality t(action,ord)left join grouped g on g.action=t.action group by t.ord)x),'totalEvents',coalesce((select sum(n)from grouped),0))into out;return out;
end$$;

-- ---------------------------------------------------------------- usage log: 7 days, From-To delete
create or replace function wlf_private.usage_log_api(a text, p jsonb, u public.wlf_profiles) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  cutoff timestamptz := now()-interval '7 days';
  member uuid;
  off integer := greatest(0,coalesce(nullif(p->>'offset','')::integer,0));
  before_at timestamptz;
  pr record;
  n bigint;
begin
  if not wlf_private.usage_allowed_v256(u) then raise exception 'Permission denied: Usage Dashboard access required'; end if;
  if a='getUsageLog' then
    member := nullif(p->>'member','')::uuid;
    return jsonb_build_object(
      'since',cutoff,'days',7,
      'total',(select count(*) from public.wlf_usage l where l.at>=cutoff and (member is null or l.actor=member)),
      'rows',coalesce((select jsonb_agg(jsonb_build_object('id',l.id,'at',l.at,'who',coalesce(wlf_private.person_label(l.actor),''),
          'action',l.action,'details',coalesce(l.details,'')) order by l.at desc, l.id desc)
        from (select * from public.wlf_usage l where l.at>=cutoff and (member is null or l.actor=member)
              order by l.at desc, l.id desc limit 200 offset off) l),'[]'::jsonb),
      'people',coalesce((select jsonb_agg(jsonb_build_object('id',x.actor,'name',x.name) order by x.name)
          from (select distinct l.actor, wlf_private.person_label(l.actor) name from public.wlf_usage l where l.at>=cutoff) x),'[]'::jsonb),
      'old',case when u.role='Super Admin' then (select jsonb_build_object('count',count(*),'oldest',min(l.at))
          from public.wlf_usage l where l.at<cutoff) end,
      'all',case when u.role='Super Admin' then (select jsonb_build_object('count',count(*),'oldest',min(l.at),'newest',max(l.at))
          from public.wlf_usage l) end);
  end if;
  if u.role is distinct from 'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
  if a in ('countUsageRange','purgeUsageRange') then
    if coalesce(p->>'from','')='' or coalesce(p->>'to','')='' then raise exception 'Choose both From and To dates.'; end if;
    select * into pr from wlf_private.period(p);
    select count(*) into n from public.wlf_usage where at>=pr.t_from and at<pr.t_to;
    if a='countUsageRange' then return jsonb_build_object('from',pr.d_from,'to',pr.d_to,'count',n); end if;
    if p->>'confirm' is distinct from 'DELETE' then raise exception 'Type DELETE to remove the activity log of this period.'; end if;
    delete from public.wlf_usage where at>=pr.t_from and at<pr.t_to;
    get diagnostics n = row_count;
    insert into wlf_private.purge_log(actor,what,counts)
      values(u.id,'Activity log '||pr.d_from||' to '||pr.d_to,jsonb_build_object('usage-log',n));
    return jsonb_build_object('from',pr.d_from,'to',pr.d_to,'deleted',n);
  end if;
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
    insert into wlf_private.purge_log(actor,what,counts) values(u.id,'Usage log older than 7 days',jsonb_build_object('usage-log',n));
    return jsonb_build_object('deleted',n);
  end if;
  raise exception 'Unsupported usage log action';
end
$$;

-- ---------------------------------------------------------------- component change log
create table if not exists wlf_private.component_log(
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid,
  actor_name text not null default '',
  action text not null check (action in ('Added','Edited','Deleted')),
  component_id bigint not null,
  label text not null default '',
  changes jsonb not null default '[]'::jsonb
);
create index if not exists component_log_at on wlf_private.component_log(at desc);
alter table wlf_private.component_log enable row level security;
revoke all on wlf_private.component_log from public, anon, authenticated;

create or replace function wlf_private.component_log_trigger() returns trigger
language plpgsql security definer set search_path='' as $$
declare
  hdr jsonb := coalesce((select value from public.wlf_settings where key='component_headers'),'[]'::jsonb);
  o jsonb := case when tg_op in ('UPDATE','DELETE') then old.values else '[]'::jsonb end;
  v jsonb := case when tg_op in ('INSERT','UPDATE') then new.values else '[]'::jsonb end;
  cur jsonb := case when tg_op='DELETE' then o else v end;
  who uuid := auth.uid();
  ch jsonb;
begin
  select coalesce(jsonb_agg(jsonb_build_object('field',coalesce(hdr->>i,'Column '||(i+1)),
      'old',coalesce(o->>i,''),'new',coalesce(v->>i,'')) order by i),'[]'::jsonb) into ch
    from generate_series(0,greatest(jsonb_array_length(o),jsonb_array_length(v))-1) i
    where coalesce(o->>i,'') is distinct from coalesce(v->>i,'');
  if tg_op='UPDATE' and jsonb_array_length(ch)=0 then return null; end if;
  insert into wlf_private.component_log(actor,actor_name,action,component_id,label,changes)
  values(who,
    coalesce((select coalesce(nullif(p.name,''),p.email) from public.wlf_profiles p where p.id=who),
             case when who is null then 'Database (SQL Editor)' else '' end),
    case tg_op when 'INSERT' then 'Added' when 'UPDATE' then 'Edited' else 'Deleted' end,
    case when tg_op='DELETE' then old.id else new.id end,
    left(concat_ws(' · ',nullif(cur->>0,'')||' KG',nullif(cur->>1,'')||' m/s',nullif(cur->>2,''),nullif(cur->>3,''),nullif(cur->>5,'')),300),
    ch);
  return null;
end
$$;
revoke all on function wlf_private.component_log_trigger() from public, anon, authenticated;
drop trigger if exists wlf_component_log on public.wlf_components;
create trigger wlf_component_log after insert or update or delete on public.wlf_components
  for each row execute function wlf_private.component_log_trigger();

create or replace function wlf_private.component_log_api(p jsonb, u public.wlf_profiles) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare pr record; q text := lower(btrim(coalesce(p->>'q','')));
begin
  if not wlf_private.component_log_allowed_v256(u) then raise exception 'Permission denied: Component change log access required'; end if;
  if coalesce(p->>'from','')='' then p := p || jsonb_build_object('from',((now() at time zone 'Asia/Dhaka')::date-29)::text); end if;
  select * into pr from wlf_private.period(p);
  return jsonb_build_object('from',pr.d_from,'to',pr.d_to,
    'total',(select count(*) from wlf_private.component_log l where l.at>=pr.t_from and l.at<pr.t_to
      and (q='' or lower(l.actor_name||' '||l.action||' '||l.label||' '||l.changes::text) like '%'||q||'%')),
    'rows',coalesce((select jsonb_agg(jsonb_build_object('id',l.id,'at',l.at,'who',l.actor_name,'action',l.action,
        'componentId',l.component_id,'label',l.label,'changes',l.changes) order by l.at desc,l.id desc)
      from (select * from wlf_private.component_log l where l.at>=pr.t_from and l.at<pr.t_to
        and (q='' or lower(l.actor_name||' '||l.action||' '||l.label||' '||l.changes::text) like '%'||q||'%')
        order by l.at desc,l.id desc limit 1000) l),'[]'::jsonb));
end
$$;

-- ---------------------------------------------------------------- dashboard: every team is listed
create or replace function wlf_private.damage_teams_v256() returns table(k text, s integer)
language sql immutable set search_path='' as $$
  values ('commissioning',1),('aftersales',2),('installation',3),('maintenance',4)
$$;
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
      'teams',coalesce((select jsonb_agg(jsonb_build_object('team',z.category,'total',z.n,'solved',z.sol,'notSolved',z.ns,'open',z.op) order by z.sort_order)
        from (select t.id category,t.sort_order,count(r.id) n,count(r.id) filter(where r.status='Solved') sol,count(r.id) filter(where r.status='Not Solved') ns,
                count(r.id) filter(where r.status in ('Pending','Received','Forwarded')) op
              from wlf_private.support_teams() t left join public.wlf_requests r on r.category=t.id and r.deleted_at is null
                and r.created_at>=pr.t_from and r.created_at<pr.t_to group by t.id,t.sort_order) z),'[]'::jsonb),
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
        from (select t.id category from wlf_private.support_teams() t) c),'{}'::jsonb)),
    -- 4. Damage Demand
    'damage',jsonb_build_object(
      'teams',coalesce((select jsonb_agg(jsonb_build_object('team',z.category,'total',z.n,'pending',z.pen,'received',z.rec,'quantity',z.qty) order by z.s)
        from (select t.k category,t.s,count(d.request_id) n,count(d.request_id) filter(where d.received_at is null) pen,
                count(d.request_id) filter(where d.received_at is not null) rec,coalesce(sum(d.quantity),0) qty
              from wlf_private.damage_teams_v256() t left join wlf_private.damage_demands d on d.category=t.k
                and d.created_at>=pr.t_from and d.created_at<pr.t_to group by t.k,t.s) z),'[]'::jsonb),
      'top',coalesce((select jsonb_agg(jsonb_build_object('item',z.item,'quantity',z.qty,'demands',z.n) order by z.qty desc,z.item)
        from (select item_name item,sum(quantity) qty,count(*) n from wlf_private.damage_demands
              where created_at>=pr.t_from and created_at<pr.t_to group by item_name order by 2 desc,1 limit 10) z),'[]'::jsonb),
      'curve',coalesce((select jsonb_object_agg(c.category,(select jsonb_agg(coalesce((select count(*) from wlf_private.damage_demands d
            where d.category=c.category and date_trunc('month',d.created_at at time zone 'Asia/Dhaka')=m.mon),0) order by m.i)
          from wlf_private.last_months() m))
        from (select t.k category from wlf_private.damage_teams_v256() t) c),'{}'::jsonb)),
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

-- ---------------------------------------------------------------- rpc layer
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v256(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v256;
  end if;
end $r$;
create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  u public.wlf_profiles;
  p jsonb := coalesce(args->0,'{}'::jsonb);
  result jsonb;
begin
  if a in ('getMyActivity','countUsageRange','purgeUsageRange','getComponentLog','adminStats') then
    u := wlf_private.me();
    if u.id is null or u.status is distinct from 'Approved' then
      raise exception 'SESSION_EXPIRED: Account is pending approval or inactive';
    end if;
    if a='getMyActivity' then raise exception 'My Activity was removed in v2.5.6.'; end if;
    if a='getComponentLog' then return wlf_private.component_log_api(p,u); end if;
    if a='adminStats' then return wlf_private.usage_stats(); end if;
    return wlf_private.usage_log_api(a,p,u);
  end if;
  result := wlf_private.rpc_before_v256(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.5.6');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v256(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
revoke all on function wlf_private.catalog_before_v256() from public, anon, authenticated;
revoke all on function wlf_private.usage_log_api(text,jsonb,public.wlf_profiles) from public, anon, authenticated;
revoke all on function wlf_private.component_log_api(jsonb,public.wlf_profiles) from public, anon, authenticated;
revoke all on function wlf_private.management_dashboard(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.usage_stats() from public, anon, authenticated;

commit;

select
  to_regprocedure('wlf_private.my_activity(jsonb,public.wlf_profiles)') is null as my_activity_removed,
  (select count(*) from jsonb_array_elements(wlf_private.catalog()) x where x->>'key' in ('usage:dashboard','components:log'))=2 as usage_permissions_ready,
  exists(select 1 from pg_trigger where tgname='wlf_component_log' and not tgisinternal) as component_log_ready,
  to_regprocedure('wlf_private.rpc_before_v256(text,jsonb)') is not null as v256_ready;


-- ==================== UPDATE_V257.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.5.7
--  * The person who submitted a support request gets a push notification
--    when an R&I user marks it Solved, Not Solved or Forwards it.
--  * The same person gets a push notification when the Damage Demand
--    raised for their request is marked Received.
--  * "My unsolved requests" count (red mark on My Profile and the top menu)
--    is calculated here: every own request that is not Solved yet.
--  * Activity log (wlf_usage): rows older than 7 days are deleted
--    automatically (checked at most once an hour, when someone uses the app).
-- Run in Supabase > SQL Editor after v2.5.6 (UPDATE_V256.sql). Safe to run
-- twice. Back up first. If an RLS warning appears, choose "Run without RLS".
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v256(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V256.sql (v2.5.6) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- push: request result -> requester
create or replace function wlf_private.push_support_result() returns trigger
language plpgsql security definer set search_path='' as $$
declare
  actor uuid := auth.uid();
  who text;
  info text;
begin
  if new.deleted_at is not null or new.status is not distinct from old.status then return new; end if;
  if new.status not in ('Solved','Not Solved','Forwarded') then return new; end if;
  if actor is not distinct from new.created_by then return new; end if;
  select coalesce(nullif(p.name,''),p.email) into who from public.wlf_profiles p
    where p.id = case when new.status='Forwarded' then new.assigned_to else actor end;
  info := coalesce(new.reference,'')
    ||case when coalesce(new.values->>'project','')<>'' then ' · '||(new.values->>'project') else '' end
    ||case when who is not null then (case when new.status='Forwarded' then ' · forwarded to ' else ' · by ' end)||who else '' end;
  perform wlf_private.push_enqueue(new.created_by,
    case new.status when 'Solved' then 'Your support request was solved'
                    when 'Not Solved' then 'Your support request was marked not solved'
                    else 'Your support request was forwarded' end,
    info, './');
  return new;
end
$$;
drop trigger if exists wlf_push_support_result on public.wlf_requests;
create trigger wlf_push_support_result after update of status on public.wlf_requests
  for each row execute function wlf_private.push_support_result();

-- ---------------------------------------------------------------- push: demand received -> requester
create or replace function wlf_private.push_demand_received() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if old.received_at is null and new.received_at is not null
     and new.requester_id is distinct from new.received_by then
    perform wlf_private.push_enqueue(new.requester_id,
      'Your Damage Demand was received',
      'Demand #'||new.demand_no||' · '||coalesce(new.request_reference,'')||' · '||coalesce(new.item_name,'')||' × '||new.quantity,
      './');
  end if;
  return new;
end
$$;
drop trigger if exists wlf_push_demand_received on wlf_private.damage_demands;
create trigger wlf_push_demand_received after update of received_at on wlf_private.damage_demands
  for each row execute function wlf_private.push_demand_received();

-- ---------------------------------------------------------------- own unsolved requests (red mark)
create or replace function wlf_private.summary()
returns jsonb language sql stable security definer set search_path='' as $$
  with grouped as (
    select category,status,count(*) n from public.wlf_requests r
    where deleted_at is null and wlf_private.visible(r.category,r.created_by)
    group by category,status
  ), counts as (
    select c.id,
      coalesce(sum(g.n) filter(where g.status='Pending'),0) pending,
      coalesce(sum(g.n) filter(where g.status<>'Solved'),0) open,
      coalesce(jsonb_object_agg(g.status,g.n) filter(where g.status is not null),'{}') statuses
    from wlf_private.support_teams() c left join grouped g on c.id=g.category group by c.id
  ), own as (
    select category,count(*) n from public.wlf_requests
    where created_by=(wlf_private.me()).id and deleted_at is null and status<>'Solved'
    group by category
  )
  select jsonb_build_object('pending',jsonb_object_agg(id,pending),'open',jsonb_object_agg(id,open),
    'statuses',jsonb_object_agg(id,statuses),'version',clock_timestamp(),'user',wlf_private.safe_user(wlf_private.me()),
    'mine',coalesce((select sum(n) from own),0)::int,
    'mineByTeam',coalesce((select jsonb_object_agg(category,n) from own),'{}'::jsonb))
  from counts
$$;

-- ---------------------------------------------------------------- activity log: automatic 7-day clean-up
create table if not exists wlf_private.usage_housekeeping(
  id integer primary key check (id=1),
  last_run timestamptz not null
);
insert into wlf_private.usage_housekeeping(id,last_run) values (1, now()-interval '2 hours') on conflict (id) do nothing;
alter table wlf_private.usage_housekeeping enable row level security;
revoke all on wlf_private.usage_housekeeping from public, anon, authenticated;

create or replace function wlf_private.usage_autopurge() returns trigger
language plpgsql security definer set search_path='' as $$
declare due integer; gone bigint;
begin
  update wlf_private.usage_housekeeping set last_run=now()
    where id=1 and last_run<now()-interval '1 hour' returning 1 into due;
  if due is not null then
    delete from public.wlf_usage where at<now()-interval '7 days';
    get diagnostics gone = row_count;
    if gone>0 then
      insert into wlf_private.purge_log(actor,what,counts)
        values (null,'Usage log older than 7 days (automatic)',jsonb_build_object('usage-log',gone));
    end if;
  end if;
  return null;
end
$$;
drop trigger if exists wlf_usage_autopurge on public.wlf_usage;
create trigger wlf_usage_autopurge after insert on public.wlf_usage
  for each statement execute function wlf_private.usage_autopurge();

-- ---------------------------------------------------------------- rpc layer (build number only)
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v257(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v257;
  end if;
end $r$;
create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  result := wlf_private.rpc_before_v257(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.5.7');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v257(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
revoke all on function wlf_private.push_support_result() from public, anon, authenticated;
revoke all on function wlf_private.push_demand_received() from public, anon, authenticated;
revoke all on function wlf_private.usage_autopurge() from public, anon, authenticated;

commit;

select
  exists(select 1 from pg_trigger where tgname='wlf_push_support_result' and not tgisinternal) as support_result_push_ready,
  exists(select 1 from pg_trigger where tgname='wlf_push_demand_received' and not tgisinternal) as demand_received_push_ready,
  exists(select 1 from pg_trigger where tgname='wlf_usage_autopurge' and not tgisinternal) as usage_autopurge_ready,
  to_regprocedure('wlf_private.rpc_before_v257(text,jsonb)') is not null as v257_ready;


-- ==================== UPDATE_V258.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.5.8
--  * Support forms, field "Problem Category": new option "MOTCUBE drive error"
--    directly below "NICE3000+ drive error". Choosing it opens the Problem
--    Sub-Category list of MOTCUBE error codes (H1 to H62, there is no H20 in
--    the manual: 61 codes) and one code must be chosen, exactly like
--    "MOT drive Error". Done for every team form that has the Problem
--    Category and Problem Sub-Category fields. Requests already submitted keep
--    the form they were written with.
--  * Support request history shows Submitted / Received / Forwarded / Solved
--    (screen change only, no database change).
-- Run in Supabase > SQL Editor after v2.5.7 (UPDATE_V257.sql). Safe to run
-- twice. Back up first. If an RLS warning appears, choose "Run without RLS".
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v257(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V257.sql (v2.5.7) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- support forms: MOTCUBE drive error
do $forms$
declare
  cat constant text := 'MOTCUBE drive error';
  after_cat constant text := 'NICE3000+ drive error';
  codes constant jsonb := '["H1", "H2", "H3", "H4", "H5", "H6", "H7", "H8", "H9", "H10", "H11", "H12", "H13", "H14", "H15", "H16", "H17", "H18", "H19", "H21", "H22", "H23", "H24", "H25", "H26", "H27", "H28", "H29", "H30", "H31", "H32", "H33", "H34", "H35", "H36", "H37", "H38", "H39", "H40", "H41", "H42", "H43", "H44", "H45", "H46", "H47", "H48", "H49", "H50", "H51", "H52", "H53", "H54", "H55", "H56", "H57", "H58", "H59", "H60", "H61", "H62"]'::jsonb;
  old_help constant text := 'Opens a list for the first five problem categories (drive and door errors, AVR).';
  r record;
  f jsonb;
  nf jsonb;
begin
  for r in select category, schema from public.wlf_forms loop
    f := r.schema->'fields';
    if f is null or jsonb_typeof(f)<>'array' then continue; end if;
    -- both fields must exist (a form where Super Admin removed one of them is left alone)
    if not exists(select 1 from jsonb_array_elements(f) x where x->>'id'='problem_category') then continue; end if;
    if not exists(select 1 from jsonb_array_elements(f) x where x->>'id'='problem_sub' and x->>'dependsOn'='problem_category') then continue; end if;
    -- already there (also if Super Admin added it by hand): nothing to do
    if exists(select 1 from jsonb_array_elements(f) x, jsonb_array_elements_text(coalesce(x->'options','[]'::jsonb)) o
              where x->>'id'='problem_category' and o=cat) then continue; end if;
    nf := (select jsonb_agg(
        case
          when x->>'id'='problem_category' then jsonb_set(x,'{options}',
            (select jsonb_agg(v order by k) from (
               select e v, o::numeric k from jsonb_array_elements(coalesce(x->'options','[]'::jsonb)) with ordinality z(e,o)
               union all
               select to_jsonb(cat),
                      coalesce((select o from jsonb_array_elements_text(coalesce(x->'options','[]'::jsonb)) with ordinality z2(e,o) where e=after_cat),
                               jsonb_array_length(coalesce(x->'options','[]'::jsonb)))+0.5) w))
          when x->>'id'='problem_sub' and x->>'dependsOn'='problem_category' then
            jsonb_set(
              jsonb_set(x,'{optionMap}',coalesce(x->'optionMap','{}'::jsonb)||jsonb_build_object(cat,codes)),
              '{help}', to_jsonb(case when x->>'help'=old_help
                then 'Opens a list for the drive and door error categories (MOT, NICE3000+, MOTCUBE, NICE900, NBSL-G220) and AVR.'
                else coalesce(x->>'help','') end))
          else x end
        order by o)
      from jsonb_array_elements(f) with ordinality t(x,o));
    nf := wlf_private.form_fields(nf);
    update public.wlf_forms set schema=jsonb_set(schema,'{fields}',nf), revision=revision+1 where category=r.category;
  end loop;
end $forms$;

-- ---------------------------------------------------------------- rpc layer (build number only)
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v258(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v258;
  end if;
end $r$;
create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  result := wlf_private.rpc_before_v258(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.5.8');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v258(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

commit;

select
  (select count(*) from public.wlf_forms f
     where exists(select 1 from jsonb_array_elements(f.schema->'fields') x, jsonb_array_elements_text(coalesce(x->'options','[]'::jsonb)) o
                  where x->>'id'='problem_category' and o='MOTCUBE drive error'))  as forms_with_motcube,
  (select count(*) from public.wlf_forms f
     where exists(select 1 from jsonb_array_elements(f.schema->'fields') x where x->>'id'='problem_category')) as forms_with_problem_category,
  to_regprocedure('wlf_private.rpc_before_v258(text,jsonb)') is not null as v258_ready;


-- ==================== UPDATE_V259.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.5.9
--  * Hardware Catalogue: one database of controller-wise hardware
--    (MOT, NICE3000+ ... plus AVR 15-120 KVA), LOP / COP / Transom and
--    other components. Filled from the controller-wise QMS workbook.
--  * Raise Damage Demand takes item code / name / spec from the catalogue.
--    Damage Demand and Supplier Claim flows are unchanged.
--  * QMS: one record per lift (Lift ID is unique), saved before delivery.
--  * New permissions: "QMS / Edit saved lift records", "QMS / Delete saved
--    lift records", "Hardware Catalogue / Add, edit, delete, import".
-- Run in Supabase > SQL Editor after v2.5.8 (UPDATE_V258.sql). Safe to run
-- twice. Back up first. If an RLS warning appears, choose "Run without RLS".
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v258(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V258.sql (v2.5.8) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- permissions
do $c$ begin
  if to_regprocedure('wlf_private.catalog_before_v259()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v259;
  end if;
end $c$;
create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.catalog_before_v259() || jsonb_build_array(
    jsonb_build_object('key','qms:edit','label','QMS / Edit saved lift records','group','QMS'),
    jsonb_build_object('key','qms:delete','label','QMS / Delete saved lift records','group','QMS'),
    jsonb_build_object('key','catalogue:edit','label','Hardware Catalogue / Add, edit, delete, import','group','QMS'))
$$;

-- ---------------------------------------------------------------- catalogue tables
create table if not exists wlf_private.hw_catalogue(
  id uuid primary key default gen_random_uuid(),
  system text not null check (length(btrim(system)) between 1 and 60),
  model text not null check (length(btrim(model)) between 1 and 80),
  grp text not null default '' check (length(grp)<=80),
  hardware text not null default '' check (length(hardware)<=160),
  spec text not null default '' check (length(spec)<=240),
  item_code text not null default '' check (length(item_code)<=60),
  item_name text not null default '' check (length(item_name)<=240),
  brand text not null default '' check (length(brand)<=80),
  supplier text not null default '' check (length(supplier)<=80),
  value numeric(14,2),
  sort integer not null default 0,
  revision integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  updated_by uuid,
  deleted_at timestamptz
);
create index if not exists hw_catalogue_model_idx on wlf_private.hw_catalogue(system,model,sort) where deleted_at is null;
alter table wlf_private.hw_catalogue enable row level security;
revoke all on wlf_private.hw_catalogue from public, anon, authenticated;

create table if not exists wlf_private.hw_suggest(
  keyword text primary key check (length(btrim(keyword)) between 1 and 60),
  groups text[] not null default '{}'
);
alter table wlf_private.hw_suggest enable row level security;
revoke all on wlf_private.hw_suggest from public, anon, authenticated;
insert into wlf_private.hw_suggest(keyword,groups) values
  ('drive',array['Drive','MOT Drive Internal Card','Braking','Circuit Breaker']),
  ('encoder',array['Control PCB']),
  ('pcb',array['Control PCB','MOT Drive Internal Card']),
  ('power',array['Power Supply','Transformer','Circuit Breaker','RCCB','UPS','ARD','Battery']),
  ('supply',array['Power Supply','Transformer','Circuit Breaker','RCCB']),
  ('brake',array['Braking','Contactor']),
  ('contactor',array['Contactor','Overload System']),
  ('overload',array['Overload System']),
  ('ups',array['UPS','ARD','Battery']),
  ('battery',array['UPS','ARD','Battery']),
  ('door',array['Control PCB']),
  ('communication',array['Control PCB']),
  ('electrical',array['Power Supply','Contactor','Circuit Breaker','RCCB','Transformer','Control PCB']),
  ('display',array['COP Display','COP Button','LOP','Transom Display']),
  ('avr',array['AVR'])
on conflict (keyword) do nothing;

-- seed from the controller-wise workbook (once)
insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort)
select x.system,x.model,x.grp,x.hardware,x.spec,x.item_code,x.item_name,x.brand,x.supplier,x.value,x.sort
from jsonb_to_recordset($seed$[{"system":"MOT","model":"MOT 5.5 kW","grp":"Drive","hardware":"Drive","spec":"14A","item_code":"166280","item_name":"Integrated Elevator Controller Mot 14A-Lift","brand":"ARKEL","supplier":"ARKEL","value":50051.0,"sort":1},{"system":"MOT","model":"MOT 5.5 kW","grp":"Circuit Breaker","hardware":"Controller Main 4 pole CB","spec":"25 A","item_code":"379863","item_name":"4 pole miniature circuit breaker 25 A","brand":"Schneider","supplier":"Schneider","value":2294.5,"sort":2},{"system":"MOT","model":"MOT 5.5 kW","grp":"Circuit Breaker","hardware":"Battery Input CB","spec":"25 A","item_code":"368023","item_name":"SP Miniature Circuit Breaker WSP6C25-1 (25A,6KA)","brand":"Walton","supplier":"Walton","value":111.3,"sort":3},{"system":"MOT","model":"MOT 5.5 kW","grp":"Circuit Breaker","hardware":"UPS Input CB","spec":"10 A","item_code":"300342","item_name":"WALTON SP Miniature Circuit Breaker WSP3C10-2 (10A,3KA)","brand":"Walton","supplier":"Walton","value":111.1,"sort":4},{"system":"MOT","model":"MOT 5.5 kW","grp":"Circuit Breaker","hardware":"TR1 Output CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":5},{"system":"MOT","model":"MOT 5.5 kW","grp":"Circuit Breaker","hardware":"TR2 Output CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":6},{"system":"MOT","model":"MOT 5.5 kW","grp":"Circuit Breaker","hardware":"SMPS Output CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":7},{"system":"MOT","model":"MOT 5.5 kW","grp":"Circuit Breaker","hardware":"Car Light CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":8},{"system":"MOT","model":"MOT 5.5 kW","grp":"Circuit Breaker","hardware":"Shaft Light CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":9},{"system":"MOT","model":"MOT 5.5 kW","grp":"RCCB","hardware":"Car & Shaft Line RCCB","spec":"25A-30mA","item_code":"261109","item_name":"Residual Current Circuit breaker Acti 9 iID - RCCB - 2P - 25A - 30mA","brand":"Ebasi","supplier":"Ebasi","value":606.83,"sort":10},{"system":"MOT","model":"MOT 5.5 kW","grp":"RCCB","hardware":"Main Line RCCB","spec":"25A-300mA","item_code":"261109","item_name":"Residual Current Circuit breaker Acti 9 iID - RCCB - 2P - 25A - 30mA","brand":"Ebasi","supplier":"Ebasi","value":606.83,"sort":11},{"system":"MOT","model":"MOT 5.5 kW","grp":"Power Supply","hardware":"SMPS","spec":"150 W","item_code":"312410","item_name":"Power Supply ABL2REM24065K","brand":"Schneider","supplier":"Schneider","value":2815.73,"sort":12},{"system":"MOT","model":"MOT 5.5 kW","grp":"Transformer","hardware":"Transformer TR1","spec":"150VA, Single Phase, Class B Insulation, Primary: 0/220/230/240V, Secondary: 0/240V, Primary Current: 0.65A @ 230V, Secondary Current: 0.62A @ 240V.","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":13},{"system":"MOT","model":"MOT 5.5 kW","grp":"Transformer","hardware":"Transformer TR2","spec":"600VA, Single Phase Multi-Tap Transformer (220V/230V/240V Input & 125V/220V/240V Output).","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":14},{"system":"MOT","model":"MOT 5.5 kW","grp":"Contactor","hardware":"Main Contactor (KM1)","spec":"9 A","item_code":"105377","item_name":"Magnetic Contactor LC1D-9-M7","brand":"Schneider","supplier":"Schneider","value":1315.41,"sort":15},{"system":"MOT","model":"MOT 5.5 kW","grp":"Contactor","hardware":"Main Contactor (KM2)","spec":"25 A","item_code":"105439","item_name":"Magnetic Contactor LC1D25 220V AC","brand":"Schneider","supplier":"Schneider","value":2199.6,"sort":16},{"system":"MOT","model":"MOT 5.5 kW","grp":"Contactor","hardware":"Brake Contactor (KMB)","spec":"25 A","item_code":"105439","item_name":"Magnetic Contactor LC1D25 220V AC","brand":"Schneider","supplier":"Schneider","value":2199.6,"sort":17},{"system":"MOT","model":"MOT 5.5 kW","grp":"Braking","hardware":"Brake Resistor","spec":"50 ohm-2KW","item_code":"183171","item_name":"Brake Resistor - 50 Ohm 2000W - Arkel","brand":"ARKEL","supplier":"ARKEL","value":2869.69,"sort":18},{"system":"MOT","model":"MOT 5.5 kW","grp":"UPS","hardware":"UPS","spec":"UPS 1500 VA/900W RD1500 ARKEL","item_code":"321146","item_name":"UPS 1500 VA/900W RD1500 ARKEL","brand":"ARKEL","supplier":"ARKEL","value":10843.42,"sort":19},{"system":"MOT","model":"MOT 5.5 kW","grp":"Battery","hardware":"Battery","spec":"Walton 9 (Ah)","item_code":"419682","item_name":"Walton Battery 12Volt ,9 Ah","brand":"Walton","supplier":"Walton","value":1320.0,"sort":20},{"system":"MOT","model":"MOT 5.5 kW","grp":"Control PCB","hardware":"Cartop PCB","spec":"IBC's Board","item_code":"157362","item_name":"Ibc-S Board Mot-Arkel","brand":"ARKEL","supplier":"ARKEL","value":6221.67,"sort":21},{"system":"MOT","model":"MOT 5.5 kW","grp":"Control PCB","hardware":"COP PCB","spec":"Cpc-Arkel","item_code":"157363","item_name":"Cop Controller Mot Cpc-Arkel","brand":"ARKEL","supplier":"ARKEL","value":3090.0,"sort":22},{"system":"MOT","model":"MOT 5.5 kW","grp":"Overload System","hardware":"Lift Overload System","spec":"Load sell controller CNT 800","item_code":"158829","item_name":"Lift Overload sensor CNT 800","brand":"Centra","supplier":"Centra","value":12082.17,"sort":23},{"system":"MOT","model":"MOT 5.5 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"ENCA","item_code":"157350","item_name":"Encoder Board Mot Enca-Arkel","brand":"ARKEL","supplier":"ARKEL","value":4744.4,"sort":24},{"system":"MOT","model":"MOT 5.5 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"ENCI","item_code":"190723","item_name":"MOT ENCI Encoder Board","brand":"ARKEL","supplier":"ARKEL","value":1480.44,"sort":25},{"system":"MOT","model":"MOT 5.5 kW","grp":"Control PCB","hardware":"KBK-12 & KBK-13 Connection Board","spec":"Car and shaft connection board","item_code":"302542","item_name":"KBK-12 CONNECTION BOARD","brand":"ARKEL","supplier":"ARKEL","value":4703.41,"sort":26},{"system":"MOT","model":"MOT 5.5 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive Filter Board","spec":"MOT Size B EMC Board","item_code":"258332","item_name":"MOT Size B EMC Board","brand":"ARKEL","supplier":"ARKEL","value":5202.33,"sort":27},{"system":"MOT","model":"MOT 5.5 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive Power Card","spec":"Power Card","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":28},{"system":"MOT","model":"MOT 5.5 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive CPU Card","spec":"MOT CPU Board","item_code":"258337","item_name":"MOT CPU Board","brand":"ARKEL","supplier":"ARKEL","value":24087.85,"sort":29},{"system":"MOT","model":"MOT 5.5 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive IO Card","spec":"IO Card","item_code":"258340","item_name":"MOT IO Card","brand":"ARKEL","supplier":"ARKEL","value":1500.0,"sort":30},{"system":"MOT","model":"MOT 5.5 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive Display Card","spec":"Display Card","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":31},{"system":"MOT","model":"MOT 7.5 kW","grp":"Drive","hardware":"Drive","spec":"","item_code":"183167","item_name":"","brand":"","supplier":"","value":null,"sort":32},{"system":"MOT","model":"MOT 7.5 kW","grp":"Circuit Breaker","hardware":"Controller Main 4 pole CB","spec":"25 A","item_code":"379863","item_name":"4 pole miniature circuit breaker 25 A","brand":"Schneider","supplier":"Schneider","value":2294.5,"sort":33},{"system":"MOT","model":"MOT 7.5 kW","grp":"Circuit Breaker","hardware":"Battery Input CB","spec":"25 A","item_code":"368023","item_name":"SP Miniature Circuit Breaker WSP6C25-1 (25A,6KA)","brand":"Walton","supplier":"Walton","value":111.3,"sort":34},{"system":"MOT","model":"MOT 7.5 kW","grp":"Circuit Breaker","hardware":"UPS Input CB","spec":"10 A","item_code":"300342","item_name":"WALTON SP Miniature Circuit Breaker WSP3C10-2 (10A,3KA)","brand":"Walton","supplier":"Walton","value":111.1,"sort":35},{"system":"MOT","model":"MOT 7.5 kW","grp":"Circuit Breaker","hardware":"TR1 Output CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":36},{"system":"MOT","model":"MOT 7.5 kW","grp":"Circuit Breaker","hardware":"TR2 Output CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":37},{"system":"MOT","model":"MOT 7.5 kW","grp":"Circuit Breaker","hardware":"SMPS Output CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":38},{"system":"MOT","model":"MOT 7.5 kW","grp":"Circuit Breaker","hardware":"Car Light CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":39},{"system":"MOT","model":"MOT 7.5 kW","grp":"Circuit Breaker","hardware":"Shaft Light CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":40},{"system":"MOT","model":"MOT 7.5 kW","grp":"RCCB","hardware":"Car & Shaft Line RCCB","spec":"25A-30mA","item_code":"261109","item_name":"Residual Current Circuit breaker Acti 9 iID - RCCB - 2P - 25A - 30mA","brand":"Ebasi","supplier":"Ebasi","value":606.83,"sort":41},{"system":"MOT","model":"MOT 7.5 kW","grp":"RCCB","hardware":"Main Line RCCB","spec":"25A-300mA","item_code":"261109","item_name":"Residual Current Circuit breaker Acti 9 iID - RCCB - 2P - 25A - 30mA","brand":"Ebasi","supplier":"Ebasi","value":606.83,"sort":42},{"system":"MOT","model":"MOT 7.5 kW","grp":"Power Supply","hardware":"SMPS","spec":"150 W","item_code":"312410","item_name":"Power Supply ABL2REM24065K","brand":"Schneider","supplier":"Schneider","value":2815.73,"sort":43},{"system":"MOT","model":"MOT 7.5 kW","grp":"Transformer","hardware":"Transformer TR1","spec":"150VA, Single Phase, Class B Insulation, Primary: 0/220/230/240V, Secondary: 0/240V, Primary Current: 0.65A @ 230V, Secondary Current: 0.62A @ 240V.","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":44},{"system":"MOT","model":"MOT 7.5 kW","grp":"Transformer","hardware":"Transformer TR2","spec":"600VA, Single Phase Multi-Tap Transformer (220V/230V/240V Input & 125V/220V/240V Output).","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":45},{"system":"MOT","model":"MOT 7.5 kW","grp":"Contactor","hardware":"Main Contactor (KM1)","spec":"9 A","item_code":"105377","item_name":"Magnetic Contactor LC1D-9-M7","brand":"Schneider","supplier":"Schneider","value":1315.41,"sort":46},{"system":"MOT","model":"MOT 7.5 kW","grp":"Contactor","hardware":"Main Contactor (KM2)","spec":"25 A","item_code":"105439","item_name":"Magnetic Contactor LC1D25 220V AC","brand":"Schneider","supplier":"Schneider","value":2199.6,"sort":47},{"system":"MOT","model":"MOT 7.5 kW","grp":"Contactor","hardware":"Brake Contactor (KMB)","spec":"25 A","item_code":"105439","item_name":"Magnetic Contactor LC1D25 220V AC","brand":"Schneider","supplier":"Schneider","value":2199.6,"sort":48},{"system":"MOT","model":"MOT 7.5 kW","grp":"Braking","hardware":"Brake Resistor","spec":"50 ohm-2KW","item_code":"183171","item_name":"Brake Resistor - 50 Ohm 2000W - Arkel","brand":"ARKEL","supplier":"ARKEL","value":2869.69,"sort":49},{"system":"MOT","model":"MOT 7.5 kW","grp":"UPS","hardware":"UPS","spec":"UPS 1500 VA/900W RD1500 ARKEL","item_code":"321146","item_name":"UPS 1500 VA/900W RD1500 ARKEL","brand":"ARKEL","supplier":"ARKEL","value":10843.42,"sort":50},{"system":"MOT","model":"MOT 7.5 kW","grp":"Battery","hardware":"Battery","spec":"Walton 9 (Ah)","item_code":"419682","item_name":"Walton Battery 12Volt ,9 Ah","brand":"Walton","supplier":"Walton","value":1400.0,"sort":51},{"system":"MOT","model":"MOT 7.5 kW","grp":"Control PCB","hardware":"Cartop PCB","spec":"IBC's Board","item_code":"157362","item_name":"Ibc-S Board Mot-Arkel","brand":"ARKEL","supplier":"ARKEL","value":6221.67,"sort":52},{"system":"MOT","model":"MOT 7.5 kW","grp":"Control PCB","hardware":"COP PCB","spec":"Cpc-Arkel","item_code":"157363","item_name":"Cop Controller Mot Cpc-Arkel","brand":"ARKEL","supplier":"ARKEL","value":3090.0,"sort":53},{"system":"MOT","model":"MOT 7.5 kW","grp":"Overload System","hardware":"Lift Overload System","spec":"Load sell controller CNT 800","item_code":"158829","item_name":"Lift Overload sensor CNT 800","brand":"Centra","supplier":"Centra","value":12082.17,"sort":54},{"system":"MOT","model":"MOT 7.5 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"ENCA","item_code":"157350","item_name":"Encoder Board Mot Enca-Arkel","brand":"ARKEL","supplier":"ARKEL","value":4744.4,"sort":55},{"system":"MOT","model":"MOT 7.5 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"ENCI","item_code":"190723","item_name":"MOT ENCI Encoder Board","brand":"ARKEL","supplier":"ARKEL","value":1480.44,"sort":56},{"system":"MOT","model":"MOT 7.5 kW","grp":"Control PCB","hardware":"KBK-12 & KBK-13 Connection Board","spec":"Car and shaft connection board","item_code":"302542","item_name":"KBK-12 CONNECTION BOARD","brand":"ARKEL","supplier":"ARKEL","value":4703.41,"sort":57},{"system":"MOT","model":"MOT 7.5 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive Filter Board","spec":"MOT Size B EMC Board","item_code":"258332","item_name":"MOT Size B EMC Board","brand":"ARKEL","supplier":"ARKEL","value":5202.33,"sort":58},{"system":"MOT","model":"MOT 7.5 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive Power Card","spec":"Power Card","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":59},{"system":"MOT","model":"MOT 7.5 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive CPU Card","spec":"MOT CPU Board","item_code":"258337","item_name":"MOT CPU Board","brand":"ARKEL","supplier":"ARKEL","value":24087.85,"sort":60},{"system":"MOT","model":"MOT 7.5 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive IO Card","spec":"IO Card","item_code":"258340","item_name":"MOT IO Card","brand":"ARKEL","supplier":"ARKEL","value":1500.0,"sort":61},{"system":"MOT","model":"MOT 7.5 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive Display Card","spec":"Display Card","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":62},{"system":"MOT","model":"MOT 11 kW","grp":"Drive","hardware":"Drive","spec":"","item_code":"157345","item_name":"Integrated Elevator Controller 4,Mot 26A-Arkel","brand":"ARKEL","supplier":"ARKEL","value":58800.0,"sort":63},{"system":"MOT","model":"MOT 11 kW","grp":"Circuit Breaker","hardware":"Controller Main 4 pole CB","spec":"32 A","item_code":"381350","item_name":"4 Pole miniature Circuit Breaker 32 A","brand":"Schneider","supplier":"Schneider","value":1892.16,"sort":64},{"system":"MOT","model":"MOT 11 kW","grp":"Circuit Breaker","hardware":"Battery Input CB","spec":"25 A","item_code":"368023","item_name":"SP Miniature Circuit Breaker WSP6C25-1 (25A,6KA)","brand":"Walton","supplier":"Walton","value":111.3,"sort":65},{"system":"MOT","model":"MOT 11 kW","grp":"Circuit Breaker","hardware":"UPS Input CB","spec":"10 A","item_code":"300342","item_name":"WALTON SP Miniature Circuit Breaker WSP3C10-2 (10A,3KA)","brand":"Walton","supplier":"Walton","value":111.1,"sort":66},{"system":"MOT","model":"MOT 11 kW","grp":"Circuit Breaker","hardware":"TR1 Output CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":67},{"system":"MOT","model":"MOT 11 kW","grp":"Circuit Breaker","hardware":"TR2 Output CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":68},{"system":"MOT","model":"MOT 11 kW","grp":"Circuit Breaker","hardware":"SMPS Output CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":69},{"system":"MOT","model":"MOT 11 kW","grp":"Circuit Breaker","hardware":"Car Light CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":70},{"system":"MOT","model":"MOT 11 kW","grp":"Circuit Breaker","hardware":"Shaft Light CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":71},{"system":"MOT","model":"MOT 11 kW","grp":"RCCB","hardware":"Car & Shaft Line RCCB","spec":"25A-30mA","item_code":"261109","item_name":"Residual Current Circuit breaker Acti 9 iID - RCCB - 2P - 25A - 30mA","brand":"Ebasi","supplier":"Ebasi","value":606.83,"sort":72},{"system":"MOT","model":"MOT 11 kW","grp":"RCCB","hardware":"Main Line RCCB","spec":"25A-300mA","item_code":"261109","item_name":"Residual Current Circuit breaker Acti 9 iID - RCCB - 2P - 25A - 30mA","brand":"Ebasi","supplier":"Ebasi","value":606.83,"sort":73},{"system":"MOT","model":"MOT 11 kW","grp":"Power Supply","hardware":"SMPS","spec":"150 W","item_code":"312410","item_name":"Power Supply ABL2REM24065K","brand":"Schneider","supplier":"Schneider","value":2815.73,"sort":74},{"system":"MOT","model":"MOT 11 kW","grp":"Transformer","hardware":"Transformer TR1","spec":"150VA, Single Phase, Class B Insulation, Primary: 0/220/230/240V, Secondary: 0/240V, Primary Current: 0.65A @ 230V, Secondary Current: 0.62A @ 240V.","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":75},{"system":"MOT","model":"MOT 11 kW","grp":"Transformer","hardware":"Transformer TR2","spec":"600VA, Single Phase Multi-Tap Transformer (220V/230V/240V Input & 125V/220V/240V Output).","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":76},{"system":"MOT","model":"MOT 11 kW","grp":"Contactor","hardware":"Main Contactor (KM1)","spec":"9 A","item_code":"105377","item_name":"Magnetic Contactor LC1D-9-M7","brand":"Schneider","supplier":"Schneider","value":1315.41,"sort":77},{"system":"MOT","model":"MOT 11 kW","grp":"Contactor","hardware":"Main Contactor (KM2)","spec":"25 A","item_code":"105439","item_name":"Magnetic Contactor LC1D25 220V AC","brand":"Schneider","supplier":"Schneider","value":2199.6,"sort":78},{"system":"MOT","model":"MOT 11 kW","grp":"Contactor","hardware":"Brake Contactor (KMB)","spec":"25 A","item_code":"105439","item_name":"Magnetic Contactor LC1D25 220V AC","brand":"Schneider","supplier":"Schneider","value":2199.6,"sort":79},{"system":"MOT","model":"MOT 11 kW","grp":"Braking","hardware":"Brake Resistor","spec":"40 Ohm 3000W","item_code":"468811","item_name":"Brake Resistor - 40 Ohm 3000W - Arkel","brand":"ARKEL","supplier":"ARKEL","value":5845.74,"sort":80},{"system":"MOT","model":"MOT 11 kW","grp":"UPS","hardware":"UPS","spec":"UPS 1500 VA/900W RD1500 ARKEL","item_code":"321146","item_name":"UPS 1500 VA/900W RD1500 ARKEL","brand":"ARKEL","supplier":"ARKEL","value":10843.42,"sort":81},{"system":"MOT","model":"MOT 11 kW","grp":"Battery","hardware":"Battery","spec":"Walton 9 (Ah)","item_code":"419682","item_name":"Walton Battery 12Volt ,9 Ah","brand":"Walton","supplier":"Walton","value":1400.0,"sort":82},{"system":"MOT","model":"MOT 11 kW","grp":"Control PCB","hardware":"Cartop PCB","spec":"IBC's Board","item_code":"157362","item_name":"Ibc-S Board Mot-Arkel","brand":"ARKEL","supplier":"ARKEL","value":6221.67,"sort":83},{"system":"MOT","model":"MOT 11 kW","grp":"Control PCB","hardware":"COP PCB","spec":"Cpc-Arkel","item_code":"157363","item_name":"Cop Controller Mot Cpc-Arkel","brand":"ARKEL","supplier":"ARKEL","value":3090.0,"sort":84},{"system":"MOT","model":"MOT 11 kW","grp":"Overload System","hardware":"Lift Overload System","spec":"Load sell controller CNT 800","item_code":"158829","item_name":"Lift Overload sensor CNT 800","brand":"Centra","supplier":"Centra","value":12082.17,"sort":85},{"system":"MOT","model":"MOT 11 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"ENCA","item_code":"157350","item_name":"Encoder Board Mot Enca-Arkel","brand":"ARKEL","supplier":"ARKEL","value":4744.4,"sort":86},{"system":"MOT","model":"MOT 11 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"ENCI","item_code":"190723","item_name":"MOT ENCI Encoder Board","brand":"ARKEL","supplier":"ARKEL","value":1480.44,"sort":87},{"system":"MOT","model":"MOT 11 kW","grp":"Control PCB","hardware":"KBK-12 & KBK-13 Connection Board","spec":"Car and shaft connection board","item_code":"302542","item_name":"KBK-12 CONNECTION BOARD","brand":"ARKEL","supplier":"ARKEL","value":4703.41,"sort":88},{"system":"MOT","model":"MOT 11 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive Filter Board","spec":"MOT Size B EMC Board","item_code":"258332","item_name":"MOT Size B EMC Board","brand":"ARKEL","supplier":"ARKEL","value":5202.33,"sort":89},{"system":"MOT","model":"MOT 11 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive Power Card","spec":"Power Card","item_code":"258322","item_name":"MOT 26A 400V Power Card","brand":"ARKEL","supplier":"ARKEL","value":26705.86,"sort":90},{"system":"MOT","model":"MOT 11 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive CPU Card","spec":"MOT CPU Board","item_code":"258337","item_name":"MOT CPU Board","brand":"ARKEL","supplier":"ARKEL","value":24087.85,"sort":91},{"system":"MOT","model":"MOT 11 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive IO Card","spec":"IO Card","item_code":"258340","item_name":"MOT IO Card","brand":"ARKEL","supplier":"ARKEL","value":1500.0,"sort":92},{"system":"MOT","model":"MOT 11 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive Display Card","spec":"Display Card","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":93},{"system":"MOT","model":"MOT 15 kW","grp":"Drive","hardware":"Drive","spec":"","item_code":"166278","item_name":"Integrated Elevator Controller Mot 35A -Lift","brand":"ARKEL","supplier":"ARKEL","value":73125.0,"sort":94},{"system":"MOT","model":"MOT 15 kW","grp":"Circuit Breaker","hardware":"Controller Main 4 pole CB","spec":"40 A","item_code":"409903","item_name":"4 Pole miniature Circuit Breaker 40 A","brand":"Schneider","supplier":"Schneider","value":1014.71,"sort":95},{"system":"MOT","model":"MOT 15 kW","grp":"Circuit Breaker","hardware":"Battery Input CB","spec":"25 A","item_code":"368023","item_name":"SP Miniature Circuit Breaker WSP6C25-1 (25A,6KA)","brand":"Walton","supplier":"Walton","value":111.3,"sort":96},{"system":"MOT","model":"MOT 15 kW","grp":"Circuit Breaker","hardware":"UPS Input CB","spec":"10 A","item_code":"300342","item_name":"WALTON SP Miniature Circuit Breaker WSP3C10-2 (10A,3KA)","brand":"Walton","supplier":"Walton","value":111.1,"sort":97},{"system":"MOT","model":"MOT 15 kW","grp":"Circuit Breaker","hardware":"TR1 Output CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":98},{"system":"MOT","model":"MOT 15 kW","grp":"Circuit Breaker","hardware":"TR2 Output CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":99},{"system":"MOT","model":"MOT 15 kW","grp":"Circuit Breaker","hardware":"SMPS Output CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":100},{"system":"MOT","model":"MOT 15 kW","grp":"Circuit Breaker","hardware":"Car Light CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":101},{"system":"MOT","model":"MOT 15 kW","grp":"Circuit Breaker","hardware":"Shaft Light CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":102},{"system":"MOT","model":"MOT 15 kW","grp":"RCCB","hardware":"Car & Shaft Line RCCB","spec":"25A-30mA","item_code":"261109","item_name":"Residual Current Circuit breaker Acti 9 iID - RCCB - 2P - 25A - 30mA","brand":"Ebasi","supplier":"Ebasi","value":606.83,"sort":103},{"system":"MOT","model":"MOT 15 kW","grp":"RCCB","hardware":"Main Line RCCB","spec":"25A-300mA","item_code":"261109","item_name":"Residual Current Circuit breaker Acti 9 iID - RCCB - 2P - 25A - 30mA","brand":"Ebasi","supplier":"Ebasi","value":606.83,"sort":104},{"system":"MOT","model":"MOT 15 kW","grp":"Power Supply","hardware":"SMPS","spec":"150 W","item_code":"312410","item_name":"Power Supply ABL2REM24065K","brand":"Schneider","supplier":"Schneider","value":2815.73,"sort":105},{"system":"MOT","model":"MOT 15 kW","grp":"Transformer","hardware":"Transformer TR1","spec":"150VA, Single Phase, Class B Insulation, Primary: 0/220/230/240V, Secondary: 0/240V, Primary Current: 0.65A @ 230V, Secondary Current: 0.62A @ 240V.","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":106},{"system":"MOT","model":"MOT 15 kW","grp":"Transformer","hardware":"Transformer TR2","spec":"600VA, Single Phase Multi-Tap Transformer (220V/230V/240V Input & 125V/220V/240V Output).","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":107},{"system":"MOT","model":"MOT 15 kW","grp":"Contactor","hardware":"Main Contactor (KM1)","spec":"9 A","item_code":"105377","item_name":"Magnetic Contactor LC1D-9-M7","brand":"Schneider","supplier":"Schneider","value":1315.41,"sort":108},{"system":"MOT","model":"MOT 15 kW","grp":"Contactor","hardware":"Main Contactor (KM2)","spec":"50 A","item_code":"293984","item_name":"Magnetic Contactor LC1D-50-M7 coil voltage 220V AC","brand":"Schneider","supplier":"Schneider","value":6541.16,"sort":109},{"system":"MOT","model":"MOT 15 kW","grp":"Contactor","hardware":"Brake Contactor (KMB)","spec":"50 A","item_code":"293984","item_name":"Magnetic Contactor LC1D-50-M7 coil voltage 220V AC","brand":"Schneider","supplier":"Schneider","value":6541.16,"sort":110},{"system":"MOT","model":"MOT 15 kW","grp":"Braking","hardware":"Brake Resistor","spec":"25 Ohm 2000W","item_code":"448631","item_name":"Brake Resistor - 25 Ohm 2000W - CN","brand":"","supplier":"","value":950.0,"sort":111},{"system":"MOT","model":"MOT 15 kW","grp":"UPS","hardware":"UPS","spec":"UPS 1500 VA/900W RD1500 ARKEL","item_code":"321146","item_name":"UPS 1500 VA/900W RD1500 ARKEL","brand":"ARKEL","supplier":"ARKEL","value":10843.42,"sort":112},{"system":"MOT","model":"MOT 15 kW","grp":"Battery","hardware":"Battery","spec":"Walton 12 (Ah)","item_code":"419683","item_name":"Walton Battery 12Volt ,12 Ah","brand":"Walton","supplier":"Walton","value":1600.0,"sort":113},{"system":"MOT","model":"MOT 15 kW","grp":"Control PCB","hardware":"Cartop PCB","spec":"IBC's Board","item_code":"157362","item_name":"Ibc-S Board Mot-Arkel","brand":"ARKEL","supplier":"ARKEL","value":6221.67,"sort":114},{"system":"MOT","model":"MOT 15 kW","grp":"Control PCB","hardware":"COP PCB","spec":"Cpc-Arkel","item_code":"157363","item_name":"Cop Controller Mot Cpc-Arkel","brand":"ARKEL","supplier":"ARKEL","value":3090.0,"sort":115},{"system":"MOT","model":"MOT 15 kW","grp":"Overload System","hardware":"Lift Overload System","spec":"Load sell controller CNT 800","item_code":"158829","item_name":"Lift Overload sensor CNT 800","brand":"Centra","supplier":"Centra","value":12082.17,"sort":116},{"system":"MOT","model":"MOT 15 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"ENCA","item_code":"157350","item_name":"Encoder Board Mot Enca-Arkel","brand":"ARKEL","supplier":"ARKEL","value":4744.4,"sort":117},{"system":"MOT","model":"MOT 15 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"ENCI","item_code":"190723","item_name":"MOT ENCI Encoder Board","brand":"ARKEL","supplier":"ARKEL","value":1480.44,"sort":118},{"system":"MOT","model":"MOT 15 kW","grp":"Control PCB","hardware":"KBK-12 & KBK-13 Connection Board","spec":"Car and shaft connection board","item_code":"302542","item_name":"KBK-12 CONNECTION BOARD","brand":"ARKEL","supplier":"ARKEL","value":4703.41,"sort":119},{"system":"MOT","model":"MOT 15 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive Filter Board","spec":"MOT Size B EMC Board","item_code":"258332","item_name":"MOT Size B EMC Board","brand":"ARKEL","supplier":"ARKEL","value":5202.33,"sort":120},{"system":"MOT","model":"MOT 15 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive Power Card","spec":"Power Card","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":121},{"system":"MOT","model":"MOT 15 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive CPU Card","spec":"MOT CPU Board","item_code":"258337","item_name":"MOT CPU Board","brand":"ARKEL","supplier":"ARKEL","value":24087.85,"sort":122},{"system":"MOT","model":"MOT 15 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive IO Card","spec":"IO Card","item_code":"258340","item_name":"MOT IO Card","brand":"ARKEL","supplier":"ARKEL","value":1500.0,"sort":123},{"system":"MOT","model":"MOT 15 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive Display Card","spec":"Display Card","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":124},{"system":"MOT","model":"MOT 22 kW","grp":"Drive","hardware":"Drive","spec":"","item_code":"157348","item_name":"Integrated Elevator Controller 4,Mot 50A-Arkel","brand":"ARKEL","supplier":"ARKEL","value":92400.0,"sort":125},{"system":"MOT","model":"MOT 22 kW","grp":"Circuit Breaker","hardware":"Controller Main 4 pole CB","spec":"63 A","item_code":"409904","item_name":"4 Pole miniature Circuit Breaker 63 A","brand":"Schneider","supplier":"Schneider","value":689.12,"sort":126},{"system":"MOT","model":"MOT 22 kW","grp":"Circuit Breaker","hardware":"Battery Input CB","spec":"25 A","item_code":"368023","item_name":"SP Miniature Circuit Breaker WSP6C25-1 (25A,6KA)","brand":"Walton","supplier":"Walton","value":111.3,"sort":127},{"system":"MOT","model":"MOT 22 kW","grp":"Circuit Breaker","hardware":"UPS Input CB","spec":"10 A","item_code":"300342","item_name":"WALTON SP Miniature Circuit Breaker WSP3C10-2 (10A,3KA)","brand":"Walton","supplier":"Walton","value":111.1,"sort":128},{"system":"MOT","model":"MOT 22 kW","grp":"Circuit Breaker","hardware":"TR1 Output CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":129},{"system":"MOT","model":"MOT 22 kW","grp":"Circuit Breaker","hardware":"TR2 Output CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":130},{"system":"MOT","model":"MOT 22 kW","grp":"Circuit Breaker","hardware":"SMPS Output CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":131},{"system":"MOT","model":"MOT 22 kW","grp":"Circuit Breaker","hardware":"Car Light CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":132},{"system":"MOT","model":"MOT 22 kW","grp":"Circuit Breaker","hardware":"Shaft Light CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":133},{"system":"MOT","model":"MOT 22 kW","grp":"RCCB","hardware":"Car & Shaft Line RCCB","spec":"25A-30mA","item_code":"261109","item_name":"Residual Current Circuit breaker Acti 9 iID - RCCB - 2P - 25A - 30mA","brand":"Ebasi","supplier":"Ebasi","value":606.83,"sort":134},{"system":"MOT","model":"MOT 22 kW","grp":"RCCB","hardware":"Main Line RCCB","spec":"25A-300mA","item_code":"261109","item_name":"Residual Current Circuit breaker Acti 9 iID - RCCB - 2P - 25A - 30mA","brand":"Ebasi","supplier":"Ebasi","value":606.83,"sort":135},{"system":"MOT","model":"MOT 22 kW","grp":"Power Supply","hardware":"SMPS","spec":"150 W","item_code":"312410","item_name":"Power Supply ABL2REM24065K","brand":"Schneider","supplier":"Schneider","value":2815.73,"sort":136},{"system":"MOT","model":"MOT 22 kW","grp":"Transformer","hardware":"Transformer TR1","spec":"150VA, Single Phase, Class B Insulation, Primary: 0/220/230/240V, Secondary: 0/240V, Primary Current: 0.65A @ 230V, Secondary Current: 0.62A @ 240V.","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":137},{"system":"MOT","model":"MOT 22 kW","grp":"Transformer","hardware":"Transformer TR2","spec":"600VA, Single Phase Multi-Tap Transformer (220V/230V/240V Input & 125V/220V/240V Output).","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":138},{"system":"MOT","model":"MOT 22 kW","grp":"Contactor","hardware":"Main Contactor (KM1)","spec":"9 A","item_code":"105377","item_name":"Magnetic Contactor LC1D-9-M7","brand":"Schneider","supplier":"Schneider","value":1315.41,"sort":139},{"system":"MOT","model":"MOT 22 kW","grp":"Contactor","hardware":"Main Contactor (KM2)","spec":"65 A","item_code":"293985","item_name":"Magnetic Contactor LC1D-65 coil voltage 220V AC","brand":"Schneider","supplier":"Schneider","value":7337.1,"sort":140},{"system":"MOT","model":"MOT 22 kW","grp":"Contactor","hardware":"Brake Contactor (KMB)","spec":"65 A","item_code":"293985","item_name":"Magnetic Contactor LC1D-65 coil voltage 220V AC","brand":"Schneider","supplier":"Schneider","value":7337.1,"sort":141},{"system":"MOT","model":"MOT 22 kW","grp":"Braking","hardware":"Brake Resistor","spec":"18 Ohm 3000W","item_code":"183174","item_name":"Brake Resistor - 18 Ohm 3000W - Arkel","brand":"ARKEL","supplier":"ARKEL","value":10945.85,"sort":142},{"system":"MOT","model":"MOT 22 kW","grp":"UPS","hardware":"UPS","spec":"UPS 1500 VA/900W RD1500 ARKEL","item_code":"321146","item_name":"UPS 1500 VA/900W RD1500 ARKEL","brand":"ARKEL","supplier":"ARKEL","value":10843.42,"sort":143},{"system":"MOT","model":"MOT 22 kW","grp":"Battery","hardware":"Battery","spec":"Walton 12 (Ah)","item_code":"419683","item_name":"Walton Battery 12Volt ,12 Ah","brand":"Walton","supplier":"Walton","value":1600.0,"sort":144},{"system":"MOT","model":"MOT 22 kW","grp":"Control PCB","hardware":"Cartop PCB","spec":"IBC's Board","item_code":"157362","item_name":"Ibc-S Board Mot-Arkel","brand":"ARKEL","supplier":"ARKEL","value":6221.67,"sort":145},{"system":"MOT","model":"MOT 22 kW","grp":"Control PCB","hardware":"COP PCB","spec":"Cpc-Arkel","item_code":"157363","item_name":"Cop Controller Mot Cpc-Arkel","brand":"ARKEL","supplier":"ARKEL","value":3090.0,"sort":146},{"system":"MOT","model":"MOT 22 kW","grp":"Overload System","hardware":"Lift Overload System","spec":"Load sell controller CNT 800","item_code":"158829","item_name":"Lift Overload sensor CNT 800","brand":"Centra","supplier":"Centra","value":12082.17,"sort":147},{"system":"MOT","model":"MOT 22 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"ENCA","item_code":"190723","item_name":"MOT ENCI Encoder Board","brand":"ARKEL","supplier":"ARKEL","value":1480.44,"sort":148},{"system":"MOT","model":"MOT 22 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"ENCI","item_code":"190723","item_name":"MOT ENCI Encoder Board","brand":"ARKEL","supplier":"ARKEL","value":1480.44,"sort":149},{"system":"MOT","model":"MOT 22 kW","grp":"Control PCB","hardware":"KBK-12 & KBK-13 Connection Board","spec":"Car and shaft connection board","item_code":"302542","item_name":"KBK-12 CONNECTION BOARD","brand":"ARKEL","supplier":"ARKEL","value":4703.41,"sort":150},{"system":"MOT","model":"MOT 22 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive Filter Board","spec":"MOT Size B EMC Board","item_code":"258332","item_name":"MOT Size B EMC Board","brand":"ARKEL","supplier":"ARKEL","value":5202.33,"sort":151},{"system":"MOT","model":"MOT 22 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive Power Card","spec":"Power Card","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":152},{"system":"MOT","model":"MOT 22 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive CPU Card","spec":"MOT CPU Board","item_code":"258337","item_name":"MOT CPU Board","brand":"ARKEL","supplier":"ARKEL","value":24087.85,"sort":153},{"system":"MOT","model":"MOT 22 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive IO Card","spec":"IO Card","item_code":"258340","item_name":"MOT IO Card","brand":"ARKEL","supplier":"ARKEL","value":1500.0,"sort":154},{"system":"MOT","model":"MOT 22 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive Display Card","spec":"Display Card","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":155},{"system":"MOT","model":"MOT 37 kW","grp":"Drive","hardware":"Drive","spec":"","item_code":"157347","item_name":"Integrated Elevator Controller 4,Mot 75A--Arkel","brand":"ARKEL","supplier":"ARKEL","value":193462.5,"sort":156},{"system":"MOT","model":"MOT 37 kW","grp":"Circuit Breaker","hardware":"Controller Main 4 pole CB","spec":"63 A","item_code":"409904","item_name":"4 Pole miniature Circuit Breaker 63 A","brand":"Schneider","supplier":"Schneider","value":689.12,"sort":157},{"system":"MOT","model":"MOT 37 kW","grp":"Circuit Breaker","hardware":"Battery Input CB","spec":"25 A","item_code":"368023","item_name":"SP Miniature Circuit Breaker WSP6C25-1 (25A,6KA)","brand":"Walton","supplier":"Walton","value":111.3,"sort":158},{"system":"MOT","model":"MOT 37 kW","grp":"Circuit Breaker","hardware":"UPS Input CB","spec":"25 A","item_code":"368023","item_name":"SP Miniature Circuit Breaker WSP6C25-1 (25A,6KA)","brand":"Walton","supplier":"Walton","value":111.3,"sort":159},{"system":"MOT","model":"MOT 37 kW","grp":"Circuit Breaker","hardware":"TR1 Output CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":160},{"system":"MOT","model":"MOT 37 kW","grp":"Circuit Breaker","hardware":"TR2 Output CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":161},{"system":"MOT","model":"MOT 37 kW","grp":"Circuit Breaker","hardware":"SMPS Output CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":162},{"system":"MOT","model":"MOT 37 kW","grp":"Circuit Breaker","hardware":"Car Light CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":163},{"system":"MOT","model":"MOT 37 kW","grp":"Circuit Breaker","hardware":"Shaft Light CB","spec":"6 A","item_code":"306812","item_name":"WALTON SP Miniature Circuit Breaker WSP3C6-2 (6A,3KA)","brand":"Walton","supplier":"Walton","value":118.04,"sort":164},{"system":"MOT","model":"MOT 37 kW","grp":"RCCB","hardware":"Car & Shaft Line RCCB","spec":"25A-30mA","item_code":"261109","item_name":"Residual Current Circuit breaker Acti 9 iID - RCCB - 2P - 25A - 30mA","brand":"Ebasi","supplier":"Ebasi","value":606.83,"sort":165},{"system":"MOT","model":"MOT 37 kW","grp":"RCCB","hardware":"Main Line RCCB","spec":"25A-300mA","item_code":"261109","item_name":"Residual Current Circuit breaker Acti 9 iID - RCCB - 2P - 25A - 30mA","brand":"Ebasi","supplier":"Ebasi","value":606.83,"sort":166},{"system":"MOT","model":"MOT 37 kW","grp":"Power Supply","hardware":"SMPS","spec":"150 W","item_code":"312410","item_name":"Power Supply ABL2REM24065K","brand":"Schneider","supplier":"Schneider","value":2815.73,"sort":167},{"system":"MOT","model":"MOT 37 kW","grp":"Transformer","hardware":"Transformer TR1","spec":"150VA, Single Phase, Class B Insulation, Primary: 0/220/230/240V, Secondary: 0/240V, Primary Current: 0.65A @ 230V, Secondary Current: 0.62A @ 240V.","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":168},{"system":"MOT","model":"MOT 37 kW","grp":"Transformer","hardware":"Transformer TR2","spec":"600VA, Single Phase Multi-Tap Transformer (220V/230V/240V Input & 125V/220V/240V Output).","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":169},{"system":"MOT","model":"MOT 37 kW","grp":"Contactor","hardware":"Main Contactor (KM1)","spec":"9 A","item_code":"105377","item_name":"Magnetic Contactor LC1D-9-M7","brand":"Schneider","supplier":"Schneider","value":1315.41,"sort":170},{"system":"MOT","model":"MOT 37 kW","grp":"Contactor","hardware":"Main Contactor (KM2)","spec":"65 A","item_code":"293985","item_name":"Magnetic Contactor LC1D-65 coil voltage 220V AC","brand":"Schneider","supplier":"Schneider","value":7337.1,"sort":171},{"system":"MOT","model":"MOT 37 kW","grp":"Contactor","hardware":"Brake Contactor (KMB)","spec":"65 A","item_code":"293985","item_name":"Magnetic Contactor LC1D-65 coil voltage 220V AC","brand":"Schneider","supplier":"Schneider","value":7337.1,"sort":172},{"system":"MOT","model":"MOT 37 kW","grp":"Braking","hardware":"Brake Resistor","spec":"10 OHM 16000W","item_code":"465542","item_name":"Brake Resistor - 10 Ohm 16000W - Arkel","brand":"ARKEL","supplier":"ARKEL","value":12732.71,"sort":173},{"system":"MOT","model":"MOT 37 kW","grp":"UPS","hardware":"UPS","spec":"Servosan Ku-S/60V Dcx Ups 3000Va-Arkel","item_code":"321146","item_name":"UPS 1500 VA/900W RD1500 ARKEL","brand":"ARKEL","supplier":"ARKEL","value":10843.42,"sort":174},{"system":"MOT","model":"MOT 37 kW","grp":"Battery","hardware":"Battery","spec":"Walton 18 (Ah)","item_code":"266476","item_name":"Battery 18AH 12 V DC","brand":"Walton","supplier":"Walton","value":3000.0,"sort":175},{"system":"MOT","model":"MOT 37 kW","grp":"Control PCB","hardware":"Cartop PCB","spec":"IBC's Board","item_code":"157362","item_name":"Ibc-S Board Mot-Arkel","brand":"ARKEL","supplier":"ARKEL","value":6221.67,"sort":176},{"system":"MOT","model":"MOT 37 kW","grp":"Control PCB","hardware":"COP PCB","spec":"Cpc-Arkel","item_code":"157363","item_name":"Cop Controller Mot Cpc-Arkel","brand":"ARKEL","supplier":"ARKEL","value":3090.0,"sort":177},{"system":"MOT","model":"MOT 37 kW","grp":"Overload System","hardware":"Lift Overload System","spec":"Load sell controller CNT 800","item_code":"158829","item_name":"Lift Overload sensor CNT 800","brand":"Centra","supplier":"Centra","value":12082.17,"sort":178},{"system":"MOT","model":"MOT 37 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"ENCI","item_code":"190723","item_name":"MOT ENCI Encoder Board","brand":"ARKEL","supplier":"ARKEL","value":1480.44,"sort":179},{"system":"MOT","model":"MOT 37 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"ENCA","item_code":"157350","item_name":"Encoder Board Mot Enca-Arkel","brand":"ARKEL","supplier":"ARKEL","value":4744.4,"sort":180},{"system":"MOT","model":"MOT 37 kW","grp":"Control PCB","hardware":"KBK-12 & KBK-13 Connection Board","spec":"Car and shaft connection board","item_code":"302542","item_name":"KBK-12 CONNECTION BOARD","brand":"ARKEL","supplier":"ARKEL","value":4703.41,"sort":181},{"system":"MOT","model":"MOT 37 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive Filter Board","spec":"MOT Size B EMC Board","item_code":"258332","item_name":"MOT Size B EMC Board","brand":"ARKEL","supplier":"ARKEL","value":5202.33,"sort":182},{"system":"MOT","model":"MOT 37 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive Power Card","spec":"Power Card","item_code":"258330","item_name":"ARCODE 75A 400V IPM POWER BOARD FUJI","brand":"ARKEL","supplier":"ARKEL","value":66472.33,"sort":183},{"system":"MOT","model":"MOT 37 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive CPU Card","spec":"MOT CPU Board","item_code":"258337","item_name":"MOT CPU Board","brand":"ARKEL","supplier":"ARKEL","value":24087.85,"sort":184},{"system":"MOT","model":"MOT 37 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive IO Card","spec":"IO Card","item_code":"258340","item_name":"MOT IO Card","brand":"ARKEL","supplier":"ARKEL","value":1500.0,"sort":185},{"system":"MOT","model":"MOT 37 kW","grp":"MOT Drive Internal Card","hardware":"MOT Drive Display Card","spec":"Display Card","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":186},{"system":"MOT","model":"LOP","grp":"LOP","hardware":"FM-Red dot matrix","spec":"","item_code":"139845","item_name":"Landing Call and Indicator BC-D3X KIRMIZI (BC-D3X V1.01 RED ARKEL)","brand":"ARKEL","supplier":"ARKEL","value":2084.76,"sort":187},{"system":"MOT","model":"LOP","grp":"LOP","hardware":"FM-White dot matrix","spec":"","item_code":"166289","item_name":"Landing Call&Indicator (White)Bc-D3X-Lift","brand":"ARKEL","supplier":"ARKEL","value":2876.08,"sort":188},{"system":"MOT","model":"LOP","grp":"LOP","hardware":"WM-LOP-208 Black","spec":"","item_code":"500835","item_name":"LOP Black Glass with LED Double Button - 208 Model - (Monarch Encrypted Walton Protocol)","brand":"SLIGHTFLY","supplier":"SLIGHTFLY","value":1475.73,"sort":189},{"system":"MOT","model":"LOP","grp":"LOP","hardware":"WM-J Model LCD","spec":"","item_code":"417145","item_name":"LOP Silver Hairline with LCD Down Button - J Model","brand":"SLIGHTFLY","supplier":"SLIGHTFLY","value":2083.66,"sort":190},{"system":"MOT","model":"LOP","grp":"LOP","hardware":"WM-J Model TFT","spec":"","item_code":"417239","item_name":"LOP Silver Hairline with TFT Double Button - J Model","brand":"SLIGHTFLY","supplier":"SLIGHTFLY","value":3686.65,"sort":191},{"system":"MOT","model":"COP","grp":"COP Display","hardware":"7 inch TFT Picture","spec":"","item_code":"417142","item_name":"COP TFT 07 Inch - Picture Display","brand":"SIGHTFLY","supplier":"SIGHTFLY","value":7498.0,"sort":192},{"system":"MOT","model":"COP","grp":"COP Button","hardware":"A18-White","spec":"","item_code":"417266","item_name":"Button A18 with Cable - White Color","brand":"SIGHTFLY","supplier":"SIGHTFLY","value":398.42,"sort":193},{"system":"MOT","model":"COP","grp":"COP Faceplate","hardware":"Hairline","spec":"","item_code":"","item_name":"Hairline","brand":"","supplier":"","value":null,"sort":194},{"system":"MOT","model":"COP","grp":"COP Display","hardware":"8 inch TFT Video","spec":"","item_code":"417144","item_name":"COP TFT 08 Inch - Video Display","brand":"SIGHTFLY","supplier":"SIGHTFLY","value":8038.72,"sort":195},{"system":"MOT","model":"COP","grp":"COP Button","hardware":"A18-Blue","spec":"","item_code":"","item_name":"","brand":"SIGHTFLY","supplier":"SIGHTFLY","value":null,"sort":196},{"system":"MOT","model":"COP","grp":"COP Faceplate","hardware":"Silver Mirror","spec":"","item_code":"","item_name":"Silver Mirror","brand":"","supplier":"","value":null,"sort":197},{"system":"MOT","model":"COP","grp":"COP Display","hardware":"Red Dot Maxtrix","spec":"","item_code":"139845","item_name":"Landing Call and Indicator BC-D3X KIRMIZI (BC-D3X V1.01 RED ARKEL)","brand":"ARKEL","supplier":"ARKEL","value":2084.76,"sort":198},{"system":"MOT","model":"COP","grp":"COP Button","hardware":"MA1H00-Red","spec":"","item_code":"239120","item_name":"MA1H00 Pushbutton B. White letters,Red illumination, with braille, 24VDC With 1 meter wire","brand":"BST","supplier":"BST","value":318.2,"sort":199},{"system":"MOT","model":"COP","grp":"COP Faceplate","hardware":"Golden Mirror","spec":"","item_code":"","item_name":"Golden Mirror","brand":"","supplier":"","value":null,"sort":200},{"system":"MOT","model":"COP","grp":"COP Display","hardware":"RGB","spec":"","item_code":"310785","item_name":"MOT Rgb Lcd Indicator Bc-Lcd10555 105X55mm-Lift","brand":"ARKEL","supplier":"ARKEL","value":3164.86,"sort":201},{"system":"MOT","model":"COP","grp":"COP Button","hardware":"MA1H00-blue","spec":"","item_code":"","item_name":"","brand":"BST","supplier":"BST","value":null,"sort":202},{"system":"MOT","model":"Transom","grp":"Transom Display","hardware":"7 inch LCD Black","spec":"","item_code":"417140","item_name":"Transum Display - 07 Inch - Black","brand":"SIGHTFLY","supplier":"SIGHTFLY","value":6739.82,"sort":203},{"system":"MOT","model":"Transom","grp":"Transom Display","hardware":"7 inch LCD Blue","spec":"","item_code":"417141","item_name":"Transum Display - 07 Inch - Blue","brand":"SIGHTFLY","supplier":"SIGHTFLY","value":2658.22,"sort":204},{"system":"MOT","model":"Transom","grp":"Transom Display","hardware":"RGB","spec":"","item_code":"310785","item_name":"MOT Rgb Lcd Indicator Bc-Lcd10555 105X55mm-Lift","brand":"ARKEL","supplier":"ARKEL","value":3164.86,"sort":205},{"system":"MOT","model":"Other components","grp":"Other","hardware":"Emergency Light","spec":"","item_code":"","item_name":"","brand":"Trader","supplier":"Masen","value":null,"sort":206},{"system":"MOT","model":"Other components","grp":"Other","hardware":"Wall Mounted Fireman Switch BS152","spec":"","item_code":"409905","item_name":"Wall Mounted Fireman Switch BS152","brand":"Trader","supplier":"Masen","value":1593.11,"sort":207},{"system":"MOT","model":"Other components","grp":"Other","hardware":"Lift sense Positioning Sensor-Arkel","spec":"","item_code":"157361","item_name":"Lift sense Positioning Sensor-Arkel","brand":"ARKEL","supplier":"ARKEL","value":3554.28,"sort":208},{"system":"MOT","model":"Other components","grp":"Other","hardware":"Stop switch JTKG-01","spec":"","item_code":"230950","item_name":"Stop switch JTKG-01","brand":"Trader","supplier":"Masen","value":350.33,"sort":209},{"system":"MOT","model":"Other components","grp":"Other","hardware":"Weco Light Curtain 917A 220VAC","spec":"","item_code":"198662","item_name":"Weco Light Curtain 917A 220VAC","brand":"Weco","supplier":"Weco","value":5159.61,"sort":210},{"system":"MOT","model":"Other components","grp":"Other","hardware":"Limit Switch NC","spec":"","item_code":"183013","item_name":"Limit Switch NC","brand":"Trader","supplier":"Masen","value":218.9,"sort":211},{"system":"MOT","model":"Other components","grp":"Other","hardware":"Cross Current Fan FB-9B 220VAC","spec":"","item_code":"198661","item_name":"Cross Current Fan FB-9B 220VAC","brand":"Trader","supplier":"Masen","value":1479.37,"sort":212},{"system":"MOT","model":"Other components","grp":"Other","hardware":"LED Tube Light","spec":"","item_code":"216214","item_name":"Walton LED Tube Light WLED-T5TUBE-60WMB-10W, 2 Feet","brand":"Walton","supplier":"Walton","value":173.18,"sort":213},{"system":"MOT","model":"Other components","grp":"Other","hardware":"Intercom Set","spec":"","item_code":"124684","item_name":"Intercom Set(1 PCS for machine,1 ground floor,1 COP,1 alarm buzzer)","brand":"Trader","supplier":"Masen","value":null,"sort":214},{"system":"MOT","model":"Other components","grp":"Other","hardware":"Traveling cable","spec":"","item_code":"183001","item_name":"Travelling Cable TVVB 36 core","brand":"Trader","supplier":"Mason","value":473.66,"sort":215},{"system":"MOT","model":"Other components","grp":"Other","hardware":"Traveling cable","spec":"","item_code":"299769","item_name":"Travelling Cable 36*.75(+2*2P*0.75+CCTV)","brand":"Trader","supplier":"Mason","value":897.11,"sort":216},{"system":"MOT","model":"Other components","grp":"Other","hardware":"Led Spot light with frame-5.5W (White light )","spec":"","item_code":"","item_name":"","brand":"Trader","supplier":"Masen","value":null,"sort":217},{"system":"MOT","model":"Other components","grp":"Other","hardware":"Led Spot light with frame-5.5W (Warm light )","spec":"","item_code":"","item_name":"","brand":"Trader","supplier":"Masen","value":null,"sort":218},{"system":"MOT","model":"Other components","grp":"Other","hardware":"LED Panel Light","spec":"","item_code":"145074","item_name":"LED Panel Light WLED-PL1F1-PR24W","brand":"Transtec","supplier":"Local","value":1085.47,"sort":219},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Drive","hardware":"Drive","spec":"18 A","item_code":"428594","item_name":"Elevator Control Cabinet - Walton - 7.5 KW - CN","brand":"Monarch","supplier":"Monarch","value":137500.0,"sort":220},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Circuit Breaker","hardware":"Controller Main CB","spec":"25 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":221},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Circuit Breaker","hardware":"F0-DP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":222},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Circuit Breaker","hardware":"F1-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":223},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Circuit Breaker","hardware":"F2-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":224},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Circuit Breaker","hardware":"F3-DP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":225},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Circuit Breaker","hardware":"F4-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":226},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Circuit Breaker","hardware":"F5-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":227},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"RCCB","hardware":"Car & Shaft Line RCCB","spec":"25A-30mA","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":228},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Power Supply","hardware":"SMPS","spec":"100 W","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":229},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Transformer","hardware":"Transformer (TCO)","spec":"Transformer: TDB-1800-03, Capacity: 1735VA, Input: 360–420VAC, Input Current: 4.2A, Output: 110VDC/3A, 207VDC/3A, 110VAC/2A & 220VAC/4A, Frequency: 50/60Hz, Insulation Class: B.","item_code":"457327","item_name":"Transformer - (TDB-1800-03) - Primary - 0-360-380-400-420, Secondary 110V AC-2A, 110 V-3A DC, 220V-4A AC, 207 V DC-3A)","brand":"Monarch","supplier":"Monarch","value":6600.0,"sort":230},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Contactor","hardware":"Main Contactor (KMB)","spec":"9 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":231},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Contactor","hardware":"Main Contactor (KAY)","spec":"32 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":232},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Contactor","hardware":"Brake Contactor (KMY)","spec":"25 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":233},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Braking","hardware":"Brake Resistor","spec":"80 ohm 2.5 kw","item_code":"","item_name":"","brand":"Monarch","supplier":"Monarch","value":null,"sort":234},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"ARD","hardware":"ARD System","spec":"Ard (MCTC-ARD-C-0P8-32A-N)","item_code":"428591","item_name":"Ard (MCTC-ARD-C-0P8-32A-N)","brand":"Monarch","supplier":"Monarch","value":17667.94,"sort":235},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Battery","hardware":"Battery","spec":"Walton 9 (Ah)","item_code":"419682","item_name":"Walton Battery 12Volt ,9 Ah","brand":"Walton","supplier":"Walton","value":1320.0,"sort":236},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Control PCB","hardware":"Cartop PCB","spec":"Inspection Box - Full Set - CN","item_code":"428604","item_name":"Inspection Box PCB - (MCTC-CTB-A2S - Walton)","brand":"Monarch","supplier":"Monarch","value":4000.0,"sort":237},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Control PCB","hardware":"COP PCB","spec":"Call Card (MCTC-CCB-A)","item_code":"428673","item_name":"Call Card (MCTC-CCB-A)","brand":"Monarch","supplier":"Monarch","value":1500.0,"sort":238},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Overload System","hardware":"Lift Overload System","spec":"Micro Switch and Rubber Pad","item_code":"450592","item_name":"Overload Micro Switch with Base","brand":"Trader","supplier":"Trader","value":970.0,"sort":239},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC- PC F1-(For Endat)","item_code":"457334","item_name":"PG Card (MCTC-PG-F1)","brand":"Monarch","supplier":"Monarch","value":3484.53,"sort":240},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-E (For Sincos)","item_code":"522404","item_name":"PG Card (MCTC-PG-E)","brand":"Monarch","supplier":"Monarch","value":4035.97,"sort":241},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-A2 (For Incrimental)","item_code":"428669","item_name":"PG Card (MCTC-PG-A2)","brand":"Monarch","supplier":"Monarch","value":2362.97,"sort":242},{"system":"NICE3000+","model":"NICE3000+ 7.5 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-E6 Terminal type (For Sincos)","item_code":"457330","item_name":"PG Card (MCTC-PG-E6)","brand":"Monarch","supplier":"Monarch","value":3000.0,"sort":243},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Drive","hardware":"Drive","spec":"27 A","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":244},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Circuit Breaker","hardware":"Controller Main CB","spec":"","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":245},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Circuit Breaker","hardware":"F0-DP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":246},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Circuit Breaker","hardware":"F1-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":247},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Circuit Breaker","hardware":"F2-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":248},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Circuit Breaker","hardware":"F3-DP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":249},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Circuit Breaker","hardware":"F4-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":250},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Circuit Breaker","hardware":"F5-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":251},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"RCCB","hardware":"Car & Shaft Line RCCB","spec":"25A-30mA","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":252},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Power Supply","hardware":"SMPS","spec":"100 W","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":253},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Transformer","hardware":"Transformer (TCO)","spec":"Transformer: TDB-1800-03, Capacity: 1735VA, Input: 360–420VAC, Input Current: 4.2A, Output: 110VDC/3A, 207VDC/3A, 110VAC/2A & 220VAC/4A, Frequency: 50/60Hz, Insulation Class: B.","item_code":"457327","item_name":"Transformer - (TDB-1800-03) - Primary - 0-360-380-400-420, Secondary 110V AC-2A, 110 V-3A DC, 220V-4A AC, 207 V DC-3A)","brand":"Monarch","supplier":"Monarch","value":6600.0,"sort":254},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Contactor","hardware":"Main Contactor (KMB)","spec":"9 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":255},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Contactor","hardware":"Main Contactor (KAY)","spec":"32 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":256},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Contactor","hardware":"Brake Contactor (KMY)","spec":"","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":257},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Braking","hardware":"Brake Resistor","spec":"50 ohm 3.5kw","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":258},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"ARD","hardware":"ARD System","spec":"Ard (MCTC-ARD-C-0P8-32A-N)","item_code":"428591","item_name":"Ard (MCTC-ARD-C-0P8-32A-N)","brand":"Monarch","supplier":"Monarch","value":17667.94,"sort":259},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Battery","hardware":"Battery","spec":"Walton 7 (Ah)","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":260},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Control PCB","hardware":"Cartop PCB","spec":"Inspection Box - Full Set - CN","item_code":"428604","item_name":"Inspection Box PCB - (MCTC-CTB-A2S - Walton)","brand":"Monarch","supplier":"Monarch","value":4000.0,"sort":261},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Control PCB","hardware":"COP PCB","spec":"Call Card (MCTC-CCB-A)","item_code":"428673","item_name":"Call Card (MCTC-CCB-A)","brand":"Monarch","supplier":"Monarch","value":1500.0,"sort":262},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Overload System","hardware":"Lift Overload System","spec":"Micro Switch and Rubber Pad","item_code":"450592","item_name":"Overload Micro Switch with Base","brand":"Trader","supplier":"Trader","value":970.0,"sort":263},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC- PC F1-(For Endat)","item_code":"457334","item_name":"PG Card (MCTC-PG-F1)","brand":"Monarch","supplier":"Monarch","value":3484.53,"sort":264},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-E (For Sincos)","item_code":"522404","item_name":"PG Card (MCTC-PG-E)","brand":"Monarch","supplier":"Monarch","value":4035.97,"sort":265},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-A2 (For Incrimental)","item_code":"428669","item_name":"PG Card (MCTC-PG-A2)","brand":"Monarch","supplier":"Monarch","value":2362.97,"sort":266},{"system":"NICE3000+","model":"NICE3000+ 11 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-E6 Terminal type (For Sincos)","item_code":"457330","item_name":"PG Card (MCTC-PG-E6)","brand":"Monarch","supplier":"Monarch","value":3000.0,"sort":267},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Drive","hardware":"Drive","spec":"33 A","item_code":"428589","item_name":"Elevator Control Cabinet - Walton - 15 KW - CN","brand":"Monarch","supplier":"Monarch","value":88000.0,"sort":268},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Circuit Breaker","hardware":"Controller Main CB","spec":"40 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":269},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Circuit Breaker","hardware":"F0-DP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":270},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Circuit Breaker","hardware":"F1-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":271},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Circuit Breaker","hardware":"F2-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":272},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Circuit Breaker","hardware":"F3-DP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":273},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Circuit Breaker","hardware":"F4-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":274},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Circuit Breaker","hardware":"F5-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":275},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"RCCB","hardware":"Car & Shaft Line RCCB","spec":"25A-30mA","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":276},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Power Supply","hardware":"SMPS","spec":"100 W","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":277},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Transformer","hardware":"Transformer (TCO)","spec":"Transformer: TDB-1800-03, Capacity: 1735VA, Input: 360–420VAC, Input Current: 4.2A, Output: 110VDC/3A, 207VDC/3A, 110VAC/2A & 220VAC/4A, Frequency: 50/60Hz, Insulation Class: B.","item_code":"457327","item_name":"Transformer - (TDB-1800-03) - Primary - 0-360-380-400-420, Secondary 110V AC-2A, 110 V-3A DC, 220V-4A AC, 207 V DC-3A)","brand":"Monarch","supplier":"Monarch","value":6600.0,"sort":278},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Contactor","hardware":"Main Contactor (KMB)","spec":"9 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":279},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Contactor","hardware":"Main Contactor (KAY)","spec":"32 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":280},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Contactor","hardware":"Brake Contactor (KMY)","spec":"38 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":281},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Braking","hardware":"Brake Resistor","spec":"40 ohm 4.5 kw","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":282},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"ARD","hardware":"ARD System","spec":"Ard (MCTC-ARD-C-0P8-50A-N)","item_code":"457332","item_name":"Ard (MCTC-ARD-C-1P6-50A-N)","brand":"Monarch","supplier":"Monarch","value":26824.99,"sort":283},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Battery","hardware":"Battery","spec":"Walton 12 V-9 (Ah)","item_code":"419682","item_name":"Walton Battery 12Volt ,9 Ah","brand":"Walton","supplier":"Walton","value":1320.0,"sort":284},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Control PCB","hardware":"Cartop PCB","spec":"Inspection Box - Full Set - CN","item_code":"428604","item_name":"Inspection Box PCB - (MCTC-CTB-A2S - Walton)","brand":"Monarch","supplier":"Monarch","value":4000.0,"sort":285},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Control PCB","hardware":"COP PCB","spec":"Call Card (MCTC-CCB-A)","item_code":"428673","item_name":"Call Card (MCTC-CCB-A)","brand":"Monarch","supplier":"Monarch","value":1500.0,"sort":286},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Overload System","hardware":"Lift Overload System","spec":"Micro Switch and Rubber Pad","item_code":"450592","item_name":"Overload Micro Switch with Base","brand":"Trader","supplier":"Trader","value":970.0,"sort":287},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC- PC F1-(For Endat)","item_code":"457334","item_name":"PG Card (MCTC-PG-F1)","brand":"Monarch","supplier":"Monarch","value":3484.53,"sort":288},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-E (For Sincos)","item_code":"522404","item_name":"PG Card (MCTC-PG-E)","brand":"Monarch","supplier":"Monarch","value":4035.97,"sort":289},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-A2 (For Incrimental)","item_code":"428669","item_name":"PG Card (MCTC-PG-A2)","brand":"Monarch","supplier":"Monarch","value":2362.97,"sort":290},{"system":"NICE3000+","model":"NICE3000+ 15 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-E6 Terminal type (For Sincos)","item_code":"457330","item_name":"PG Card (MCTC-PG-E6)","brand":"Monarch","supplier":"Monarch","value":3000.0,"sort":291},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Drive","hardware":"Drive","spec":"48 A","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":292},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Circuit Breaker","hardware":"Controller Main CB","spec":"","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":293},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Circuit Breaker","hardware":"F0-DP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":294},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Circuit Breaker","hardware":"F1-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":295},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Circuit Breaker","hardware":"F2-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":296},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Circuit Breaker","hardware":"F3-DP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":297},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Circuit Breaker","hardware":"F4-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":298},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Circuit Breaker","hardware":"F5-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":299},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"RCCB","hardware":"Car & Shaft Line RCCB","spec":"25A-30mA","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":300},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Power Supply","hardware":"SMPS","spec":"100 W","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":301},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Transformer","hardware":"Transformer (TCO)","spec":"Transformer: TDB-1800-03, Capacity: 1735VA, Input: 360–420VAC, Input Current: 4.2A, Output: 110VDC/3A, 207VDC/3A, 110VAC/2A & 220VAC/4A, Frequency: 50/60Hz, Insulation Class: B.","item_code":"457327","item_name":"Transformer - (TDB-1800-03) - Primary - 0-360-380-400-420, Secondary 110V AC-2A, 110 V-3A DC, 220V-4A AC, 207 V DC-3A)","brand":"Monarch","supplier":"Monarch","value":6600.0,"sort":302},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Contactor","hardware":"Main Contactor (KMB)","spec":"9 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":303},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Contactor","hardware":"Main Contactor (KAY)","spec":"32 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":304},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Contactor","hardware":"Brake Contactor (KMY)","spec":"","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":305},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Braking","hardware":"Brake Resistor","spec":"24 ohm 6.5 kw","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":306},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"ARD","hardware":"ARD System","spec":"Ard (MCTC-ARD-C-0P8-50A-N)","item_code":"457332","item_name":"Ard (MCTC-ARD-C-1P6-50A-N)","brand":"Monarch","supplier":"Monarch","value":26824.99,"sort":307},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Battery","hardware":"Battery","spec":"Walton 12 V-9 (Ah)","item_code":"419682","item_name":"Walton Battery 12Volt ,9 Ah","brand":"Walton","supplier":"Walton","value":1320.0,"sort":308},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Control PCB","hardware":"Cartop PCB","spec":"Inspection Box - Full Set - CN","item_code":"428604","item_name":"Inspection Box PCB - (MCTC-CTB-A2S - Walton)","brand":"Monarch","supplier":"Monarch","value":4000.0,"sort":309},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Control PCB","hardware":"COP PCB","spec":"Call Card (MCTC-CCB-A)","item_code":"428673","item_name":"Call Card (MCTC-CCB-A)","brand":"Monarch","supplier":"Monarch","value":1500.0,"sort":310},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Overload System","hardware":"Lift Overload System","spec":"Micro Switch and Rubber Pad","item_code":"450592","item_name":"Overload Micro Switch with Base","brand":"Trader","supplier":"Trader","value":970.0,"sort":311},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC- PC F1-(For Endat)","item_code":"457334","item_name":"PG Card (MCTC-PG-F1)","brand":"Monarch","supplier":"Monarch","value":3484.53,"sort":312},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-E (For Sincos)","item_code":"522404","item_name":"PG Card (MCTC-PG-E)","brand":"Monarch","supplier":"Monarch","value":4035.97,"sort":313},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-A2 (For Incrimental)","item_code":"428669","item_name":"PG Card (MCTC-PG-A2)","brand":"Monarch","supplier":"Monarch","value":2362.97,"sort":314},{"system":"NICE3000+","model":"NICE3000+ 22 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-E6 Terminal type (For Sincos)","item_code":"457330","item_name":"PG Card (MCTC-PG-E6)","brand":"Monarch","supplier":"Monarch","value":3000.0,"sort":315},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Drive","hardware":"Drive","spec":"60 A","item_code":"500833","item_name":"Elevator Control Cabinet - Walton - 30 KW - CN","brand":"Monarch","supplier":"Monarch","value":150000.0,"sort":316},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Circuit Breaker","hardware":"Controller Main CB","spec":"63 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":317},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Circuit Breaker","hardware":"F0-DP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":318},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Circuit Breaker","hardware":"F1-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":319},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Circuit Breaker","hardware":"F2-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":320},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Circuit Breaker","hardware":"F3-DP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":321},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Circuit Breaker","hardware":"F4-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":322},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Circuit Breaker","hardware":"F5-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":323},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"RCCB","hardware":"Car & Shaft Line RCCB","spec":"25A-30mA","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":324},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Power Supply","hardware":"SMPS","spec":"100 W","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":325},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Transformer","hardware":"Transformer (TCO)","spec":"Transformer: TDB-1800-03, Capacity: 1735VA, Input: 360–420VAC, Input Current: 4.2A, Output: 110VDC/3A, 207VDC/3A, 110VAC/2A & 220VAC/4A, Frequency: 50/60Hz, Insulation Class: B.","item_code":"457327","item_name":"Transformer - (TDB-1800-03) - Primary - 0-360-380-400-420, Secondary 110V AC-2A, 110 V-3A DC, 220V-4A AC, 207 V DC-3A)","brand":"Monarch","supplier":"Monarch","value":6600.0,"sort":326},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Contactor","hardware":"Main Contactor (KMB)","spec":"9 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":327},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Contactor","hardware":"Main Contactor (KAY)","spec":"32 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":328},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Contactor","hardware":"Brake Contactor (KMY)","spec":"65 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":329},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Braking","hardware":"Brake Resistor","spec":"20 ohm 9 kw","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":330},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"ARD","hardware":"ARD System","spec":"Ard (MCTC-ARD-C-1P6-80A-N)","item_code":"428593","item_name":"Ard (MCTC-ARD-C-1P6-80A-N)","brand":"Monarch","supplier":"Monarch","value":null,"sort":331},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Battery","hardware":"Battery","spec":"Walton 12 V-9 (Ah)","item_code":"419682","item_name":"Walton Battery 12Volt ,9 Ah","brand":"Walton","supplier":"Walton","value":1320.0,"sort":332},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Control PCB","hardware":"Cartop PCB","spec":"Inspection Box - Full Set - CN","item_code":"428604","item_name":"Inspection Box PCB - (MCTC-CTB-A2S - Walton)","brand":"Monarch","supplier":"Monarch","value":4000.0,"sort":333},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Control PCB","hardware":"COP PCB","spec":"Call Card (MCTC-CCB-A)","item_code":"428673","item_name":"Call Card (MCTC-CCB-A)","brand":"Monarch","supplier":"Monarch","value":1500.0,"sort":334},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Overload System","hardware":"Lift Overload System","spec":"Micro Switch and Rubber Pad","item_code":"450592","item_name":"Overload Micro Switch with Base","brand":"Trader","supplier":"Trader","value":970.0,"sort":335},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC- PC F1-(For Endat)","item_code":"457334","item_name":"PG Card (MCTC-PG-F1)","brand":"Monarch","supplier":"Monarch","value":3484.53,"sort":336},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-E (For Sincos)","item_code":"522404","item_name":"PG Card (MCTC-PG-E)","brand":"Monarch","supplier":"Monarch","value":4035.97,"sort":337},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-A2 (For Incrimental)","item_code":"428669","item_name":"PG Card (MCTC-PG-A2)","brand":"Monarch","supplier":"Monarch","value":2362.97,"sort":338},{"system":"NICE3000+","model":"NICE3000+ 30 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-E6 Terminal type (For Sincos)","item_code":"457330","item_name":"PG Card (MCTC-PG-E6)","brand":"Monarch","supplier":"Monarch","value":3000.0,"sort":339},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Drive","hardware":"Drive","spec":"75 A","item_code":"457333","item_name":"Elevator Control Cabinet - Walton - 37 KW - CN","brand":"Monarch","supplier":"Monarch","value":165500.0,"sort":340},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Circuit Breaker","hardware":"Controller Main CB","spec":"80 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":341},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Circuit Breaker","hardware":"F0-DP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":342},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Circuit Breaker","hardware":"F1-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":343},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Circuit Breaker","hardware":"F2-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":344},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Circuit Breaker","hardware":"F3-DP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":345},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Circuit Breaker","hardware":"F4-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":346},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Circuit Breaker","hardware":"F5-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":347},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"RCCB","hardware":"Car & Shaft Line RCCB","spec":"25A-30mA","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":348},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Power Supply","hardware":"SMPS","spec":"100 W","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":349},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Transformer","hardware":"Transformer (TCO)","spec":"Transformer: TDB-1800-03, Capacity: 1735VA, Input: 360–420VAC, Input Current: 4.2A, Output: 110VDC/3A, 207VDC/3A, 110VAC/2A & 220VAC/4A, Frequency: 50/60Hz, Insulation Class: B.","item_code":"457327","item_name":"Transformer - (TDB-1800-03) - Primary - 0-360-380-400-420, Secondary 110V AC-2A, 110 V-3A DC, 220V-4A AC, 207 V DC-3A)","brand":"Monarch","supplier":"Monarch","value":6600.0,"sort":350},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Contactor","hardware":"Main Contactor (KMB)","spec":"9 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":351},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Contactor","hardware":"Main Contactor (KAY)","spec":"32 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":352},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Contactor","hardware":"Brake Contactor (KMY)","spec":"80 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":353},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Braking","hardware":"Brake Resistor","spec":"15 ohm 11 kw","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":354},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"ARD","hardware":"ARD System","spec":"Ard (MCTC-ARD-C-1P6-80A-N)","item_code":"428593","item_name":"Ard (MCTC-ARD-C-1P6-80A-N)","brand":"Monarch","supplier":"Monarch","value":null,"sort":355},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Battery","hardware":"Battery","spec":"Walton 12 V-9 (Ah)","item_code":"419682","item_name":"Walton Battery 12Volt ,9 Ah","brand":"Walton","supplier":"Walton","value":1320.0,"sort":356},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Control PCB","hardware":"Cartop PCB","spec":"Inspection Box - Full Set - CN","item_code":"428604","item_name":"Inspection Box PCB - (MCTC-CTB-A2S - Walton)","brand":"Monarch","supplier":"Monarch","value":4000.0,"sort":357},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Control PCB","hardware":"COP PCB","spec":"Call Card (MCTC-CCB-A)","item_code":"428673","item_name":"Call Card (MCTC-CCB-A)","brand":"Monarch","supplier":"Monarch","value":1500.0,"sort":358},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Overload System","hardware":"Lift Overload System","spec":"Micro Switch and Rubber Pad","item_code":"450592","item_name":"Overload Micro Switch with Base","brand":"Trader","supplier":"Trader","value":970.0,"sort":359},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC- PC F1-(For Endat)","item_code":"457334","item_name":"PG Card (MCTC-PG-F1)","brand":"Monarch","supplier":"Monarch","value":3484.53,"sort":360},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-E (For Sincos)","item_code":"522404","item_name":"PG Card (MCTC-PG-E)","brand":"Monarch","supplier":"Monarch","value":4035.97,"sort":361},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-A2 (For Incrimental)","item_code":"428669","item_name":"PG Card (MCTC-PG-A2)","brand":"Monarch","supplier":"Monarch","value":2362.97,"sort":362},{"system":"NICE3000+","model":"NICE3000+ 37 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-E6 Terminal type (For Sincos)","item_code":"457330","item_name":"PG Card (MCTC-PG-E6)","brand":"Monarch","supplier":"Monarch","value":3000.0,"sort":363},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Drive","hardware":"Drive","spec":"91 A","item_code":"482295","item_name":"Elevator Control Cabinet 45 KW - Walton - CN","brand":"Monarch","supplier":"Monarch","value":185000.0,"sort":364},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Circuit Breaker","hardware":"Controller Main CB","spec":"","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":365},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Circuit Breaker","hardware":"F0-DP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":366},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Circuit Breaker","hardware":"F1-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":367},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Circuit Breaker","hardware":"F2-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":368},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Circuit Breaker","hardware":"F3-DP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":369},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Circuit Breaker","hardware":"F4-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":370},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Circuit Breaker","hardware":"F5-SP Output CB","spec":"10 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":371},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"RCCB","hardware":"Car & Shaft Line RCCB","spec":"25A-30mA","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":372},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Power Supply","hardware":"SMPS","spec":"100 W","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":373},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Transformer","hardware":"Transformer (TCO)","spec":"Transformer: TDB-1800-03, Capacity: 1735VA, Input: 360–420VAC, Input Current: 4.2A, Output: 110VDC/3A, 207VDC/3A, 110VAC/2A & 220VAC/4A, Frequency: 50/60Hz, Insulation Class: B.","item_code":"457327","item_name":"Transformer - (TDB-1800-03) - Primary - 0-360-380-400-420, Secondary 110V AC-2A, 110 V-3A DC, 220V-4A AC, 207 V DC-3A)","brand":"Monarch","supplier":"Monarch","value":6600.0,"sort":374},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Contactor","hardware":"Main Contactor (KMB)","spec":"9 A","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":375},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Contactor","hardware":"Main Contactor (KAY)","spec":"","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":376},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Contactor","hardware":"Brake Contactor (KMY)","spec":"","item_code":"","item_name":"","brand":"Schneider","supplier":"Schneider","value":null,"sort":377},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Braking","hardware":"Brake Resistor","spec":"","item_code":"","item_name":"","brand":"","supplier":"","value":null,"sort":378},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"ARD","hardware":"ARD System","spec":"Ard (MCTC-ARD-C-1P6-80A-N)","item_code":"428593","item_name":"Ard (MCTC-ARD-C-1P6-80A-N)","brand":"Monarch","supplier":"Monarch","value":null,"sort":379},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Battery","hardware":"Battery","spec":"Walton 12 V-9 (Ah)","item_code":"419682","item_name":"Walton Battery 12Volt ,9 Ah","brand":"Walton","supplier":"Walton","value":1320.0,"sort":380},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Control PCB","hardware":"Cartop PCB","spec":"Inspection Box - Full Set - CN","item_code":"428604","item_name":"Inspection Box PCB - (MCTC-CTB-A2S - Walton)","brand":"Monarch","supplier":"Monarch","value":4000.0,"sort":381},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Control PCB","hardware":"COP PCB","spec":"Call Card (MCTC-CCB-A)","item_code":"428673","item_name":"Call Card (MCTC-CCB-A)","brand":"Monarch","supplier":"Monarch","value":1500.0,"sort":382},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Overload System","hardware":"Lift Overload System","spec":"Micro Switch and Rubber Pad","item_code":"450592","item_name":"Overload Micro Switch with Base","brand":"Trader","supplier":"Trader","value":970.0,"sort":383},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC- PC F1-(For Endat)","item_code":"457334","item_name":"PG Card (MCTC-PG-F1)","brand":"Monarch","supplier":"Monarch","value":3484.53,"sort":384},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-E (For Sincos)","item_code":"522404","item_name":"PG Card (MCTC-PG-E)","brand":"Monarch","supplier":"Monarch","value":4035.97,"sort":385},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-A2 (For Incrimental)","item_code":"428669","item_name":"PG Card (MCTC-PG-A2)","brand":"Monarch","supplier":"Monarch","value":2362.97,"sort":386},{"system":"NICE3000+","model":"NICE3000+ 45 kW","grp":"Control PCB","hardware":"Encoder Card","spec":"MCTC-PG-E6 Terminal type (For Sincos)","item_code":"457330","item_name":"PG Card (MCTC-PG-E6)","brand":"Monarch","supplier":"Monarch","value":3000.0,"sort":387},{"system":"NICE3000+","model":"LOP","grp":"LOP","hardware":"D634S-Flat Model","spec":"","item_code":"428693","item_name":"Wall Mounted LOP - (MORD10-ZX-GJP, D634S, Silver Mirror, Up & Down)","brand":"MONARCH","supplier":"MONARCH","value":1468.95,"sort":388},{"system":"NICE3000+","model":"LOP","grp":"LOP","hardware":"D634S-Curve Model","spec":"","item_code":"","item_name":"","brand":"MONARCH","supplier":"MONARCH","value":null,"sort":389},{"system":"NICE3000+","model":"LOP","grp":"LOP","hardware":"D634S-Black Model","spec":"","item_code":"","item_name":"","brand":"MONARCH","supplier":"MONARCH","value":null,"sort":390},{"system":"NICE3000+","model":"COP","grp":"COP Display","hardware":"MCTC-T647S","spec":"","item_code":"506101","item_name":"7 inch TFT picture Display(MCTC-HCB-T647)Monarch","brand":"MONARCH","supplier":"MONARCH","value":5957.27,"sort":391},{"system":"NICE3000+","model":"COP","grp":"COP Button","hardware":"A18-White","spec":"","item_code":"417266","item_name":"Button A18 with Cable - White Color","brand":"SIGHTFLY","supplier":"SIGHTFLY","value":398.42,"sort":392},{"system":"NICE3000+","model":"COP","grp":"COP Faceplate","hardware":"Hairline","spec":"","item_code":"","item_name":"Hairline","brand":"","supplier":"","value":null,"sort":393},{"system":"NICE3000+","model":"COP","grp":"COP Display","hardware":"MCTC-M618S","spec":"","item_code":"524653","item_name":"8-inch video display(MCTC-HCB-M618S)","brand":"MONARCH","supplier":"MONARCH","value":17315.59,"sort":394},{"system":"NICE3000+","model":"COP","grp":"COP Button","hardware":"A18-Blue","spec":"","item_code":"","item_name":"","brand":"SIGHTFLY","supplier":"SIGHTFLY","value":null,"sort":395},{"system":"NICE3000+","model":"COP","grp":"COP Faceplate","hardware":"Silver Mirror","spec":"","item_code":"","item_name":"Silver Mirror","brand":"","supplier":"","value":null,"sort":396},{"system":"NICE3000+","model":"COP","grp":"COP Button","hardware":"MA1H00-Red","spec":"","item_code":"239120","item_name":"MA1H00 Pushbutton B. White letters,Red illumination, with braille, 24VDC With 1 meter wire","brand":"BST","supplier":"BST","value":318.2,"sort":397},{"system":"NICE3000+","model":"COP","grp":"COP Faceplate","hardware":"Golden Mirror","spec":"","item_code":"","item_name":"Golden Mirror","brand":"","supplier":"","value":null,"sort":398},{"system":"NICE3000+","model":"COP","grp":"COP Button","hardware":"MA1H00-blue","spec":"","item_code":"","item_name":"","brand":"BST","supplier":"BST","value":null,"sort":399},{"system":"NICE3000+","model":"Transom","grp":"Transom Display","hardware":"6.4 inch LED","spec":"","item_code":"506099","item_name":"6.4 inch LED segement display(MCTC-HCB-D636)Monarch","brand":"MONARCH","supplier":"MONARCH","value":2128.63,"sort":400},{"system":"NICE3000+","model":"Other components","grp":"Other","hardware":"Emergency Light","spec":"","item_code":"","item_name":"","brand":"Trader","supplier":"Masen","value":null,"sort":401},{"system":"NICE3000+","model":"Other components","grp":"Other","hardware":"Wall Mounted Fireman Switch BS152","spec":"","item_code":"409905","item_name":"Wall Mounted Fireman Switch BS152","brand":"Trader","supplier":"Masen","value":1593.11,"sort":402},{"system":"NICE3000+","model":"Other components","grp":"Other","hardware":"Lift sense Positioning Sensor-Arkel","spec":"","item_code":"157361","item_name":"Lift sense Positioning Sensor-Arkel","brand":"ARKEL","supplier":"ARKEL","value":3554.28,"sort":403},{"system":"NICE3000+","model":"Other components","grp":"Other","hardware":"Stop switch JTKG-01","spec":"","item_code":"230950","item_name":"Stop switch JTKG-01","brand":"Trader","supplier":"Masen","value":350.33,"sort":404},{"system":"NICE3000+","model":"Other components","grp":"Other","hardware":"Weco Light Curtain 917A 220VAC","spec":"","item_code":"198662","item_name":"Weco Light Curtain 917A 220VAC","brand":"Weco","supplier":"Weco","value":5159.61,"sort":405},{"system":"NICE3000+","model":"Other components","grp":"Other","hardware":"Limit Switch NC","spec":"","item_code":"183013","item_name":"Limit Switch NC","brand":"Trader","supplier":"Masen","value":218.9,"sort":406},{"system":"NICE3000+","model":"Other components","grp":"Other","hardware":"Cross Current Fan FB-9B 220VAC","spec":"","item_code":"198661","item_name":"Cross Current Fan FB-9B 220VAC","brand":"Trader","supplier":"Masen","value":1479.37,"sort":407},{"system":"NICE3000+","model":"Other components","grp":"Other","hardware":"LED Tube Light","spec":"","item_code":"216214","item_name":"Walton LED Tube Light WLED-T5TUBE-60WMB-10W, 2 Feet","brand":"Walton","supplier":"Walton","value":173.18,"sort":408},{"system":"NICE3000+","model":"Other components","grp":"Other","hardware":"Intercom Set","spec":"","item_code":"124684","item_name":"Intercom Set(1 PCS for machine,1 ground floor,1 COP,1 alarm buzzer)","brand":"Trader","supplier":"Masen","value":null,"sort":409},{"system":"NICE3000+","model":"Other components","grp":"Other","hardware":"Traveling cable","spec":"","item_code":"317400","item_name":"Travelling Cable 28X0.75 RM, 300/500 V","brand":"Walton","supplier":"Walton","value":712.79,"sort":410},{"system":"NICE3000+","model":"Other components","grp":"Other","hardware":"Traveling cable","spec":"","item_code":"299769","item_name":"Travelling Cable 36*.75(+2*2P*0.75+CCTV)","brand":"Trader","supplier":"Mason","value":897.11,"sort":411},{"system":"NICE3000+","model":"Other components","grp":"Other","hardware":"Led Spot light with frame-5.5W (White light )","spec":"","item_code":"","item_name":"","brand":"Trader","supplier":"Masen","value":null,"sort":412},{"system":"NICE3000+","model":"Other components","grp":"Other","hardware":"Led Spot light with frame-5.5W (Warm light )","spec":"","item_code":"","item_name":"","brand":"Trader","supplier":"Masen","value":null,"sort":413},{"system":"NICE3000+","model":"Other components","grp":"Other","hardware":"LED Panel Light","spec":"","item_code":"145074","item_name":"LED Panel Light WLED-PL1F1-PR24W","brand":"Transtec","supplier":"Local","value":1085.47,"sort":414}]$seed$::jsonb) as x(system text,model text,grp text,hardware text,spec text,
  item_code text,item_name text,brand text,supplier text,value numeric,sort integer)
where not exists (select 1 from wlf_private.hw_catalogue where system in ('MOT','NICE3000+'));

-- AVR: one category, eight sizes, ten blank rows each (to be filled by the Super Admin)
insert into wlf_private.hw_catalogue(system,model,grp,sort)
select 'AVR','AVR '||k||' KVA','AVR',n
from unnest(array[15,20,30,40,60,80,100,120]) k, generate_series(1,10) n
where not exists (select 1 from wlf_private.hw_catalogue where system='AVR');

-- ---------------------------------------------------------------- damage demand: catalogue link
alter table wlf_private.damage_demands
  add column if not exists component_model text,
  add column if not exists supplier text,
  add column if not exists brand text,
  add column if not exists catalog_id uuid;

-- ---------------------------------------------------------------- QMS lift records
create table if not exists wlf_private.qms_lifts(
  id uuid primary key,
  lift_id text not null check (length(btrim(lift_id)) between 1 and 80),
  project text not null check (length(btrim(project)) between 1 and 180),
  address text not null default '' check (length(address)<=240),
  delivery_date date,
  motor_type text not null default '' check (length(motor_type)<=40),
  lift_type text not null default '' check (length(lift_type)<=40),
  system text not null default '' check (length(system)<=60),
  controller_model text not null default '' check (length(controller_model)<=80),
  serials jsonb not null default '{}',
  selection jsonb,
  parts jsonb not null default '[]',
  created_by uuid not null,
  created_name text not null default '',
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_name text not null default '',
  updated_at timestamptz not null default now(),
  revision integer not null default 1,
  history jsonb not null default '[]',
  deleted_at timestamptz,
  deleted_by uuid
);
create unique index if not exists qms_lifts_lift_unique on wlf_private.qms_lifts(lower(btrim(lift_id))) where deleted_at is null;
create index if not exists qms_lifts_project_idx on wlf_private.qms_lifts(lower(project)) where deleted_at is null;
alter table wlf_private.qms_lifts enable row level security;
revoke all on wlf_private.qms_lifts from public, anon, authenticated;

-- ---------------------------------------------------------------- helpers
create or replace function wlf_private.hw_has(key text) returns boolean
language sql stable security definer set search_path='' as $$
  select coalesce((select status='Approved' and (role='Super Admin' or key=any(permissions))
    from public.wlf_profiles where id=auth.uid()),false)
$$;

create or replace function wlf_private.hw_row(r wlf_private.hw_catalogue) returns jsonb
language sql immutable set search_path='' as $$
  select jsonb_build_object('id',r.id,'system',r.system,'model',r.model,'grp',r.grp,'hardware',r.hardware,
    'spec',r.spec,'itemCode',r.item_code,'itemName',r.item_name,'brand',r.brand,'supplier',r.supplier,
    'value',r.value,'sort',r.sort,'revision',r.revision)
$$;

create or replace function wlf_private.hw_clean(v text, max integer, label text) returns text
language plpgsql immutable set search_path='' as $$
declare t text := btrim(coalesce(v,''));
begin
  if length(t)>max then raise exception '% is too long (maximum % characters).',label,max; end if;
  return t;
end
$$;

create or replace function wlf_private.qms_lift_view(r wlf_private.qms_lifts, detailed boolean) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare base jsonb;
begin
  base := jsonb_build_object('id',r.id,'liftId',r.lift_id,'project',r.project,'deliveryDate',r.delivery_date,
    'system',r.system,'controllerModel',r.controller_model,'updatedAt',r.updated_at,'updatedName',r.updated_name,
    'createdName',r.created_name,'revision',r.revision);
  if detailed then
    base := base || jsonb_build_object('address',r.address,'motorType',r.motor_type,'liftType',r.lift_type,
      'serials',r.serials,'selection',r.selection,'parts',r.parts,'history',r.history,'createdAt',r.created_at,
      'canEdit',wlf_private.hw_has('qms:edit'),'canDelete',wlf_private.hw_has('qms:delete'));
  end if;
  return base;
end
$$;

-- ---------------------------------------------------------------- API
create or replace function wlf_private.hw_api(a text, p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  u public.wlf_profiles := wlf_private.me();
  can_read boolean := wlf_private.hw_has('catalogue:edit') or wlf_private.hw_has('qms:components') or wlf_private.hw_has('damage:demand') or u.role='R&I';
  can_edit boolean := wlf_private.hw_has('catalogue:edit');
  r wlf_private.hw_catalogue;
  q wlf_private.qms_lifts;
  rows jsonb;
  n integer;
  rev integer;
  sys text; mdl text;
  it jsonb;
  c wlf_private.hw_catalogue;
  snap jsonb := '[]';
  changes text[] := '{}';
  who text := coalesce(nullif(u.name,''),u.email);
  lid text; term text; code_term text;
  sections text[] := array['control','lop','cop','faceplate','transom','cable','other','avr'];
begin
  if u.id is null or u.status<>'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;

  -- ---- catalogue (read)
  if a='getCatalogue' then
    if not can_read then raise exception 'Hardware Catalogue access required.'; end if;
    select coalesce(jsonb_agg(wlf_private.hw_row(x) order by x.system,x.model,x.sort,x.created_at),'[]') into rows
      from wlf_private.hw_catalogue x where x.deleted_at is null;
    return jsonb_build_object('rows',rows,'canEdit',can_edit,
      'map',coalesce((select jsonb_agg(jsonb_build_object('keyword',keyword,'groups',groups) order by keyword) from wlf_private.hw_suggest),'[]'));
  end if;

  -- ---- catalogue (write)
  if a in ('saveCatalogueRow','deleteCatalogueRow','newCatalogueModel','renameCatalogueModel','deleteCatalogueModel','importCatalogue','saveCatalogueMap') then
    if not can_edit then raise exception 'Hardware Catalogue edit permission required.'; end if;
  end if;

  if a='saveCatalogueRow' then
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'model',80,'Model');
    if sys='' or mdl='' then raise exception 'Select the control system and model.'; end if;
    if coalesce(p->>'value','')<>'' and (p->>'value') !~ '^[0-9]{1,12}([.][0-9]{1,2})?$' then raise exception 'Value must be a number.'; end if;
    if nullif(p->>'id','') is not null then
      select * into r from wlf_private.hw_catalogue where id=(p->>'id')::uuid and deleted_at is null for update;
      if not found then raise exception 'This row was deleted. Refresh the catalogue.'; end if;
      if r.revision is distinct from (p->>'revision')::integer then raise exception 'CONFLICT: This row was changed by someone else. Refresh and try again.'; end if;
      update wlf_private.hw_catalogue set system=sys,model=mdl,grp=wlf_private.hw_clean(p->>'grp',80,'Group'),
        hardware=wlf_private.hw_clean(p->>'hardware',160,'Hardware'),spec=wlf_private.hw_clean(p->>'spec',240,'Spec'),
        item_code=wlf_private.hw_clean(p->>'itemCode',60,'Item code'),item_name=wlf_private.hw_clean(p->>'itemName',240,'Item name'),
        brand=wlf_private.hw_clean(p->>'brand',80,'Brand'),supplier=wlf_private.hw_clean(p->>'supplier',80,'Supplier'),
        value=nullif(p->>'value','')::numeric,revision=revision+1,updated_at=now(),updated_by=u.id
        where id=r.id returning * into r;
    else
      insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,updated_by)
      values(sys,mdl,wlf_private.hw_clean(p->>'grp',80,'Group'),wlf_private.hw_clean(p->>'hardware',160,'Hardware'),
        wlf_private.hw_clean(p->>'spec',240,'Spec'),wlf_private.hw_clean(p->>'itemCode',60,'Item code'),
        wlf_private.hw_clean(p->>'itemName',240,'Item name'),wlf_private.hw_clean(p->>'brand',80,'Brand'),
        wlf_private.hw_clean(p->>'supplier',80,'Supplier'),nullif(p->>'value','')::numeric,
        coalesce((select max(sort) from wlf_private.hw_catalogue where system=sys and model=mdl and deleted_at is null),0)+1,u.id)
      returning * into r;
    end if;
    return wlf_private.hw_row(r);
  end if;

  if a='deleteCatalogueRow' then
    update wlf_private.hw_catalogue set deleted_at=now(),updated_at=now(),updated_by=u.id,revision=revision+1
      where id=(p->>'id')::uuid and deleted_at is null;
    return jsonb_build_object('ok',true);
  end if;

  if a='newCatalogueModel' then
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'model',80,'Model');
    if sys='' or mdl='' then raise exception 'Enter the control system and the new model name.'; end if;
    if exists(select 1 from wlf_private.hw_catalogue where lower(system)=lower(sys) and lower(model)=lower(mdl) and deleted_at is null) then
      raise exception 'This model already exists in the catalogue.'; end if;
    if nullif(p->>'copyFrom','') is not null then
      insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,updated_by)
      select sys,mdl,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,u.id
        from wlf_private.hw_catalogue where system=sys and model=p->>'copyFrom' and deleted_at is null;
      get diagnostics n = row_count;
    else
      insert into wlf_private.hw_catalogue(system,model,grp,sort,updated_by)
        select sys,mdl,case when upper(sys)='AVR' then 'AVR' else '' end,g,u.id from generate_series(1,6) g;
      n := 6;
    end if;
    return jsonb_build_object('ok',true,'rows',n);
  end if;

  if a='renameCatalogueModel' then
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'to',80,'Model');
    if mdl='' then raise exception 'Enter the new model name.'; end if;
    if exists(select 1 from wlf_private.hw_catalogue where system=sys and model=mdl and deleted_at is null) then
      raise exception 'A model with this name already exists.'; end if;
    update wlf_private.hw_catalogue set model=mdl,updated_at=now(),updated_by=u.id,revision=revision+1
      where system=sys and model=p->>'from' and deleted_at is null;
    return jsonb_build_object('ok',true);
  end if;

  if a='deleteCatalogueModel' then
    update wlf_private.hw_catalogue set deleted_at=now(),updated_at=now(),updated_by=u.id,revision=revision+1
      where system=p->>'system' and model=p->>'model' and deleted_at is null;
    get diagnostics n = row_count;
    return jsonb_build_object('ok',true,'rows',n);
  end if;

  if a='importCatalogue' then
    if jsonb_typeof(p->'rows')<>'array' or jsonb_array_length(p->'rows')=0 then raise exception 'No rows to import.'; end if;
    if jsonb_array_length(p->'rows')>2000 then raise exception 'Import at most 2000 rows at a time.'; end if;
    n := 0;
    for it in select * from jsonb_array_elements(p->'rows') loop
      sys := wlf_private.hw_clean(it->>'system',60,'Control system'); mdl := wlf_private.hw_clean(it->>'model',80,'Model');
      if sys='' or mdl='' then continue; end if;
      insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,updated_by)
      values(sys,mdl,wlf_private.hw_clean(it->>'grp',80,'Group'),wlf_private.hw_clean(it->>'hardware',160,'Hardware'),
        wlf_private.hw_clean(it->>'spec',240,'Spec'),wlf_private.hw_clean(it->>'itemCode',60,'Item code'),
        wlf_private.hw_clean(it->>'itemName',240,'Item name'),wlf_private.hw_clean(it->>'brand',80,'Brand'),
        wlf_private.hw_clean(it->>'supplier',80,'Supplier'),
        case when coalesce(it->>'value','') ~ '^[0-9]{1,12}([.][0-9]{1,2})?$' then (it->>'value')::numeric end,
        coalesce((select max(sort) from wlf_private.hw_catalogue where system=sys and model=mdl and deleted_at is null),0)+1,u.id);
      n := n+1;
    end loop;
    return jsonb_build_object('ok',true,'imported',n);
  end if;

  if a='saveCatalogueMap' then
    if jsonb_typeof(p->'rows')<>'array' or jsonb_array_length(p->'rows')>200 then raise exception 'Invalid suggestion list.'; end if;
    delete from wlf_private.hw_suggest where true;
    for it in select * from jsonb_array_elements(p->'rows') loop
      if btrim(coalesce(it->>'keyword',''))='' then continue; end if;
      insert into wlf_private.hw_suggest(keyword,groups)
        values(lower(btrim(it->>'keyword')),coalesce((select array_agg(btrim(g)) from jsonb_array_elements_text(it->'groups') g where btrim(g)<>''),'{}'))
        on conflict (keyword) do update set groups=excluded.groups;
    end loop;
    return jsonb_build_object('ok',true);
  end if;

  -- ---- QMS lift records
  if a in ('getQmsLifts','getQmsLift','saveQmsLift','deleteQmsLift') then
    if not wlf_private.hw_has('qms:components') then raise exception 'QMS access required.'; end if;
  end if;

  if a='getQmsLifts' then
    term := lower(btrim(coalesce(p->>'liftId',''))); lid := lower(btrim(coalesce(p->>'project','')));
    code_term := lower(btrim(coalesce(p->>'itemCode','')));
    select coalesce(jsonb_agg(wlf_private.qms_lift_view(x,coalesce((p->>'full')::boolean,false)) order by x.updated_at desc),'[]') into rows
    from (select * from wlf_private.qms_lifts z where z.deleted_at is null
      and (term='' or lower(z.lift_id) like '%'||term||'%')
      and (lid='' or lower(z.project) like '%'||lid||'%')
      and (code_term='' or exists(select 1 from jsonb_array_elements(z.parts) pp
           where lower(pp->>'code')=code_term or lower(pp->>'name') like '%'||code_term||'%'))
      order by z.updated_at desc limit case when coalesce((p->>'full')::boolean,false) then 300 else 60 end) x;
    return jsonb_build_object('rows',rows);
  end if;

  if a='getQmsLift' then
    select * into q from wlf_private.qms_lifts where id=(p->>'id')::uuid and deleted_at is null;
    if not found then raise exception 'This lift record was not found.'; end if;
    return wlf_private.qms_lift_view(q,true);
  end if;

  if a='deleteQmsLift' then
    if not wlf_private.hw_has('qms:delete') then raise exception 'QMS delete permission required.'; end if;
    update wlf_private.qms_lifts set deleted_at=now(),deleted_by=u.id,revision=revision+1,
      history=history||jsonb_build_array(jsonb_build_object('at',now(),'by',who,'action','deleted'))
      where id=(p->>'id')::uuid and deleted_at is null;
    return jsonb_build_object('ok',true);
  end if;

  if a='saveQmsLift' then
    lid := wlf_private.hw_clean(p->>'liftId',80,'Lift ID');
    if lid='' then raise exception 'Enter the Lift ID.'; end if;
    if wlf_private.hw_clean(p->>'project',180,'Project name')='' then raise exception 'Enter the project name.'; end if;
    if coalesce(p->>'deliveryDate','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Select the delivery date.'; end if;
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'controllerModel',80,'Controller model');
    if sys='' or mdl='' then raise exception 'Select the control system and the controller model.'; end if;
    if jsonb_typeof(coalesce(p->'items','[]'))<>'array' or jsonb_array_length(coalesce(p->'items','[]'))>300 then raise exception 'Too many components selected.'; end if;
    if octet_length(coalesce(p->'selection','{}')::text)>60000 then raise exception 'Motor selection data is too large.'; end if;
    if jsonb_typeof(coalesce(p->'serials','{}'))<>'object' then raise exception 'Invalid serial numbers.'; end if;
    for it in select * from jsonb_array_elements(coalesce(p->'items','[]')) loop
      if not (it->>'section' = any(sections)) then raise exception 'Invalid component section.'; end if;
      select * into c from wlf_private.hw_catalogue where id=(it->>'catalogueId')::uuid;
      if not found then raise exception 'A selected component is no longer in the catalogue. Reload the form.'; end if;
      snap := snap||jsonb_build_array(jsonb_build_object('section',it->>'section','system',c.system,'model',c.model,'grp',c.grp,
        'hardware',c.hardware,'spec',c.spec,'code',c.item_code,'name',c.item_name,'brand',c.brand,'supplier',c.supplier,
        'value',c.value,'serial',left(btrim(coalesce(it->>'serial','')),80),'catalogueId',c.id));
    end loop;

    select * into q from wlf_private.qms_lifts where id=(p->>'id')::uuid for update;
    if not found then
      if not wlf_private.hw_has('qms:components') then raise exception 'QMS access required.'; end if;
      if exists(select 1 from wlf_private.qms_lifts where lower(btrim(lift_id))=lower(lid) and deleted_at is null) then
        raise exception 'This Lift ID already exists. Search it in QMS Data and edit that record.'; end if;
      insert into wlf_private.qms_lifts(id,lift_id,project,address,delivery_date,motor_type,lift_type,system,controller_model,
        serials,selection,parts,created_by,created_name,updated_by,updated_name,history)
      values((p->>'id')::uuid,lid,wlf_private.hw_clean(p->>'project',180,'Project name'),wlf_private.hw_clean(p->>'address',240,'Address'),
        (p->>'deliveryDate')::date,wlf_private.hw_clean(p->>'motorType',40,'Motor type'),wlf_private.hw_clean(p->>'liftType',40,'Lift type'),
        sys,mdl,coalesce(p->'serials','{}'),p->'selection',snap,u.id,who,u.id,who,
        jsonb_build_array(jsonb_build_object('at',now(),'by',who,'action','created')))
      returning * into q;
    else
      if q.deleted_at is not null then raise exception 'This lift record was deleted.'; end if;
      if not wlf_private.hw_has('qms:edit') then raise exception 'QMS edit permission required.'; end if;
      if q.revision is distinct from (p->>'revision')::integer then raise exception 'CONFLICT: This lift record was changed by someone else. Refresh and review.'; end if;
      if exists(select 1 from wlf_private.qms_lifts where lower(btrim(lift_id))=lower(lid) and deleted_at is null and id<>q.id) then
        raise exception 'This Lift ID already exists. Search it in QMS Data and edit that record.'; end if;
      if q.lift_id is distinct from lid then changes := array_append(changes,'Lift ID'); end if;
      if q.project is distinct from btrim(p->>'project') then changes := array_append(changes,'Project'); end if;
      if q.delivery_date is distinct from (p->>'deliveryDate')::date then changes := array_append(changes,'Delivery date'); end if;
      if q.controller_model is distinct from mdl then changes := array_append(changes,'Controller model'); end if;
      if q.serials is distinct from coalesce(p->'serials','{}') then changes := array_append(changes,'Serial numbers'); end if;
      if q.selection is distinct from p->'selection' then changes := array_append(changes,'Motor selection'); end if;
      if q.parts is distinct from snap then changes := array_append(changes,'Components'); end if;
      update wlf_private.qms_lifts set lift_id=lid,project=wlf_private.hw_clean(p->>'project',180,'Project name'),
        address=wlf_private.hw_clean(p->>'address',240,'Address'),delivery_date=(p->>'deliveryDate')::date,
        motor_type=wlf_private.hw_clean(p->>'motorType',40,'Motor type'),lift_type=wlf_private.hw_clean(p->>'liftType',40,'Lift type'),
        system=sys,controller_model=mdl,serials=coalesce(p->'serials','{}'),selection=p->'selection',parts=snap,
        updated_by=u.id,updated_name=who,updated_at=now(),revision=revision+1,
        history=history||jsonb_build_array(jsonb_build_object('at',now(),'by',who,'action','edited','changed',to_jsonb(changes)))
        where id=q.id returning * into q;
    end if;
    return wlf_private.qms_lift_view(q,true);
  end if;

  raise exception 'Unknown action.';
end
$$;

-- ---------------------------------------------------------------- Damage Demand: item comes from the catalogue
create or replace function wlf_private.hw_demand_prepare(p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c wlf_private.hw_catalogue; spec text;
begin
  if nullif(p->>'catalogId','') is null then
    if coalesce(p->>'manual','')<>'true' then
      raise exception 'Select the component from the Hardware Catalogue, or choose "Not in the catalogue" and type it.';
    end if;
    return p - 'catalogId';
  end if;
  select * into c from wlf_private.hw_catalogue where id=(p->>'catalogId')::uuid and deleted_at is null;
  if not found then raise exception 'This component is no longer in the catalogue. Reopen the form.'; end if;
  if coalesce(nullif(c.item_name,''),nullif(c.hardware,'')) is null then raise exception 'This catalogue row is empty.'; end if;
  spec := concat_ws(' | ',nullif(c.spec,''),'Model: '||c.model,nullif('Brand: '||c.brand,'Brand: '),nullif('Supplier: '||c.supplier,'Supplier: '));
  return p||jsonb_build_object('itemName',left(coalesce(nullif(c.item_name,''),c.hardware),180),
    'itemCode',c.item_code,'itemSpec',left(spec,240));
end
$$;

create or replace function wlf_private.hw_demand_after(p jsonb) returns void
language plpgsql security definer set search_path='' as $$
begin
  if nullif(p->>'catalogId','') is null then return; end if;
  update wlf_private.damage_demands d set component_model=c.model,supplier=c.supplier,brand=c.brand,catalog_id=c.id
    from wlf_private.hw_catalogue c
    where c.id=(p->>'catalogId')::uuid and d.request_id=(p->>'id')::uuid;
end
$$;

-- ---------------------------------------------------------------- rpc layer
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v259(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v259;
  end if;
end $r$;
create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}');
  result jsonb;
  pr record;
begin
  if a='getManagementDashboard' then
    -- the QMS card counts the new lift records (the old component register is no longer used)
    result := wlf_private.rpc_before_v259(a,args);
    select * into pr from wlf_private.period(p);
    return jsonb_set(result,'{qms}',jsonb_build_object(
      'lifts',(select count(*) from wlf_private.qms_lifts where deleted_at is null and created_at>=pr.t_from and created_at<pr.t_to),
      'total',(select count(*) from wlf_private.qms_lifts where deleted_at is null),
      'people',coalesce((select jsonb_agg(jsonb_build_object('name',wlf_private.person_label(z.created_by),'n',z.n) order by z.n desc)
        from (select created_by,count(*) n from wlf_private.qms_lifts
              where deleted_at is null and created_at>=pr.t_from and created_at<pr.t_to group by 1) z),'[]'::jsonb)));
  end if;
  if a in ('getCatalogue','saveCatalogueRow','deleteCatalogueRow','newCatalogueModel','renameCatalogueModel',
           'deleteCatalogueModel','importCatalogue','saveCatalogueMap','getQmsLifts','getQmsLift','saveQmsLift','deleteQmsLift') then
    if not wlf_private.approved() then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
    if octet_length(args::text)>400000 then raise exception 'Request too large'; end if;
    return wlf_private.hw_api(a,p);
  end if;
  if a='createDamageDemand' then
    p := wlf_private.hw_demand_prepare(p);
    result := wlf_private.rpc_before_v259(a,jsonb_set(args,'{0}',p));
    perform wlf_private.hw_demand_after(p);
    return result;
  end if;
  result := wlf_private.rpc_before_v259(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.5.9');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v259(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
revoke all on function wlf_private.hw_api(text,jsonb), wlf_private.hw_has(text), wlf_private.hw_row(wlf_private.hw_catalogue),
  wlf_private.hw_clean(text,integer,text), wlf_private.qms_lift_view(wlf_private.qms_lifts,boolean),
  wlf_private.hw_demand_prepare(jsonb), wlf_private.hw_demand_after(jsonb), wlf_private.catalog_before_v259()
  from public, anon, authenticated;

commit;

select
  (select count(*) from wlf_private.hw_catalogue where deleted_at is null and system in ('MOT','NICE3000+')) as controller_rows,
  (select count(distinct model) from wlf_private.hw_catalogue where system='AVR' and deleted_at is null) as avr_sizes,
  to_regclass('wlf_private.qms_lifts') is not null as qms_lifts_ready,
  to_regprocedure('wlf_private.rpc_before_v259(text,jsonb)') is not null as v259_ready;


-- ==================== UPDATE_V260.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.6.0
--  * Hardware Catalogue: COP Faceplate is its own list (Hairline, Silver
--    Mirror, Golden Mirror, Black Mirror, Black Hairline, Rose Gold Mirror);
--    MOTCUBE 5.5 / 7.5 / 11 kW tables are ready (blank) for after-sales use.
--    The old "Value" column is now called Price (same numbers).
--  * Technical Support forms: a Controller Model list (MOT, NICE3000+,
--    MOTCUBE models) opens after the Control System Brand and must be chosen.
--    Raise Damage Demand then starts from that model.
--  * Components Data: Super Admin can replace all rows from a CSV file.
--  * QMS: every serial number is required; MOTCUBE is not a QMS controller.
-- Run in Supabase > SQL Editor after v2.5.9 (UPDATE_V259.sql). Safe to run
-- twice. Back up first. If an RLS warning appears, choose "Run without RLS".
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v259(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V259.sql (v2.5.9) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- catalogue: COP Faceplate list
update wlf_private.hw_catalogue set model='COP Faceplate', system=system
 where grp='COP Faceplate' and model='COP' and deleted_at is null;

insert into wlf_private.hw_catalogue(system,model,grp,hardware,item_name,sort)
select s.system,'COP Faceplate','COP Faceplate',n.name,n.name,
       coalesce((select max(c.sort) from wlf_private.hw_catalogue c where c.system=s.system and c.model='COP Faceplate'),0)+n.ord
from (select distinct system from wlf_private.hw_catalogue where system in ('MOT','NICE3000+') and deleted_at is null) s,
     (values (1,'Hairline'),(2,'Silver Mirror'),(3,'Golden Mirror'),(4,'Black Mirror'),(5,'Black Hairline'),(6,'Rose Gold Mirror')) n(ord,name)
where not exists (select 1 from wlf_private.hw_catalogue c
                  where c.system=s.system and c.model='COP Faceplate' and lower(c.hardware)=lower(n.name) and c.deleted_at is null);

-- ---------------------------------------------------------------- catalogue: MOTCUBE (blank tables, after-sales only)
insert into wlf_private.hw_catalogue(system,model,grp,hardware,sort)
select 'MOTCUBE', replace(c.model,'MOT ','MOTCUBE '), c.grp, c.hardware, c.sort
from wlf_private.hw_catalogue c
where c.system='MOT' and c.model in ('MOT 5.5 kW','MOT 7.5 kW','MOT 11 kW') and c.deleted_at is null
  and not exists (select 1 from wlf_private.hw_catalogue where system='MOTCUBE');

-- ---------------------------------------------------------------- Technical Support forms: Controller Model
do $forms$
declare
  fld jsonb := jsonb_build_object('id','controller_model','label','Controller Model','type','select','required',false,'autoFill','','options','[]'::jsonb,
    'help','Choose the controller model of this lift. Raise Damage Demand starts from this model.',
    'dependsOn','controller',
    'optionMap',jsonb_build_object(
      'MOT','["MOT 5.5 kW","MOT 7.5 kW","MOT 11 kW","MOT 15 kW","MOT 22 kW","MOT 37 kW"]'::jsonb,
      'NICE3000+','["NICE3000+ 7.5 kW","NICE3000+ 11 kW","NICE3000+ 15 kW","NICE3000+ 22 kW","NICE3000+ 30 kW","NICE3000+ 37 kW","NICE3000+ 45 kW"]'::jsonb,
      'MOTCUBE','["MOTCUBE 5.5 kW","MOTCUBE 7.5 kW","MOTCUBE 11 kW"]'::jsonb));
  r record; f jsonb; nf jsonb; pos integer;
begin
  for r in select category, schema from public.wlf_forms loop
    f := r.schema->'fields';
    if f is null or jsonb_typeof(f)<>'array' then continue; end if;
    if not exists(select 1 from jsonb_array_elements(f) x where x->>'id'='controller') then continue; end if;
    if exists(select 1 from jsonb_array_elements(f) x where x->>'id'='controller_model') then continue; end if;
    select o::integer into pos from jsonb_array_elements(f) with ordinality z(x,o) where x->>'id'='controller';
    nf := (select jsonb_agg(y order by k) from (
            select x y, o::numeric k from jsonb_array_elements(f) with ordinality z(x,o)
            union all select fld, pos+0.5) w);
    nf := wlf_private.form_fields(nf);
    update public.wlf_forms set schema=jsonb_set(schema,'{fields}',nf), revision=revision+1 where category=r.category;
  end loop;
end $forms$;

-- ---------------------------------------------------------------- rpc layer
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v260(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v260;
  end if;
end $r$;
create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}');
  result jsonb;
  me public.wlf_profiles;
  hdr jsonb;
  rows_in jsonb;
  row_in jsonb;
  k text;
  removed integer;
  added integer;
begin
  if a='saveQmsLift' then
    if coalesce(p->>'system','')='MOTCUBE' then raise exception 'MOTCUBE is not a QMS controller.'; end if;
    foreach k in array array['motor','encoder','drive','ups','cartop','cop','copDisplay'] loop
      if btrim(coalesce(p->'serials'->>k,''))='' then
        raise exception 'Enter every serial number (missing: %).', k;
      end if;
    end loop;
  end if;
  if a='adminImportComponents' then
    select * into me from public.wlf_profiles where id=auth.uid();
    if not found or me.status<>'Approved' or me.role<>'Super Admin' then raise exception 'Permission denied'; end if;
    if octet_length(args::text)>2000000 then raise exception 'The file is too large.'; end if;
    rows_in := p->'rows';
    if jsonb_typeof(rows_in)<>'array' or jsonb_array_length(rows_in)=0 then raise exception 'The CSV has no data rows.'; end if;
    if jsonb_array_length(rows_in)>3000 then raise exception 'Too many rows (limit 3000).'; end if;
    select value into hdr from public.wlf_settings where key='component_headers';
    for row_in in select value from jsonb_array_elements(rows_in) loop
      if jsonb_typeof(row_in)<>'array' or jsonb_array_length(row_in)<>jsonb_array_length(hdr) then
        raise exception 'Every row needs exactly % columns.', jsonb_array_length(hdr);
      end if;
      for k in select i::text from generate_series(0,3) i loop
        if btrim(coalesce(row_in->>(k::integer),''))='' then raise exception 'The first four columns are required in every row.'; end if;
      end loop;
    end loop;
    select count(*) into removed from public.wlf_components;
    delete from public.wlf_components where true;
    insert into public.wlf_components(values) select value from jsonb_array_elements(rows_in);
    get diagnostics added = row_count;
    return jsonb_build_object('removed',removed,'added',added);
  end if;
  result := wlf_private.rpc_before_v260(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.6.0');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v260(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

commit;

select
  (select count(distinct hardware) from wlf_private.hw_catalogue where system='MOT' and model='COP Faceplate' and deleted_at is null) as mot_faceplates,
  (select count(distinct model) from wlf_private.hw_catalogue where system='MOTCUBE' and deleted_at is null) as motcube_models,
  (select count(*) from public.wlf_forms f, jsonb_array_elements(f.schema->'fields') x where x->>'id'='controller_model') as forms_with_controller_model,
  to_regprocedure('wlf_private.rpc_before_v260(text,jsonb)') is not null as v260_ready;


-- ==================== UPDATE_V261.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.6.1
--  * QMS lift records no longer keep a full private copy of every part and
--    of the motor data. Each distinct catalogue row (as it was when the lift
--    was saved) is stored ONCE in wlf_private.hw_snap and the lift keeps a
--    short reference. A lift still shows exactly the data of the day it was
--    saved; a changed catalogue only affects lifts saved or edited later.
--    Existing lifts are converted in this script (nothing is lost).
--  * Storage & Backup: Super Admin can see database use per option, download
--    a backup of the Hardware Catalogue and of the QMS lift records, and
--    restore from such a file (adds what is missing, never deletes).
-- Run in Supabase > SQL Editor after v2.6.0 (UPDATE_V260.sql). Safe to run
-- twice. Back up first. If an RLS warning appears, choose "Run without RLS".
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v260(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V260.sql (v2.6.0) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- shared snapshot rows
create table if not exists wlf_private.hw_snap(
  h text primary key,
  body jsonb not null,
  created_at timestamptz not null default now()
);
alter table wlf_private.hw_snap enable row level security;
revoke all on wlf_private.hw_snap from public, anon, authenticated;

create or replace function wlf_private.hw_snap_put(b jsonb) returns text
language plpgsql security definer set search_path='' as $$
declare k text := md5(b::text);
begin
  insert into wlf_private.hw_snap(h,body) values(k,b) on conflict (h) do nothing;
  return k;
end
$$;

create or replace function wlf_private.qms_parts_open(parts jsonb) returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(
    case when e ? 'h' then coalesce((select s.body from wlf_private.hw_snap s where s.h=e->>'h'),'{}'::jsonb) || (e - 'h') else e end
    order by o),'[]'::jsonb)
  from jsonb_array_elements(case when jsonb_typeof(parts)='array' then parts else '[]'::jsonb end) with ordinality t(e,o)
$$;

create or replace function wlf_private.qms_sel_open(sel jsonb) returns jsonb
language sql stable security definer set search_path='' as $$
  select case when sel is not null and jsonb_typeof(sel)='object' and sel ? 'h' and (select count(*) from jsonb_object_keys(sel))=1
    then (select s.body from wlf_private.hw_snap s where s.h=sel->>'h') else sel end
$$;

create or replace function wlf_private.qms_parts_pack(parts jsonb) returns jsonb
language sql volatile security definer set search_path='' as $$
  select coalesce(jsonb_agg(
    case when e ? 'h' then e
         else jsonb_build_object('section',e->>'section','serial',coalesce(e->>'serial',''),'h',wlf_private.hw_snap_put(e - 'section' - 'serial')) end
    order by o),'[]'::jsonb)
  from jsonb_array_elements(case when jsonb_typeof(parts)='array' then parts else '[]'::jsonb end) with ordinality t(e,o)
$$;

create or replace function wlf_private.qms_sel_pack(sel jsonb) returns jsonb
language sql volatile security definer set search_path='' as $$
  select case when sel is null or jsonb_typeof(sel)<>'object' or sel ? 'h' then sel
              else jsonb_build_object('h',wlf_private.hw_snap_put(sel)) end
$$;
revoke all on function wlf_private.hw_snap_put(jsonb), wlf_private.qms_parts_open(jsonb), wlf_private.qms_sel_open(jsonb),
  wlf_private.qms_parts_pack(jsonb), wlf_private.qms_sel_pack(jsonb) from public, anon, authenticated;

-- existing lifts: convert once
update wlf_private.qms_lifts
   set parts=wlf_private.qms_parts_pack(parts), selection=wlf_private.qms_sel_pack(selection)
 where exists (select 1 from jsonb_array_elements(case when jsonb_typeof(parts)='array' then parts else '[]'::jsonb end) e where not (e ? 'h'))
    or (selection is not null and jsonb_typeof(selection)='object' and not (selection ? 'h'));

-- ---------------------------------------------------------------- readers and writer use the shared rows
create or replace function wlf_private.qms_lift_view(r wlf_private.qms_lifts, detailed boolean) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare base jsonb;
begin
  base := jsonb_build_object('id',r.id,'liftId',r.lift_id,'project',r.project,'deliveryDate',r.delivery_date,
    'system',r.system,'controllerModel',r.controller_model,'updatedAt',r.updated_at,'updatedName',r.updated_name,
    'createdName',r.created_name,'revision',r.revision);
  if detailed then
    base := base || jsonb_build_object('address',r.address,'motorType',r.motor_type,'liftType',r.lift_type,
      'serials',r.serials,'selection',wlf_private.qms_sel_open(r.selection),'parts',wlf_private.qms_parts_open(r.parts),'history',r.history,'createdAt',r.created_at,
      'canEdit',wlf_private.hw_has('qms:edit'),'canDelete',wlf_private.hw_has('qms:delete'));
  end if;
  return base;
end
$$;

create or replace function wlf_private.hw_api(a text, p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  u public.wlf_profiles := wlf_private.me();
  can_read boolean := wlf_private.hw_has('catalogue:edit') or wlf_private.hw_has('qms:components') or wlf_private.hw_has('damage:demand') or u.role='R&I';
  can_edit boolean := wlf_private.hw_has('catalogue:edit');
  r wlf_private.hw_catalogue;
  q wlf_private.qms_lifts;
  rows jsonb;
  n integer;
  rev integer;
  sys text; mdl text;
  it jsonb;
  c wlf_private.hw_catalogue;
  snap jsonb := '[]';
  selc jsonb;
  changes text[] := '{}';
  who text := coalesce(nullif(u.name,''),u.email);
  lid text; term text; code_term text;
  sections text[] := array['control','lop','cop','faceplate','transom','cable','other','avr'];
begin
  if u.id is null or u.status<>'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;

  -- ---- catalogue (read)
  if a='getCatalogue' then
    if not can_read then raise exception 'Hardware Catalogue access required.'; end if;
    select coalesce(jsonb_agg(wlf_private.hw_row(x) order by x.system,x.model,x.sort,x.created_at),'[]') into rows
      from wlf_private.hw_catalogue x where x.deleted_at is null;
    return jsonb_build_object('rows',rows,'canEdit',can_edit,
      'map',coalesce((select jsonb_agg(jsonb_build_object('keyword',keyword,'groups',groups) order by keyword) from wlf_private.hw_suggest),'[]'));
  end if;

  -- ---- catalogue (write)
  if a in ('saveCatalogueRow','deleteCatalogueRow','newCatalogueModel','renameCatalogueModel','deleteCatalogueModel','importCatalogue','saveCatalogueMap') then
    if not can_edit then raise exception 'Hardware Catalogue edit permission required.'; end if;
  end if;

  if a='saveCatalogueRow' then
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'model',80,'Model');
    if sys='' or mdl='' then raise exception 'Select the control system and model.'; end if;
    if coalesce(p->>'value','')<>'' and (p->>'value') !~ '^[0-9]{1,12}([.][0-9]{1,2})?$' then raise exception 'Value must be a number.'; end if;
    if nullif(p->>'id','') is not null then
      select * into r from wlf_private.hw_catalogue where id=(p->>'id')::uuid and deleted_at is null for update;
      if not found then raise exception 'This row was deleted. Refresh the catalogue.'; end if;
      if r.revision is distinct from (p->>'revision')::integer then raise exception 'CONFLICT: This row was changed by someone else. Refresh and try again.'; end if;
      update wlf_private.hw_catalogue set system=sys,model=mdl,grp=wlf_private.hw_clean(p->>'grp',80,'Group'),
        hardware=wlf_private.hw_clean(p->>'hardware',160,'Hardware'),spec=wlf_private.hw_clean(p->>'spec',240,'Spec'),
        item_code=wlf_private.hw_clean(p->>'itemCode',60,'Item code'),item_name=wlf_private.hw_clean(p->>'itemName',240,'Item name'),
        brand=wlf_private.hw_clean(p->>'brand',80,'Brand'),supplier=wlf_private.hw_clean(p->>'supplier',80,'Supplier'),
        value=nullif(p->>'value','')::numeric,revision=revision+1,updated_at=now(),updated_by=u.id
        where id=r.id returning * into r;
    else
      insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,updated_by)
      values(sys,mdl,wlf_private.hw_clean(p->>'grp',80,'Group'),wlf_private.hw_clean(p->>'hardware',160,'Hardware'),
        wlf_private.hw_clean(p->>'spec',240,'Spec'),wlf_private.hw_clean(p->>'itemCode',60,'Item code'),
        wlf_private.hw_clean(p->>'itemName',240,'Item name'),wlf_private.hw_clean(p->>'brand',80,'Brand'),
        wlf_private.hw_clean(p->>'supplier',80,'Supplier'),nullif(p->>'value','')::numeric,
        coalesce((select max(sort) from wlf_private.hw_catalogue where system=sys and model=mdl and deleted_at is null),0)+1,u.id)
      returning * into r;
    end if;
    return wlf_private.hw_row(r);
  end if;

  if a='deleteCatalogueRow' then
    update wlf_private.hw_catalogue set deleted_at=now(),updated_at=now(),updated_by=u.id,revision=revision+1
      where id=(p->>'id')::uuid and deleted_at is null;
    return jsonb_build_object('ok',true);
  end if;

  if a='newCatalogueModel' then
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'model',80,'Model');
    if sys='' or mdl='' then raise exception 'Enter the control system and the new model name.'; end if;
    if exists(select 1 from wlf_private.hw_catalogue where lower(system)=lower(sys) and lower(model)=lower(mdl) and deleted_at is null) then
      raise exception 'This model already exists in the catalogue.'; end if;
    if nullif(p->>'copyFrom','') is not null then
      insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,updated_by)
      select sys,mdl,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,u.id
        from wlf_private.hw_catalogue where system=sys and model=p->>'copyFrom' and deleted_at is null;
      get diagnostics n = row_count;
    else
      insert into wlf_private.hw_catalogue(system,model,grp,sort,updated_by)
        select sys,mdl,case when upper(sys)='AVR' then 'AVR' else '' end,g,u.id from generate_series(1,6) g;
      n := 6;
    end if;
    return jsonb_build_object('ok',true,'rows',n);
  end if;

  if a='renameCatalogueModel' then
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'to',80,'Model');
    if mdl='' then raise exception 'Enter the new model name.'; end if;
    if exists(select 1 from wlf_private.hw_catalogue where system=sys and model=mdl and deleted_at is null) then
      raise exception 'A model with this name already exists.'; end if;
    update wlf_private.hw_catalogue set model=mdl,updated_at=now(),updated_by=u.id,revision=revision+1
      where system=sys and model=p->>'from' and deleted_at is null;
    return jsonb_build_object('ok',true);
  end if;

  if a='deleteCatalogueModel' then
    update wlf_private.hw_catalogue set deleted_at=now(),updated_at=now(),updated_by=u.id,revision=revision+1
      where system=p->>'system' and model=p->>'model' and deleted_at is null;
    get diagnostics n = row_count;
    return jsonb_build_object('ok',true,'rows',n);
  end if;

  if a='importCatalogue' then
    if jsonb_typeof(p->'rows')<>'array' or jsonb_array_length(p->'rows')=0 then raise exception 'No rows to import.'; end if;
    if jsonb_array_length(p->'rows')>2000 then raise exception 'Import at most 2000 rows at a time.'; end if;
    n := 0;
    for it in select * from jsonb_array_elements(p->'rows') loop
      sys := wlf_private.hw_clean(it->>'system',60,'Control system'); mdl := wlf_private.hw_clean(it->>'model',80,'Model');
      if sys='' or mdl='' then continue; end if;
      insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,updated_by)
      values(sys,mdl,wlf_private.hw_clean(it->>'grp',80,'Group'),wlf_private.hw_clean(it->>'hardware',160,'Hardware'),
        wlf_private.hw_clean(it->>'spec',240,'Spec'),wlf_private.hw_clean(it->>'itemCode',60,'Item code'),
        wlf_private.hw_clean(it->>'itemName',240,'Item name'),wlf_private.hw_clean(it->>'brand',80,'Brand'),
        wlf_private.hw_clean(it->>'supplier',80,'Supplier'),
        case when coalesce(it->>'value','') ~ '^[0-9]{1,12}([.][0-9]{1,2})?$' then (it->>'value')::numeric end,
        coalesce((select max(sort) from wlf_private.hw_catalogue where system=sys and model=mdl and deleted_at is null),0)+1,u.id);
      n := n+1;
    end loop;
    return jsonb_build_object('ok',true,'imported',n);
  end if;

  if a='saveCatalogueMap' then
    if jsonb_typeof(p->'rows')<>'array' or jsonb_array_length(p->'rows')>200 then raise exception 'Invalid suggestion list.'; end if;
    delete from wlf_private.hw_suggest where true;
    for it in select * from jsonb_array_elements(p->'rows') loop
      if btrim(coalesce(it->>'keyword',''))='' then continue; end if;
      insert into wlf_private.hw_suggest(keyword,groups)
        values(lower(btrim(it->>'keyword')),coalesce((select array_agg(btrim(g)) from jsonb_array_elements_text(it->'groups') g where btrim(g)<>''),'{}'))
        on conflict (keyword) do update set groups=excluded.groups;
    end loop;
    return jsonb_build_object('ok',true);
  end if;

  -- ---- QMS lift records
  if a in ('getQmsLifts','getQmsLift','saveQmsLift','deleteQmsLift') then
    if not wlf_private.hw_has('qms:components') then raise exception 'QMS access required.'; end if;
  end if;

  if a='getQmsLifts' then
    term := lower(btrim(coalesce(p->>'liftId',''))); lid := lower(btrim(coalesce(p->>'project','')));
    code_term := lower(btrim(coalesce(p->>'itemCode','')));
    select coalesce(jsonb_agg(wlf_private.qms_lift_view(x,coalesce((p->>'full')::boolean,false)) order by x.updated_at desc),'[]') into rows
    from (select * from wlf_private.qms_lifts z where z.deleted_at is null
      and (term='' or lower(z.lift_id) like '%'||term||'%')
      and (lid='' or lower(z.project) like '%'||lid||'%')
      and (code_term='' or exists(select 1 from jsonb_array_elements(wlf_private.qms_parts_open(z.parts)) pp
           where lower(pp->>'code')=code_term or lower(pp->>'name') like '%'||code_term||'%'))
      order by z.updated_at desc limit case when coalesce((p->>'full')::boolean,false) then 300 else 60 end) x;
    return jsonb_build_object('rows',rows);
  end if;

  if a='getQmsLift' then
    select * into q from wlf_private.qms_lifts where id=(p->>'id')::uuid and deleted_at is null;
    if not found then raise exception 'This lift record was not found.'; end if;
    return wlf_private.qms_lift_view(q,true);
  end if;

  if a='deleteQmsLift' then
    if not wlf_private.hw_has('qms:delete') then raise exception 'QMS delete permission required.'; end if;
    update wlf_private.qms_lifts set deleted_at=now(),deleted_by=u.id,revision=revision+1,
      history=history||jsonb_build_array(jsonb_build_object('at',now(),'by',who,'action','deleted'))
      where id=(p->>'id')::uuid and deleted_at is null;
    return jsonb_build_object('ok',true);
  end if;

  if a='saveQmsLift' then
    lid := wlf_private.hw_clean(p->>'liftId',80,'Lift ID');
    if lid='' then raise exception 'Enter the Lift ID.'; end if;
    if wlf_private.hw_clean(p->>'project',180,'Project name')='' then raise exception 'Enter the project name.'; end if;
    if coalesce(p->>'deliveryDate','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Select the delivery date.'; end if;
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'controllerModel',80,'Controller model');
    if sys='' or mdl='' then raise exception 'Select the control system and the controller model.'; end if;
    if jsonb_typeof(coalesce(p->'items','[]'))<>'array' or jsonb_array_length(coalesce(p->'items','[]'))>300 then raise exception 'Too many components selected.'; end if;
    if octet_length(coalesce(p->'selection','{}')::text)>60000 then raise exception 'Motor selection data is too large.'; end if;
    if jsonb_typeof(coalesce(p->'serials','{}'))<>'object' then raise exception 'Invalid serial numbers.'; end if;
    for it in select * from jsonb_array_elements(coalesce(p->'items','[]')) loop
      if not (it->>'section' = any(sections)) then raise exception 'Invalid component section.'; end if;
      select * into c from wlf_private.hw_catalogue where id=(it->>'catalogueId')::uuid;
      if not found then raise exception 'A selected component is no longer in the catalogue. Reload the form.'; end if;
      -- v2.6.1: the catalogue row as it is right now is stored once (shared by every lift that uses the same data)
      snap := snap||jsonb_build_array(jsonb_build_object('section',it->>'section','serial',left(btrim(coalesce(it->>'serial','')),80),
        'h',wlf_private.hw_snap_put(jsonb_build_object('system',c.system,'model',c.model,'grp',c.grp,
        'hardware',c.hardware,'spec',c.spec,'code',c.item_code,'name',c.item_name,'brand',c.brand,'supplier',c.supplier,
        'value',c.value,'catalogueId',c.id))));
    end loop;
    selc := case when p->'selection' is null or jsonb_typeof(p->'selection')='null' then null
                 else jsonb_build_object('h',wlf_private.hw_snap_put(p->'selection')) end;

    select * into q from wlf_private.qms_lifts where id=(p->>'id')::uuid for update;
    if not found then
      if not wlf_private.hw_has('qms:components') then raise exception 'QMS access required.'; end if;
      if exists(select 1 from wlf_private.qms_lifts where lower(btrim(lift_id))=lower(lid) and deleted_at is null) then
        raise exception 'This Lift ID already exists. Search it in QMS Data and edit that record.'; end if;
      insert into wlf_private.qms_lifts(id,lift_id,project,address,delivery_date,motor_type,lift_type,system,controller_model,
        serials,selection,parts,created_by,created_name,updated_by,updated_name,history)
      values((p->>'id')::uuid,lid,wlf_private.hw_clean(p->>'project',180,'Project name'),wlf_private.hw_clean(p->>'address',240,'Address'),
        (p->>'deliveryDate')::date,wlf_private.hw_clean(p->>'motorType',40,'Motor type'),wlf_private.hw_clean(p->>'liftType',40,'Lift type'),
        sys,mdl,coalesce(p->'serials','{}'),selc,snap,u.id,who,u.id,who,
        jsonb_build_array(jsonb_build_object('at',now(),'by',who,'action','created')))
      returning * into q;
    else
      if q.deleted_at is not null then raise exception 'This lift record was deleted.'; end if;
      if not wlf_private.hw_has('qms:edit') then raise exception 'QMS edit permission required.'; end if;
      if q.revision is distinct from (p->>'revision')::integer then raise exception 'CONFLICT: This lift record was changed by someone else. Refresh and review.'; end if;
      if exists(select 1 from wlf_private.qms_lifts where lower(btrim(lift_id))=lower(lid) and deleted_at is null and id<>q.id) then
        raise exception 'This Lift ID already exists. Search it in QMS Data and edit that record.'; end if;
      if q.lift_id is distinct from lid then changes := array_append(changes,'Lift ID'); end if;
      if q.project is distinct from btrim(p->>'project') then changes := array_append(changes,'Project'); end if;
      if q.delivery_date is distinct from (p->>'deliveryDate')::date then changes := array_append(changes,'Delivery date'); end if;
      if q.controller_model is distinct from mdl then changes := array_append(changes,'Controller model'); end if;
      if q.serials is distinct from coalesce(p->'serials','{}') then changes := array_append(changes,'Serial numbers'); end if;
      if q.selection is distinct from selc then changes := array_append(changes,'Motor selection'); end if;
      if q.parts is distinct from snap then changes := array_append(changes,'Components'); end if;
      update wlf_private.qms_lifts set lift_id=lid,project=wlf_private.hw_clean(p->>'project',180,'Project name'),
        address=wlf_private.hw_clean(p->>'address',240,'Address'),delivery_date=(p->>'deliveryDate')::date,
        motor_type=wlf_private.hw_clean(p->>'motorType',40,'Motor type'),lift_type=wlf_private.hw_clean(p->>'liftType',40,'Lift type'),
        system=sys,controller_model=mdl,serials=coalesce(p->'serials','{}'),selection=selc,parts=snap,
        updated_by=u.id,updated_name=who,updated_at=now(),revision=revision+1,
        history=history||jsonb_build_array(jsonb_build_object('at',now(),'by',who,'action','edited','changed',to_jsonb(changes)))
        where id=q.id returning * into q;
    end if;
    return wlf_private.qms_lift_view(q,true);
  end if;

  raise exception 'Unknown action.';
end
$$;


-- ---------------------------------------------------------------- RPC wrapper
do $mig$ begin
  if to_regprocedure('wlf_private.rpc_before_v261(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v261;
  end if;
end $mig$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}');
  result jsonb;
  me public.wlf_profiles;
  kind text;
  lim integer;
  off integer;
  total integer;
  rows_in jsonb;
  r jsonb;
  added integer := 0;
  skipped integer := 0;
  changed integer := 0;
  n integer;
  rec wlf_private.qms_lifts;
  t record;
  cnt bigint;
  usage jsonb := '[]';
begin
  if a in ('adminDataUsage','adminExportData','adminImportData') then
    select * into me from public.wlf_profiles where id=auth.uid();
    if not found or me.status<>'Approved' or me.role<>'Super Admin' then raise exception 'Permission denied'; end if;
    kind := coalesce(p->>'kind','');

    if a='adminDataUsage' then
      for t in select n.nspname sch, c.relname rel, pg_total_relation_size(c.oid) bytes
               from pg_class c join pg_namespace n on n.oid=c.relnamespace
               where n.nspname in ('public','wlf_private') and c.relkind='r' order by 3 desc loop
        execute format('select count(*) from %I.%I',t.sch,t.rel) into cnt;
        usage := usage||jsonb_build_array(jsonb_build_object('table',t.sch||'.'||t.rel,'rows',cnt,'bytes',t.bytes));
      end loop;
      return jsonb_build_object('tables',usage,'at',now());
    end if;

    if a='adminExportData' then
      if kind='catalogue' then
        return jsonb_build_object('app','WLF','kind','catalogue','version','2.6.1','exportedAt',now(),
          'rows',(select coalesce(jsonb_agg(to_jsonb(x) order by x.system,x.model,x.sort,x.created_at),'[]') from wlf_private.hw_catalogue x),
          'suggest',(select coalesce(jsonb_agg(to_jsonb(s) order by s.keyword),'[]') from wlf_private.hw_suggest s));
      elsif kind='qms' then
        lim := least(greatest(coalesce((p->>'limit')::integer,100),1),200); off := greatest(coalesce((p->>'offset')::integer,0),0);
        select count(*) into total from wlf_private.qms_lifts;
        return jsonb_build_object('app','WLF','kind','qms','version','2.6.1','exportedAt',now(),'total',total,'offset',off,
          'rows',(select coalesce(jsonb_agg(q.z order by q.ord),'[]') from (
             select to_jsonb(x) || jsonb_build_object('parts',wlf_private.qms_parts_open(x.parts),'selection',wlf_private.qms_sel_open(x.selection)) as z,
                    row_number() over (order by x.created_at,x.id) as ord
             from (select * from wlf_private.qms_lifts order by created_at,id offset off limit lim) x) q));
      end if;
      raise exception 'Unknown backup kind.';
    end if;

    if a='adminImportData' then
      if octet_length(args::text)>4000000 then raise exception 'The backup part is too large.'; end if;
      rows_in := p->'rows';
      if jsonb_typeof(rows_in)<>'array' then raise exception 'The file has no rows.'; end if;
      if kind='catalogue' then
        if jsonb_array_length(rows_in)>6000 then raise exception 'Too many catalogue rows.'; end if;
        for r in select value from jsonb_array_elements(rows_in) loop
          if coalesce(r->>'id','')='' or coalesce(r->>'system','')='' or coalesce(r->>'model','')='' then raise exception 'The file is not a Hardware Catalogue backup.'; end if;
          if exists(select 1 from wlf_private.hw_catalogue where id=(r->>'id')::uuid) then changed := changed+1; else added := added+1; end if;
        end loop;
        insert into wlf_private.hw_catalogue(id,system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,revision,created_at,updated_at,updated_by,deleted_at)
          select x.id,x.system,x.model,coalesce(x.grp,''),coalesce(x.hardware,''),coalesce(x.spec,''),coalesce(x.item_code,''),coalesce(x.item_name,''),
                 coalesce(x.brand,''),coalesce(x.supplier,''),x.value,coalesce(x.sort,0),coalesce(x.revision,1),coalesce(x.created_at,now()),coalesce(x.updated_at,now()),x.updated_by,x.deleted_at
          from jsonb_populate_recordset(null::wlf_private.hw_catalogue, rows_in) x
          on conflict (id) do update set system=excluded.system,model=excluded.model,grp=excluded.grp,hardware=excluded.hardware,spec=excluded.spec,
            item_code=excluded.item_code,item_name=excluded.item_name,brand=excluded.brand,supplier=excluded.supplier,value=excluded.value,sort=excluded.sort,
            revision=greatest(wlf_private.hw_catalogue.revision,excluded.revision)+1,updated_at=now(),deleted_at=excluded.deleted_at;
        if jsonb_typeof(p->'suggest')='array' then
          insert into wlf_private.hw_suggest(keyword,groups)
            select x.keyword,coalesce(x.groups,'{}') from jsonb_populate_recordset(null::wlf_private.hw_suggest, p->'suggest') x
            on conflict (keyword) do update set groups=excluded.groups;
        end if;
        return jsonb_build_object('added',added,'updated',changed);
      elsif kind='qms' then
        if jsonb_array_length(rows_in)>200 then raise exception 'Too many lifts in one part.'; end if;
        for r in select value from jsonb_array_elements(rows_in) loop
          if coalesce(r->>'id','')='' or coalesce(r->>'lift_id','')='' then raise exception 'The file is not a QMS backup.'; end if;
          rec := jsonb_populate_record(null::wlf_private.qms_lifts, r);
          rec.parts := wlf_private.qms_parts_pack(rec.parts); rec.selection := wlf_private.qms_sel_pack(rec.selection);
          insert into wlf_private.qms_lifts select (rec).* on conflict do nothing;
          get diagnostics n = row_count;
          if n=1 then added := added+1; else skipped := skipped+1; end if;
        end loop;
        return jsonb_build_object('added',added,'skipped',skipped);
      end if;
      raise exception 'Unknown backup kind.';
    end if;
  end if;
  result := wlf_private.rpc_before_v261(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.6.1');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v261(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

commit;

select
  (select count(*) from wlf_private.qms_lifts) as qms_lifts,
  (select count(*) from wlf_private.qms_lifts q, jsonb_array_elements(q.parts) e where not (e ? 'h')) as unconverted_parts,
  (select count(*) from wlf_private.hw_snap) as shared_rows,
  to_regprocedure('wlf_private.rpc_before_v261(text,jsonb)') is not null as v261_ready;


-- ==================== UPDATE_V262.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.6.2
--  * Storage & Backup > Excel backup: four new modules (R&I Project,
--    QMS data, Damage Demand, Supplier Claim). Each can be backed up
--    WITHOUT clearing, or WITH clearing (the data is removed only after the
--    Excel file and a recovery file are saved and verified on Google Drive).
--    Every backup is also downloaded to the PC.
--  * Old Excel backup history can be deleted (one row or all rows). The files
--    already saved on Google Drive are never touched.
--  * QMS: a deleted lift goes to the Recycle bin. Restore brings it back;
--    deleting it from the Recycle bin removes it from the database.
--  * Documents Links: the Super Admin decides who can open it (new option
--    "Documents Links / View" in Users). Existing approved users keep access.
--    Only the Super Admin can add, edit or delete documents, folders and
--    sub menus (this was already enforced and stays so).
-- Run in Supabase > SQL Editor after v2.6.1 (UPDATE_V261.sql). Safe to run
-- twice. Back up first. If an RLS warning appears, choose "Run without RLS".
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v261(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V261.sql (v2.6.1) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- constraints
do $c$ declare k record; begin
  for k in select conname from pg_constraint where conrelid='wlf_private.excel_runs'::regclass and contype='c'
           and pg_get_constraintdef(oid) like '%kind%' loop
    execute format('alter table wlf_private.excel_runs drop constraint %I',k.conname);
  end loop;
  alter table wlf_private.excel_runs add constraint excel_runs_kind_v262
    check (kind in ('support','activity','project','qms','damage','claim'));
  for k in select conname from pg_constraint where conrelid='wlf_private.recycle_bin'::regclass and contype='c'
           and pg_get_constraintdef(oid) like '%kind%' loop
    execute format('alter table wlf_private.recycle_bin drop constraint %I',k.conname);
  end loop;
  alter table wlf_private.recycle_bin add constraint recycle_bin_kind_v262
    check (kind in ('request','ri-entry','project','task','troubleshooting','document','doc-category','doc-folder','announcement','qms-lift'));
end $c$;

-- ---------------------------------------------------------------- permission: Documents Links
do $c$ begin
  if to_regprocedure('wlf_private.catalog_before_v262()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v262;
  end if;
end $c$;
create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.catalog_before_v262() || jsonb_build_array(
    jsonb_build_object('key','documents:view','label','Documents Links / Open documents','group','Workspace'))
$$;

-- everybody who could open Documents Links until now keeps that access
update public.wlf_profiles
   set permissions=array_append(permissions,'documents:view'), access_revision=access_revision+1
 where status='Approved' and role<>'Super Admin' and not ('documents:view'=any(permissions));

-- ---------------------------------------------------------------- helpers
create or replace function wlf_private.hw_snap_gc() returns integer
language plpgsql security definer set search_path='' as $$
declare refs text; n integer;
begin
  select coalesce(string_agg(parts::text||coalesce(selection::text,''),' '),'') into refs from wlf_private.qms_lifts;
  delete from wlf_private.hw_snap s where position(s.h in refs)=0;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function wlf_private.excel_eligible(k text, d wlf_private.damage_demands) returns boolean
language sql immutable set search_path='' as $$
  select case k
    when 'damage' then d.received_at is not null and (d.claim_at is null or d.sc_received_at is not null)
    when 'claim' then d.claim_at is not null and d.sc_received_at is not null
    else false end
$$;
revoke all on function wlf_private.hw_snap_gc(), wlf_private.excel_eligible(text,wlf_private.damage_demands) from public, anon, authenticated;


-- ---------------------------------------------------------------- Recycle bin: QMS lifts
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
    or (r.kind='troubleshooting' and not exists(select 1 from public.wlf_troubleshooting q where q.id=r.ref and q.deleted)
    or (r.kind='qms-lift' and not exists(select 1 from wlf_private.qms_lifts q where q.id::text=r.ref and q.deleted_at is not null)));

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
      elsif b.kind='qms-lift' then
        update wlf_private.qms_lifts set deleted_at=null,deleted_by=null,revision=revision+1,updated_at=now(),
          history=history||jsonb_build_array(jsonb_build_object('at',now(),'by',coalesce(u.name,''),'action','restored from the recycle bin'))
          where id=b.ref::uuid and deleted_at is not null;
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
      elsif b.kind='qms-lift' then
        delete from wlf_private.qms_lifts where id=b.ref::uuid and deleted_at is not null;
      end if;  -- tasks, documents, sub menus, folders, announcements live only in the bin row
      counts := counts||jsonb_build_object(b.kind,coalesce((counts->>b.kind)::integer,0)+1);
    end loop;
    delete from wlf_private.recycle_bin where id=any(ids);
    if coalesce((counts->>'qms-lift')::integer,0)>0 then perform wlf_private.hw_snap_gc(); end if;
    insert into wlf_private.purge_log(actor,what,counts)
      values(u.id,case when everything then 'Empty bin' else 'Delete permanently' end,counts);
    return jsonb_build_object('deleted',cardinality(ids),'counts',counts);
  end if;
  raise exception 'Unsupported recycle bin action';
end
$$;
revoke all on function wlf_private.recycle_api(text,jsonb,public.wlf_profiles) from public, anon, authenticated;

-- lifts deleted before v2.6.2 were hidden but not listed: put them in the bin
insert into wlf_private.recycle_bin(kind,ref,label,detail,deleted_by,deleted_at)
select 'qms-lift',q.id::text,q.lift_id,'QMS lift · '||q.project,q.deleted_by,q.deleted_at
  from wlf_private.qms_lifts q where q.deleted_at is not null
on conflict (kind,ref) do nothing;

-- ---------------------------------------------------------------- Documents Links in the activity report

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
    ('documents','Documents Links',wlf_private.can('documents:view'))
  ) v(section,label,allowed) where v.allowed
$$;
revoke all on function wlf_private.workspace_sections(boolean) from public, anon, authenticated;

-- ---------------------------------------------------------------- Excel backup: new modules + history delete
create or replace function public.wlf_excel_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  run_id uuid; run_row wlf_private.excel_runs; workbook_kind text=payload->>'kind';
  period_from date; period_to date; clear_mode boolean;
  x jsonb; obj jsonb; source_row record; records jsonb[]='{}'; row_count int=0; total_bytes int=0;
  categories jsonb; ids uuid[]; archive jsonb; restored int=0; restore_offset integer; entries jsonb[];
  rec wlf_private.qms_lifts; n integer; removed integer;
begin
  if not exists(select 1 from public.wlf_profiles where id=actor and status='Approved' and role='Super Admin') then
    raise exception 'Super Admin only';
  end if;
  if action='history' then
    return (select coalesce(jsonb_agg(wlf_private.excel_receipt(r) order by created_at desc,id),'[]')
      from (select * from wlf_private.excel_runs where workbook_id is not null order by created_at desc,id limit 100) r);
  end if;
  if action='deleteHistory' then
    if coalesce((payload->>'all')::boolean,false) then
      if payload->>'confirm' is distinct from 'DELETE' then raise exception 'Type DELETE to delete all backup history.'; end if;
      delete from wlf_private.excel_runs where workbook_id is not null;
    else
      delete from wlf_private.excel_runs where id=nullif(payload->>'id','')::uuid and workbook_id is not null;
    end if;
    get diagnostics removed = row_count;
    return jsonb_build_object('deleted',removed);
  end if;
  run_id=(payload->>'id')::uuid;
  if run_id is null then raise exception 'Missing Excel backup ID'; end if;

  if action='prepare' then
    period_from=nullif(payload->>'from','')::date; period_to=nullif(payload->>'to','')::date;
    clear_mode=coalesce((payload->>'withClear')::boolean,false);
    if coalesce(workbook_kind,'') not in ('support','activity','project','qms','damage','claim') or (period_from is null)<>(period_to is null)
      or period_from>period_to then raise exception 'Choose a valid module and date range'; end if;
    insert into wlf_private.excel_runs(id,actor,kind,date_from,date_to,with_clear)
      values(run_id,actor,workbook_kind,period_from,period_to,clear_mode) on conflict(id) do nothing;
  end if;
  select * into run_row from wlf_private.excel_runs where id=run_id for update;
  if not found then raise exception 'Excel backup not found'; end if;

  if action='read' then
    if run_row.workbook_id is null then raise exception 'Verified Excel backup not found'; end if;
    return wlf_private.excel_receipt(run_row);
  end if;
  if action in ('prepare','verify','release','clear') and run_row.actor<>actor then
    raise exception 'Only the Super Admin who started this backup can complete it';
  end if;

  if action='prepare' then
    if run_row.kind<>workbook_kind or run_row.with_clear<>clear_mode or run_row.date_from is distinct from period_from
      or run_row.date_to is distinct from period_to then raise exception 'Backup ID reused with different settings'; end if;
    if run_row.workbook_id is not null then return jsonb_build_object('verified',true); end if;
    if run_row.lease_until>now() then raise exception 'This Excel backup is already in progress. Retry shortly.'; end if;
    categories='[]';

    if run_row.kind='support' then
      select jsonb_agg(jsonb_build_object('id',t.id,'name',t.title,'schema',f.schema) order by t.sort_order) into categories
      from wlf_private.support_teams() t join public.wlf_forms f on f.category=t.id;
      for source_row in
        select r, p.name author_name, a.name assignee_name, s.name solver_name
        from public.wlf_requests r join public.wlf_profiles p on p.id=r.created_by
        left join public.wlf_profiles a on a.id=r.assigned_to left join public.wlf_profiles s on s.id=r.solved_by
        where r.deleted_at is null
          and (period_from is null or (r.created_at at time zone 'Asia/Dhaka')::date between period_from and period_to)
        order by r.created_at,r.id limit 1001
      loop
        obj=wlf_private.backup_record(source_row.r);
        x=obj||jsonb_build_object('authorName',source_row.author_name,'assigneeName',source_row.assignee_name,
          'solverName',source_row.solver_name,'id',obj->'request'->>'id','fingerprint',encode(sha256(convert_to(obj::text,'UTF8')),'hex'),
          'eligible',obj->'request'->>'status'='Solved');
        row_count=row_count+1; total_bytes=total_bytes+octet_length(x::text);
        if row_count>1000 or total_bytes>4000000 then raise exception 'Excel backup is too large. Choose a shorter date range.'; end if;
        records=array_append(records,x);
      end loop;
    elsif run_row.kind='activity' then
      select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'schema',c.schema) order by c.position,c.name),'[]') into categories
      from public.wlf_ri_categories c where c.active or exists(
        select 1 from public.wlf_ri_entries e where e.category=c.id and e.deleted_at is null);
      for source_row in
        select e.* from public.wlf_ri_entries e where e.deleted_at is null
          and (period_from is null or (e.created_at at time zone 'Asia/Dhaka')::date between period_from and period_to)
        order by e.created_at,e.id limit 1001
      loop
        obj=to_jsonb(source_row);
        x=jsonb_build_object('entry',obj,'id',source_row.id,'fingerprint',encode(sha256(convert_to(obj::text,'UTF8')),'hex'),
          'eligible',source_row.status in ('Completed','Solved'));
        row_count=row_count+1; total_bytes=total_bytes+octet_length(x::text);
        if row_count>1000 or total_bytes>4000000 then raise exception 'Excel backup is too large. Choose a shorter date range.'; end if;
        records=array_append(records,x);
      end loop;
    elsif run_row.kind='project' then
      for source_row in
        select p.*, o.name owner_name from public.wlf_ri_projects p left join public.wlf_profiles o on o.id=p.owner
        where p.deleted_at is null
          and (period_from is null or (p.created_at at time zone 'Asia/Dhaka')::date between period_from and period_to)
        order by p.created_at,p.id limit 1001
      loop
        obj=to_jsonb(source_row)-'owner_name';
        x=jsonb_build_object('project',obj,'ownerName',source_row.owner_name,'id',source_row.id,
          'fingerprint',encode(sha256(convert_to(obj::text,'UTF8')),'hex'),'eligible',source_row.data->>'status'='Done');
        row_count=row_count+1; total_bytes=total_bytes+octet_length(x::text);
        if row_count>1000 or total_bytes>4000000 then raise exception 'Excel backup is too large. Choose a shorter date range.'; end if;
        records=array_append(records,x);
      end loop;
    elsif run_row.kind='qms' then
      for source_row in
        select q.* from wlf_private.qms_lifts q where q.deleted_at is null
          and (period_from is null or (q.created_at at time zone 'Asia/Dhaka')::date between period_from and period_to)
        order by q.created_at,q.id limit 1001
      loop
        obj=to_jsonb(source_row);
        x=jsonb_build_object('lift',obj||jsonb_build_object('parts',wlf_private.qms_parts_open(source_row.parts),
            'selection',wlf_private.qms_sel_open(source_row.selection)),
          'id',source_row.id,'fingerprint',encode(sha256(convert_to(obj::text,'UTF8')),'hex'),'eligible',true);
        row_count=row_count+1; total_bytes=total_bytes+octet_length(x::text);
        if row_count>1000 or total_bytes>4000000 then raise exception 'Excel backup is too large. Choose a shorter date range.'; end if;
        records=array_append(records,x);
      end loop;
    else  -- damage / claim: both are stored in the same demand record
      for source_row in
        select d.* from wlf_private.damage_demands d
        where (run_row.kind='damage' or d.claim_at is not null)
          and (period_from is null or (case when run_row.kind='claim' then d.claim_at else d.created_at end
               at time zone 'Asia/Dhaka')::date between period_from and period_to)
        order by d.demand_no limit 1001
      loop
        obj=to_jsonb(source_row);
        x=jsonb_build_object('demand',obj,'id',source_row.request_id,'fingerprint',encode(sha256(convert_to(obj::text,'UTF8')),'hex'),
          'eligible',wlf_private.excel_eligible(run_row.kind,jsonb_populate_record(null::wlf_private.damage_demands,obj)));
        row_count=row_count+1; total_bytes=total_bytes+octet_length(x::text);
        if row_count>1000 or total_bytes>4000000 then raise exception 'Excel backup is too large. Choose a shorter date range.'; end if;
        records=array_append(records,x);
      end loop;
    end if;
    update wlf_private.excel_runs set nonce=(payload->>'nonce')::uuid,lease_until=now()+interval '2 minutes',
      items=coalesce((select jsonb_agg(jsonb_build_object('id',item->'id','fingerprint',item->'fingerprint',
        'eligible',item->'eligible')) from unnest(records) item),'[]') where id=run_id;
    return jsonb_build_object('verified',false,'kind',run_row.kind,'total',row_count,'categories',categories,
      'records',to_jsonb(records));
  end if;

  if action='release' then
    update wlf_private.excel_runs set lease_until=null,nonce=null
      where id=run_id and workbook_id is null and nonce=(payload->>'nonce')::uuid;
    return 'true';
  elsif action='verify' then
    if run_row.workbook_id is not null or run_row.nonce is distinct from (payload->>'nonce')::uuid
       or coalesce(payload->>'workbookId','') !~ '^[-a-zA-Z0-9_]{5,200}$'
       or coalesce(payload->>'workbookHash','') !~ '^[a-f0-9]{64}$'
       or (run_row.with_clear and (coalesce(payload->>'recoveryId','') !~ '^[-a-zA-Z0-9_]{5,200}$'
          or coalesce(payload->>'recoveryHash','') !~ '^[a-f0-9]{64}$')) then
      raise exception 'Excel backup verification rejected';
    end if;
    update wlf_private.excel_runs set workbook_id=payload->>'workbookId',workbook_hash=payload->>'workbookHash',
      recovery_id=payload->>'recoveryId',recovery_hash=payload->>'recoveryHash',nonce=null,lease_until=null
      where id=run_id returning * into run_row;
    return wlf_private.excel_receipt(run_row);
  elsif action='clear' then
    if not run_row.with_clear or run_row.workbook_id is null or run_row.recovery_id is null then
      raise exception 'Verified workbook and recovery file required for Clear';
    end if;
    if run_row.clear_finished then return wlf_private.excel_receipt(run_row); end if;
    if run_row.kind='support' then
      perform r.id from public.wlf_requests r
        join jsonb_array_elements(run_row.items) i on r.id=(i->>'id')::uuid
        where (i->>'eligible')::boolean order by r.id for update of r;
      select array_agg(r.id) into ids from public.wlf_requests r
        join jsonb_array_elements(run_row.items) i on r.id=(i->>'id')::uuid
        where (i->>'eligible')::boolean and r.deleted_at is null and r.status='Solved'
          and encode(sha256(convert_to(wlf_private.backup_record(r)::text,'UTF8')),'hex')=i->>'fingerprint';
      if ids is not null then
        insert into wlf_private.archived_operations(actor,mutation_id,request_id)
          select o.actor,o.mutation_id,o.request_id from public.wlf_operations o where o.request_id=any(ids) on conflict do nothing;
        delete from public.wlf_operations where request_id=any(ids);
        delete from public.wlf_history where request_id=any(ids);
        delete from public.wlf_requests where id=any(ids);
      end if;
    elsif run_row.kind='activity' then
      perform e.id from public.wlf_ri_entries e
        join jsonb_array_elements(run_row.items) i on e.id=(i->>'id')::uuid
        where (i->>'eligible')::boolean order by e.id for update of e;
      select array_agg(e.id) into ids from public.wlf_ri_entries e
        join jsonb_array_elements(run_row.items) i on e.id=(i->>'id')::uuid
        where (i->>'eligible')::boolean and e.deleted_at is null and e.status in ('Completed','Solved')
          and encode(sha256(convert_to(to_jsonb(e)::text,'UTF8')),'hex')=i->>'fingerprint';
      if ids is not null then
        insert into wlf_private.ri_entry_archive(id) select unnest(ids) on conflict do nothing;
        delete from public.wlf_ri_entries where id=any(ids);
      end if;
    elsif run_row.kind='project' then
      perform e.id from public.wlf_ri_projects e
        join jsonb_array_elements(run_row.items) i on e.id=(i->>'id')::uuid
        where (i->>'eligible')::boolean order by e.id for update of e;
      select array_agg(e.id) into ids from public.wlf_ri_projects e
        join jsonb_array_elements(run_row.items) i on e.id=(i->>'id')::uuid
        where (i->>'eligible')::boolean and e.deleted_at is null and e.data->>'status'='Done'
          and encode(sha256(convert_to(to_jsonb(e)::text,'UTF8')),'hex')=i->>'fingerprint';
      if ids is not null then delete from public.wlf_ri_projects where id=any(ids); end if;
    elsif run_row.kind='qms' then
      perform e.id from wlf_private.qms_lifts e
        join jsonb_array_elements(run_row.items) i on e.id=(i->>'id')::uuid
        where (i->>'eligible')::boolean order by e.id for update of e;
      select array_agg(e.id) into ids from wlf_private.qms_lifts e
        join jsonb_array_elements(run_row.items) i on e.id=(i->>'id')::uuid
        where (i->>'eligible')::boolean and e.deleted_at is null
          and encode(sha256(convert_to(to_jsonb(e)::text,'UTF8')),'hex')=i->>'fingerprint';
      if ids is not null then
        delete from wlf_private.qms_lifts where id=any(ids);
        perform wlf_private.hw_snap_gc();
      end if;
    else
      perform e.request_id from wlf_private.damage_demands e
        join jsonb_array_elements(run_row.items) i on e.request_id=(i->>'id')::uuid
        where (i->>'eligible')::boolean order by e.request_id for update of e;
      select array_agg(e.request_id) into ids from wlf_private.damage_demands e
        join jsonb_array_elements(run_row.items) i on e.request_id=(i->>'id')::uuid
        where (i->>'eligible')::boolean and wlf_private.excel_eligible(run_row.kind,e)
          and encode(sha256(convert_to(to_jsonb(e)::text,'UTF8')),'hex')=i->>'fingerprint';
      if ids is not null then delete from wlf_private.damage_demands where request_id=any(ids); end if;
    end if;
    update wlf_private.excel_runs set clear_finished=true,cleared_ids=coalesce(ids,'{}')
      where id=run_id returning * into run_row;
    return wlf_private.excel_receipt(run_row);
  elsif action='restore' then
    archive=payload->'archive';
    if run_row.recovery_id is null or not run_row.clear_finished or run_row.restored_at is not null
      or archive->>'format' is distinct from 'WLF-EXCEL-RECOVERY-2.2'
      or archive->>'project' is distinct from payload->>'project' or archive->>'id' is distinct from run_id::text
      or archive->>'kind' is distinct from run_row.kind or jsonb_typeof(archive->'records') is distinct from 'array'
      or jsonb_array_length(archive->'records')>1000 then
      raise exception 'This recovery file cannot be applied';
    end if;
    if run_row.kind='support' then
      entries=array(select r-'id'-'fingerprint'-'eligible'-'authorName'-'assigneeName'-'solverName'
        from jsonb_array_elements(archive->'records') r where (r->'request'->>'id')::uuid=any(run_row.cleared_ids));
      for restore_offset in 1..coalesce(cardinality(entries),0) by 25 loop
        x=public.wlf_backup_admin('restore',actor,jsonb_build_object('project',payload->>'project','archive',
          jsonb_build_object('format','WLF-SUPPORT-2.1','project',payload->>'project','records',to_jsonb(entries[restore_offset:restore_offset+24]))));
        restored=restored+(x->>'restored')::int;
      end loop;
    elsif run_row.kind='activity' then
      insert into public.wlf_ri_entries
        select (jsonb_populate_record(null::public.wlf_ri_entries,r->'entry')).*
        from jsonb_array_elements(archive->'records') r
        where (r->'entry'->>'id')::uuid=any(run_row.cleared_ids)
        on conflict(id) do nothing;
      get diagnostics restored=row_count;
    elsif run_row.kind='project' then
      insert into public.wlf_ri_projects
        select (jsonb_populate_record(null::public.wlf_ri_projects,r->'project')).*
        from jsonb_array_elements(archive->'records') r
        where (r->'project'->>'id')::uuid=any(run_row.cleared_ids)
        on conflict do nothing;
      get diagnostics restored=row_count;
    elsif run_row.kind='qms' then
      for x in select r->'lift' from jsonb_array_elements(archive->'records') r
               where (r->'lift'->>'id')::uuid=any(run_row.cleared_ids) loop
        rec := jsonb_populate_record(null::wlf_private.qms_lifts, x);
        rec.parts := wlf_private.qms_parts_pack(rec.parts); rec.selection := wlf_private.qms_sel_pack(rec.selection);
        insert into wlf_private.qms_lifts select (rec).* on conflict do nothing;
        get diagnostics n = row_count; restored := restored+n;
      end loop;
    else
      insert into wlf_private.damage_demands overriding system value
        select (jsonb_populate_record(null::wlf_private.damage_demands,r->'demand')).*
        from jsonb_array_elements(archive->'records') r
        where (r->'demand'->>'request_id')::uuid=any(run_row.cleared_ids)
        on conflict do nothing;
      get diagnostics restored=row_count;
    end if;
    update wlf_private.excel_runs set restored_at=now() where id=run_id;
    return jsonb_build_object('restored',restored);
  end if;
  raise exception 'Unsupported Excel backup action';
end
$$;

revoke all on function public.wlf_excel_admin(text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.wlf_excel_admin(text,uuid,jsonb) to service_role;


-- ---------------------------------------------------------------- Support data backup history: delete
do $r$ begin
  if to_regprocedure('public.wlf_backup_admin_before_v262(text,uuid,jsonb)') is null then
    alter function public.wlf_backup_admin(text,uuid,jsonb) rename to wlf_backup_admin_before_v262;
  end if;
end $r$;

create or replace function public.wlf_backup_admin(action text,actor uuid,payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare removed integer;
begin
  if action<>'deleteBackupHistory' then
    return public.wlf_backup_admin_before_v262(action,actor,payload);
  end if;
  if not exists(select 1 from public.wlf_profiles p
    where p.id=actor and p.auth_user_id is not null and p.status='Approved' and p.role='Super Admin') then
    raise exception 'Super Admin only';
  end if;
  if coalesce((payload->>'all')::boolean,false) then
    if payload->>'confirm' is distinct from 'DELETE' then raise exception 'Type DELETE to delete all backup history.'; end if;
    delete from wlf_private.backup_runs;
  else
    delete from wlf_private.backup_runs where id=nullif(payload->>'id','')::uuid;
  end if;
  get diagnostics removed = row_count;
  return jsonb_build_object('deleted',removed);
end
$$;
revoke all on function public.wlf_backup_admin_before_v262(text,uuid,jsonb) from public,anon,authenticated;
revoke all on function public.wlf_backup_admin(text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.wlf_backup_admin(text,uuid,jsonb) to service_role;

-- ---------------------------------------------------------------- API wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v262(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v262;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}');
  result jsonb;
  lift wlf_private.qms_lifts;
begin
  if a='getDocuments' and not wlf_private.can('documents:view') then
    raise exception 'Documents Links access is not enabled for your account.';
  end if;
  if a in ('saveDocumentCategory','deleteDocumentCategory','saveDocument','deleteDocument','saveDocumentFolder','deleteDocumentFolder')
     and not exists(select 1 from public.wlf_profiles where id=auth.uid() and status='Approved' and role='Super Admin') then
    raise exception 'Permission denied: Super Admin only';
  end if;
  if a='deleteQmsLift' and wlf_private.hw_has('qms:delete') then
    select * into lift from wlf_private.qms_lifts where id=nullif(p->>'id','')::uuid and deleted_at is null;
    if found then
      perform wlf_private.bin_add('qms-lift',lift.id::text,lift.lift_id,'QMS lift · '||lift.project,null,auth.uid());
    end if;
  end if;
  result := wlf_private.rpc_before_v262(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.6.2');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v262(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

commit;

select
  (select count(*) from jsonb_array_elements(wlf_private.catalog()) x where x->>'key'='documents:view')=1 as documents_permission_ready,
  (select count(*) from wlf_private.recycle_bin where kind='qms-lift') as qms_lifts_in_bin,
  (select count(*) from public.wlf_profiles where status='Approved' and role<>'Super Admin' and not ('documents:view'=any(permissions))) as users_without_documents,
  to_regprocedure('wlf_private.rpc_before_v262(text,jsonb)') is not null as v262_ready;


-- ==================== UPDATE_V263.sql ====================

-- WLF v2.6.3 — Usage log archive to Google Drive, Backup of all other data, calculations no longer saved.
-- Needs UPDATE_V262.sql first. Safe to run twice. Run in Supabase SQL Editor.
begin;

do $c$ begin
  if to_regprocedure('wlf_private.rpc_before_v262(text,jsonb)') is null and to_regprocedure('wlf_private.rpc_before_v263(text,jsonb)') is null then
    raise exception 'Run UPDATE_V262.sql first (v2.6.2 is not installed).';
  end if;
end $c$;

-- ---------------------------------------------------------------- 1. Usage log: Drive archive before delete
create table if not exists wlf_private.usage_archives(
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  actor uuid,
  rows_count integer not null,
  from_at timestamptz,
  to_at timestamptz,
  file_id text not null,
  sha256 text not null
);
alter table wlf_private.usage_archives enable row level security;
revoke all on wlf_private.usage_archives from public, anon, authenticated;

create or replace function public.wlf_usage_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  cutoff timestamptz := now()-interval '7 days';
  max_id bigint; cnt integer; gone integer; stamp timestamptz; first_at timestamptz; last_at timestamptz; rows_json jsonb;
begin
  if not exists(select 1 from public.wlf_profiles where id=actor and status='Approved' and role='Super Admin') then
    raise exception 'Super Admin only';
  end if;
  if action='prepare' then
    select coalesce(jsonb_agg(jsonb_build_object('id',l.id,'at',l.at,'who',coalesce(wlf_private.person_label(l.actor),''),
        'action',l.action,'details',coalesce(l.details,'')) order by l.id),'[]'),count(*),max(l.id),min(l.at),max(l.at)
      into rows_json,cnt,max_id,first_at,last_at
      from (select * from public.wlf_usage where at<cutoff order by id limit 20000) l;
    return jsonb_build_object('count',cnt,'maxId',max_id,'cutoff',cutoff,'from',first_at,'to',last_at,
      'remaining',(select count(*) from public.wlf_usage where at<cutoff)-cnt,'rows',rows_json);
  elsif action='finish' then
    if coalesce(payload->>'fileId','')!~'^[-a-zA-Z0-9_]{5,200}$' or coalesce(payload->>'sha256','')!~'^[0-9a-f]{64}$' then
      raise exception 'The verified Drive file is missing. Nothing was deleted.';
    end if;
    max_id := (payload->>'maxId')::bigint; cnt := (payload->>'count')::integer; stamp := (payload->>'cutoff')::timestamptz;
    if stamp>now()-interval '7 days' then raise exception 'Only rows older than 7 days can be deleted.'; end if;
    select min(at),max(at) into first_at,last_at from public.wlf_usage where id<=max_id and at<stamp;
    delete from public.wlf_usage where id<=max_id and at<stamp;
    get diagnostics gone = row_count;
    if gone>cnt then raise exception 'The log changed after the backup. Nothing was deleted.'; end if;
    insert into wlf_private.usage_archives(actor,rows_count,from_at,to_at,file_id,sha256)
      values(actor,gone,first_at,last_at,payload->>'fileId',payload->>'sha256');
    insert into wlf_private.purge_log(actor,what,counts)
      values(actor,'Activity log saved to Google Drive, then deleted (older than 7 days)',jsonb_build_object('usage-log',gone));
    return jsonb_build_object('deleted',gone);
  elsif action='history' then
    return (select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'created_at',a.created_at,'rows',a.rows_count,'from',a.from_at,'to',a.to_at) order by a.created_at desc),'[]')
      from (select * from wlf_private.usage_archives order by created_at desc limit 30) a);
  end if;
  raise exception 'Unsupported usage archive action';
end
$$;
revoke all on function public.wlf_usage_admin(text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.wlf_usage_admin(text,uuid,jsonb) to service_role;

-- Safety net only: the Drive archive runs from the Super Admin session. Rows are deleted without an archive
-- only when they are older than 30 days, so the database can never fill up even if nobody opens the app.
create or replace function wlf_private.usage_autopurge() returns trigger
language plpgsql security definer set search_path='' as $$
declare due integer; gone bigint;
begin
  update wlf_private.usage_housekeeping set last_run=now()
    where id=1 and last_run<now()-interval '1 hour' returning 1 into due;
  if due is not null then
    delete from public.wlf_usage where at<now()-interval '30 days';
    get diagnostics gone = row_count;
    if gone>0 then
      insert into wlf_private.purge_log(actor,what,counts)
        values (null,'Usage log older than 30 days (automatic safety net, not archived)',jsonb_build_object('usage-log',gone));
    end if;
  end if;
  return null;
end
$$;

-- ---------------------------------------------------------------- 2. Backup of all other data
create table if not exists wlf_private.full_backups(
  id uuid primary key,
  created_at timestamptz not null default now(),
  actor uuid,
  counts jsonb not null,
  bytes integer not null,
  file_id text not null,
  sha256 text not null
);
alter table wlf_private.full_backups enable row level security;
revoke all on wlf_private.full_backups from public, anon, authenticated;

create or replace function public.wlf_full_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  spec text[][] := array[
    ['public.wlf_profiles','users'],['public.wlf_settings','settings'],['public.wlf_forms','support-forms'],
    ['public.wlf_ri_categories','ri-categories'],['public.wlf_troubleshooting','troubleshooting'],['public.wlf_components','components'],
    ['public.wlf_document_categories','document-categories'],['public.wlf_document_folders','document-folders'],['public.wlf_documents','documents'],
    ['wlf_private.hw_catalogue','hardware-catalogue'],['wlf_private.hw_suggest','hardware-suggest'],['wlf_private.announcements','announcements']];
  i integer; tbl text; key text; rows_json jsonb; tables jsonb := '{}'; counts jsonb := '{}'; n integer; archive jsonb; restored jsonb := '{}';
  run wlf_private.full_backups;
begin
  if not exists(select 1 from public.wlf_profiles where id=actor and status='Approved' and role='Super Admin') then
    raise exception 'Super Admin only';
  end if;
  if action='history' then
    return (select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'created_at',r.created_at,'counts',r.counts,'bytes',r.bytes) order by r.created_at desc),'[]')
      from (select * from wlf_private.full_backups order by created_at desc limit 100) r);
  elsif action='deleteHistory' then
    if coalesce((payload->>'all')::boolean,false) then
      if payload->>'confirm' is distinct from 'DELETE' then raise exception 'Type DELETE to delete all backup history.'; end if;
      delete from wlf_private.full_backups;
    else
      delete from wlf_private.full_backups where id=nullif(payload->>'id','')::uuid;
    end if;
    get diagnostics n = row_count;
    return jsonb_build_object('deleted',n);
  elsif action='export' then
    for i in 1..array_length(spec,1) loop
      execute format('select coalesce(jsonb_agg(to_jsonb(x)),''[]''::jsonb) from %s x',spec[i][1]) into rows_json;
      tables := tables || jsonb_build_object(spec[i][2],rows_json);
      counts := counts || jsonb_build_object(spec[i][2],jsonb_array_length(rows_json));
    end loop;
    if octet_length(tables::text)>7000000 then raise exception 'The data is too large for one backup file.'; end if;
    return jsonb_build_object('id',gen_random_uuid(),'counts',counts,'tables',tables);
  elsif action='record' then
    if coalesce(payload->>'fileId','')!~'^[-a-zA-Z0-9_]{5,200}$' or coalesce(payload->>'sha256','')!~'^[0-9a-f]{64}$' then
      raise exception 'The verified Drive file is missing.';
    end if;
    insert into wlf_private.full_backups(id,actor,counts,bytes,file_id,sha256)
      values((payload->>'id')::uuid,actor,coalesce(payload->'counts','{}'),coalesce((payload->>'bytes')::integer,0),payload->>'fileId',payload->>'sha256')
      on conflict(id) do nothing;
    return jsonb_build_object('id',payload->>'id');
  elsif action='read' then
    select * into run from wlf_private.full_backups where id=nullif(payload->>'id','')::uuid;
    if not found then raise exception 'Backup not found. It may have been deleted from the history.'; end if;
    return jsonb_build_object('id',run.id,'created_at',run.created_at,'counts',run.counts,'bytes',run.bytes,'file_id',run.file_id,'sha256',run.sha256);
  elsif action='restore' then
    archive := payload->'archive';
    if archive->>'format' is distinct from 'WLF-FULL-2.6.3' or jsonb_typeof(archive->'tables')<>'object' then raise exception 'Invalid backup file.'; end if;
    -- users are only kept in the file for reference: they belong to Supabase Auth and are never restored from here
    for i in 1..array_length(spec,1) loop
      continue when spec[i][2]='users';
      rows_json := archive->'tables'->spec[i][2];
      continue when rows_json is null or jsonb_typeof(rows_json)<>'array' or jsonb_array_length(rows_json)=0;
      execute format('insert into %s overriding system value select * from jsonb_populate_recordset(null::%s,$1) on conflict do nothing',spec[i][1],spec[i][1]) using rows_json;
      get diagnostics n = row_count;
      restored := restored || jsonb_build_object(spec[i][2],n);
    end loop;
    return jsonb_build_object('restored',restored);
  end if;
  raise exception 'Unsupported backup action';
end
$$;
revoke all on function public.wlf_full_admin(text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.wlf_full_admin(text,uuid,jsonb) to service_role;

-- ---------------------------------------------------------------- 3. API wrapper: calculations are no longer saved
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v263(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v263;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  if a='saveEngineeringRecord' then
    raise exception 'Saving calculations has been removed. Use Print / Save as PDF.';
  end if;
  result := wlf_private.rpc_before_v263(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.6.3');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.rpc_before_v263(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

commit;

select
  to_regprocedure('public.wlf_usage_admin(text,uuid,jsonb)') is not null as usage_archive_ready,
  to_regprocedure('public.wlf_full_admin(text,uuid,jsonb)') is not null as full_backup_ready,
  (select count(*) from public.wlf_records) as saved_calculations_left,
  to_regprocedure('wlf_private.rpc_before_v263(text,jsonb)') is not null as v263_ready;


-- ==================== UPDATE_V264.sql ====================

-- WLF v2.6.4 · Admin Panel (per R&I user activity) and the Admin Panel permission name
-- Requires UPDATE_V263.sql (v2.6.3). Safe to run again.
begin;

do $c$ begin
  if to_regprocedure('wlf_private.rpc_before_v263(text,jsonb)') is null and to_regprocedure('wlf_private.rpc_before_v264(text,jsonb)') is null then
    raise exception 'Run UPDATE_V263.sql first (v2.6.3 is not installed).';
  end if;
end $c$;

-- ---------------------------------------------------------------- 1. minutes recorded in an R&I activity entry
create or replace function wlf_private.entry_minutes(vals jsonb) returns numeric
language sql immutable set search_path='' as $$
  select coalesce(sum(case when v ~ '^\s*[0-9]+(\.[0-9]+)?\s*$' then v::numeric end),0)
  from (select vals->>k v from unnest(array['duration_minute','duration_min','duration']) k) z
$$;

-- ---------------------------------------------------------------- 2. Admin Panel data: one block per approved R&I user
create or replace function wlf_private.admin_panel(p jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare pr record;
begin
  if not wlf_private.ri_enabled('workspace:dashboard') then raise exception 'Admin Panel access required'; end if;
  select * into pr from wlf_private.period(p);
  return jsonb_build_object('from',pr.d_from,'to',pr.d_to,
    'months',(select jsonb_agg(label order by i) from wlf_private.last_months()),
    'users',coalesce((select jsonb_agg(jsonb_build_object(
      'id',u.id,'name',wlf_private.person_label(u.id),
      'sectors',(select jsonb_agg(jsonb_build_object('section',s.k,'entries',x.n,'completed',x.c,'ongoing',x.o,'incomplete',x.i,'minutes',x.m) order by s.o)
        from (values ('team',1),('scm',2),('sales',3),('reports',4)) s(k,o)
        cross join lateral (
          select count(e.id) n,
            count(*) filter (where lower(e.status) in ('completed','solved','done')) c,
            count(*) filter (where lower(e.status) in ('ongoing','in progress')) o,
            count(*) filter (where lower(e.status) not in ('completed','solved','done','ongoing','in progress')) i,
            coalesce(sum(wlf_private.entry_minutes(e.values)),0) m
          from public.wlf_ri_entries e join public.wlf_ri_categories c on c.id=e.category
          where e.owner=u.id and c.section=s.k and e.deleted_at is null and e.created_at>=pr.t_from and e.created_at<pr.t_to) x),
      'support',(select jsonb_build_object('received',count(*) filter(where h.action='receive'),'solved',count(*) filter(where h.action='solve'),
          'notSolved',count(*) filter(where h.action='notSolved'),'forwarded',count(*) filter(where h.action='forward'))
        from public.wlf_history h join public.wlf_requests r on r.id=h.request_id and r.deleted_at is null
        where h.actor=u.id and h.at>=pr.t_from and h.at<pr.t_to and h.action in ('receive','forward','solve','notSolved')),
      'damage',(select count(*) from wlf_private.damage_demands d where d.confirmed_by=u.id and d.created_at>=pr.t_from and d.created_at<pr.t_to),
      'claims',(select count(*) from wlf_private.damage_demands d where d.claim_by=u.id and d.claim_at>=pr.t_from and d.claim_at<pr.t_to),
      'curve',jsonb_build_object(
        'Activity entries',(select jsonb_agg(coalesce((select count(*) from public.wlf_ri_entries e where e.owner=u.id and e.deleted_at is null
            and date_trunc('month',e.created_at at time zone 'Asia/Dhaka')=m.mon),0) order by m.i) from wlf_private.last_months() m),
        'Support solved',(select jsonb_agg(coalesce((select count(*) from public.wlf_history h join public.wlf_requests r on r.id=h.request_id and r.deleted_at is null
            where h.actor=u.id and h.action='solve' and date_trunc('month',h.at at time zone 'Asia/Dhaka')=m.mon),0) order by m.i) from wlf_private.last_months() m))
      ) order by wlf_private.person_label(u.id))
      from public.wlf_profiles u where u.role='R&I' and u.status='Approved'),'[]'::jsonb));
end
$$;
revoke all on function wlf_private.entry_minutes(jsonb), wlf_private.admin_panel(jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------- 3. permission wording: Dashboard becomes Admin Panel
do $c$ begin
  if to_regprocedure('wlf_private.catalog_before_v264()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v264;
  end if;
end $c$;
create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(case when e->>'key'='workspace:dashboard'
      then e || jsonb_build_object('label','Admin Panel / View team performance and export','group','Admin Panel') else e end order by o),'[]'::jsonb)
  from jsonb_array_elements(wlf_private.catalog_before_v264()) with ordinality t(e,o)
$$;
revoke all on function wlf_private.catalog_before_v264() from public, anon, authenticated;

-- ---------------------------------------------------------------- 4. API wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v264(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v264;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  if a='getAdminPanel' then
    if not wlf_private.approved() then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
    return wlf_private.admin_panel(coalesce(args->0,'{}'));
  end if;
  result := wlf_private.rpc_before_v264(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.6.4');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.rpc_before_v264(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;

select
  to_regprocedure('wlf_private.admin_panel(jsonb)') is not null as admin_panel_ready,
  (select e->>'label' from jsonb_array_elements(wlf_private.catalog()) e where e->>'key'='workspace:dashboard') as permission_label,
  to_regprocedure('wlf_private.rpc_before_v264(text,jsonb)') is not null as v264_ready;


-- ==================== UPDATE_V265.sql ====================

-- WLF v2.6.5 · QMS Paid feature information (input chips, output table 7, special note)
-- Requires UPDATE_V264.sql (v2.6.4). Safe to run again. Back up first.
begin;

do $c$ begin
  if to_regprocedure('wlf_private.rpc_before_v264(text,jsonb)') is null and to_regprocedure('wlf_private.rpc_before_v265(text,jsonb)') is null then
    raise exception 'Run UPDATE_V264.sql first (v2.6.4 is not installed).';
  end if;
end $c$;

-- ---------------------------------------------------------------- 1. optional special note on a lift record
alter table wlf_private.qms_lifts add column if not exists paid_note text not null default '';

-- ---------------------------------------------------------------- 2. Paid feature rows (from QMS_Paid_feature_information_input_output.xlsx)
-- One model called 'Paid feature' under each control system. Group = the chip name. Seeded only when the system has no Paid feature rows yet.
do $seed$ begin
  if not exists(select 1 from wlf_private.hw_catalogue where system='MOT' and model='Paid feature') then
    insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort) values
  ('MOT','Paid feature','Voice Announcer','Voice Announcer','','270428','G&Z-PLUS LIFT ANNOUNCER','ARKEL','ARKEL',4610.48,1),
  ('MOT','Paid feature','Access Controller Card+Finger','Access Controller Card+Finger','','271338','Access Controller with card+Finger WAC22','Walton','Walton',9953.34,2),
  ('MOT','Paid feature','Access Controller Card+Finger+Password','Access Controller Card+Finger+Password','','271339','Access Controller with card +finger+password WAC33','Walton','Walton',11475,3),
  ('MOT','Paid feature','Access Controller AI Face','Access Controller AI Face','','473059','AI access controller- WAC44E','Walton','Walton',38475,4),
  ('MOT','Paid feature','RFID Card','RFID Card','','271340','RFID Card','Walton','Walton',19.61,5),
  ('MOT','Paid feature','Cloud Monitoring','Cloud Monitoring','','190727','Arkel Arlift','','',10080.53,6),
  ('MOT','Paid feature','Remote Alarm','Remote Alarm','','190728','Arline-M Center Module','ARKEL','ARKEL',8990.43,7),
  ('MOT','Paid feature','Remote Alarm','Remote Alarm','','190730','Arline-S Cop Speaking Unit','ARKEL','ARKEL',998.15,8),
  ('MOT','Paid feature','Remote Alarm','Remote Alarm','','190729','Arline-S General Speaking Un','ARKEL','ARKEL',1998.42,9),
  ('MOT','Paid feature','Remote Alarm','Remote Alarm','','190731','Arline-S-Int Speaking Uni','ARKEL','ARKEL',1499.13,10),
  ('MOT','Paid feature','BMS','BMS','','','','','',null,11),
  ('MOT','Paid feature','Regenerative drive','Regenerative drive','','321528','Regenerative Device RGN-B06 (Arkel)','ARKEL','ARKEL',93072.84,12);
  end if;
  if not exists(select 1 from wlf_private.hw_catalogue where system='NICE3000+' and model='Paid feature') then
    insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort) values
  ('NICE3000+','Paid feature','Voice Announcer','Voice Announcer','','','','MONARCH','MONARCH',null,1),
  ('NICE3000+','Paid feature','Access Controller Card+Finger','Access Controller Card+Finger','','271338','Access Controller with card+Finger WAC22','Walton','Walton',9953.34,2),
  ('NICE3000+','Paid feature','Access Controller Card+Finger+Password','Access Controller Card+Finger+Password','','271339','Access Controller with card +finger+password WAC33','Walton','Walton',11475,3),
  ('NICE3000+','Paid feature','Access Controller AI Face','Access Controller AI Face','','473059','AI access controller- WAC44E','Walton','Walton',38475,4),
  ('NICE3000+','Paid feature','RFID Card','RFID Card','','271340','RFID Card','Walton','Walton',19.61,5),
  ('NICE3000+','Paid feature','Cloud Monitoring','Cloud Monitoring','','','','MONARCH','MONARCH',null,6),
  ('NICE3000+','Paid feature','Remote Alarm','Remote Alarm','','','','MONARCH','MONARCH',null,7),
  ('NICE3000+','Paid feature','Remote Alarm','Remote Alarm','','','','MONARCH','MONARCH',null,8),
  ('NICE3000+','Paid feature','Remote Alarm','Remote Alarm','','','','MONARCH','MONARCH',null,9),
  ('NICE3000+','Paid feature','Remote Alarm','Remote Alarm','','','','MONARCH','MONARCH',null,10),
  ('NICE3000+','Paid feature','BMS','BMS','','','','','',null,11),
  ('NICE3000+','Paid feature','Regenerative drive','Regenerative drive 5 kW','5 kW','','','MONARCH','MONARCH',null,12),
  ('NICE3000+','Paid feature','Regenerative drive','Regenerative drive 7 kW','7 kW','','','MONARCH','MONARCH',null,13),
  ('NICE3000+','Paid feature','Regenerative drive','Regenerative drive 11 kW','11 kW','','','MONARCH','MONARCH',null,14),
  ('NICE3000+','Paid feature','Regenerative drive','Regenerative drive 15 kW','15 kW','494757','Regenerative Device - MCTC-AFE-4015N','MONARCH','MONARCH',117926.68,15),
  ('NICE3000+','Paid feature','Regenerative drive','Regenerative drive 18 kW','18 kW','','','MONARCH','MONARCH',null,16),
  ('NICE3000+','Paid feature','Regenerative drive','Regenerative drive 22 kW','22 kW','','','MONARCH','MONARCH',null,17),
  ('NICE3000+','Paid feature','Regenerative drive','Regenerative drive 30 kW','30 kW','','','MONARCH','MONARCH',null,18);
  end if;
end $seed$;

-- ---------------------------------------------------------------- 3. QMS reader and writer (section 'paid' and the note)
create or replace function wlf_private.qms_lift_view(r wlf_private.qms_lifts, detailed boolean) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare base jsonb;
begin
  base := jsonb_build_object('id',r.id,'liftId',r.lift_id,'project',r.project,'deliveryDate',r.delivery_date,
    'system',r.system,'controllerModel',r.controller_model,'updatedAt',r.updated_at,'updatedName',r.updated_name,
    'createdName',r.created_name,'revision',r.revision,'paidNote',r.paid_note);
  if detailed then
    base := base || jsonb_build_object('address',r.address,'motorType',r.motor_type,'liftType',r.lift_type,
      'serials',r.serials,'selection',wlf_private.qms_sel_open(r.selection),'parts',wlf_private.qms_parts_open(r.parts),'history',r.history,'createdAt',r.created_at,
      'canEdit',wlf_private.hw_has('qms:edit'),'canDelete',wlf_private.hw_has('qms:delete'));
  end if;
  return base;
end
$$;

create or replace function wlf_private.hw_api(a text, p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  u public.wlf_profiles := wlf_private.me();
  can_read boolean := wlf_private.hw_has('catalogue:edit') or wlf_private.hw_has('qms:components') or wlf_private.hw_has('damage:demand') or u.role='R&I';
  can_edit boolean := wlf_private.hw_has('catalogue:edit');
  r wlf_private.hw_catalogue;
  q wlf_private.qms_lifts;
  rows jsonb;
  n integer;
  rev integer;
  sys text; mdl text;
  it jsonb;
  c wlf_private.hw_catalogue;
  snap jsonb := '[]';
  selc jsonb;
  changes text[] := '{}';
  who text := coalesce(nullif(u.name,''),u.email);
  lid text; term text; code_term text;
  sections text[] := array['control','lop','cop','faceplate','transom','cable','other','avr','paid'];
begin
  if u.id is null or u.status<>'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;

  -- ---- catalogue (read)
  if a='getCatalogue' then
    if not can_read then raise exception 'Hardware Catalogue access required.'; end if;
    select coalesce(jsonb_agg(wlf_private.hw_row(x) order by x.system,x.model,x.sort,x.created_at),'[]') into rows
      from wlf_private.hw_catalogue x where x.deleted_at is null;
    return jsonb_build_object('rows',rows,'canEdit',can_edit,
      'map',coalesce((select jsonb_agg(jsonb_build_object('keyword',keyword,'groups',groups) order by keyword) from wlf_private.hw_suggest),'[]'));
  end if;

  -- ---- catalogue (write)
  if a in ('saveCatalogueRow','deleteCatalogueRow','newCatalogueModel','renameCatalogueModel','deleteCatalogueModel','importCatalogue','saveCatalogueMap') then
    if not can_edit then raise exception 'Hardware Catalogue edit permission required.'; end if;
  end if;

  if a='saveCatalogueRow' then
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'model',80,'Model');
    if sys='' or mdl='' then raise exception 'Select the control system and model.'; end if;
    if coalesce(p->>'value','')<>'' and (p->>'value') !~ '^[0-9]{1,12}([.][0-9]{1,2})?$' then raise exception 'Value must be a number.'; end if;
    if nullif(p->>'id','') is not null then
      select * into r from wlf_private.hw_catalogue where id=(p->>'id')::uuid and deleted_at is null for update;
      if not found then raise exception 'This row was deleted. Refresh the catalogue.'; end if;
      if r.revision is distinct from (p->>'revision')::integer then raise exception 'CONFLICT: This row was changed by someone else. Refresh and try again.'; end if;
      update wlf_private.hw_catalogue set system=sys,model=mdl,grp=wlf_private.hw_clean(p->>'grp',80,'Group'),
        hardware=wlf_private.hw_clean(p->>'hardware',160,'Hardware'),spec=wlf_private.hw_clean(p->>'spec',240,'Spec'),
        item_code=wlf_private.hw_clean(p->>'itemCode',60,'Item code'),item_name=wlf_private.hw_clean(p->>'itemName',240,'Item name'),
        brand=wlf_private.hw_clean(p->>'brand',80,'Brand'),supplier=wlf_private.hw_clean(p->>'supplier',80,'Supplier'),
        value=nullif(p->>'value','')::numeric,revision=revision+1,updated_at=now(),updated_by=u.id
        where id=r.id returning * into r;
    else
      insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,updated_by)
      values(sys,mdl,wlf_private.hw_clean(p->>'grp',80,'Group'),wlf_private.hw_clean(p->>'hardware',160,'Hardware'),
        wlf_private.hw_clean(p->>'spec',240,'Spec'),wlf_private.hw_clean(p->>'itemCode',60,'Item code'),
        wlf_private.hw_clean(p->>'itemName',240,'Item name'),wlf_private.hw_clean(p->>'brand',80,'Brand'),
        wlf_private.hw_clean(p->>'supplier',80,'Supplier'),nullif(p->>'value','')::numeric,
        coalesce((select max(sort) from wlf_private.hw_catalogue where system=sys and model=mdl and deleted_at is null),0)+1,u.id)
      returning * into r;
    end if;
    return wlf_private.hw_row(r);
  end if;

  if a='deleteCatalogueRow' then
    update wlf_private.hw_catalogue set deleted_at=now(),updated_at=now(),updated_by=u.id,revision=revision+1
      where id=(p->>'id')::uuid and deleted_at is null;
    return jsonb_build_object('ok',true);
  end if;

  if a='newCatalogueModel' then
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'model',80,'Model');
    if sys='' or mdl='' then raise exception 'Enter the control system and the new model name.'; end if;
    if exists(select 1 from wlf_private.hw_catalogue where lower(system)=lower(sys) and lower(model)=lower(mdl) and deleted_at is null) then
      raise exception 'This model already exists in the catalogue.'; end if;
    if nullif(p->>'copyFrom','') is not null then
      insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,updated_by)
      select sys,mdl,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,u.id
        from wlf_private.hw_catalogue where system=sys and model=p->>'copyFrom' and deleted_at is null;
      get diagnostics n = row_count;
    else
      insert into wlf_private.hw_catalogue(system,model,grp,sort,updated_by)
        select sys,mdl,case when upper(sys)='AVR' then 'AVR' else '' end,g,u.id from generate_series(1,6) g;
      n := 6;
    end if;
    return jsonb_build_object('ok',true,'rows',n);
  end if;

  if a='renameCatalogueModel' then
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'to',80,'Model');
    if mdl='' then raise exception 'Enter the new model name.'; end if;
    if exists(select 1 from wlf_private.hw_catalogue where system=sys and model=mdl and deleted_at is null) then
      raise exception 'A model with this name already exists.'; end if;
    update wlf_private.hw_catalogue set model=mdl,updated_at=now(),updated_by=u.id,revision=revision+1
      where system=sys and model=p->>'from' and deleted_at is null;
    return jsonb_build_object('ok',true);
  end if;

  if a='deleteCatalogueModel' then
    update wlf_private.hw_catalogue set deleted_at=now(),updated_at=now(),updated_by=u.id,revision=revision+1
      where system=p->>'system' and model=p->>'model' and deleted_at is null;
    get diagnostics n = row_count;
    return jsonb_build_object('ok',true,'rows',n);
  end if;

  if a='importCatalogue' then
    if jsonb_typeof(p->'rows')<>'array' or jsonb_array_length(p->'rows')=0 then raise exception 'No rows to import.'; end if;
    if jsonb_array_length(p->'rows')>2000 then raise exception 'Import at most 2000 rows at a time.'; end if;
    n := 0;
    for it in select * from jsonb_array_elements(p->'rows') loop
      sys := wlf_private.hw_clean(it->>'system',60,'Control system'); mdl := wlf_private.hw_clean(it->>'model',80,'Model');
      if sys='' or mdl='' then continue; end if;
      insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,updated_by)
      values(sys,mdl,wlf_private.hw_clean(it->>'grp',80,'Group'),wlf_private.hw_clean(it->>'hardware',160,'Hardware'),
        wlf_private.hw_clean(it->>'spec',240,'Spec'),wlf_private.hw_clean(it->>'itemCode',60,'Item code'),
        wlf_private.hw_clean(it->>'itemName',240,'Item name'),wlf_private.hw_clean(it->>'brand',80,'Brand'),
        wlf_private.hw_clean(it->>'supplier',80,'Supplier'),
        case when coalesce(it->>'value','') ~ '^[0-9]{1,12}([.][0-9]{1,2})?$' then (it->>'value')::numeric end,
        coalesce((select max(sort) from wlf_private.hw_catalogue where system=sys and model=mdl and deleted_at is null),0)+1,u.id);
      n := n+1;
    end loop;
    return jsonb_build_object('ok',true,'imported',n);
  end if;

  if a='saveCatalogueMap' then
    if jsonb_typeof(p->'rows')<>'array' or jsonb_array_length(p->'rows')>200 then raise exception 'Invalid suggestion list.'; end if;
    delete from wlf_private.hw_suggest where true;
    for it in select * from jsonb_array_elements(p->'rows') loop
      if btrim(coalesce(it->>'keyword',''))='' then continue; end if;
      insert into wlf_private.hw_suggest(keyword,groups)
        values(lower(btrim(it->>'keyword')),coalesce((select array_agg(btrim(g)) from jsonb_array_elements_text(it->'groups') g where btrim(g)<>''),'{}'))
        on conflict (keyword) do update set groups=excluded.groups;
    end loop;
    return jsonb_build_object('ok',true);
  end if;

  -- ---- QMS lift records
  if a in ('getQmsLifts','getQmsLift','saveQmsLift','deleteQmsLift') then
    if not wlf_private.hw_has('qms:components') then raise exception 'QMS access required.'; end if;
  end if;

  if a='getQmsLifts' then
    term := lower(btrim(coalesce(p->>'liftId',''))); lid := lower(btrim(coalesce(p->>'project','')));
    code_term := lower(btrim(coalesce(p->>'itemCode','')));
    select coalesce(jsonb_agg(wlf_private.qms_lift_view(x,coalesce((p->>'full')::boolean,false)) order by x.updated_at desc),'[]') into rows
    from (select * from wlf_private.qms_lifts z where z.deleted_at is null
      and (term='' or lower(z.lift_id) like '%'||term||'%')
      and (lid='' or lower(z.project) like '%'||lid||'%')
      and (code_term='' or exists(select 1 from jsonb_array_elements(wlf_private.qms_parts_open(z.parts)) pp
           where lower(pp->>'code')=code_term or lower(pp->>'name') like '%'||code_term||'%'))
      order by z.updated_at desc limit case when coalesce((p->>'full')::boolean,false) then 300 else 60 end) x;
    return jsonb_build_object('rows',rows);
  end if;

  if a='getQmsLift' then
    select * into q from wlf_private.qms_lifts where id=(p->>'id')::uuid and deleted_at is null;
    if not found then raise exception 'This lift record was not found.'; end if;
    return wlf_private.qms_lift_view(q,true);
  end if;

  if a='deleteQmsLift' then
    if not wlf_private.hw_has('qms:delete') then raise exception 'QMS delete permission required.'; end if;
    update wlf_private.qms_lifts set deleted_at=now(),deleted_by=u.id,revision=revision+1,
      history=history||jsonb_build_array(jsonb_build_object('at',now(),'by',who,'action','deleted'))
      where id=(p->>'id')::uuid and deleted_at is null;
    return jsonb_build_object('ok',true);
  end if;

  if a='saveQmsLift' then
    lid := wlf_private.hw_clean(p->>'liftId',80,'Lift ID');
    if lid='' then raise exception 'Enter the Lift ID.'; end if;
    if wlf_private.hw_clean(p->>'project',180,'Project name')='' then raise exception 'Enter the project name.'; end if;
    if coalesce(p->>'deliveryDate','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Select the delivery date.'; end if;
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'controllerModel',80,'Controller model');
    if sys='' or mdl='' then raise exception 'Select the control system and the controller model.'; end if;
    if jsonb_typeof(coalesce(p->'items','[]'))<>'array' or jsonb_array_length(coalesce(p->'items','[]'))>300 then raise exception 'Too many components selected.'; end if;
    if octet_length(coalesce(p->'selection','{}')::text)>60000 then raise exception 'Motor selection data is too large.'; end if;
    if jsonb_typeof(coalesce(p->'serials','{}'))<>'object' then raise exception 'Invalid serial numbers.'; end if;
    for it in select * from jsonb_array_elements(coalesce(p->'items','[]')) loop
      if not (it->>'section' = any(sections)) then raise exception 'Invalid component section.'; end if;
      select * into c from wlf_private.hw_catalogue where id=(it->>'catalogueId')::uuid;
      if not found then raise exception 'A selected component is no longer in the catalogue. Reload the form.'; end if;
      -- v2.6.1: the catalogue row as it is right now is stored once (shared by every lift that uses the same data)
      snap := snap||jsonb_build_array(jsonb_build_object('section',it->>'section','serial',left(btrim(coalesce(it->>'serial','')),80),
        'h',wlf_private.hw_snap_put(jsonb_build_object('system',c.system,'model',c.model,'grp',c.grp,
        'hardware',c.hardware,'spec',c.spec,'code',c.item_code,'name',c.item_name,'brand',c.brand,'supplier',c.supplier,
        'value',c.value,'catalogueId',c.id))));
    end loop;
    selc := case when p->'selection' is null or jsonb_typeof(p->'selection')='null' then null
                 else jsonb_build_object('h',wlf_private.hw_snap_put(p->'selection')) end;

    select * into q from wlf_private.qms_lifts where id=(p->>'id')::uuid for update;
    if not found then
      if not wlf_private.hw_has('qms:components') then raise exception 'QMS access required.'; end if;
      if exists(select 1 from wlf_private.qms_lifts where lower(btrim(lift_id))=lower(lid) and deleted_at is null) then
        raise exception 'This Lift ID already exists. Search it in QMS Data and edit that record.'; end if;
      insert into wlf_private.qms_lifts(id,lift_id,project,address,delivery_date,motor_type,lift_type,system,controller_model,
        serials,selection,parts,paid_note,created_by,created_name,updated_by,updated_name,history)
      values((p->>'id')::uuid,lid,wlf_private.hw_clean(p->>'project',180,'Project name'),wlf_private.hw_clean(p->>'address',240,'Address'),
        (p->>'deliveryDate')::date,wlf_private.hw_clean(p->>'motorType',40,'Motor type'),wlf_private.hw_clean(p->>'liftType',40,'Lift type'),
        sys,mdl,coalesce(p->'serials','{}'),selc,snap,wlf_private.hw_clean(p->>'paidNote',500,'Special note'),u.id,who,u.id,who,
        jsonb_build_array(jsonb_build_object('at',now(),'by',who,'action','created')))
      returning * into q;
    else
      if q.deleted_at is not null then raise exception 'This lift record was deleted.'; end if;
      if not wlf_private.hw_has('qms:edit') then raise exception 'QMS edit permission required.'; end if;
      if q.revision is distinct from (p->>'revision')::integer then raise exception 'CONFLICT: This lift record was changed by someone else. Refresh and review.'; end if;
      if exists(select 1 from wlf_private.qms_lifts where lower(btrim(lift_id))=lower(lid) and deleted_at is null and id<>q.id) then
        raise exception 'This Lift ID already exists. Search it in QMS Data and edit that record.'; end if;
      if q.lift_id is distinct from lid then changes := array_append(changes,'Lift ID'); end if;
      if q.project is distinct from btrim(p->>'project') then changes := array_append(changes,'Project'); end if;
      if q.delivery_date is distinct from (p->>'deliveryDate')::date then changes := array_append(changes,'Delivery date'); end if;
      if q.controller_model is distinct from mdl then changes := array_append(changes,'Controller model'); end if;
      if q.serials is distinct from coalesce(p->'serials','{}') then changes := array_append(changes,'Serial numbers'); end if;
      if q.selection is distinct from selc then changes := array_append(changes,'Motor selection'); end if;
      if q.parts is distinct from snap then changes := array_append(changes,'Components'); end if;
      if q.paid_note is distinct from wlf_private.hw_clean(p->>'paidNote',500,'Special note') then changes := array_append(changes,'Paid feature note'); end if;
      update wlf_private.qms_lifts set lift_id=lid,project=wlf_private.hw_clean(p->>'project',180,'Project name'),
        address=wlf_private.hw_clean(p->>'address',240,'Address'),delivery_date=(p->>'deliveryDate')::date,
        motor_type=wlf_private.hw_clean(p->>'motorType',40,'Motor type'),lift_type=wlf_private.hw_clean(p->>'liftType',40,'Lift type'),
        system=sys,controller_model=mdl,serials=coalesce(p->'serials','{}'),selection=selc,parts=snap,paid_note=wlf_private.hw_clean(p->>'paidNote',500,'Special note'),
        updated_by=u.id,updated_name=who,updated_at=now(),revision=revision+1,
        history=history||jsonb_build_array(jsonb_build_object('at',now(),'by',who,'action','edited','changed',to_jsonb(changes)))
        where id=q.id returning * into q;
    end if;
    return wlf_private.qms_lift_view(q,true);
  end if;

  raise exception 'Unknown action.';
end
$$;



-- ---------------------------------------------------------------- 4. API wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v265(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v265;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  result := wlf_private.rpc_before_v265(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.6.5');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.rpc_before_v265(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;

select
  (select count(*) from wlf_private.hw_catalogue where model='Paid feature' and system='MOT' and deleted_at is null) as mot_paid_rows,
  (select count(*) from wlf_private.hw_catalogue where model='Paid feature' and system='NICE3000+' and deleted_at is null) as nice_paid_rows,
  exists(select 1 from information_schema.columns where table_schema='wlf_private' and table_name='qms_lifts' and column_name='paid_note') as paid_note_ready,
  to_regprocedure('wlf_private.rpc_before_v265(text,jsonb)') is not null as v265_ready;


-- ==================== UPDATE_V266.sql ====================

-- WLF v2.6.6 · Admin Panel (one dashboard at a time, curves for every dashboard) and a separate Special note on QMS lifts
-- Requires UPDATE_V265.sql (v2.6.5). Safe to run again. Back up first.
begin;

do $c$ begin
  if to_regprocedure('wlf_private.rpc_before_v265(text,jsonb)') is null and to_regprocedure('wlf_private.rpc_before_v266(text,jsonb)') is null then
    raise exception 'Run UPDATE_V265.sql first (v2.6.5 is not installed).';
  end if;
end $c$;

-- ---------------------------------------------------------------- 1. Admin Panel curves: one value per day, last 365 days, per approved R&I user
-- The screen adds the days up into 1 month (daily), 3 months (weekly), 6 and 12 months (monthly). Dhaka dates.
create or replace function wlf_private.admin_series() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare cur date := (now() at time zone 'Asia/Dhaka')::date; t0 timestamptz;
begin
  if not wlf_private.ri_enabled('workspace:dashboard') then raise exception 'Admin Panel access required'; end if;
  t0 := ((cur-364)::timestamp) at time zone 'Asia/Dhaka';
  return jsonb_build_object('end',cur,'days',365,'users',coalesce((
    with days as (select generate_series(cur-364,cur,interval '1 day')::date d),
    usr as (select id from public.wlf_profiles where role='R&I' and status='Approved'),
    ev as (select e.owner o,(e.created_at at time zone 'Asia/Dhaka')::date d,count(*) n,
             count(*) filter (where lower(e.status) in ('completed','solved','done')) c, coalesce(sum(wlf_private.entry_minutes(e.values)),0) m
           from public.wlf_ri_entries e where e.deleted_at is null and e.created_at>=t0 group by 1,2),
    hv as (select h.actor o,(h.at at time zone 'Asia/Dhaka')::date d,
             count(*) filter (where h.action='receive') rc, count(*) filter (where h.action='solve') sv,
             count(*) filter (where h.action='notSolved') ns, count(*) filter (where h.action='forward') fw
           from public.wlf_history h join public.wlf_requests r on r.id=h.request_id and r.deleted_at is null
           where h.at>=t0 and h.action in ('receive','forward','solve','notSolved') group by 1,2),
    dv as (select d0.confirmed_by o,(d0.created_at at time zone 'Asia/Dhaka')::date d,count(*) n from wlf_private.damage_demands d0 where d0.created_at>=t0 group by 1,2),
    cv as (select d1.claim_by o,(d1.claim_at at time zone 'Asia/Dhaka')::date d,count(*) n from wlf_private.damage_demands d1 where d1.claim_at>=t0 group by 1,2)
    select jsonb_agg(jsonb_build_object('id',u.id,'name',wlf_private.person_label(u.id),'s',jsonb_build_object(
      'entries',(select jsonb_agg(coalesce(ev.n,0) order by days.d) from days left join ev on ev.o=u.id and ev.d=days.d),
      'completed',(select jsonb_agg(coalesce(ev.c,0) order by days.d) from days left join ev on ev.o=u.id and ev.d=days.d),
      'hours',(select jsonb_agg(round(coalesce(ev.m,0)/60.0,1) order by days.d) from days left join ev on ev.o=u.id and ev.d=days.d),
      'received',(select jsonb_agg(coalesce(hv.rc,0) order by days.d) from days left join hv on hv.o=u.id and hv.d=days.d),
      'solved',(select jsonb_agg(coalesce(hv.sv,0) order by days.d) from days left join hv on hv.o=u.id and hv.d=days.d),
      'notSolved',(select jsonb_agg(coalesce(hv.ns,0) order by days.d) from days left join hv on hv.o=u.id and hv.d=days.d),
      'forwarded',(select jsonb_agg(coalesce(hv.fw,0) order by days.d) from days left join hv on hv.o=u.id and hv.d=days.d),
      'damage',(select jsonb_agg(coalesce(dv.n,0) order by days.d) from days left join dv on dv.o=u.id and dv.d=days.d),
      'claims',(select jsonb_agg(coalesce(cv.n,0) order by days.d) from days left join cv on cv.o=u.id and cv.d=days.d)))
      order by wlf_private.person_label(u.id))
    from usr u),'[]'::jsonb));
end
$$;
revoke all on function wlf_private.admin_series() from public, anon, authenticated;

-- ---------------------------------------------------------------- 2. Special note is its own part of a lift record (stored in the existing note column, so every backup keeps working)
create or replace function wlf_private.qms_lift_view(r wlf_private.qms_lifts, detailed boolean) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare base jsonb;
begin
  base := jsonb_build_object('id',r.id,'liftId',r.lift_id,'project',r.project,'deliveryDate',r.delivery_date,
    'system',r.system,'controllerModel',r.controller_model,'updatedAt',r.updated_at,'updatedName',r.updated_name,
    'createdName',r.created_name,'revision',r.revision,'specialNote',r.paid_note);
  if detailed then
    base := base || jsonb_build_object('address',r.address,'motorType',r.motor_type,'liftType',r.lift_type,
      'serials',r.serials,'selection',wlf_private.qms_sel_open(r.selection),'parts',wlf_private.qms_parts_open(r.parts),'history',r.history,'createdAt',r.created_at,
      'canEdit',wlf_private.hw_has('qms:edit'),'canDelete',wlf_private.hw_has('qms:delete'));
  end if;
  return base;
end
$$;

create or replace function wlf_private.hw_api(a text, p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  u public.wlf_profiles := wlf_private.me();
  can_read boolean := wlf_private.hw_has('catalogue:edit') or wlf_private.hw_has('qms:components') or wlf_private.hw_has('damage:demand') or u.role='R&I';
  can_edit boolean := wlf_private.hw_has('catalogue:edit');
  r wlf_private.hw_catalogue;
  q wlf_private.qms_lifts;
  rows jsonb;
  n integer;
  rev integer;
  sys text; mdl text;
  it jsonb;
  c wlf_private.hw_catalogue;
  snap jsonb := '[]';
  selc jsonb;
  changes text[] := '{}';
  who text := coalesce(nullif(u.name,''),u.email);
  lid text; term text; code_term text;
  sections text[] := array['control','lop','cop','faceplate','transom','cable','other','avr','paid'];
begin
  if u.id is null or u.status<>'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;

  -- ---- catalogue (read)
  if a='getCatalogue' then
    if not can_read then raise exception 'Hardware Catalogue access required.'; end if;
    select coalesce(jsonb_agg(wlf_private.hw_row(x) order by x.system,x.model,x.sort,x.created_at),'[]') into rows
      from wlf_private.hw_catalogue x where x.deleted_at is null;
    return jsonb_build_object('rows',rows,'canEdit',can_edit,
      'map',coalesce((select jsonb_agg(jsonb_build_object('keyword',keyword,'groups',groups) order by keyword) from wlf_private.hw_suggest),'[]'));
  end if;

  -- ---- catalogue (write)
  if a in ('saveCatalogueRow','deleteCatalogueRow','newCatalogueModel','renameCatalogueModel','deleteCatalogueModel','importCatalogue','saveCatalogueMap') then
    if not can_edit then raise exception 'Hardware Catalogue edit permission required.'; end if;
  end if;

  if a='saveCatalogueRow' then
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'model',80,'Model');
    if sys='' or mdl='' then raise exception 'Select the control system and model.'; end if;
    if coalesce(p->>'value','')<>'' and (p->>'value') !~ '^[0-9]{1,12}([.][0-9]{1,2})?$' then raise exception 'Value must be a number.'; end if;
    if nullif(p->>'id','') is not null then
      select * into r from wlf_private.hw_catalogue where id=(p->>'id')::uuid and deleted_at is null for update;
      if not found then raise exception 'This row was deleted. Refresh the catalogue.'; end if;
      if r.revision is distinct from (p->>'revision')::integer then raise exception 'CONFLICT: This row was changed by someone else. Refresh and try again.'; end if;
      update wlf_private.hw_catalogue set system=sys,model=mdl,grp=wlf_private.hw_clean(p->>'grp',80,'Group'),
        hardware=wlf_private.hw_clean(p->>'hardware',160,'Hardware'),spec=wlf_private.hw_clean(p->>'spec',240,'Spec'),
        item_code=wlf_private.hw_clean(p->>'itemCode',60,'Item code'),item_name=wlf_private.hw_clean(p->>'itemName',240,'Item name'),
        brand=wlf_private.hw_clean(p->>'brand',80,'Brand'),supplier=wlf_private.hw_clean(p->>'supplier',80,'Supplier'),
        value=nullif(p->>'value','')::numeric,revision=revision+1,updated_at=now(),updated_by=u.id
        where id=r.id returning * into r;
    else
      insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,updated_by)
      values(sys,mdl,wlf_private.hw_clean(p->>'grp',80,'Group'),wlf_private.hw_clean(p->>'hardware',160,'Hardware'),
        wlf_private.hw_clean(p->>'spec',240,'Spec'),wlf_private.hw_clean(p->>'itemCode',60,'Item code'),
        wlf_private.hw_clean(p->>'itemName',240,'Item name'),wlf_private.hw_clean(p->>'brand',80,'Brand'),
        wlf_private.hw_clean(p->>'supplier',80,'Supplier'),nullif(p->>'value','')::numeric,
        coalesce((select max(sort) from wlf_private.hw_catalogue where system=sys and model=mdl and deleted_at is null),0)+1,u.id)
      returning * into r;
    end if;
    return wlf_private.hw_row(r);
  end if;

  if a='deleteCatalogueRow' then
    update wlf_private.hw_catalogue set deleted_at=now(),updated_at=now(),updated_by=u.id,revision=revision+1
      where id=(p->>'id')::uuid and deleted_at is null;
    return jsonb_build_object('ok',true);
  end if;

  if a='newCatalogueModel' then
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'model',80,'Model');
    if sys='' or mdl='' then raise exception 'Enter the control system and the new model name.'; end if;
    if exists(select 1 from wlf_private.hw_catalogue where lower(system)=lower(sys) and lower(model)=lower(mdl) and deleted_at is null) then
      raise exception 'This model already exists in the catalogue.'; end if;
    if nullif(p->>'copyFrom','') is not null then
      insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,updated_by)
      select sys,mdl,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,u.id
        from wlf_private.hw_catalogue where system=sys and model=p->>'copyFrom' and deleted_at is null;
      get diagnostics n = row_count;
    else
      insert into wlf_private.hw_catalogue(system,model,grp,sort,updated_by)
        select sys,mdl,case when upper(sys)='AVR' then 'AVR' else '' end,g,u.id from generate_series(1,6) g;
      n := 6;
    end if;
    return jsonb_build_object('ok',true,'rows',n);
  end if;

  if a='renameCatalogueModel' then
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'to',80,'Model');
    if mdl='' then raise exception 'Enter the new model name.'; end if;
    if exists(select 1 from wlf_private.hw_catalogue where system=sys and model=mdl and deleted_at is null) then
      raise exception 'A model with this name already exists.'; end if;
    update wlf_private.hw_catalogue set model=mdl,updated_at=now(),updated_by=u.id,revision=revision+1
      where system=sys and model=p->>'from' and deleted_at is null;
    return jsonb_build_object('ok',true);
  end if;

  if a='deleteCatalogueModel' then
    update wlf_private.hw_catalogue set deleted_at=now(),updated_at=now(),updated_by=u.id,revision=revision+1
      where system=p->>'system' and model=p->>'model' and deleted_at is null;
    get diagnostics n = row_count;
    return jsonb_build_object('ok',true,'rows',n);
  end if;

  if a='importCatalogue' then
    if jsonb_typeof(p->'rows')<>'array' or jsonb_array_length(p->'rows')=0 then raise exception 'No rows to import.'; end if;
    if jsonb_array_length(p->'rows')>2000 then raise exception 'Import at most 2000 rows at a time.'; end if;
    n := 0;
    for it in select * from jsonb_array_elements(p->'rows') loop
      sys := wlf_private.hw_clean(it->>'system',60,'Control system'); mdl := wlf_private.hw_clean(it->>'model',80,'Model');
      if sys='' or mdl='' then continue; end if;
      insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,updated_by)
      values(sys,mdl,wlf_private.hw_clean(it->>'grp',80,'Group'),wlf_private.hw_clean(it->>'hardware',160,'Hardware'),
        wlf_private.hw_clean(it->>'spec',240,'Spec'),wlf_private.hw_clean(it->>'itemCode',60,'Item code'),
        wlf_private.hw_clean(it->>'itemName',240,'Item name'),wlf_private.hw_clean(it->>'brand',80,'Brand'),
        wlf_private.hw_clean(it->>'supplier',80,'Supplier'),
        case when coalesce(it->>'value','') ~ '^[0-9]{1,12}([.][0-9]{1,2})?$' then (it->>'value')::numeric end,
        coalesce((select max(sort) from wlf_private.hw_catalogue where system=sys and model=mdl and deleted_at is null),0)+1,u.id);
      n := n+1;
    end loop;
    return jsonb_build_object('ok',true,'imported',n);
  end if;

  if a='saveCatalogueMap' then
    if jsonb_typeof(p->'rows')<>'array' or jsonb_array_length(p->'rows')>200 then raise exception 'Invalid suggestion list.'; end if;
    delete from wlf_private.hw_suggest where true;
    for it in select * from jsonb_array_elements(p->'rows') loop
      if btrim(coalesce(it->>'keyword',''))='' then continue; end if;
      insert into wlf_private.hw_suggest(keyword,groups)
        values(lower(btrim(it->>'keyword')),coalesce((select array_agg(btrim(g)) from jsonb_array_elements_text(it->'groups') g where btrim(g)<>''),'{}'))
        on conflict (keyword) do update set groups=excluded.groups;
    end loop;
    return jsonb_build_object('ok',true);
  end if;

  -- ---- QMS lift records
  if a in ('getQmsLifts','getQmsLift','saveQmsLift','deleteQmsLift') then
    if not wlf_private.hw_has('qms:components') then raise exception 'QMS access required.'; end if;
  end if;

  if a='getQmsLifts' then
    term := lower(btrim(coalesce(p->>'liftId',''))); lid := lower(btrim(coalesce(p->>'project','')));
    code_term := lower(btrim(coalesce(p->>'itemCode','')));
    select coalesce(jsonb_agg(wlf_private.qms_lift_view(x,coalesce((p->>'full')::boolean,false)) order by x.updated_at desc),'[]') into rows
    from (select * from wlf_private.qms_lifts z where z.deleted_at is null
      and (term='' or lower(z.lift_id) like '%'||term||'%')
      and (lid='' or lower(z.project) like '%'||lid||'%')
      and (code_term='' or exists(select 1 from jsonb_array_elements(wlf_private.qms_parts_open(z.parts)) pp
           where lower(pp->>'code')=code_term or lower(pp->>'name') like '%'||code_term||'%'))
      order by z.updated_at desc limit case when coalesce((p->>'full')::boolean,false) then 300 else 60 end) x;
    return jsonb_build_object('rows',rows);
  end if;

  if a='getQmsLift' then
    select * into q from wlf_private.qms_lifts where id=(p->>'id')::uuid and deleted_at is null;
    if not found then raise exception 'This lift record was not found.'; end if;
    return wlf_private.qms_lift_view(q,true);
  end if;

  if a='deleteQmsLift' then
    if not wlf_private.hw_has('qms:delete') then raise exception 'QMS delete permission required.'; end if;
    update wlf_private.qms_lifts set deleted_at=now(),deleted_by=u.id,revision=revision+1,
      history=history||jsonb_build_array(jsonb_build_object('at',now(),'by',who,'action','deleted'))
      where id=(p->>'id')::uuid and deleted_at is null;
    return jsonb_build_object('ok',true);
  end if;

  if a='saveQmsLift' then
    lid := wlf_private.hw_clean(p->>'liftId',80,'Lift ID');
    if lid='' then raise exception 'Enter the Lift ID.'; end if;
    if wlf_private.hw_clean(p->>'project',180,'Project name')='' then raise exception 'Enter the project name.'; end if;
    if coalesce(p->>'deliveryDate','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Select the delivery date.'; end if;
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'controllerModel',80,'Controller model');
    if sys='' or mdl='' then raise exception 'Select the control system and the controller model.'; end if;
    if jsonb_typeof(coalesce(p->'items','[]'))<>'array' or jsonb_array_length(coalesce(p->'items','[]'))>300 then raise exception 'Too many components selected.'; end if;
    if octet_length(coalesce(p->'selection','{}')::text)>60000 then raise exception 'Motor selection data is too large.'; end if;
    if jsonb_typeof(coalesce(p->'serials','{}'))<>'object' then raise exception 'Invalid serial numbers.'; end if;
    for it in select * from jsonb_array_elements(coalesce(p->'items','[]')) loop
      if not (it->>'section' = any(sections)) then raise exception 'Invalid component section.'; end if;
      select * into c from wlf_private.hw_catalogue where id=(it->>'catalogueId')::uuid;
      if not found then raise exception 'A selected component is no longer in the catalogue. Reload the form.'; end if;
      -- v2.6.1: the catalogue row as it is right now is stored once (shared by every lift that uses the same data)
      snap := snap||jsonb_build_array(jsonb_build_object('section',it->>'section','serial',left(btrim(coalesce(it->>'serial','')),80),
        'h',wlf_private.hw_snap_put(jsonb_build_object('system',c.system,'model',c.model,'grp',c.grp,
        'hardware',c.hardware,'spec',c.spec,'code',c.item_code,'name',c.item_name,'brand',c.brand,'supplier',c.supplier,
        'value',c.value,'catalogueId',c.id))));
    end loop;
    selc := case when p->'selection' is null or jsonb_typeof(p->'selection')='null' then null
                 else jsonb_build_object('h',wlf_private.hw_snap_put(p->'selection')) end;

    select * into q from wlf_private.qms_lifts where id=(p->>'id')::uuid for update;
    if not found then
      if not wlf_private.hw_has('qms:components') then raise exception 'QMS access required.'; end if;
      if exists(select 1 from wlf_private.qms_lifts where lower(btrim(lift_id))=lower(lid) and deleted_at is null) then
        raise exception 'This Lift ID already exists. Search it in QMS Data and edit that record.'; end if;
      insert into wlf_private.qms_lifts(id,lift_id,project,address,delivery_date,motor_type,lift_type,system,controller_model,
        serials,selection,parts,paid_note,created_by,created_name,updated_by,updated_name,history)
      values((p->>'id')::uuid,lid,wlf_private.hw_clean(p->>'project',180,'Project name'),wlf_private.hw_clean(p->>'address',240,'Address'),
        (p->>'deliveryDate')::date,wlf_private.hw_clean(p->>'motorType',40,'Motor type'),wlf_private.hw_clean(p->>'liftType',40,'Lift type'),
        sys,mdl,coalesce(p->'serials','{}'),selc,snap,wlf_private.hw_clean(coalesce(p->>'specialNote',p->>'paidNote'),500,'Special note'),u.id,who,u.id,who,
        jsonb_build_array(jsonb_build_object('at',now(),'by',who,'action','created')))
      returning * into q;
    else
      if q.deleted_at is not null then raise exception 'This lift record was deleted.'; end if;
      if not wlf_private.hw_has('qms:edit') then raise exception 'QMS edit permission required.'; end if;
      if q.revision is distinct from (p->>'revision')::integer then raise exception 'CONFLICT: This lift record was changed by someone else. Refresh and review.'; end if;
      if exists(select 1 from wlf_private.qms_lifts where lower(btrim(lift_id))=lower(lid) and deleted_at is null and id<>q.id) then
        raise exception 'This Lift ID already exists. Search it in QMS Data and edit that record.'; end if;
      if q.lift_id is distinct from lid then changes := array_append(changes,'Lift ID'); end if;
      if q.project is distinct from btrim(p->>'project') then changes := array_append(changes,'Project'); end if;
      if q.delivery_date is distinct from (p->>'deliveryDate')::date then changes := array_append(changes,'Delivery date'); end if;
      if q.controller_model is distinct from mdl then changes := array_append(changes,'Controller model'); end if;
      if q.serials is distinct from coalesce(p->'serials','{}') then changes := array_append(changes,'Serial numbers'); end if;
      if q.selection is distinct from selc then changes := array_append(changes,'Motor selection'); end if;
      if q.parts is distinct from snap then changes := array_append(changes,'Components'); end if;
      if q.paid_note is distinct from wlf_private.hw_clean(coalesce(p->>'specialNote',p->>'paidNote'),500,'Special note') then changes := array_append(changes,'Special note'); end if;
      update wlf_private.qms_lifts set lift_id=lid,project=wlf_private.hw_clean(p->>'project',180,'Project name'),
        address=wlf_private.hw_clean(p->>'address',240,'Address'),delivery_date=(p->>'deliveryDate')::date,
        motor_type=wlf_private.hw_clean(p->>'motorType',40,'Motor type'),lift_type=wlf_private.hw_clean(p->>'liftType',40,'Lift type'),
        system=sys,controller_model=mdl,serials=coalesce(p->'serials','{}'),selection=selc,parts=snap,paid_note=wlf_private.hw_clean(coalesce(p->>'specialNote',p->>'paidNote'),500,'Special note'),
        updated_by=u.id,updated_name=who,updated_at=now(),revision=revision+1,
        history=history||jsonb_build_array(jsonb_build_object('at',now(),'by',who,'action','edited','changed',to_jsonb(changes)))
        where id=q.id returning * into q;
    end if;
    return wlf_private.qms_lift_view(q,true);
  end if;

  raise exception 'Unknown action.';
end
$$;




-- ---------------------------------------------------------------- 3. API wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v266(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v266;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  if a='getAdminSeries' then
    if not wlf_private.approved() then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
    return wlf_private.admin_series();
  end if;
  result := wlf_private.rpc_before_v266(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.6.6');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.rpc_before_v266(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;

select
  to_regprocedure('wlf_private.admin_series()') is not null as admin_series_ready,
  exists(select 1 from information_schema.columns where table_schema='wlf_private' and table_name='qms_lifts' and column_name='paid_note') as note_column_ready,
  to_regprocedure('wlf_private.rpc_before_v266(text,jsonb)') is not null as v266_ready;


-- ==================== UPDATE_V267.sql ====================

-- WLF v2.6.7 · AVR model in the control system section with its own input/output table, AVR and Battery serial numbers, required Address / Motor type / Lift type,
-- Serial numbers table permission, QMS Data Excel in the backup format with a Recorded from / to filter, AVR Hardware Catalogue data
-- Requires UPDATE_V266.sql (v2.6.6). Safe to run again. Back up first.
begin;

do $c$ begin
  if to_regprocedure('wlf_private.rpc_before_v266(text,jsonb)') is null and to_regprocedure('wlf_private.rpc_before_v267(text,jsonb)') is null then
    raise exception 'Run UPDATE_V266.sql first (v2.6.6 is not installed).';
  end if;
end $c$;

-- ---------------------------------------------------------------- 1. permission: who may see and download the Serial numbers table
do $c$ begin
  if to_regprocedure('wlf_private.catalog_before_v267()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v267;
  end if;
end $c$;
create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.catalog_before_v267() || jsonb_build_array(
    jsonb_build_object('key','qms:serials','label','QMS / See and download the Serial numbers table','group','QMS'))
$$;
revoke all on function wlf_private.catalog_before_v267() from public, anon, authenticated;

-- ---------------------------------------------------------------- 2. lift view: Serial numbers are sent only to users with the permission
create or replace function wlf_private.qms_lift_view(r wlf_private.qms_lifts, detailed boolean) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare base jsonb;
begin
  base := jsonb_build_object('id',r.id,'liftId',r.lift_id,'project',r.project,'deliveryDate',r.delivery_date,
    'system',r.system,'controllerModel',r.controller_model,'updatedAt',r.updated_at,'updatedName',r.updated_name,
    'createdName',r.created_name,'revision',r.revision,'specialNote',r.paid_note);
  if detailed then
    base := base || jsonb_build_object('address',r.address,'motorType',r.motor_type,'liftType',r.lift_type,
      'serials',case when wlf_private.hw_has('qms:serials') then r.serials else '{}'::jsonb end,'serialsHidden',not wlf_private.hw_has('qms:serials'),'selection',wlf_private.qms_sel_open(r.selection),'parts',wlf_private.qms_parts_open(r.parts),'history',r.history,'createdAt',r.created_at,
      'canEdit',wlf_private.hw_has('qms:edit'),'canDelete',wlf_private.hw_has('qms:delete'));
  end if;
  return base;
end
$$;

-- ---------------------------------------------------------------- 3. lift API (QMS)
create or replace function wlf_private.hw_api(a text, p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  u public.wlf_profiles := wlf_private.me();
  can_read boolean := wlf_private.hw_has('catalogue:edit') or wlf_private.hw_has('qms:components') or wlf_private.hw_has('damage:demand') or u.role='R&I';
  can_edit boolean := wlf_private.hw_has('catalogue:edit');
  r wlf_private.hw_catalogue;
  q wlf_private.qms_lifts;
  rows jsonb;
  n integer;
  rev integer;
  sys text; mdl text;
  it jsonb;
  c wlf_private.hw_catalogue;
  snap jsonb := '[]';
  selc jsonb;
  changes text[] := '{}';
  who text := coalesce(nullif(u.name,''),u.email);
  lid text; term text; code_term text;
  sections text[] := array['control','lop','cop','faceplate','transom','cable','other','avr','paid'];
  d_from date; d_to date; skip integer; sers jsonb; sk text; sv jsonb;
begin
  if u.id is null or u.status<>'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;

  -- ---- catalogue (read)
  if a='getCatalogue' then
    if not can_read then raise exception 'Hardware Catalogue access required.'; end if;
    select coalesce(jsonb_agg(wlf_private.hw_row(x) order by x.system,x.model,x.sort,x.created_at),'[]') into rows
      from wlf_private.hw_catalogue x where x.deleted_at is null;
    return jsonb_build_object('rows',rows,'canEdit',can_edit,
      'map',coalesce((select jsonb_agg(jsonb_build_object('keyword',keyword,'groups',groups) order by keyword) from wlf_private.hw_suggest),'[]'));
  end if;

  -- ---- catalogue (write)
  if a in ('saveCatalogueRow','deleteCatalogueRow','newCatalogueModel','renameCatalogueModel','deleteCatalogueModel','importCatalogue','saveCatalogueMap') then
    if not can_edit then raise exception 'Hardware Catalogue edit permission required.'; end if;
  end if;

  if a='saveCatalogueRow' then
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'model',80,'Model');
    if sys='' or mdl='' then raise exception 'Select the control system and model.'; end if;
    if coalesce(p->>'value','')<>'' and (p->>'value') !~ '^[0-9]{1,12}([.][0-9]{1,2})?$' then raise exception 'Value must be a number.'; end if;
    if nullif(p->>'id','') is not null then
      select * into r from wlf_private.hw_catalogue where id=(p->>'id')::uuid and deleted_at is null for update;
      if not found then raise exception 'This row was deleted. Refresh the catalogue.'; end if;
      if r.revision is distinct from (p->>'revision')::integer then raise exception 'CONFLICT: This row was changed by someone else. Refresh and try again.'; end if;
      update wlf_private.hw_catalogue set system=sys,model=mdl,grp=wlf_private.hw_clean(p->>'grp',80,'Group'),
        hardware=wlf_private.hw_clean(p->>'hardware',160,'Hardware'),spec=wlf_private.hw_clean(p->>'spec',240,'Spec'),
        item_code=wlf_private.hw_clean(p->>'itemCode',60,'Item code'),item_name=wlf_private.hw_clean(p->>'itemName',240,'Item name'),
        brand=wlf_private.hw_clean(p->>'brand',80,'Brand'),supplier=wlf_private.hw_clean(p->>'supplier',80,'Supplier'),
        value=nullif(p->>'value','')::numeric,revision=revision+1,updated_at=now(),updated_by=u.id
        where id=r.id returning * into r;
    else
      insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,updated_by)
      values(sys,mdl,wlf_private.hw_clean(p->>'grp',80,'Group'),wlf_private.hw_clean(p->>'hardware',160,'Hardware'),
        wlf_private.hw_clean(p->>'spec',240,'Spec'),wlf_private.hw_clean(p->>'itemCode',60,'Item code'),
        wlf_private.hw_clean(p->>'itemName',240,'Item name'),wlf_private.hw_clean(p->>'brand',80,'Brand'),
        wlf_private.hw_clean(p->>'supplier',80,'Supplier'),nullif(p->>'value','')::numeric,
        coalesce((select max(sort) from wlf_private.hw_catalogue where system=sys and model=mdl and deleted_at is null),0)+1,u.id)
      returning * into r;
    end if;
    return wlf_private.hw_row(r);
  end if;

  if a='deleteCatalogueRow' then
    update wlf_private.hw_catalogue set deleted_at=now(),updated_at=now(),updated_by=u.id,revision=revision+1
      where id=(p->>'id')::uuid and deleted_at is null;
    return jsonb_build_object('ok',true);
  end if;

  if a='newCatalogueModel' then
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'model',80,'Model');
    if sys='' or mdl='' then raise exception 'Enter the control system and the new model name.'; end if;
    if exists(select 1 from wlf_private.hw_catalogue where lower(system)=lower(sys) and lower(model)=lower(mdl) and deleted_at is null) then
      raise exception 'This model already exists in the catalogue.'; end if;
    if nullif(p->>'copyFrom','') is not null then
      insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,updated_by)
      select sys,mdl,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,u.id
        from wlf_private.hw_catalogue where system=sys and model=p->>'copyFrom' and deleted_at is null;
      get diagnostics n = row_count;
    else
      insert into wlf_private.hw_catalogue(system,model,grp,sort,updated_by)
        select sys,mdl,case when upper(sys)='AVR' then 'AVR' else '' end,g,u.id from generate_series(1,6) g;
      n := 6;
    end if;
    return jsonb_build_object('ok',true,'rows',n);
  end if;

  if a='renameCatalogueModel' then
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'to',80,'Model');
    if mdl='' then raise exception 'Enter the new model name.'; end if;
    if exists(select 1 from wlf_private.hw_catalogue where system=sys and model=mdl and deleted_at is null) then
      raise exception 'A model with this name already exists.'; end if;
    update wlf_private.hw_catalogue set model=mdl,updated_at=now(),updated_by=u.id,revision=revision+1
      where system=sys and model=p->>'from' and deleted_at is null;
    return jsonb_build_object('ok',true);
  end if;

  if a='deleteCatalogueModel' then
    update wlf_private.hw_catalogue set deleted_at=now(),updated_at=now(),updated_by=u.id,revision=revision+1
      where system=p->>'system' and model=p->>'model' and deleted_at is null;
    get diagnostics n = row_count;
    return jsonb_build_object('ok',true,'rows',n);
  end if;

  if a='importCatalogue' then
    if jsonb_typeof(p->'rows')<>'array' or jsonb_array_length(p->'rows')=0 then raise exception 'No rows to import.'; end if;
    if jsonb_array_length(p->'rows')>2000 then raise exception 'Import at most 2000 rows at a time.'; end if;
    n := 0;
    for it in select * from jsonb_array_elements(p->'rows') loop
      sys := wlf_private.hw_clean(it->>'system',60,'Control system'); mdl := wlf_private.hw_clean(it->>'model',80,'Model');
      if sys='' or mdl='' then continue; end if;
      insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,updated_by)
      values(sys,mdl,wlf_private.hw_clean(it->>'grp',80,'Group'),wlf_private.hw_clean(it->>'hardware',160,'Hardware'),
        wlf_private.hw_clean(it->>'spec',240,'Spec'),wlf_private.hw_clean(it->>'itemCode',60,'Item code'),
        wlf_private.hw_clean(it->>'itemName',240,'Item name'),wlf_private.hw_clean(it->>'brand',80,'Brand'),
        wlf_private.hw_clean(it->>'supplier',80,'Supplier'),
        case when coalesce(it->>'value','') ~ '^[0-9]{1,12}([.][0-9]{1,2})?$' then (it->>'value')::numeric end,
        coalesce((select max(sort) from wlf_private.hw_catalogue where system=sys and model=mdl and deleted_at is null),0)+1,u.id);
      n := n+1;
    end loop;
    return jsonb_build_object('ok',true,'imported',n);
  end if;

  if a='saveCatalogueMap' then
    if jsonb_typeof(p->'rows')<>'array' or jsonb_array_length(p->'rows')>200 then raise exception 'Invalid suggestion list.'; end if;
    delete from wlf_private.hw_suggest where true;
    for it in select * from jsonb_array_elements(p->'rows') loop
      if btrim(coalesce(it->>'keyword',''))='' then continue; end if;
      insert into wlf_private.hw_suggest(keyword,groups)
        values(lower(btrim(it->>'keyword')),coalesce((select array_agg(btrim(g)) from jsonb_array_elements_text(it->'groups') g where btrim(g)<>''),'{}'))
        on conflict (keyword) do update set groups=excluded.groups;
    end loop;
    return jsonb_build_object('ok',true);
  end if;

  -- ---- QMS lift records
  if a in ('getQmsLifts','getQmsLift','saveQmsLift','deleteQmsLift') then
    if not wlf_private.hw_has('qms:components') then raise exception 'QMS access required.'; end if;
  end if;

  if a='getQmsLifts' then
    term := lower(btrim(coalesce(p->>'liftId',''))); lid := lower(btrim(coalesce(p->>'project','')));
    code_term := lower(btrim(coalesce(p->>'itemCode','')));
    if coalesce(p->>'from','')<>'' then
      if (p->>'from') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Enter a valid From date.'; end if;
      d_from := (p->>'from')::date;
    end if;
    if coalesce(p->>'to','')<>'' then
      if (p->>'to') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Enter a valid To date.'; end if;
      d_to := (p->>'to')::date;
    end if;
    if d_from is not null and d_to is not null and d_from>d_to then raise exception 'From date must not be after To date.'; end if;
    skip := greatest(0,coalesce(nullif(p->>'offset','')::integer,0));
    -- paged download (full): oldest first, 50 lifts per page; the screen asks for the next page until 'more' is false
    if coalesce((p->>'full')::boolean,false) then
      select coalesce(jsonb_agg(wlf_private.qms_lift_view(y,true) order by y.created_at,y.id),'[]') into rows
      from (select z.* from wlf_private.qms_lifts z where z.deleted_at is null
        and (term='' or lower(z.lift_id) like '%'||term||'%')
        and (lid='' or lower(z.project) like '%'||lid||'%')
        and (d_from is null or (z.created_at at time zone 'Asia/Dhaka')::date>=d_from)
        and (d_to is null or (z.created_at at time zone 'Asia/Dhaka')::date<=d_to)
        and (code_term='' or exists(select 1 from jsonb_array_elements(wlf_private.qms_parts_open(z.parts)) pp
             where lower(pp->>'code')=code_term or lower(pp->>'name') like '%'||code_term||'%'))
        order by z.created_at,z.id offset skip limit 50) y;
      return jsonb_build_object('rows',rows,'more',jsonb_array_length(rows)=50,'next',skip+jsonb_array_length(rows));
    end if;
    select coalesce(jsonb_agg(wlf_private.qms_lift_view(x,false) order by x.updated_at desc),'[]') into rows
    from (select * from wlf_private.qms_lifts z where z.deleted_at is null
      and (term='' or lower(z.lift_id) like '%'||term||'%')
      and (lid='' or lower(z.project) like '%'||lid||'%')
      and (d_from is null or (z.created_at at time zone 'Asia/Dhaka')::date>=d_from)
      and (d_to is null or (z.created_at at time zone 'Asia/Dhaka')::date<=d_to)
      and (code_term='' or exists(select 1 from jsonb_array_elements(wlf_private.qms_parts_open(z.parts)) pp
           where lower(pp->>'code')=code_term or lower(pp->>'name') like '%'||code_term||'%'))
      order by z.updated_at desc limit 60) x;
    return jsonb_build_object('rows',rows,'more',false);
  end if;

  if a='getQmsLift' then
    select * into q from wlf_private.qms_lifts where id=(p->>'id')::uuid and deleted_at is null;
    if not found then raise exception 'This lift record was not found.'; end if;
    return wlf_private.qms_lift_view(q,true);
  end if;

  if a='deleteQmsLift' then
    if not wlf_private.hw_has('qms:delete') then raise exception 'QMS delete permission required.'; end if;
    update wlf_private.qms_lifts set deleted_at=now(),deleted_by=u.id,revision=revision+1,
      history=history||jsonb_build_array(jsonb_build_object('at',now(),'by',who,'action','deleted'))
      where id=(p->>'id')::uuid and deleted_at is null;
    return jsonb_build_object('ok',true);
  end if;

  if a='saveQmsLift' then
    lid := wlf_private.hw_clean(p->>'liftId',80,'Lift ID');
    if lid='' then raise exception 'Enter the Lift ID.'; end if;
    if wlf_private.hw_clean(p->>'project',180,'Project name')='' then raise exception 'Enter the project name.'; end if;
    if wlf_private.hw_clean(p->>'address',240,'Address')='' then raise exception 'Enter the address.'; end if;
    if wlf_private.hw_clean(p->>'motorType',40,'Motor type')='' then raise exception 'Select the motor type.'; end if;
    if wlf_private.hw_clean(p->>'liftType',40,'Lift type')='' then raise exception 'Select the lift type.'; end if;
    if coalesce(p->>'deliveryDate','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Select the delivery date.'; end if;
    sys := wlf_private.hw_clean(p->>'system',60,'Control system'); mdl := wlf_private.hw_clean(p->>'controllerModel',80,'Controller model');
    if sys='' or mdl='' then raise exception 'Select the control system and the controller model.'; end if;
    if jsonb_typeof(coalesce(p->'items','[]'))<>'array' or jsonb_array_length(coalesce(p->'items','[]'))>300 then raise exception 'Too many components selected.'; end if;
    if octet_length(coalesce(p->'selection','{}')::text)>60000 then raise exception 'Motor selection data is too large.'; end if;
    if jsonb_typeof(coalesce(p->'serials','{}'))<>'object' then raise exception 'Invalid serial numbers.'; end if;
    for sk,sv in select * from jsonb_each(coalesce(p->'serials','{}')) loop
      if jsonb_typeof(sv)<>'string' or length(sv#>>'{}')>200 then raise exception 'Each serial number can have at most 200 characters.'; end if;
    end loop;
    sers := coalesce(p->'serials','{}');
    for it in select * from jsonb_array_elements(coalesce(p->'items','[]')) loop
      if not (it->>'section' = any(sections)) then raise exception 'Invalid component section.'; end if;
      select * into c from wlf_private.hw_catalogue where id=(it->>'catalogueId')::uuid;
      if not found then raise exception 'A selected component is no longer in the catalogue. Reload the form.'; end if;
      -- v2.6.1: the catalogue row as it is right now is stored once (shared by every lift that uses the same data)
      snap := snap||jsonb_build_array(jsonb_build_object('section',it->>'section','serial',left(btrim(coalesce(it->>'serial','')),80),
        'h',wlf_private.hw_snap_put(jsonb_build_object('system',c.system,'model',c.model,'grp',c.grp,
        'hardware',c.hardware,'spec',c.spec,'code',c.item_code,'name',c.item_name,'brand',c.brand,'supplier',c.supplier,
        'value',c.value,'catalogueId',c.id))));
    end loop;
    selc := case when p->'selection' is null or jsonb_typeof(p->'selection')='null' then null
                 else jsonb_build_object('h',wlf_private.hw_snap_put(p->'selection')) end;

    select * into q from wlf_private.qms_lifts where id=(p->>'id')::uuid for update;
    if not found then
      if not wlf_private.hw_has('qms:components') then raise exception 'QMS access required.'; end if;
      if exists(select 1 from wlf_private.qms_lifts where lower(btrim(lift_id))=lower(lid) and deleted_at is null) then
        raise exception 'This Lift ID already exists. Search it in QMS Data and edit that record.'; end if;
      insert into wlf_private.qms_lifts(id,lift_id,project,address,delivery_date,motor_type,lift_type,system,controller_model,
        serials,selection,parts,paid_note,created_by,created_name,updated_by,updated_name,history)
      values((p->>'id')::uuid,lid,wlf_private.hw_clean(p->>'project',180,'Project name'),wlf_private.hw_clean(p->>'address',240,'Address'),
        (p->>'deliveryDate')::date,wlf_private.hw_clean(p->>'motorType',40,'Motor type'),wlf_private.hw_clean(p->>'liftType',40,'Lift type'),
        sys,mdl,sers,selc,snap,wlf_private.hw_clean(coalesce(p->>'specialNote',p->>'paidNote'),500,'Special note'),u.id,who,u.id,who,
        jsonb_build_array(jsonb_build_object('at',now(),'by',who,'action','created')))
      returning * into q;
    else
      if q.deleted_at is not null then raise exception 'This lift record was deleted.'; end if;
      if not wlf_private.hw_has('qms:serials') then
        sers := coalesce(q.serials,'{}')||coalesce((select jsonb_object_agg(k,v) from jsonb_each(coalesce(p->'serials','{}')) e(k,v) where btrim(v#>>'{}')<>''),'{}');
      end if;
      if not wlf_private.hw_has('qms:edit') then raise exception 'QMS edit permission required.'; end if;
      if q.revision is distinct from (p->>'revision')::integer then raise exception 'CONFLICT: This lift record was changed by someone else. Refresh and review.'; end if;
      if exists(select 1 from wlf_private.qms_lifts where lower(btrim(lift_id))=lower(lid) and deleted_at is null and id<>q.id) then
        raise exception 'This Lift ID already exists. Search it in QMS Data and edit that record.'; end if;
      if q.lift_id is distinct from lid then changes := array_append(changes,'Lift ID'); end if;
      if q.project is distinct from btrim(p->>'project') then changes := array_append(changes,'Project'); end if;
      if q.delivery_date is distinct from (p->>'deliveryDate')::date then changes := array_append(changes,'Delivery date'); end if;
      if q.controller_model is distinct from mdl then changes := array_append(changes,'Controller model'); end if;
      if q.serials is distinct from sers then changes := array_append(changes,'Serial numbers'); end if;
      if q.selection is distinct from selc then changes := array_append(changes,'Motor selection'); end if;
      if q.parts is distinct from snap then changes := array_append(changes,'Components'); end if;
      if q.paid_note is distinct from wlf_private.hw_clean(coalesce(p->>'specialNote',p->>'paidNote'),500,'Special note') then changes := array_append(changes,'Special note'); end if;
      update wlf_private.qms_lifts set lift_id=lid,project=wlf_private.hw_clean(p->>'project',180,'Project name'),
        address=wlf_private.hw_clean(p->>'address',240,'Address'),delivery_date=(p->>'deliveryDate')::date,
        motor_type=wlf_private.hw_clean(p->>'motorType',40,'Motor type'),lift_type=wlf_private.hw_clean(p->>'liftType',40,'Lift type'),
        system=sys,controller_model=mdl,serials=sers,selection=selc,parts=snap,paid_note=wlf_private.hw_clean(coalesce(p->>'specialNote',p->>'paidNote'),500,'Special note'),
        updated_by=u.id,updated_name=who,updated_at=now(),revision=revision+1,
        history=history||jsonb_build_array(jsonb_build_object('at',now(),'by',who,'action','edited','changed',to_jsonb(changes)))
        where id=q.id returning * into q;
    end if;
    return wlf_private.qms_lift_view(q,true);
  end if;

  raise exception 'Unknown action.';
end
$$;

-- ---------------------------------------------------------------- 4. AVR Hardware Catalogue from the "AVR Specification" sheet (6 models x 15 rows)
-- AVR models that are not in the sheet (for example 80 KVA) are left exactly as they are (blank). Running this again replaces the same models, so rows never double.
do $s$
declare ms text[] := array['AVR 15 KVA','AVR 20 KVA','AVR 30 KVA','AVR 40 KVA','AVR 60 KVA','AVR 100 KVA'];
begin
  update wlf_private.hw_catalogue set deleted_at=now(),updated_at=now(),revision=revision+1
    where system='AVR' and model=any(ms) and deleted_at is null;
  insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,brand,supplier,value,sort)
  select 'AVR',v.model,v.grp,v.hardware,v.spec,coalesce(v.code,''),coalesce(v.brand,''),coalesce(v.supplier,''),v.price,v.sort
  from (values
  ('AVR 15 KVA','AVR 15 KVA','Full AVR','Automatic Voltage Regulator (AVR) - 15 KVA','314445','SAKO','SAKO',35944.85,1),
  ('AVR 15 KVA','Circuit Breaker','Input Circuit Breaker (Bypass Circuit Breaker)','DZ47-63,D-25,6KA -1 Pcs','','','',null,2),
  ('AVR 15 KVA','Circuit Breaker','Steady Circuit Breaker','DZ47-63,D-25,6KA -1 Pcs','','','',null,3),
  ('AVR 15 KVA','Trip Coil','Trip Coil ( MX+ OFF )','AC/DC 24-48V -1 Pcs','','','',null,4),
  ('AVR 15 KVA','Relay','Power Relay','JOX-16F ( T91 )-1C ,(40/30A ,250VAC/28VDC),Coil Voltage 12V DC -3 Pcs','','','',null,5),
  ('AVR 15 KVA','Transformer','Buck Boost Transformer','BD-5KVA ( 175-265 Q ) -3 Pcs','','','',null,6),
  ('AVR 15 KVA','Transformer','Auto transformer','BD-5KVA ( 175-265 Q ) -3 Pcs','','','',null,7),
  ('AVR 15 KVA','SPD','Surge Protective Device ( SPD )','HJH2-40 ( UC~385V, Imax-40KA ) -1 Pcs','','','',null,8),
  ('AVR 15 KVA','Main PCB','Main PCB Board','TNS Integrated Board (S-V-V1.0.2) -1 Pcs','','','',null,9),
  ('AVR 15 KVA','Display Board','Display Board','(TM1680_HSN_12582_S_V1.0.1) -1 Pcs','','','',null,10),
  ('AVR 15 KVA','Capacitor Board','Capacitor Board','(TNS_HW_V1.0.1) -1 Pcs','','','',null,11),
  ('AVR 15 KVA','Power Supply Board','Power Supply Board','24v DC - 1 Pcs','','','',null,12),
  ('AVR 15 KVA','Power Supply Board','Power Supply Board','12v DC - 1 Pcs','','','',null,13),
  ('AVR 15 KVA','Cooling Fan','Cooling Fan','220-240V, 50-60HZ – 3 Pcs','','','',null,14),
  ('AVR 15 KVA','Connector','Connector','Connector Type - M4','','','',null,15),
  ('AVR 20 KVA','AVR 20 KVA','Full AVR','Automatic Voltage Regulator (AVR) - 20 KVA','221077','SAKO','SAKO',46378.74,1),
  ('AVR 20 KVA','Circuit Breaker','Input Circuit Breaker (Bypass Circuit Breaker)','D-32,6KA -1 Pcs','','','',null,2),
  ('AVR 20 KVA','Circuit Breaker','Steady Circuit Breaker','D-32,6KA -1 Pcs','','','',null,3),
  ('AVR 20 KVA','Trip Coil','Trip Coil ( MX+ OFF )','AC/DC 24-48V -1 Pcs','','','',null,4),
  ('AVR 20 KVA','Relay','Power Relay','JOQX-60F-DF05-1H ,Coil Voltage 12V DC -3 Pcs','','','',null,5),
  ('AVR 20 KVA','Transformer','Buck Boost Transformer','BD-7.5KVA ( 175-265 R ) -3 Pcs','','','',null,6),
  ('AVR 20 KVA','Transformer','Auto transformer','BD-7.5KVA ( 175-265 R ) -3 Pcs','','','',null,7),
  ('AVR 20 KVA','SPD','Surge Protective Device ( SPD )','HJH2-40 ( UC~385V, Imax-40KA ) -1 Pcs','','','',null,8),
  ('AVR 20 KVA','Main PCB','Main PCB Board','TNS Integrated Board (S-V-V1.0.3) -1 Pcs','','','',null,9),
  ('AVR 20 KVA','Display Board','Display Board','(TM1680_HSN_12582_S_V1.0.1) -1 Pcs','','','',null,10),
  ('AVR 20 KVA','Capacitor Board','Capacitor Board','(TNS_HW_V1.0.1) -1 Pcs','','','',null,11),
  ('AVR 20 KVA','Power Supply Board','Power Supply Board','24v DC - 1 Pcs','','','',null,12),
  ('AVR 20 KVA','Power Supply Board','Power Supply Board','12v DC - 1 Pcs','','','',null,13),
  ('AVR 20 KVA','Cooling Fan','Cooling Fan','220-240V, 50-60HZ – 3 Pcs','','','',null,14),
  ('AVR 20 KVA','Connector','Connector','Screw Type – M6 Bolt','','','',null,15),
  ('AVR 30 KVA','AVR 30 KVA','Full AVR','Automatic Voltage Regulator (AVR) - 30 KVA','231085','SAKO','SAKO',40000,1),
  ('AVR 30 KVA','Circuit Breaker','Input Circuit Breaker (Bypass Circuit Breaker)','D-50,6KA -1 Pcs','','','',null,2),
  ('AVR 30 KVA','Circuit Breaker','Steady Circuit Breaker','D-50,6KA -1 Pcs','','','',null,3),
  ('AVR 30 KVA','Trip Coil','Trip Coil ( MX+ OFF )','AC/DC 24-48V -1 Pcs','','','',null,4),
  ('AVR 30 KVA','Relay','Power Relay','JOX-70A ( DF06-B ) -3 Pcs','','','',null,5),
  ('AVR 30 KVA','Transformer','Buck Boost Transformer','BD-10KVA ( 175-265 Q ) -3 Pcs','','','',null,6),
  ('AVR 30 KVA','Transformer','Auto transformer','BD-10KVA ( 175-265 Q ) -3 Pcs','','','',null,7),
  ('AVR 30 KVA','SPD','Surge Protective Device ( SPD )','HJH2-40 ( UC~385V, Imax-40KA ) -1 Pcs','','','',null,8),
  ('AVR 30 KVA','Main PCB','Main PCB Board','TNS Integrated Board (S-V-V1.0.3) -1 Pcs','','','',null,9),
  ('AVR 30 KVA','Display Board','Display Board','(TM1680_HSN_12582_S_V1.0.1) -1 Pcs','','','',null,10),
  ('AVR 30 KVA','Capacitor Board','Capacitor Board','(TNS_HW_V1.0.1) -1 Pcs','','','',null,11),
  ('AVR 30 KVA','Power Supply Board','Power Supply Board','24v DC - 1 Pcs','','','',null,12),
  ('AVR 30 KVA','Power Supply Board','Power Supply Board','12v DC - 1 Pcs','','','',null,13),
  ('AVR 30 KVA','Cooling Fan','Cooling Fan','220-240V, 50-60HZ – 3 Pcs','','','',null,14),
  ('AVR 30 KVA','Connector','Connector','Screw Type - M6 Bolt','','','',null,15),
  ('AVR 40 KVA','AVR 40 KVA','Full AVR','Automatic Voltage Regulator (AVR) - 40 KVA','187765','SAKO','SAKO',100000,1),
  ('AVR 40 KVA','Circuit Breaker','Input Circuit Breaker (Bypass Circuit Breaker)','D-63,6KA -1 Pcs','','','',null,2),
  ('AVR 40 KVA','Circuit Breaker','Steady Circuit Breaker','D-63,6KA -1 Pcs','','','',null,3),
  ('AVR 40 KVA','Trip Coil','Trip Coil ( MX+ OFF )','AC/DC 24-48V -1 Pcs','','','',null,4),
  ('AVR 40 KVA','Relay','Power Relay','JOX-90A ( DF07-B ) -3 Pcs','','','',null,5),
  ('AVR 40 KVA','Transformer','Buck Boost Transformer','Not Found -3 Pcs','','','',null,6),
  ('AVR 40 KVA','Transformer','Auto transformer','Not Found -3 Pcs','','','',null,7),
  ('AVR 40 KVA','SPD','Surge Protective Device ( SPD )','HJH2-40 ( UC~385V, Imax-40KA ) -1 Pcs','','','',null,8),
  ('AVR 40 KVA','Main PCB','Main PCB Board','TNS Integrated Board (S-V-V1.0.3) -1 Pcs','','','',null,9),
  ('AVR 40 KVA','Display Board','Display Board','(TM1680_HSN_18011_S_V1.0.1) -1 Pcs','','','',null,10),
  ('AVR 40 KVA','Capacitor Board','Capacitor Board','(TNS_HW_V1.0.1) -1 Pcs','','','',null,11),
  ('AVR 40 KVA','Power Supply Board','Power Supply Board','24v DC - 1 Pcs','','','',null,12),
  ('AVR 40 KVA','Power Supply Board','Power Supply Board','12v DC - 1 Pcs','','','',null,13),
  ('AVR 40 KVA','Cooling Fan','Cooling Fan','220-240V, 50-60HZ – 3 Pcs','','','',null,14),
  ('AVR 40 KVA','Connector','Connector','Screw Type - M6 Bolt','','','',null,15),
  ('AVR 60 KVA','AVR 60 KVA','Full AVR','Automatic Voltage Regulator (AVR) - 60 KVA','309116','SAKO','SAKO',70000,1),
  ('AVR 60 KVA','Circuit Breaker','Input Circuit Breaker (Bypass Circuit Breaker)','D-100,10KA -1 Pcs','','','',null,2),
  ('AVR 60 KVA','Circuit Breaker','Steady Circuit Breaker','D-100,10KA -1 Pcs','','','',null,3),
  ('AVR 60 KVA','Trip Coil','Trip Coil ( MX+ OFF )','AC/DC 24-48V -1 Pcs','','','',null,4),
  ('AVR 60 KVA','Relay','Power Relay','JOX-100A ( DF10-B ),Coil Voltage 12V DC -3 Pcs','','','',null,5),
  ('AVR 60 KVA','Transformer','Buck Boost Transformer','BD-20KVA ( 175-265 R ) -3 Pcs','','','',null,6),
  ('AVR 60 KVA','Transformer','Auto transformer','BD-20KVA ( 175-265 R ) -3 Pcs','','','',null,7),
  ('AVR 60 KVA','SPD','Surge Protective Device ( SPD )','HJH2-40 ( UC~385V, Imax-40KA ) -1 Pcs','','','',null,8),
  ('AVR 60 KVA','Main PCB','Main PCB Board','TNS Integrated Board (S-V-V1.0.3) -1 Pcs','','','',null,9),
  ('AVR 60 KVA','Display Board','Display Board','(TM1680_HSN_180118_S_V1.0.1) -1 Pcs','','','',null,10),
  ('AVR 60 KVA','Capacitor Board','Capacitor Board','(TNS_HW_V1.0.1) -1 Pcs','','','',null,11),
  ('AVR 60 KVA','Power Supply Board','Power Supply Board','24v DC - 1 Pcs','','','',null,12),
  ('AVR 60 KVA','Power Supply Board','Power Supply Board','12v DC - 1 Pcs','','','',null,13),
  ('AVR 60 KVA','Cooling Fan','Cooling Fan','220-240V, 50-60HZ – 3 Pcs','','','',null,14),
  ('AVR 60 KVA','Connector','Connector','Screw Type - M6 Bolt','','','',null,15),
  ('AVR 100 KVA','AVR 100 KVA','Full AVR','Automatic Voltage Regulator (AVR) - 100 KVA','372973','SAKO','SAKO',170000,1),
  ('AVR 100 KVA','Circuit Breaker','Input Circuit Breaker (Bypass Circuit Breaker)','D-125,10KA -1 Pcs','','','',null,2),
  ('AVR 100 KVA','Circuit Breaker','Steady Circuit Breaker','D-125,10KA -1 Pcs','','','',null,3),
  ('AVR 100 KVA','Trip Coil','Trip Coil ( MX+ OFF )','AC/DC 24-48V -1 Pcs','','','',null,4),
  ('AVR 100 KVA','Relay','Power Relay','WJOX-150F-1H_150A ,Coil Voltage 12V DC -3 Pcs','','','',null,5),
  ('AVR 100 KVA','Transformer','Buck Boost Transformer','BD-30KVA ( 175-265 R ) -3 Pcs','','','',null,6),
  ('AVR 100 KVA','Transformer','Auto transformer','BD-30KVA ( 175-265 R ) -3 Pcs','','','',null,7),
  ('AVR 100 KVA','SPD','Surge Protective Device ( SPD )','HJH2-40 ( UC~385V, Imax-40KA ) -1 Pcs','','','',null,8),
  ('AVR 100 KVA','Main PCB','Main PCB Board','TNS Integrated Board (S-V-V1.0.3) -1 Pcs','','','',null,9),
  ('AVR 100 KVA','Display Board','Display Board','(TM1680_HSN_180118_S_V1.0.1) -1 Pcs','','','',null,10),
  ('AVR 100 KVA','Capacitor Board','Capacitor Board','(TNS_HW_V1.0.1) -1 Pcs','','','',null,11),
  ('AVR 100 KVA','Power Supply Board','Power Supply Board','24v DC - 1 Pcs','','','',null,12),
  ('AVR 100 KVA','Power Supply Board','Power Supply Board','12v DC - 1 Pcs','','','',null,13),
  ('AVR 100 KVA','Cooling Fan','Cooling Fan','220-240V, 50-60HZ – 3 Pcs','','','',null,14),
  ('AVR 100 KVA','Connector','Connector','Screw Type – M10 Bolt','','','',null,15)
  ) as v(model,grp,hardware,spec,code,brand,supplier,price,sort);
end $s$;

-- ---------------------------------------------------------------- 5. API wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v267(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v267;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb; kept jsonb;
begin
  -- a user who may not see Serial numbers edits a lift with the fields blank: the stored values are put back before the older "every serial number" check runs
  if a='saveQmsLift' and not wlf_private.hw_has('qms:serials') then
    select q.serials into kept from wlf_private.qms_lifts q where q.id=nullif(args->0->>'id','')::uuid and q.deleted_at is null;
    if kept is not null then
      args := jsonb_set(args,'{0,serials}',kept||coalesce((select jsonb_object_agg(k,v) from jsonb_each(coalesce(args->0->'serials','{}')) e(k,v) where jsonb_typeof(v)='string' and btrim(v#>>'{}')<>''),'{}'));
    end if;
  end if;
  result := wlf_private.rpc_before_v267(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.6.7');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.rpc_before_v267(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;

select
  exists(select 1 from jsonb_array_elements(wlf_private.catalog()) e where e->>'key'='qms:serials') as serials_permission_ready,
  (select count(*) from wlf_private.hw_catalogue where system='AVR' and model='AVR 15 KVA' and deleted_at is null) as avr_15_rows,
  (select count(distinct model) from wlf_private.hw_catalogue where system='AVR' and deleted_at is null and item_code<>'') as avr_models_with_data,
  to_regprocedure('wlf_private.rpc_before_v267(text,jsonb)') is not null as v267_ready;


-- ==================== UPDATE_V268.sql ====================

-- WLF v2.6.8 · Hardware Catalogue import replaces whole model tables (by Control system + Model), preview before change.
-- Requires UPDATE_V267.sql (v2.6.7). Safe to run again. Back up first.
begin;

do $c$ begin
  if to_regprocedure('wlf_private.rpc_before_v267(text,jsonb)') is null then
    raise exception 'Run UPDATE_V267.sql first (v2.6.7 is not installed).';
  end if;
end $c$;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v268(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v268;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  result jsonb; p jsonb; u public.wlf_profiles; it jsonb;
  total integer := 0; dry boolean; sys text; mdl text; tbl jsonb := '[]'; t record; old_n integer; new_n integer; n integer;
begin
  if a='replaceCatalogueTables' then
    u := wlf_private.me();
    if u.id is null or u.status<>'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
    if not wlf_private.hw_has('catalogue:edit') then raise exception 'Hardware Catalogue edit permission required.'; end if;
    p := args->0;
    if jsonb_typeof(p->'rows')<>'array' or jsonb_array_length(p->'rows')=0 then raise exception 'No rows to import.'; end if;
    if jsonb_array_length(p->'rows')>2000 then raise exception 'Import at most 2000 rows at a time.'; end if;
    dry := coalesce((p->>'dryRun')::boolean,false);
    -- clean every row once; rows without a control system or model are skipped
    create temp table if not exists wlf_imp(ord integer, system text, model text, grp text, hardware text, spec text, item_code text, item_name text, brand text, supplier text, value numeric) on commit drop;
    delete from wlf_imp;
    n := 0;
    for it in select * from jsonb_array_elements(p->'rows') loop
      sys := wlf_private.hw_clean(it->>'system',60,'Control system'); mdl := wlf_private.hw_clean(it->>'model',80,'Model');
      if sys='' or mdl='' then continue; end if;
      n := n+1;
      insert into wlf_imp values(n,sys,mdl,wlf_private.hw_clean(it->>'grp',80,'Group'),wlf_private.hw_clean(it->>'hardware',160,'Hardware'),
        wlf_private.hw_clean(it->>'spec',240,'Spec'),wlf_private.hw_clean(it->>'itemCode',60,'Item code'),wlf_private.hw_clean(it->>'itemName',240,'Item name'),
        wlf_private.hw_clean(it->>'brand',80,'Brand'),wlf_private.hw_clean(it->>'supplier',80,'Supplier'),
        case when coalesce(it->>'value','') ~ '^[0-9]{1,12}([.][0-9]{1,2})?$' then (it->>'value')::numeric end);
    end loop;
    if n=0 then raise exception 'No usable rows: every row needs a Control system and a Model.'; end if;
    for t in select lower(system) ls, lower(model) lm, min(system) fs, min(model) fm, count(*) c from wlf_imp group by 1,2 order by 1,2 loop
      select count(*), min(x.system), min(x.model) into old_n, sys, mdl from wlf_private.hw_catalogue x
        where lower(x.system)=t.ls and lower(x.model)=t.lm and x.deleted_at is null;
      new_n := t.c;
      if not dry then
        update wlf_private.hw_catalogue set deleted_at=now(),updated_at=now(),updated_by=u.id,revision=revision+1
          where lower(system)=t.ls and lower(model)=t.lm and deleted_at is null;
        insert into wlf_private.hw_catalogue(system,model,grp,hardware,spec,item_code,item_name,brand,supplier,value,sort,updated_by)
          select coalesce(sys,t.fs),coalesce(mdl,t.fm),i.grp,i.hardware,i.spec,i.item_code,i.item_name,i.brand,i.supplier,i.value,
                 row_number() over(order by i.ord),u.id
          from wlf_imp i where lower(i.system)=t.ls and lower(i.model)=t.lm;
      end if;
      tbl := tbl || jsonb_build_array(jsonb_build_object('system',coalesce(sys,t.fs),'model',coalesce(mdl,t.fm),'oldRows',old_n,'newRows',new_n,'isNew',old_n=0));
      total := total+new_n;
    end loop;
    return jsonb_build_object('ok',true,'dryRun',dry,'tables',tbl,'rows',total);
  end if;
  result := wlf_private.rpc_before_v268(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.6.8');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.rpc_before_v268(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v268(text,jsonb)') is not null as v268_ready;


-- ==================== UPDATE_V270.sql ====================

-- WLF v2.7.0 · Monthly reports (Technical Support, R&I Team Activity, Damage Demand) saved to Google Drive every month.
-- Requires UPDATE_V268.sql (v2.6.8). v2.6.9 has no SQL. Safe to run again. Nothing existing is changed or deleted.
-- The schedule uses the Supabase extensions pg_cron and pg_net. This file tries to switch them on; if your project
-- does not allow it, switch them on in Database > Extensions and run this file again.
begin;

do $c$ begin
  if to_regprocedure('wlf_private.rpc_before_v268(text,jsonb)') is null then
    raise exception 'Run UPDATE_V268.sql first (v2.6.8 is not installed).';
  end if;
end $c$;

-- ---------------------------------------------------------------- 1. scheduler extensions (optional here, checked again when the schedule is turned on)
do $x$ begin
  begin create extension if not exists pg_cron; exception when others then raise notice 'pg_cron could not be enabled here: %', sqlerrm; end;
  begin create extension if not exists pg_net; exception when others then raise notice 'pg_net could not be enabled here: %', sqlerrm; end;
end $x$;

-- ---------------------------------------------------------------- 2. report list and schedule settings
create table if not exists wlf_private.monthly_reports(
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('support','activity','damage')),
  month date not null check (extract(day from month)=1),
  file_id text not null check (file_id ~ '^[-a-zA-Z0-9_]{5,200}$'),
  file_name text not null,
  sha256 text not null check (sha256 ~ '^[a-f0-9]{64}$'),
  records integer not null default 0,
  source text not null check (source in ('schedule','manual')),
  actor uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (kind, month)
);
alter table wlf_private.monthly_reports enable row level security;
revoke all on wlf_private.monthly_reports from public, anon, authenticated;

create table if not exists wlf_private.report_settings(
  id integer primary key default 1 check (id=1),
  enabled boolean not null default false,
  token text,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  last_check timestamptz,
  last_error text
);
insert into wlf_private.report_settings(id) values (1) on conflict (id) do nothing;
alter table wlf_private.report_settings enable row level security;
revoke all on wlf_private.report_settings from public, anon, authenticated;

-- first day of a month from 'YYYY-MM'
create or replace function wlf_private.report_month(m text) returns date
language plpgsql immutable set search_path='' as $$
declare d date;
begin
  if coalesce(m,'') !~ '^[0-9]{4}-(0[1-9]|1[0-2])$' then raise exception 'Choose a month (YYYY-MM).'; end if;
  d := (m||'-01')::date;
  if d < date '2024-01-01' then raise exception 'Choose a month from 2024 on.'; end if;
  return d;
end
$$;

-- the last complete month in Bangladesh time
create or replace function wlf_private.report_last_month() returns date
language sql stable set search_path='' as $$
  select (date_trunc('month', now() at time zone 'Asia/Dhaka') - interval '1 month')::date
$$;

-- ---------------------------------------------------------------- 3. data of one month for one report
create or replace function wlf_private.report_data(kind text, mon date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare t_from timestamptz := (mon::timestamp) at time zone 'Asia/Dhaka';
        t_to timestamptz := ((mon + interval '1 month')::timestamp) at time zone 'Asia/Dhaka';
        rows_json jsonb; extra jsonb := '{}';
begin
  if kind='support' then
    select coalesce(jsonb_agg(jsonb_build_object(
        'reference',r.reference,'at',r.created_at,'team',r.category,'status',r.status,
        'requester',wlf_private.person_label(r.created_by),'requesterSection',coalesce(p.section,''),
        'assignee',wlf_private.person_label(r.assigned_to),'solver',wlf_private.person_label(r.solved_by),'solvedAt',r.solved_at,
        'solution',r.solution,'values',r.values,'schema',r.form_schema,
        'forwards',(select count(*) from public.wlf_history hh where hh.request_id=r.id and hh.action='forward'))
        order by r.created_at, r.id),'[]') into rows_json
    from public.wlf_requests r left join public.wlf_profiles p on p.id=r.created_by
    where r.deleted_at is null and r.created_at>=t_from and r.created_at<t_to;
    select jsonb_build_object(
      'teams',(select jsonb_agg(jsonb_build_object('id',t.id,'name',replace(t.title,' Support Request','')) order by t.sort_order) from wlf_private.support_teams() t),
      'given',coalesce((select jsonb_agg(x order by x->>'name') from (
          select jsonb_build_object('name',wlf_private.person_label(h.actor),
            'received',count(*) filter (where h.action='receive'),'solved',count(*) filter (where h.action='solve'),
            'notSolved',count(*) filter (where h.action='notSolved'),'forwarded',count(*) filter (where h.action='forward')) x
          from public.wlf_history h join public.wlf_requests r on r.id=h.request_id and r.deleted_at is null
          where h.at>=t_from and h.at<t_to and h.action in ('receive','solve','notSolved','forward')
          group by h.actor) g),'[]')) into extra;
  elsif kind='activity' then
    select coalesce(jsonb_agg(jsonb_build_object(
        'at',e.created_at,'sector',c.section,'form',c.name,'status',e.status,
        'member',coalesce(nullif(wlf_private.person_label(e.owner),''),e.author_name),
        'minutes',wlf_private.entry_minutes(e.values),'values',e.values,'schema',e.form_schema)
        order by e.created_at, e.id),'[]') into rows_json
    from public.wlf_ri_entries e join public.wlf_ri_categories c on c.id=e.category
    where e.deleted_at is null and e.created_at>=t_from and e.created_at<t_to;
  elsif kind='damage' then
    select coalesce(jsonb_agg(jsonb_build_object(
        'reference','DD-'||d.demand_no,'at',d.created_at,'team',d.category,'requester',d.requester_name,
        'project',d.project,'liftId',d.lift_id,'controllers',to_jsonb(d.controllers),'problems',to_jsonb(d.problem_categories),
        'item',d.item_name,'spec',d.item_spec,'model',coalesce(d.component_model,''),'brand',coalesce(d.brand,''),
        'supplier',coalesce(d.supplier,''),'quantity',d.quantity,'confirmedBy',d.confirmed_name,
        'received',d.received_at is not null,'claimed',d.claim_at is not null)
        order by d.created_at, d.demand_no),'[]') into rows_json
    from wlf_private.damage_demands d
    where d.created_at>=t_from and d.created_at<t_to;
    select jsonb_build_object('teams',(select jsonb_agg(jsonb_build_object('id',t.id,'name',replace(t.title,' Support Request','')) order by t.sort_order)
      from wlf_private.support_teams() t where t.id in ('commissioning','aftersales','installation','maintenance'))) into extra;
  else
    raise exception 'Unknown report';
  end if;
  if jsonb_array_length(rows_json)>20000 then raise exception 'Too many records in one month for one report.'; end if;
  return jsonb_build_object('kind',kind,'month',to_char(mon,'YYYY-MM'),'from',t_from,'to',t_to,'records',rows_json) || extra;
end
$$;
revoke all on function wlf_private.report_data(text,date) from public, anon, authenticated;

-- ---------------------------------------------------------------- 4. service function used only by the wlf-maintenance Edge Function
create or replace function public.wlf_report_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare s wlf_private.report_settings; mon date; k text; out jsonb; job_url text; cmd text; removed integer;
begin
  select * into s from wlf_private.report_settings where id=1;
  if actor is null then
    -- the monthly schedule: the token stored here must come back with the call
    if not coalesce(s.enabled,false) or s.token is null or payload->>'token' is distinct from s.token then
      raise exception 'Monthly report schedule is not allowed';
    end if;
    if action not in ('pending','data','saved','checked') then raise exception 'Not allowed for the schedule'; end if;
  elsif not exists(select 1 from public.wlf_profiles where id=actor and status='Approved' and role='Super Admin') then
    raise exception 'Super Admin only';
  end if;

  if action='status' then
    return jsonb_build_object('enabled',s.enabled,'lastCheck',s.last_check,'lastError',s.last_error,
      'cronReady',to_regnamespace('cron') is not null,'netReady',to_regnamespace('net') is not null,
      'lastMonth',to_char(wlf_private.report_last_month(),'YYYY-MM'));
  elsif action='history' then
    return coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'kind',r.kind,'month',to_char(r.month,'YYYY-MM'),'fileId',r.file_id,
        'fileName',r.file_name,'records',r.records,'source',r.source,'createdAt',r.created_at,'updatedAt',r.updated_at)
        order by r.month desc, array_position(array['support','activity','damage'],r.kind))
      from (select * from wlf_private.monthly_reports order by month desc limit 120) r),'[]');
  elsif action='pending' then
    mon := wlf_private.report_last_month();
    return jsonb_build_object('month',to_char(mon,'YYYY-MM'),'kinds',coalesce((select jsonb_agg(x.k order by x.o) from (values ('support',1),('activity',2),('damage',3)) x(k,o)
      where not exists(select 1 from wlf_private.monthly_reports r where r.kind=x.k and r.month=mon)),'[]'));
  elsif action='data' then
    k := payload->>'kind'; mon := wlf_private.report_month(payload->>'month');
    if mon > wlf_private.report_last_month() + interval '1 month' then raise exception 'That month has not started yet.'; end if;
    out := wlf_private.report_data(k, mon);
    return out || jsonb_build_object('existing',(select jsonb_build_object('fileId',r.file_id,'fileName',r.file_name)
      from wlf_private.monthly_reports r where r.kind=k and r.month=mon));
  elsif action='saved' then
    k := payload->>'kind'; mon := wlf_private.report_month(payload->>'month');
    if k not in ('support','activity','damage') or coalesce(payload->>'fileId','') !~ '^[-a-zA-Z0-9_]{5,200}$'
       or coalesce(payload->>'sha256','') !~ '^[a-f0-9]{64}$' then raise exception 'Report receipt rejected'; end if;
    insert into wlf_private.monthly_reports(kind,month,file_id,file_name,sha256,records,source,actor)
      values(k,mon,payload->>'fileId',left(coalesce(payload->>'fileName',''),200),payload->>'sha256',coalesce((payload->>'records')::int,0),
        case when actor is null then 'schedule' else 'manual' end,actor)
      on conflict (kind,month) do update set file_id=excluded.file_id,file_name=excluded.file_name,sha256=excluded.sha256,
        records=excluded.records,source=excluded.source,actor=excluded.actor,updated_at=now();
    return jsonb_build_object('saved',true);
  elsif action='checked' then
    update wlf_private.report_settings set last_check=now(),last_error=nullif(left(coalesce(payload->>'error',''),500),'') where id=1;
    return 'true';
  elsif action='deleteHistory' then
    delete from wlf_private.monthly_reports where id=nullif(payload->>'id','')::uuid;
    get diagnostics removed = row_count;
    return jsonb_build_object('deleted',removed);
  elsif action='schedule' then
    if coalesce((payload->>'enable')::boolean,false) then
      if to_regnamespace('cron') is null or to_regnamespace('net') is null then
        raise exception 'Turn on the extensions pg_cron and pg_net first (Supabase: Database > Extensions), then try again.';
      end if;
      job_url := payload->>'url';
      if coalesce(job_url,'') !~ '^https://[a-z0-9-]+\.supabase\.co/functions/v1/wlf-maintenance$' then raise exception 'Schedule address rejected'; end if;
      update wlf_private.report_settings set enabled=true,token=encode(extensions.gen_random_bytes(24),'hex'),updated_at=now(),updated_by=actor,last_error=null
        where id=1 returning * into s;
      cmd := format('select net.http_post(url:=%L, headers:=jsonb_build_object(%L,%L,%L,%L), body:=jsonb_build_object(%L,%L,%L,jsonb_build_object(%L,%L)), timeout_milliseconds:=120000)',
        job_url,'Content-Type','application/json','x-wlf-cron',s.token,'action','monthlyReports','payload','token',s.token);
      -- every night at 02:00 Bangladesh time (20:00 UTC); only the month that is still missing is made, so a failed night is retried the next night
      execute 'select cron.schedule($1,$2,$3)' using 'wlf-monthly-reports','0 20 * * *',cmd;
    else
      update wlf_private.report_settings set enabled=false,token=null,updated_at=now(),updated_by=actor where id=1;
      if to_regnamespace('cron') is not null then
        execute 'select cron.unschedule(jobid) from cron.job where jobname=$1' using 'wlf-monthly-reports';
      end if;
    end if;
    select * into s from wlf_private.report_settings where id=1;
    return jsonb_build_object('enabled',s.enabled);
  end if;
  raise exception 'Unsupported report action';
end
$$;
revoke all on function public.wlf_report_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_report_admin(text,uuid,jsonb) to service_role;

-- ---------------------------------------------------------------- 5. build number
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v270(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v270;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  result := wlf_private.rpc_before_v270(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.7.0');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.rpc_before_v270(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v270(text,jsonb)') is not null
   and to_regprocedure('public.wlf_report_admin(text,uuid,jsonb)') is not null as v270_ready;


-- ==================== UPDATE_V271.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.7.1 — Admin Panel: QMS and Supplier Claim dashboards
--   * QMS: projects and lifts per control system; project tracking by hardware category
--     (category -> model -> the projects and Lift IDs that use it)
--   * Supplier Claim: Pending / Received, every supplier's claims, the components claimed most
-- Read-only: nothing is stored, nothing is changed. Needs UPDATE_V270.sql (v2.7.0).
-- Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v270(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V270.sql (v2.7.0) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- 1. dashboard data (Admin Panel permission)
create or replace function wlf_private.admin_insights(p jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare pr record; all_lifts boolean;
begin
  if not wlf_private.ri_enabled('workspace:dashboard') then raise exception 'Admin Panel access required'; end if;
  select * into pr from wlf_private.period(p);
  all_lifts := coalesce(p->>'qmsScope','')='all';
  return jsonb_build_object('from',pr.d_from,'to',pr.d_to,'qmsScope',case when all_lifts then 'all' else 'period' end,
    'qms',(
      with lifts as (
        select l.id, btrim(l.lift_id) lift_id, btrim(l.project) project, coalesce(nullif(btrim(l.system),''),'Not set') sys,
               coalesce(nullif(btrim(l.controller_model),''),'') controller, l.created_at, l.parts, l.selection
          from wlf_private.qms_lifts l
         where l.deleted_at is null and (all_lifts or (l.created_at>=pr.t_from and l.created_at<pr.t_to))),
      used as (
        -- one row per lift, category and model (an AVR model has many rows of its own: counted once)
        select distinct x.lift, x.lift_id, x.project, x.sys, x.at, x.category, x.model, x.code, x.brand from (
          select l.id lift, l.lift_id, l.project, l.sys, l.created_at at, 'Controller' category, l.controller model, '' code, l.sys brand
            from lifts l where l.controller<>''
          union all
          select l.id, l.lift_id, l.project, l.sys, l.created_at, 'Motor',
                 coalesce((select it->>'value' from jsonb_array_elements(coalesce(s.sel->'categories'->0->'items','[]'::jsonb)) it where it->>'label' ~* '^\s*motor model\s*$' limit 1),
                          (select it->>'value' from jsonb_array_elements(coalesce(s.sel->'categories'->0->'items','[]'::jsonb)) it where it->>'label' ~* 'model' limit 1),''),
                 '',
                 coalesce((select it->>'value' from jsonb_array_elements(coalesce(s.sel->'categories'->0->'items','[]'::jsonb)) it where it->>'label' ~* 'brand' limit 1),'')
            from lifts l cross join lateral (select wlf_private.qms_sel_open(l.selection) sel) s
           where jsonb_typeof(s.sel)='object'
          union all
          select l.id, l.lift_id, l.project, l.sys, l.created_at,
                 case when e->>'section'='avr' then 'AVR'
                      else coalesce(nullif(btrim(e->>'grp'),''), nullif(btrim(e->>'hardware'),''), initcap(coalesce(e->>'section','Other'))) end,
                 case when e->>'section'='avr' then coalesce(nullif(btrim(e->>'model'),''),'AVR')
                      else concat_ws(' · ', nullif(btrim(e->>'hardware'),''), nullif(btrim(e->>'spec'),''), nullif(btrim(e->>'name'),'')) end,
                 case when e->>'section'='avr' then '' else coalesce(e->>'code','') end,
                 case when e->>'section'='avr' then '' else coalesce(e->>'brand','') end
            from lifts l cross join lateral jsonb_array_elements(wlf_private.qms_parts_open(l.parts)) e
        ) x where coalesce(x.model,'')<>''),
      models as (
        select u.category, u.model, max(u.code) code, max(u.brand) brand,
               count(distinct u.lift) lifts, count(distinct lower(u.project)) projects,
               (select jsonb_agg(jsonb_build_object('liftId',s.lift_id,'project',s.project,'system',s.sys,'at',s.at) order by s.at desc, s.lift_id)
                  from (select * from used v where v.category=u.category and v.model=u.model order by v.at desc limit 300) s) sites
          from used u group by u.category, u.model)
      select jsonb_build_object(
        'lifts',(select count(*) from lifts),
        'projects',(select count(distinct lower(project)) from lifts),
        'allLifts',(select count(*) from wlf_private.qms_lifts where deleted_at is null),
        'systems',coalesce((select jsonb_agg(jsonb_build_object('system',s.sys,'projects',s.projects,'lifts',s.lifts,'controllers',s.controllers) order by s.lifts desc, s.sys)
          from (select l.sys, count(distinct lower(l.project)) projects, count(*) lifts,
                       (select jsonb_agg(jsonb_build_object('model',c.controller,'lifts',c.n) order by c.n desc, c.controller)
                          from (select controller, count(*) n from lifts z where z.sys=l.sys and z.controller<>'' group by controller) c) controllers
                  from lifts l group by l.sys) s),'[]'::jsonb),
        'categories',coalesce((select jsonb_agg(jsonb_build_object('category',c.category,'lifts',c.lifts,'projects',c.projects,'models',c.models) order by c.ord, c.category)
          from (select m.category,
                       (select count(distinct v.lift) from used v where v.category=m.category) lifts,
                       (select count(distinct lower(v.project)) from used v where v.category=m.category) projects,
                       case m.category when 'Controller' then 0 when 'Motor' then 1 when 'AVR' then 2 else 3 end ord,
                       jsonb_agg(jsonb_build_object('model',m.model,'code',m.code,'brand',m.brand,'lifts',m.lifts,'projects',m.projects,'sites',m.sites) order by m.lifts desc, m.model) models
                  from models m group by m.category) c),'[]'::jsonb))),
    'claims',(
      with c as (
        select d.demand_no, coalesce(nullif(btrim(d.claim_supplier),''), nullif(btrim(d.supplier),''), 'Not named') supplier,
               concat_ws(' · ', nullif(btrim(d.item_name),''), nullif(btrim(coalesce(d.component_model,'')),''), nullif(btrim(d.item_spec),'')) item,
               coalesce(d.quantity,0) qty, d.sc_received_at is not null received
          from wlf_private.damage_demands d
         where d.confirm_at is not null and d.confirm_at>=pr.t_from and d.confirm_at<pr.t_to)
      select jsonb_build_object(
        'claims',(select count(*) from c),
        'pending',(select count(*) from c where not received),
        'received',(select count(*) from c where received),
        'units',(select coalesce(sum(qty),0) from c),
        'waiting',(select count(*) from wlf_private.damage_demands d where d.claim_at is not null and d.confirm_at is null and d.claim_at>=pr.t_from and d.claim_at<pr.t_to),
        'pendingNow',(select count(*) from wlf_private.damage_demands d where d.confirm_at is not null and d.sc_received_at is null),
        'suppliers',coalesce((select jsonb_agg(jsonb_build_object('supplier',s.supplier,'claims',s.n,'pending',s.p,'received',s.r,'units',s.u,'topItem',s.top_item,'topUnits',s.top_units) order by s.n desc, s.u desc, s.supplier)
          from (select x.supplier, count(*) n, count(*) filter (where not x.received) p, count(*) filter (where x.received) r, coalesce(sum(x.qty),0) u,
                       (select t.item from c t where t.supplier=x.supplier group by t.item order by sum(t.qty) desc, count(*) desc, t.item limit 1) top_item,
                       (select sum(t.qty) from c t where t.supplier=x.supplier group by t.item order by sum(t.qty) desc, count(*) desc, t.item limit 1) top_units
                  from c x group by x.supplier) s),'[]'::jsonb),
        'components',coalesce((select jsonb_agg(jsonb_build_object('item',k.item,'supplier',k.supplier,'claims',k.n,'units',k.u,'pending',k.p) order by k.u desc, k.n desc, k.item)
          from (select x.item, x.supplier, count(*) n, coalesce(sum(x.qty),0) u, count(*) filter (where not x.received) p
                  from c x group by x.item, x.supplier order by u desc, n desc, x.item limit 20) k),'[]'::jsonb))));
end
$$;
revoke all on function wlf_private.admin_insights(jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------- 2. API wrapper + build number
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v271(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v271;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  if a='getAdminInsights' then
    if not wlf_private.approved() then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
    return wlf_private.admin_insights(coalesce(args->0,'{}'));
  end if;
  result := wlf_private.rpc_before_v271(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.7.1');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.rpc_before_v271(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.admin_insights(jsonb)') is not null
   and to_regprocedure('wlf_private.rpc_before_v271(text,jsonb)') is not null as v271_ready;


-- ==================== UPDATE_V272.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.7.2
--   1. Request access: Name, Employee ID and Section are required for every sign-up that comes from the app;
--      an account without Employee ID and Section cannot be approved
--   2. date indexes for period queries; faster clean-up of unused QMS snapshots
--   3. monthly automatic Excel backup (previous month, never clears) on the monthly schedule
--   4. error log: errors in the app are kept 7 days for the Super Admin
--   5. build number 2.7.2 (System status card compares app, database and Edge Function)
-- Needs UPDATE_V271.sql (v2.7.1). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v271(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V271.sql (v2.7.1) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- 1. Request access: all fields required
create or replace function wlf_private.new_user() returns trigger
language plpgsql security definer set search_path='' as $$
declare
  meta jsonb := coalesce(new.raw_user_meta_data,'{}'::jsonb);
  sec text := nullif(btrim(coalesce(meta->>'section','')),'');
  emp text := nullif(btrim(coalesce(meta->>'employeeId','')),'');
  nm text := nullif(btrim(coalesce(meta->>'name','')),'');
begin
  -- v2.7.2: any sign-up that carries a name (every version of the app's Request access form does) must carry
  -- Name, Employee ID and Section. Only accounts added by an administrator in the Supabase dashboard have no form data.
  if meta ? 'name' or meta ? 'employeeId' or meta ? 'section' or meta ? 'full_name' then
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

-- ---------------------------------------------------------------- 2. indexes and snapshot clean-up
create index if not exists wlf_requests_created_idx on public.wlf_requests(created_at) where deleted_at is null;
create index if not exists wlf_history_at_idx on public.wlf_history(at);
create index if not exists wlf_ri_entries_created_idx on public.wlf_ri_entries(created_at) where deleted_at is null;
create index if not exists qms_lifts_created_idx on wlf_private.qms_lifts(created_at) where deleted_at is null;
create index if not exists damage_demands_claim_idx on wlf_private.damage_demands(claim_at) where claim_at is not null;

-- a snapshot is kept while any lift (also one in the Recycle bin) points at it; set-based, no huge text in memory
create or replace function wlf_private.hw_snap_gc() returns integer
language plpgsql security definer set search_path='' as $$
declare n integer;
begin
  with used as (
    select e->>'h' h from wlf_private.qms_lifts l
      cross join lateral jsonb_array_elements(case when jsonb_typeof(l.parts)='array' then l.parts else '[]'::jsonb end) e
     where e ? 'h'
    union
    select l.selection->>'h' from wlf_private.qms_lifts l where jsonb_typeof(l.selection)='object' and l.selection ? 'h')
  delete from wlf_private.hw_snap s where not exists (select 1 from used u where u.h=s.h);
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function wlf_private.hw_snap_gc() from public, anon, authenticated;

-- ---------------------------------------------------------------- 3. monthly automatic Excel backup
alter table wlf_private.report_settings add column if not exists backup_enabled boolean not null default false;
alter table wlf_private.excel_runs add column if not exists monthly_month date;
create index if not exists excel_runs_monthly_idx on wlf_private.excel_runs(monthly_month, kind) where monthly_month is not null;

create or replace function public.wlf_report_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare s wlf_private.report_settings; mon date; k text; out jsonb; job_url text; cmd text; removed integer; on_now boolean;
begin
  select * into s from wlf_private.report_settings where id=1;
  if actor is null then
    -- the monthly schedule: the token stored here must come back with the call
    if not (coalesce(s.enabled,false) or coalesce(s.backup_enabled,false)) or s.token is null or payload->>'token' is distinct from s.token then
      raise exception 'Monthly report schedule is not allowed';
    end if;
    if action not in ('pending','data','saved','checked','backupActor','backupSaved') then raise exception 'Not allowed for the schedule'; end if;
  elsif not exists(select 1 from public.wlf_profiles where id=actor and status='Approved' and role='Super Admin') then
    raise exception 'Super Admin only';
  end if;

  if action='status' then
    return jsonb_build_object('enabled',s.enabled,'backupEnabled',s.backup_enabled,'lastCheck',s.last_check,'lastError',s.last_error,
      'cronReady',to_regnamespace('cron') is not null,'netReady',to_regnamespace('net') is not null,
      'lastMonth',to_char(wlf_private.report_last_month(),'YYYY-MM'),'build','2.7.2');
  elsif action='history' then
    return coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'kind',r.kind,'month',to_char(r.month,'YYYY-MM'),'fileId',r.file_id,
        'fileName',r.file_name,'records',r.records,'source',r.source,'createdAt',r.created_at,'updatedAt',r.updated_at)
        order by r.month desc, array_position(array['support','activity','damage'],r.kind))
      from (select * from wlf_private.monthly_reports order by month desc limit 120) r),'[]');
  elsif action='backupHistory' then
    return coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'kind',r.kind,'month',to_char(r.monthly_month,'YYYY-MM'),'fileId',r.workbook_id,
        'records',coalesce(jsonb_array_length(r.items),0),'createdAt',r.created_at)
        order by r.monthly_month desc, array_position(array['support','activity','project','qms','damage','claim'],r.kind))
      from (select * from wlf_private.excel_runs where monthly_month is not null and workbook_id is not null order by monthly_month desc limit 120) r),'[]');
  elsif action='pending' then
    mon := wlf_private.report_last_month();
    return jsonb_build_object('month',to_char(mon,'YYYY-MM'),
      'kinds',case when coalesce(s.enabled,false) then coalesce((select jsonb_agg(x.k order by x.o) from (values ('support',1),('activity',2),('damage',3)) x(k,o)
        where not exists(select 1 from wlf_private.monthly_reports r where r.kind=x.k and r.month=mon)),'[]') else '[]'::jsonb end,
      'backups',case when coalesce(s.backup_enabled,false) then coalesce((select jsonb_agg(x.k order by x.o)
        from (values ('support',1),('activity',2),('project',3),('qms',4),('damage',5),('claim',6)) x(k,o)
        where not exists(select 1 from wlf_private.excel_runs r where r.kind=x.k and r.monthly_month=mon and r.workbook_id is not null)),'[]') else '[]'::jsonb end,
      'from',mon,'to',(mon + interval '1 month' - interval '1 day')::date);
  elsif action='backupActor' then
    -- the schedule makes the backups in the name of the Super Admin who turned it on
    if s.updated_by is null or not exists(select 1 from public.wlf_profiles where id=s.updated_by and status='Approved' and role='Super Admin') then
      raise exception 'The Super Admin who turned on the monthly backup is no longer active. Turn it on again.';
    end if;
    return jsonb_build_object('actor',s.updated_by);
  elsif action='backupSaved' then
    mon := wlf_private.report_month(payload->>'month');
    -- a month made again replaces the older receipt; its Drive file goes to the Drive bin
    select coalesce(jsonb_agg(r.workbook_id),'[]') into out from wlf_private.excel_runs r
     where r.monthly_month=mon and r.kind=(select x.kind from wlf_private.excel_runs x where x.id=nullif(payload->>'id','')::uuid)
       and r.id<>nullif(payload->>'id','')::uuid;
    update wlf_private.excel_runs r set monthly_month=null
     where r.monthly_month=mon and r.kind=(select x.kind from wlf_private.excel_runs x where x.id=nullif(payload->>'id','')::uuid)
       and r.id<>nullif(payload->>'id','')::uuid;
    update wlf_private.excel_runs set monthly_month=mon
     where id=nullif(payload->>'id','')::uuid and workbook_id is not null and not with_clear
       and date_from=mon and date_to=(mon + interval '1 month' - interval '1 day')::date;
    get diagnostics removed = row_count;
    if removed<>1 then raise exception 'Monthly backup receipt rejected'; end if;
    return jsonb_build_object('saved',true,'replaced',out);
  elsif action='backupDeleteHistory' then
    update wlf_private.excel_runs set monthly_month=null where id=nullif(payload->>'id','')::uuid and monthly_month is not null;
    get diagnostics removed = row_count;
    return jsonb_build_object('deleted',removed);
  elsif action='data' then
    k := payload->>'kind'; mon := wlf_private.report_month(payload->>'month');
    if mon > wlf_private.report_last_month() + interval '1 month' then raise exception 'That month has not started yet.'; end if;
    out := wlf_private.report_data(k, mon);
    return out || jsonb_build_object('existing',(select jsonb_build_object('fileId',r.file_id,'fileName',r.file_name)
      from wlf_private.monthly_reports r where r.kind=k and r.month=mon));
  elsif action='saved' then
    k := payload->>'kind'; mon := wlf_private.report_month(payload->>'month');
    if k not in ('support','activity','damage') or coalesce(payload->>'fileId','') !~ '^[-a-zA-Z0-9_]{5,200}$'
       or coalesce(payload->>'sha256','') !~ '^[a-f0-9]{64}$' then raise exception 'Report receipt rejected'; end if;
    insert into wlf_private.monthly_reports(kind,month,file_id,file_name,sha256,records,source,actor)
      values(k,mon,payload->>'fileId',left(coalesce(payload->>'fileName',''),200),payload->>'sha256',coalesce((payload->>'records')::int,0),
        case when actor is null then 'schedule' else 'manual' end,actor)
      on conflict (kind,month) do update set file_id=excluded.file_id,file_name=excluded.file_name,sha256=excluded.sha256,
        records=excluded.records,source=excluded.source,actor=excluded.actor,updated_at=now();
    return jsonb_build_object('saved',true);
  elsif action='checked' then
    update wlf_private.report_settings set last_check=now(),last_error=nullif(left(coalesce(payload->>'error',''),500),'') where id=1;
    return 'true';
  elsif action='deleteHistory' then
    delete from wlf_private.monthly_reports where id=nullif(payload->>'id','')::uuid;
    get diagnostics removed = row_count;
    return jsonb_build_object('deleted',removed);
  elsif action='schedule' then
    -- payload.enable = monthly reports, payload.backup = monthly Excel backup (left out: unchanged)
    on_now := coalesce((payload->>'enable')::boolean, s.enabled);
    if (on_now or coalesce((payload->>'backup')::boolean, s.backup_enabled)) then
      if to_regnamespace('cron') is null or to_regnamespace('net') is null then
        raise exception 'Turn on the extensions pg_cron and pg_net first (Supabase: Database > Extensions), then try again.';
      end if;
      job_url := payload->>'url';
      if coalesce(job_url,'') !~ '^https://[a-z0-9-]+\.supabase\.co/functions/v1/wlf-maintenance$' then raise exception 'Schedule address rejected'; end if;
      update wlf_private.report_settings set enabled=on_now, backup_enabled=coalesce((payload->>'backup')::boolean, backup_enabled),
             token=coalesce(token,encode(extensions.gen_random_bytes(24),'hex')),updated_at=now(),updated_by=actor,last_error=null
        where id=1 returning * into s;
      cmd := format('select net.http_post(url:=%L, headers:=jsonb_build_object(%L,%L,%L,%L), body:=jsonb_build_object(%L,%L,%L,jsonb_build_object(%L,%L)), timeout_milliseconds:=120000)',
        job_url,'Content-Type','application/json','x-wlf-cron',s.token,'action','monthlyReports','payload','token',s.token);
      -- every night between 02:00 and 05:00 Bangladesh time (20:00-23:00 UTC), once an hour; each call makes only what is
      -- still missing for the last month, a few files at a time, so a failed hour is retried in the next one
      execute 'select cron.schedule($1,$2,$3)' using 'wlf-monthly-reports','0 20-23 * * *',cmd;
    else
      update wlf_private.report_settings set enabled=false,backup_enabled=false,token=null,updated_at=now(),updated_by=actor where id=1;
      if to_regnamespace('cron') is not null then
        execute 'select cron.unschedule(jobid) from cron.job where jobname=$1' using 'wlf-monthly-reports';
      end if;
    end if;
    select * into s from wlf_private.report_settings where id=1;
    return jsonb_build_object('enabled',s.enabled,'backupEnabled',s.backup_enabled);
  end if;
  raise exception 'Unsupported report action';
end
$$;
revoke all on function public.wlf_report_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_report_admin(text,uuid,jsonb) to service_role;

-- a schedule that is already on moves to the new hours
do $s$ declare s wlf_private.report_settings; begin
  select * into s from wlf_private.report_settings where id=1;
  if s.enabled and s.token is not null and to_regnamespace('cron') is not null then
    begin
      -- cron.job cannot be written directly in Supabase; cron.alter_job is the supported way
      execute 'select cron.alter_job(job_id:=(select jobid from cron.job where jobname=$2), schedule:=$1)' using '0 20-23 * * *','wlf-monthly-reports';
    exception when others then
      raise notice 'Schedule not moved (%). Press Turn off, then Turn on in Storage & Backup to apply the new hours.', sqlerrm;
    end;
  end if;
end $s$;

-- ---------------------------------------------------------------- 4. error log (7 days)
create table if not exists wlf_private.client_errors(
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  user_id uuid,
  who text not null default '',
  page text not null default '',
  message text not null default '',
  detail text not null default '',
  version text not null default '',
  agent text not null default ''
);
create index if not exists client_errors_at_idx on wlf_private.client_errors(at);
create index if not exists client_errors_user_idx on wlf_private.client_errors(user_id, at);
alter table wlf_private.client_errors enable row level security;
revoke all on wlf_private.client_errors from public, anon, authenticated;

create or replace function wlf_private.log_client_error(p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare uid uuid := auth.uid(); who text;
begin
  if uid is null then return jsonb_build_object('saved',false); end if;
  delete from wlf_private.client_errors where at < now() - interval '7 days';
  -- at most 30 errors per account per hour, 5000 in total: the log can never fill the database
  if (select count(*) from wlf_private.client_errors where user_id=uid and at > now() - interval '1 hour') >= 30
     or (select count(*) from wlf_private.client_errors) >= 5000 then
    return jsonb_build_object('saved',false);
  end if;
  select coalesce(nullif(wlf_private.person_label(uid),''),email,'') into who from public.wlf_profiles where id=uid;
  insert into wlf_private.client_errors(user_id,who,page,message,detail,version,agent)
  values(uid,left(coalesce(who,''),160),left(coalesce(p->>'page',''),120),left(coalesce(nullif(p->>'message',''),'Unknown error'),500),
         left(coalesce(p->>'detail',''),2000),left(coalesce(p->>'version',''),20),left(coalesce(p->>'agent',''),200));
  return jsonb_build_object('saved',true);
end
$$;
revoke all on function wlf_private.log_client_error(jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------- 5. API wrapper + build number
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v272(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v272;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb; p jsonb := coalesce(args->0,'{}'); me public.wlf_profiles; target public.wlf_profiles; n integer;
begin
  if a='logClientError' then
    return wlf_private.log_client_error(p);
  end if;
  if a in ('getClientErrors','clearClientErrors') then
    select * into me from public.wlf_profiles where id=auth.uid();
    if me.id is null or me.status<>'Approved' or me.role<>'Super Admin' then raise exception 'Super Admin only'; end if;
    delete from wlf_private.client_errors where at < now() - interval '7 days';
    if a='clearClientErrors' then
      delete from wlf_private.client_errors;
      get diagnostics n = row_count;
      return jsonb_build_object('deleted',n);
    end if;
    return jsonb_build_object('total',(select count(*) from wlf_private.client_errors),
      'errors',coalesce((select jsonb_agg(jsonb_build_object('at',e.at,'who',e.who,'page',e.page,'message',e.message,'detail',e.detail,'version',e.version,'agent',e.agent) order by e.at desc)
        from (select * from wlf_private.client_errors order by at desc limit 200) e),'[]'));
  end if;
  if a='saveAppUserAccess' then
    -- v2.7.2: an account can be approved only with an Employee ID and a Section
    select * into target from public.wlf_profiles where email=lower(btrim(coalesce(p->>'email','')));
    if target.id is not null and coalesce(p->>'status','')='Approved' and target.status is distinct from 'Approved'
       and (coalesce(nullif(btrim(coalesce(p->>'empId','')),''),nullif(btrim(coalesce(target.employee_id,'')),'')) is null
            or coalesce(nullif(btrim(coalesce(p->>'section','')),''),nullif(btrim(coalesce(target.section,'')),'')) is null) then
      raise exception 'Fill in the Employee ID and the Section before approving this account.';
    end if;
  end if;
  result := wlf_private.rpc_before_v272(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.7.2');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.rpc_before_v272(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v272(text,jsonb)') is not null
   and to_regclass('wlf_private.client_errors') is not null as v272_ready,
   (select count(*) from public.wlf_profiles where status='Pending' and (coalesce(employee_id,'')='' or coalesce(section,'')='')) as pending_without_id_or_section;


-- ==================== UPDATE_V273.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.7.3
--   * R&I Project Manager: the person who created a project (and the Super Admin) can HIDE it.
--     A hidden project is not shown to anyone else: not in the project list, not in the dashboards, not in My work.
--     Nothing is deleted: the project can be shown again at any time.
-- Needs UPDATE_V272.sql (v2.7.2). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v272(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V272.sql (v2.7.2) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- 1. the flag (empty = not hidden, so old backups still restore)
alter table public.wlf_ri_projects add column if not exists hidden boolean default false;

-- the projects a signed-in person may see: not hidden, or created by them, or they are Super Admin
create or replace view wlf_private.ri_projects_visible as
  select p.id, p.owner, p.created_at, p.updated_at, p.data, p.revision, p.last_operation, p.last_payload_hash, p.deleted_at, p.hidden
    from public.wlf_ri_projects p
   where not coalesce(p.hidden,false)
      or p.owner = auth.uid()
      or exists(select 1 from public.wlf_profiles me where me.id = auth.uid() and me.status = 'Approved' and me.role = 'Super Admin');
revoke all on wlf_private.ri_projects_visible from public, anon, authenticated;

-- ---------------------------------------------------------------- 2. every screen that lists or counts projects reads the visible ones
do $patch$
declare
  f record; def text; fixed text;
begin
  for f in
    select * from (values
      ('wlf_private.management_dashboard(jsonb)'::text, 'public\.wlf_ri_projects'::text),
      ('wlf_private.ri_dashboard()', 'public\.wlf_ri_projects'),
      ('wlf_private.workspace_activity(boolean,timestamp with time zone,timestamp with time zone)', 'public\.wlf_ri_projects'),
      ('wlf_private.workspace_insights(text,jsonb)', 'public\.wlf_ri_projects'),
      ('wlf_private.ri_projects(text,jsonb)', 'public\.wlf_ri_projects r\s+join public\.wlf_profiles profile')
    ) as t(fn, pattern)
  loop
    def := pg_get_functiondef(to_regprocedure(f.fn));
    if def like '%ri_projects_visible%' then continue; end if;   -- already patched
    if f.fn like 'wlf_private.ri_projects(%' then
      fixed := regexp_replace(def, f.pattern, 'wlf_private.ri_projects_visible r join public.wlf_profiles profile');
    else
      fixed := regexp_replace(def, f.pattern, 'wlf_private.ri_projects_visible', 'g');
    end if;
    if fixed = def then raise exception 'STOP: % was not recognised. Nothing was changed.', f.fn; end if;
    execute fixed;
  end loop;
end $patch$;

-- ---------------------------------------------------------------- 3. API wrapper: hide / show + build number
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v273(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v273;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb; p jsonb := coalesce(args->0,'{}'); me public.wlf_profiles; rec public.wlf_ri_projects;
begin
  if a='setRiProjectHidden' then
    if not wlf_private.approved() then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
    if not wlf_private.ri_enabled('ri:projects') then raise exception 'R&I Project Manager access required'; end if;
    select * into me from public.wlf_profiles where id=auth.uid();
    select * into rec from public.wlf_ri_projects where id=nullif(p->>'id','')::uuid and deleted_at is null for update;
    if rec.id is null then raise exception 'Project no longer available'; end if;
    if rec.owner<>me.id and me.role<>'Super Admin' then
      raise exception 'Only the person who created the project or the Super Admin can hide or show it';
    end if;
    -- the revision is not changed: a person who is editing the project is not interrupted
    update public.wlf_ri_projects set hidden=coalesce((p->>'hidden')::boolean,false) where id=rec.id returning * into rec;
    return to_jsonb(rec)-'last_operation'-'last_payload_hash';
  end if;
  result := wlf_private.rpc_before_v273(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.7.3');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.rpc_before_v273(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v273(text,jsonb)') is not null
   and to_regclass('wlf_private.ri_projects_visible') is not null as v273_ready;


-- ==================== UPDATE_V274.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.7.4
--   * Hardware Catalogue page: Super Admin only. The old "Hardware Catalogue edit" permission is removed from everyone.
--   * Hardware Catalogue change log: who added, edited or deleted a catalogue row. The Super Admin chooses who may see it.
--   * Component change log moves to Components Data; the Super Admin chooses who may see it (no Usage Dashboard needed).
--   * Announcement: the Super Admin chooses who may create, edit and delete announcements.
-- Needs UPDATE_V273.sql (v2.7.3). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v273(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V273.sql (v2.7.3) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- 1. the list of permissions the Super Admin can give
do $c$ begin
  if to_regprocedure('wlf_private.catalog_before_v274()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v274;
  end if;
end $c$;
create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce((select jsonb_agg(case when x->>'key'='components:log'
        then x||'{"label":"Component change log (who added, edited or deleted components)","group":"Components Data"}'::jsonb else x end order by o)
      from jsonb_array_elements(wlf_private.catalog_before_v274()) with ordinality t(x,o)
      where x->>'key' <> 'catalogue:edit'),'[]'::jsonb)
  || jsonb_build_array(
    jsonb_build_object('key','catalogue:log','label','Hardware Catalogue change log (who added, edited or deleted catalogue rows)','group','Hardware Catalogue'),
    jsonb_build_object('key','announcements:manage','label','Announcement (create, edit and delete announcements)','group','Announcement'))
$$;
revoke all on function wlf_private.catalog_before_v274() from public, anon, authenticated;

-- ---------------------------------------------------------------- 2. nobody but the Super Admin edits the catalogue
update public.wlf_profiles set permissions = array_remove(permissions,'catalogue:edit') where 'catalogue:edit' = any(permissions);

-- ---------------------------------------------------------------- 3. Component change log: its own permission
create or replace function wlf_private.component_log_allowed_v256(u public.wlf_profiles) returns boolean
language sql stable set search_path='' as $$
  select u.status='Approved' and (u.role='Super Admin' or 'components:log'=any(u.permissions))
$$;

-- ---------------------------------------------------------------- 4. Announcement: Super Admin or a person the Super Admin chose
do $patch$
declare def text; fixed text; repl text;
begin
  def := pg_get_functiondef(to_regprocedure('wlf_private.announcement_api(text,jsonb,public.wlf_profiles)'));
  if def like '%announcements:manage%' then return; end if;   -- already patched
  repl := 'if not (u.status=''Approved'' and (u.role=''Super Admin'' or ''announcements:manage''=any(u.permissions))) then raise exception ''Permission denied: Announcement access required''; end if;\1if a=''getAnnouncementAdmin''';
  fixed := regexp_replace(def, 'if u\.role is distinct from ''Super Admin'' then raise exception ''Permission denied: Super Admin only''; end if;(\s*)if a=''getAnnouncementAdmin''', repl);
  if fixed = def then raise exception 'STOP: the announcement function was not recognised. Nothing was changed.'; end if;
  execute fixed;
end $patch$;

-- ---------------------------------------------------------------- 5. Hardware Catalogue change log
create table if not exists wlf_private.hw_catalogue_log(
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid,
  actor_name text not null default '',
  action text not null check (action in ('Added','Edited','Deleted','Restored')),
  row_id uuid,
  label text not null default '',
  changes jsonb not null default '[]'::jsonb
);
create index if not exists hw_catalogue_log_at on wlf_private.hw_catalogue_log(at desc);
alter table wlf_private.hw_catalogue_log enable row level security;
revoke all on wlf_private.hw_catalogue_log from public, anon, authenticated;

create or replace function wlf_private.hw_catalogue_log_trigger() returns trigger
language plpgsql security definer set search_path='' as $$
declare
  o jsonb := case when tg_op in ('UPDATE','DELETE') then to_jsonb(old) else '{}'::jsonb end;
  v jsonb := case when tg_op in ('INSERT','UPDATE') then to_jsonb(new) else '{}'::jsonb end;
  cur jsonb := case when tg_op='DELETE' then o else v end;
  who uuid := auth.uid();
  act text;
  ch jsonb;
begin
  if tg_op='INSERT' then act := 'Added';
  elsif tg_op='DELETE' then act := 'Deleted';
  elsif old.deleted_at is null and new.deleted_at is not null then act := 'Deleted';
  elsif old.deleted_at is not null and new.deleted_at is null then act := 'Restored';
  else act := 'Edited'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('field',f.label,'old',coalesce(o->>f.k,''),'new',coalesce(v->>f.k,'')) order by f.ord),'[]'::jsonb) into ch
    from (values ('system','Control system',1),('model','Model',2),('grp','Group',3),('hardware','Hardware',4),('spec','Spec',5),
                 ('item_code','Item code',6),('item_name','Item name',7),('brand','Brand',8),('supplier','Supplier',9),('value','Price',10)) as f(k,label,ord)
   where case when act in ('Added','Deleted','Restored') then coalesce(cur->>f.k,'')<>'' else coalesce(o->>f.k,'') is distinct from coalesce(v->>f.k,'') end;
  if act='Edited' and jsonb_array_length(ch)=0 then return null; end if;   -- only the order or the revision changed
  insert into wlf_private.hw_catalogue_log(actor,actor_name,action,row_id,label,changes)
  values(who,
    coalesce((select coalesce(nullif(p.name,''),p.email) from public.wlf_profiles p where p.id=who),
             case when who is null then 'Database (SQL Editor)' else '' end),
    act, case when tg_op='DELETE' then old.id else new.id end,
    left(concat_ws(' · ',nullif(cur->>'system',''),nullif(cur->>'model',''),coalesce(nullif(cur->>'item_name',''),nullif(cur->>'hardware',''))),300),
    ch);
  return null;
end
$$;
revoke all on function wlf_private.hw_catalogue_log_trigger() from public, anon, authenticated;
drop trigger if exists wlf_hw_catalogue_log on wlf_private.hw_catalogue;
create trigger wlf_hw_catalogue_log after insert or update or delete on wlf_private.hw_catalogue
  for each row execute function wlf_private.hw_catalogue_log_trigger();

create or replace function wlf_private.hw_log_api(p jsonb, u public.wlf_profiles) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare pr record; q text := lower(btrim(coalesce(p->>'q','')));
begin
  if not (u.status='Approved' and (u.role='Super Admin' or 'catalogue:log'=any(u.permissions))) then
    raise exception 'Permission denied: Hardware Catalogue change log access required';
  end if;
  if coalesce(p->>'from','')='' then p := p || jsonb_build_object('from',((now() at time zone 'Asia/Dhaka')::date-29)::text); end if;
  select * into pr from wlf_private.period(p);
  return jsonb_build_object('from',pr.d_from,'to',pr.d_to,
    'total',(select count(*) from wlf_private.hw_catalogue_log l where l.at>=pr.t_from and l.at<pr.t_to
      and (q='' or lower(l.actor_name||' '||l.action||' '||l.label||' '||l.changes::text) like '%'||q||'%')),
    'rows',coalesce((select jsonb_agg(jsonb_build_object('id',l.id,'at',l.at,'who',l.actor_name,'action',l.action,
        'rowId',l.row_id,'label',l.label,'changes',l.changes) order by l.at desc,l.id desc)
      from (select * from wlf_private.hw_catalogue_log l where l.at>=pr.t_from and l.at<pr.t_to
        and (q='' or lower(l.actor_name||' '||l.action||' '||l.label||' '||l.changes::text) like '%'||q||'%')
        order by l.at desc,l.id desc limit 1000) l),'[]'::jsonb));
end
$$;
revoke all on function wlf_private.hw_log_api(jsonb,public.wlf_profiles) from public, anon, authenticated;

-- ---------------------------------------------------------------- 6. API wrapper: the new action + build number
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v274(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v274;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb; p jsonb := coalesce(args->0,'{}'); me public.wlf_profiles;
begin
  if a='getCatalogueLog' then
    me := wlf_private.me();
    if me.id is null or me.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
    return wlf_private.hw_log_api(p,me);
  end if;
  result := wlf_private.rpc_before_v274(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.7.4');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.rpc_before_v274(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v274(text,jsonb)') is not null
   and to_regclass('wlf_private.hw_catalogue_log') is not null
   and not exists(select 1 from public.wlf_profiles where 'catalogue:edit'=any(permissions)) as v274_ready;


-- ==================== UPDATE_V275.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.7.5
--   * New permission "Traffic Calculation" (Calculations). Everyone who can use Travel Time gets it now;
--     the Super Admin can take it away or give it to others in User Management.
-- Needs UPDATE_V274.sql (v2.7.4). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v274(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V274.sql (v2.7.4) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- the list of permissions the Super Admin can give
do $c$ begin
  if to_regprocedure('wlf_private.catalog_before_v275()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v275;
  end if;
end $c$;
create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce((select jsonb_agg(x order by o) from jsonb_array_elements(wlf_private.catalog_before_v275()) with ordinality t(x,o)
      where x->>'key' <> 'calc:traffic'),'[]'::jsonb)
  || jsonb_build_array(jsonb_build_object('key','calc:traffic','label','Traffic Calculation','group','Calculations'))
$$;
revoke all on function wlf_private.catalog_before_v275() from public, anon, authenticated;

-- people who may use Travel Time may use Traffic Calculation (the Super Admin can change this)
update public.wlf_profiles set permissions = array_append(permissions,'calc:traffic')
 where 'calc:travel' = any(permissions) and not ('calc:traffic' = any(permissions));

-- ---------------------------------------------------------------- API wrapper: build number
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v275(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v275;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  result := wlf_private.rpc_before_v275(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.7.5');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.rpc_before_v275(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v275(text,jsonb)') is not null
   and wlf_private.catalog() @> '[{"key":"calc:traffic"}]'::jsonb as v275_ready;


-- ==================== UPDATE_V276.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.7.6
--   * Faster support counts, lists and dashboard (same results); version number.
-- Needs UPDATE_V275.sql (v2.7.5). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v275(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V275.sql (v2.7.5) first. Nothing was changed.';
  end if;
end $pre$;



-- ---------------------------------------------------------------- speed: support lists and counts
-- The same rules as wlf_private.visible(category, created_by), but the signed-in person is read once
-- per query instead of three times per request row. Results are unchanged; with many requests the
-- 60-second badge refresh, the team lists and the dashboard become much faster.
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
      coalesce(sum(g.n) filter(where g.status<>'Solved'),0) open,
      coalesce(jsonb_object_agg(g.status,g.n) filter(where g.status is not null),'{}') statuses
    from wlf_private.support_teams() c left join grouped g on c.id=g.category group by c.id
  ), own as (
    select category,count(*) n from public.wlf_requests
    where created_by=auth.uid() and deleted_at is null and status<>'Solved'
    group by category
  )
  select jsonb_build_object('pending',jsonb_object_agg(id,pending),'open',jsonb_object_agg(id,open),
    'statuses',jsonb_object_agg(id,statuses),'version',clock_timestamp(),'user',wlf_private.safe_user(wlf_private.me()),
    'mine',coalesce((select sum(n) from own),0)::int,
    'mineByTeam',coalesce((select jsonb_object_agg(category,n) from own),'{}'::jsonb))
  from counts
$$;

create or replace function wlf_private.filtered(f jsonb) returns setof public.wlf_requests language sql stable security definer set search_path='' as $$
 select r.* from public.wlf_requests r
 cross join (select p.id,p.role,p.status,p.permissions from public.wlf_profiles p where p.id=auth.uid()) me
 where r.deleted_at is null and me.status='Approved'
 and (me.role='Super Admin' or ('support:'||r.category||':request')=any(me.permissions))
 and (me.role<>'User' or r.created_by=me.id)
 and(coalesce(f->>'category','')='' or r.category=f->>'category')
 and(coalesce(f->>'status','')='' or r.status=f->>'status')
 and(coalesce(f->>'assignee','')='' or r.assigned_to=(select id from public.wlf_profiles where email=f->>'assignee'))
 and(coalesce(f->>'engineer','')='' or case when f->>'dateBasis'='solved' or f->>'status'='Solved' then r.solved_by=(select id from public.wlf_profiles where email=f->>'engineer') else exists(select 1 from public.wlf_history h join public.wlf_profiles p on p.id=h.actor where h.request_id=r.id and p.email=f->>'engineer' and h.action in ('receive','solve','forward','notSolved','pending')) end)
 and(coalesce(f->>'from','')='' or (case when f->>'dateBasis'='solved' then r.solved_at else r.created_at end at time zone 'Asia/Dhaka')::date >= (f->>'from')::date)
 and(coalesce(f->>'to','')='' or (case when f->>'dateBasis'='solved' then r.solved_at else r.created_at end at time zone 'Asia/Dhaka')::date <= (f->>'to')::date)
 and(coalesce(f->>'query','')='' or position(lower(left(f->>'query',200)) in lower(r.search_text||' '||r.reference||' '||r.id||' '||r.solution))>0)
 and(coalesce(f->>'controller','')='' or exists(select 1 from wlf_private.field_choices(r.form_schema,r.values,'controller') x where lower(x)=lower(btrim(f->>'controller'))))
 and(coalesce(f->>'sub','')='' or exists(select 1 from wlf_private.field_choices(r.form_schema,r.values,'sub') x where lower(x)=lower(btrim(f->>'sub'))))
 order by r.updated_at desc,r.id$$;

create or replace function wlf_private.support_facets(team text)
returns jsonb language sql stable security definer set search_path='' as $$
  with me as (
    select p.id,p.role,p.status,p.permissions from public.wlf_profiles p where p.id=auth.uid()
  ), saved as (
    select kind,choice from public.wlf_requests r
    cross join me
    cross join unnest(array['controller','sub']) kind
    cross join lateral wlf_private.field_choices(r.form_schema,r.values,kind) choice
    where r.category=team and r.deleted_at is null and me.status='Approved'
      and (me.role='Super Admin' or ('support:'||r.category||':request')=any(me.permissions))
      and (me.role<>'User' or r.created_by=me.id)
  ), configured as (
    select wlf_private.field_role(field) kind, choice
    from public.wlf_forms f cross join lateral jsonb_array_elements(f.schema->'fields') field
    cross join lateral jsonb_array_elements_text(coalesce(field->'options','[]')) choice
    where f.category=team and wlf_private.team(team) and wlf_private.field_role(field) in ('controller','sub')
  ), all_choices as (select * from saved union select * from configured)
  select jsonb_build_object(
    'controller',coalesce(jsonb_agg(choice order by choice) filter(where kind='controller'),'[]'),
    'sub',coalesce(jsonb_agg(choice order by choice) filter(where kind='sub'),'[]'))
  from all_choices
$$;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v276(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v276;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  result := wlf_private.rpc_before_v276(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.7.6');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.rpc_before_v276(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v276(text,jsonb)') is not null as v276_ready;


-- ==================== UPDATE_V277.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.7.7
--   * Damage Demand typed by hand ("Not in the catalogue"): the supplier is chosen or typed, and kept.
--   * Supplier claim form: Supplier name is filled from the demand's supplier.
-- Needs UPDATE_V276.sql (v2.7.6). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v276(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V276.sql (v2.7.6) first. Nothing was changed.';
  end if;
end $pre$;

-- a hand-typed demand must carry a supplier name
create or replace function wlf_private.hw_demand_prepare(p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c wlf_private.hw_catalogue; spec text;
begin
  if nullif(p->>'catalogId','') is null then
    if coalesce(p->>'manual','')<>'true' then
      raise exception 'Select the component from the Hardware Catalogue, or choose "Not in the catalogue" and type it.';
    end if;
    if nullif(btrim(coalesce(p->>'supplierName','')),'') is null then raise exception 'Select or type the supplier name.'; end if;
    return (p - 'catalogId') || jsonb_build_object('supplierName',left(btrim(p->>'supplierName'),120));
  end if;
  select * into c from wlf_private.hw_catalogue where id=(p->>'catalogId')::uuid and deleted_at is null;
  if not found then raise exception 'This component is no longer in the catalogue. Reopen the form.'; end if;
  if coalesce(nullif(c.item_name,''),nullif(c.hardware,'')) is null then raise exception 'This catalogue row is empty.'; end if;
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
      update wlf_private.damage_demands d set supplier=p->>'supplierName' where d.request_id=(p->>'id')::uuid;
    end if;
    return;
  end if;
  update wlf_private.damage_demands d set component_model=c.model,supplier=c.supplier,brand=c.brand,catalog_id=c.id
    from wlf_private.hw_catalogue c
    where c.id=(p->>'catalogId')::uuid and d.request_id=(p->>'id')::uuid;
end
$$;

-- the demand's own supplier is shown to the app (the claim form uses it)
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

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v277(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v277;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  result := wlf_private.rpc_before_v277(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.7.7');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.rpc_before_v277(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
revoke all on function wlf_private.hw_demand_prepare(jsonb), wlf_private.hw_demand_after(jsonb) from public, anon, authenticated;

notify pgrst, 'reload schema';

commit;

select to_regprocedure('wlf_private.rpc_before_v277(text,jsonb)') is not null as v277_ready;


-- ==================== UPDATE_V278.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.7.8 (database only: no app or Edge Function change)
--   * Admin Panel "QMS insights" stays fast with thousands of lifts (it re-read the whole list for every model).
--   * Heavy dashboards no longer pay for PostgreSQL's JIT compiler (it added 1 to 2 seconds per call on a big database).
-- Needs UPDATE_V277.sql. Safe to run more than once. Results are unchanged.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v277(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V277.sql (v2.7.7) first. Nothing was changed.';
  end if;
end $pre$;

create or replace function wlf_private.admin_insights(p jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare pr record; all_lifts boolean;
begin
  if not wlf_private.ri_enabled('workspace:dashboard') then raise exception 'Admin Panel access required'; end if;
  select * into pr from wlf_private.period(p);
  all_lifts := coalesce(p->>'qmsScope','')='all';
  return jsonb_build_object('from',pr.d_from,'to',pr.d_to,'qmsScope',case when all_lifts then 'all' else 'period' end,
    'qms',(
      with lifts as (
        select l.id, btrim(l.lift_id) lift_id, btrim(l.project) project, coalesce(nullif(btrim(l.system),''),'Not set') sys,
               coalesce(nullif(btrim(l.controller_model),''),'') controller, l.created_at, l.parts, l.selection
          from wlf_private.qms_lifts l
         where l.deleted_at is null and (all_lifts or (l.created_at>=pr.t_from and l.created_at<pr.t_to))),
      used as (
        -- one row per lift, category and model (an AVR model has many rows of its own: counted once)
        select distinct x.lift, x.lift_id, x.project, x.sys, x.at, x.category, x.model, x.code, x.brand from (
          select l.id lift, l.lift_id, l.project, l.sys, l.created_at at, 'Controller' category, l.controller model, '' code, l.sys brand
            from lifts l where l.controller<>''
          union all
          select l.id, l.lift_id, l.project, l.sys, l.created_at, 'Motor',
                 coalesce((select it->>'value' from jsonb_array_elements(coalesce(s.sel->'categories'->0->'items','[]'::jsonb)) it where it->>'label' ~* '^\s*motor model\s*$' limit 1),
                          (select it->>'value' from jsonb_array_elements(coalesce(s.sel->'categories'->0->'items','[]'::jsonb)) it where it->>'label' ~* 'model' limit 1),''),
                 '',
                 coalesce((select it->>'value' from jsonb_array_elements(coalesce(s.sel->'categories'->0->'items','[]'::jsonb)) it where it->>'label' ~* 'brand' limit 1),'')
            from lifts l cross join lateral (select wlf_private.qms_sel_open(l.selection) sel) s
           where jsonb_typeof(s.sel)='object'
          union all
          select l.id, l.lift_id, l.project, l.sys, l.created_at,
                 case when e->>'section'='avr' then 'AVR'
                      else coalesce(nullif(btrim(e->>'grp'),''), nullif(btrim(e->>'hardware'),''), initcap(coalesce(e->>'section','Other'))) end,
                 case when e->>'section'='avr' then coalesce(nullif(btrim(e->>'model'),''),'AVR')
                      else concat_ws(' · ', nullif(btrim(e->>'hardware'),''), nullif(btrim(e->>'spec'),''), nullif(btrim(e->>'name'),'')) end,
                 case when e->>'section'='avr' then '' else coalesce(e->>'code','') end,
                 case when e->>'section'='avr' then '' else coalesce(e->>'brand','') end
            from lifts l cross join lateral jsonb_array_elements(wlf_private.qms_parts_open(l.parts)) e
        ) x where coalesce(x.model,'')<>''),
      models as (
        -- v2.7.8: the 300 newest sites per model come from one ranked pass (before, every model re-read the whole list)
        select u.category, u.model, max(u.code) code, max(u.brand) brand,
               count(distinct u.lift) lifts, count(distinct lower(u.project)) projects,
               jsonb_agg(jsonb_build_object('liftId',u.lift_id,'project',u.project,'system',u.sys,'at',u.at) order by u.at desc, u.lift_id) filter (where u.rn<=300) sites
          from (select x.*, row_number() over (partition by x.category, x.model order by x.at desc, x.lift_id) rn from used x) u
         group by u.category, u.model)
      select jsonb_build_object(
        'lifts',(select count(*) from lifts),
        'projects',(select count(distinct lower(project)) from lifts),
        'allLifts',(select count(*) from wlf_private.qms_lifts where deleted_at is null),
        'systems',coalesce((select jsonb_agg(jsonb_build_object('system',s.sys,'projects',s.projects,'lifts',s.lifts,'controllers',s.controllers) order by s.lifts desc, s.sys)
          from (select l.sys, count(distinct lower(l.project)) projects, count(*) lifts,
                       (select jsonb_agg(jsonb_build_object('model',c.controller,'lifts',c.n) order by c.n desc, c.controller)
                          from (select controller, count(*) n from lifts z where z.sys=l.sys and z.controller<>'' group by controller) c) controllers
                  from lifts l group by l.sys) s),'[]'::jsonb),
        'categories',coalesce((select jsonb_agg(jsonb_build_object('category',c.category,'lifts',c.lifts,'projects',c.projects,'models',c.models) order by c.ord, c.category)
          from (select m.category,
                       (select count(distinct v.lift) from used v where v.category=m.category) lifts,
                       (select count(distinct lower(v.project)) from used v where v.category=m.category) projects,
                       case m.category when 'Controller' then 0 when 'Motor' then 1 when 'AVR' then 2 else 3 end ord,
                       jsonb_agg(jsonb_build_object('model',m.model,'code',m.code,'brand',m.brand,'lifts',m.lifts,'projects',m.projects,'sites',m.sites) order by m.lifts desc, m.model) models
                  from models m group by m.category) c),'[]'::jsonb))),
    'claims',(
      with c as (
        select d.demand_no, coalesce(nullif(btrim(d.claim_supplier),''), nullif(btrim(d.supplier),''), 'Not named') supplier,
               concat_ws(' · ', nullif(btrim(d.item_name),''), nullif(btrim(coalesce(d.component_model,'')),''), nullif(btrim(d.item_spec),'')) item,
               coalesce(d.quantity,0) qty, d.sc_received_at is not null received
          from wlf_private.damage_demands d
         where d.confirm_at is not null and d.confirm_at>=pr.t_from and d.confirm_at<pr.t_to)
      select jsonb_build_object(
        'claims',(select count(*) from c),
        'pending',(select count(*) from c where not received),
        'received',(select count(*) from c where received),
        'units',(select coalesce(sum(qty),0) from c),
        'waiting',(select count(*) from wlf_private.damage_demands d where d.claim_at is not null and d.confirm_at is null and d.claim_at>=pr.t_from and d.claim_at<pr.t_to),
        'pendingNow',(select count(*) from wlf_private.damage_demands d where d.confirm_at is not null and d.sc_received_at is null),
        'suppliers',coalesce((select jsonb_agg(jsonb_build_object('supplier',s.supplier,'claims',s.n,'pending',s.p,'received',s.r,'units',s.u,'topItem',s.top_item,'topUnits',s.top_units) order by s.n desc, s.u desc, s.supplier)
          from (select x.supplier, count(*) n, count(*) filter (where not x.received) p, count(*) filter (where x.received) r, coalesce(sum(x.qty),0) u,
                       (select t.item from c t where t.supplier=x.supplier group by t.item order by sum(t.qty) desc, count(*) desc, t.item limit 1) top_item,
                       (select sum(t.qty) from c t where t.supplier=x.supplier group by t.item order by sum(t.qty) desc, count(*) desc, t.item limit 1) top_units
                  from c x group by x.supplier) s),'[]'::jsonb),
        'components',coalesce((select jsonb_agg(jsonb_build_object('item',k.item,'supplier',k.supplier,'claims',k.n,'units',k.u,'pending',k.p) order by k.u desc, k.n desc, k.item)
          from (select x.item, x.supplier, count(*) n, coalesce(sum(x.qty),0) u, count(*) filter (where not x.received) p
                  from c x group by x.item, x.supplier order by u desc, n desc, x.item limit 20) k),'[]'::jsonb))));
end
$$;
revoke all on function wlf_private.admin_insights(jsonb) from public, anon, authenticated;

-- JIT off for the app's entry points (it only helps very long analytic queries, not these)
alter function wlf_private.rpc(text,jsonb) set jit = 'off';
alter function public.wlf_rpc(text,jsonb) set jit = 'off';
alter function public.wlf_report_admin(text,uuid,jsonb) set jit = 'off';
alter function public.wlf_excel_admin(text,uuid,jsonb) set jit = 'off';
alter function public.wlf_backup_admin(text,uuid,jsonb) set jit = 'off';
alter function public.wlf_full_admin(text,uuid,jsonb) set jit = 'off';
alter function public.wlf_usage_admin(text,uuid,jsonb) set jit = 'off';

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.admin_insights(jsonb)') is not null
   and exists(select 1 from pg_proc p where p.oid='public.wlf_rpc(text,jsonb)'::regprocedure and 'jit=off'=any(p.proconfig)) as v278_ready;


-- ==================== UPDATE_V280.sql ====================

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


-- ==================== UPDATE_V281.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.8.1
--   * Technical Support: new sub-category lists that follow the Control System Brand (COP / LOP / Transom display, UPS, ARD, Encoder);
--     new "LOP display issue" and "Transom display issue"; the four old controller-specific LOP / transom categories are removed
--     from the forms (earlier requests keep what they recorded). Categories with a sub-category list come first.
--   * QMS: automatic unique serial number (production date YYMMDD + running number from 2036), new field "Control panel created by".
-- Needs UPDATE_V280.sql (v2.8.0). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v280(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V280.sql (v2.8.0) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- 1. sub-category lists keyed "Category||Control System Brand"
do $r$ begin
  if to_regprocedure('wlf_private.form_values_before_v281(jsonb,jsonb,text,date,jsonb)') is null then
    alter function wlf_private.form_values(jsonb,jsonb,text,date,jsonb) rename to form_values_before_v281;
  end if;
  if to_regprocedure('wlf_private.form_fields_before_v281(jsonb)') is null then
    alter function wlf_private.form_fields(jsonb) rename to form_fields_before_v281;
  end if;
end $r$;

-- the brand-wise list for the chosen brand is used as the category's list
create or replace function wlf_private.form_resolve_v281(form jsonb, vals jsonb) returns jsonb
language sql immutable set search_path='' as $$
  select case when jsonb_typeof(form->'fields')<>'array' then form else
    jsonb_set(form,'{fields}',(select coalesce(jsonb_agg(
      case when f ? 'dependsOn' and jsonb_typeof(f->'optionMap')='object'
             and exists(select 1 from jsonb_object_keys(f->'optionMap') k where position('||' in k)>0)
        then jsonb_set(f,'{optionMap}',
          coalesce((select jsonb_object_agg(k,v) from jsonb_each(f->'optionMap') e(k,v) where position('||' in k)=0),'{}'::jsonb)
          ||coalesce((select jsonb_object_agg(split_part(k,'||',1),v) from jsonb_each(f->'optionMap') e(k,v)
                      where position('||' in k)>0 and split_part(k,'||',2)=btrim(coalesce(vals->>'controller',''))),'{}'::jsonb))
        else f end order by o),'[]'::jsonb)
      from jsonb_array_elements(form->'fields') with ordinality t(f,o))) end
$$;

create or replace function wlf_private.form_values(form jsonb, vals jsonb, identity_name text, submitted_on date, previous jsonb default '{}'::jsonb)
returns jsonb language sql immutable set search_path='' as $$
  select wlf_private.form_values_before_v281(wlf_private.form_resolve_v281(form,vals),vals,identity_name,submitted_on,previous)
$$;

-- the Super Admin's form editor: brand-wise lists are checked here and kept
create or replace function wlf_private.form_fields(fields jsonb) returns jsonb
language plpgsql stable set search_path='' as $$
declare plain jsonb; result jsonb; f jsonb; k text; lst jsonb; extra jsonb; parent jsonb; brands jsonb; out jsonb='[]';
begin
  if jsonb_typeof(fields)<>'array' then return wlf_private.form_fields_before_v281(fields); end if;
  select coalesce(jsonb_agg(case when x ? 'optionMap' and jsonb_typeof(x->'optionMap')='object'
      then jsonb_set(x,'{optionMap}',coalesce((select jsonb_object_agg(k2,v) from jsonb_each(x->'optionMap') e(k2,v) where position('||' in k2)=0),'{}'::jsonb))
      else x end order by o),'[]') into plain
    from jsonb_array_elements(fields) with ordinality t(x,o);
  result := wlf_private.form_fields_before_v281(plain);
  select coalesce(e->'options','[]') into brands from jsonb_array_elements(result) e where e->>'id'='controller';
  for f in select value from jsonb_array_elements(result) loop
    extra := '{}';
    if f ? 'dependsOn' then
      select x->'optionMap' into lst from jsonb_array_elements(fields) x where x->>'id'=f->>'id' limit 1;
      select e into parent from jsonb_array_elements(result) e where e->>'id'=f->>'dependsOn';
      if jsonb_typeof(lst)='object' then
        for k in select key from jsonb_each(lst) where position('||' in key)>0 loop
          if not (parent->'options' @> jsonb_build_array(split_part(k,'||',1))) or not (coalesce(brands,'[]') @> jsonb_build_array(split_part(k,'||',2))) then
            raise exception 'Sub-category list "%" does not match a % option and a Control System Brand.', replace(k,'||',' / '), parent->>'label';
          end if;
          if jsonb_typeof(lst->k)<>'array' or jsonb_array_length(lst->k)>400
             or exists(select 1 from jsonb_array_elements(lst->k) c where jsonb_typeof(c)<>'string' or length(btrim(c#>>'{}')) not between 1 and 300) then
            raise exception 'Check the sub-category list for "%".', replace(k,'||',' / ');
          end if;
          if jsonb_array_length(lst->k)>0 then
            extra := extra||jsonb_build_object(k,(select jsonb_agg(x order by mo) from (select btrim(c) x,min(o) mo from jsonb_array_elements_text(lst->k) with ordinality t(c,o) group by btrim(c)) q));
          end if;
        end loop;
      end if;
      if extra<>'{}' then f := jsonb_set(f,'{optionMap}',coalesce(f->'optionMap','{}')||extra); end if;
    end if;
    out := out||jsonb_build_array(f);
  end loop;
  return out;
end
$$;

-- the saved support forms: new lists, new categories, new order
do $forms$
declare
  frm record; flds jsonb; pc jsonb; ps jsonb; opts text[]; heads text[]; mid text[] := array['COP display issue','LOP display issue','Transom display issue','UPS related problem','ARD related problem','Encoder problem'];
  gone text[] := array['MOT compatible LOP issue','NICE3000+ compatible LOP issue','MOT compatible transom display issue','NICE3000+ compatible transom display issue'];
  lists jsonb := $json${"COP display issue||MOT": ["7\" TFT PICTURE", "8\" TFT VIDEO", "RGB LCD", "RED DOT MATRIX"], "COP display issue||MOTCUBE": ["7\" TFT PICTURE", "8\" TFT VIDEO", "RGB LCD", "RED DOT MATRIX"], "COP display issue||NICE3000+": ["TFT PICTURE-T647S", "TFT VIDEO-M618S"], "LOP display issue||MOT": ["FM-RED DOT MATRIX", "WM-LOP-208", "LOP- J Model LCD", "LOP- J Model TFT"], "LOP display issue||MOTCUBE": ["FM-RED DOT MATRIX", "WM-LOP-208", "LOP- J Model LCD", "LOP- J Model TFT"], "LOP display issue||NICE3000+": ["WLOP - D634S FLAT", "WLOP - D634S CURVE", "WLOP - LCD", "WLOP - TFT"], "Transom display issue||MOT": ["7\" LCD BLACK", "7\" LCD BLUE", "RGB"], "Transom display issue||MOTCUBE": ["7\" LCD BLACK", "7\" LCD BLUE", "RGB"], "Transom display issue||NICE3000+": ["6.4\" LED Black", "6.4\" LCD BLUE", "6.4\" LCD BLACK"], "UPS related problem||MOT": ["Adalift-1500 VA", "Servosan-1500 VA", "Servosan-3000 VA", "Arkel-1500 VA", "Ups- CN-1000 W", "Ups- CN-2000 W"], "UPS related problem||MOTCUBE": ["Adalift-1500 VA", "Servosan-1500 VA", "Servosan-3000 VA", "Arkel-1500 VA", "Ups- CN-1000 W", "Ups- CN-2000 W"], "ARD related problem||NICE3000+": ["ARD-32 A", "ARD-50 A", "ARD-80 A"], "Encoder problem||MOT": ["ECN-1313", "ERN-1387"], "Encoder problem||MOTCUBE": ["ECN-1313", "ERN-1387"], "Encoder problem||NICE3000+": ["ECN-1313", "ERN-1387"]}$json$::jsonb; neworder text[]; map jsonb;
begin
  for frm in select category, schema from public.wlf_forms
      where exists(select 1 from jsonb_array_elements(schema->'fields') f where f->>'id'='problem_category')
        and exists(select 1 from jsonb_array_elements(schema->'fields') f where f->>'id'='problem_sub' and f->>'dependsOn'='problem_category')
        and exists(select 1 from jsonb_array_elements(schema->'fields') f where f->>'id'='controller') loop
    flds := frm.schema->'fields';
    select f into pc from jsonb_array_elements(flds) f where f->>'id'='problem_category';
    select f into ps from jsonb_array_elements(flds) f where f->>'id'='problem_sub';
    select array_agg(x order by o) into opts from jsonb_array_elements_text(pc->'options') with ordinality t(x,o);
    map := coalesce(ps->'optionMap','{}')||lists;
    -- categories that already had a plain list keep their place at the top (drive errors, AVR ...)
    select coalesce(array_agg(x order by o),'{}') into heads from unnest(opts) with ordinality t(x,o)
      where jsonb_typeof(map->x)='array' and jsonb_array_length(map->x)>0 and not (x = any(mid));
    neworder := heads || mid
      || coalesce((select array_agg(x order by o) from unnest(opts) with ordinality t(x,o) where not (x = any(heads)) and not (x = any(mid)) and not (x = any(gone))),'{}');
    map := (select coalesce(jsonb_object_agg(k,v),'{}') from jsonb_each(map) e(k,v) where not (split_part(k,'||',1) = any(gone)));
    flds := (select jsonb_agg(case
        when f->>'id'='problem_category' then jsonb_set(f,'{options}',to_jsonb(neworder))
        when f->>'id'='problem_sub' then jsonb_set(jsonb_set(f,'{optionMap}',map),'{help}',
          to_jsonb('Opens a list when the chosen Problem Category has sub-categories. For COP / LOP / Transom display, UPS, ARD and Encoder the list follows the Control System Brand.'::text))
        else f end order by o) from jsonb_array_elements(flds) with ordinality t(f,o));
    if flds is distinct from frm.schema->'fields' then
      update public.wlf_forms set schema=jsonb_set(schema,'{fields}',flds),revision=revision+1 where category=frm.category;
    end if;
  end loop;
end $forms$;

-- ---------------------------------------------------------------- 2. QMS serial number and "Control panel created by"
create sequence if not exists wlf_private.qms_serial_seq start with 2036 minvalue 1;
revoke all on sequence wlf_private.qms_serial_seq from public, anon, authenticated;
create table if not exists wlf_private.qms_lift_serial(
  lift_id uuid primary key,
  seq bigint not null unique,
  serial text not null unique,
  created_at timestamptz not null default now()
);
alter table wlf_private.qms_lift_serial enable row level security;
revoke all on wlf_private.qms_lift_serial from public, anon, authenticated;
alter table wlf_private.qms_lift_extra add column if not exists panel_by text not null default '';

create or replace function wlf_private.qms_serial_text(d date, n bigint) returns text
language sql immutable set search_path='' as $$
  select to_char(coalesce(d,current_date),'YYMMDD')||case when n<10000 then lpad(n::text,4,'0') else n::text end
$$;

-- one number per lift, given once and never changed
create or replace function wlf_private.qms_serial_give() returns trigger
language plpgsql security definer set search_path='' as $$
declare n bigint;
begin
  if not exists(select 1 from wlf_private.qms_lift_serial where lift_id=new.id) then
    n := nextval('wlf_private.qms_serial_seq');
    insert into wlf_private.qms_lift_serial(lift_id,seq,serial) values(new.id,n,wlf_private.qms_serial_text(new.delivery_date,n))
      on conflict (lift_id) do nothing;
  end if;
  return new;
end
$$;
drop trigger if exists wlf_qms_serial on wlf_private.qms_lifts;
create trigger wlf_qms_serial after insert on wlf_private.qms_lifts for each row execute function wlf_private.qms_serial_give();

-- lifts saved before v2.8.1 get their numbers in the order they were recorded
do $b$
declare r record; n bigint;
begin
  perform pg_advisory_xact_lock(hashtextextended('wlf-qms-serial',0));
  for r in select q.id,q.delivery_date from wlf_private.qms_lifts q
      where not exists(select 1 from wlf_private.qms_lift_serial s where s.lift_id=q.id) order by q.created_at,q.id loop
    n := nextval('wlf_private.qms_serial_seq');
    insert into wlf_private.qms_lift_serial(lift_id,seq,serial) values(r.id,n,wlf_private.qms_serial_text(r.delivery_date,n));
  end loop;
end $b$;

do $r$ begin
  if to_regprocedure('wlf_private.qms_lift_view_before_v281(wlf_private.qms_lifts,boolean)') is null then
    alter function wlf_private.qms_lift_view(wlf_private.qms_lifts,boolean) rename to qms_lift_view_before_v281;
  end if;
end $r$;
create or replace function wlf_private.qms_lift_view(r wlf_private.qms_lifts, detailed boolean) returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.qms_lift_view_before_v281(r,detailed)||jsonb_build_object(
    'qmsSerial',coalesce((select s.serial from wlf_private.qms_lift_serial s where s.lift_id=r.id),''),
    'panelBy',coalesce((select e.panel_by from wlf_private.qms_lift_extra e where e.lift_id=r.id),''))
$$;

-- ---------------------------------------------------------------- 3. API wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v281(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v281;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb; p jsonb := coalesce(args->0,'{}'::jsonb); who text;
begin
  if a='saveQmsLift' and p ? 'extra' and jsonb_typeof(p->'extra')='object' then
    who := left(btrim(coalesce(p->'extra'->>'panelBy','')),120);
    if who='' then raise exception 'Enter: Control panel created by.'; end if;
  end if;
  result := wlf_private.rpc_before_v281(a,args);
  if a='saveQmsLift' and who is not null and jsonb_typeof(result)='object' and result ? 'id' then
    update wlf_private.qms_lift_extra set panel_by=who where lift_id=(result->>'id')::uuid;
    result := result||jsonb_build_object('panelBy',who,
      'qmsSerial',coalesce((select s.serial from wlf_private.qms_lift_serial s where s.lift_id=(result->>'id')::uuid),''));
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.8.1');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v281(text,jsonb), wlf_private.qms_lift_view_before_v281(wlf_private.qms_lifts,boolean),
  wlf_private.form_values_before_v281(jsonb,jsonb,text,date,jsonb), wlf_private.form_fields_before_v281(jsonb),
  wlf_private.form_resolve_v281(jsonb,jsonb), wlf_private.qms_serial_text(date,bigint), wlf_private.qms_serial_give()
  from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';

commit;

select to_regprocedure('wlf_private.rpc_before_v281(text,jsonb)') is not null as v281_ready,
  (select count(*) from public.wlf_forms where schema::text like '%Transom display issue||NICE3000+%') as forms_with_new_lists,
  (select count(*) from wlf_private.qms_lift_serial) as qms_serials;


-- ==================== UPDATE_V282.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.8.2
--   * QMS serial number is tied to the Lift ID for good: a lift that is deleted and entered again with the same Lift ID gets the SAME serial.
--   * New "This is a test entry" tick in QMS Input: a test entry gets no serial number and uses up no number.
--   * One-time clean-up: Lift ID 312743 becomes serial ...2035 (production date + 2035), every other lift saved so far is marked as a test entry
--     (its serial is removed) and the next real lift gets ...2036.
-- Needs UPDATE_V281.sql (v2.8.1). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v281(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V281.sql (v2.8.1) first. Nothing was changed.';
  end if;
end $pre$;

alter table wlf_private.qms_lift_extra add column if not exists is_test boolean not null default false;

create table if not exists wlf_private.qms_serial_keys(
  lift_key text primary key,
  seq bigint not null unique,
  serial text not null unique,
  created_at timestamptz not null default now()
);
alter table wlf_private.qms_serial_keys enable row level security;
revoke all on wlf_private.qms_serial_keys from public, anon, authenticated;

-- the serial is no longer handed out the moment a row is inserted (the save call decides: test entries get none)
drop trigger if exists wlf_qms_serial on wlf_private.qms_lifts;

-- ---------------------------------------------------------------- one-time clean-up
do $m$
declare q wlf_private.qms_lifts;
begin
  perform pg_advisory_xact_lock(hashtextextended('wlf-qms-serial',0));
  if not exists(select 1 from wlf_private.qms_serial_keys) then
    if exists(select 1 from wlf_private.qms_lifts) then
      select * into q from wlf_private.qms_lifts where lower(btrim(lift_id))='312743' order by (deleted_at is null) desc, created_at limit 1;
      if not found then
        raise exception 'STOP: Lift ID 312743 was not found, so the serial numbers were not changed. Nothing was changed.';
      end if;
      insert into wlf_private.qms_lift_extra(lift_id,is_test)
        select x.id,true from wlf_private.qms_lifts x where x.id<>q.id
        on conflict (lift_id) do update set is_test=true;
      insert into wlf_private.qms_lift_extra(lift_id,is_test) values(q.id,false)
        on conflict (lift_id) do update set is_test=false;
      insert into wlf_private.qms_serial_keys(lift_key,seq,serial)
        values('312743',2035,to_char(coalesce(q.delivery_date,current_date),'YYMMDD')||'2035');
    end if;
    delete from wlf_private.qms_lift_serial;
    perform setval('wlf_private.qms_serial_seq',2035,true);
  end if;
end $m$;

-- ---------------------------------------------------------------- serial helpers
create or replace function wlf_private.qms_serial_of(lid text) returns text
language sql stable security definer set search_path='' as $$
  select coalesce((select s.serial from wlf_private.qms_serial_keys s where s.lift_key=lower(btrim(coalesce(lid,'')))),'')
$$;

create or replace function wlf_private.qms_serial_issue(p_id uuid) returns text
language plpgsql security definer set search_path='' as $$
declare q wlf_private.qms_lifts; k text; s text; n bigint;
begin
  select * into q from wlf_private.qms_lifts where id=p_id;
  if not found then return ''; end if;
  k := lower(btrim(q.lift_id));
  select serial into s from wlf_private.qms_serial_keys where lift_key=k;
  if s is not null then return s; end if;
  perform pg_advisory_xact_lock(hashtextextended('wlf-qms-serial',0));
  select serial into s from wlf_private.qms_serial_keys where lift_key=k;
  if s is not null then return s; end if;
  n := nextval('wlf_private.qms_serial_seq');
  s := wlf_private.qms_serial_text(q.delivery_date,n);
  insert into wlf_private.qms_serial_keys(lift_key,seq,serial) values(k,n,s);
  return s;
end
$$;

-- ---------------------------------------------------------------- lift view
do $r$ begin
  if to_regprocedure('wlf_private.qms_lift_view_before_v282(wlf_private.qms_lifts,boolean)') is null then
    alter function wlf_private.qms_lift_view(wlf_private.qms_lifts,boolean) rename to qms_lift_view_before_v282;
  end if;
end $r$;
create or replace function wlf_private.qms_lift_view(r wlf_private.qms_lifts, detailed boolean) returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.qms_lift_view_before_v282(r,detailed)||jsonb_build_object(
    'qmsSerial',wlf_private.qms_serial_of(r.lift_id),
    'isTest',coalesce((select e.is_test from wlf_private.qms_lift_extra e where e.lift_id=r.id),false))
$$;

-- ---------------------------------------------------------------- API wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v282(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v282;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb; p jsonb := coalesce(args->0,'{}'::jsonb); is_t boolean; oldk text; newk text; lid uuid; ser text;
begin
  if a='saveQmsLift' then
    if p ? 'extra' and jsonb_typeof(p->'extra')='object' then is_t := coalesce(p->'extra'->>'isTest','')='true'; end if;
    if coalesce(p->>'id','') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      select lower(btrim(lift_id)) into oldk from wlf_private.qms_lifts where id=(p->>'id')::uuid;
    end if;
    newk := lower(btrim(coalesce(p->>'liftId','')));
    if is_t is true and exists(select 1 from wlf_private.qms_serial_keys where lift_key in (newk,coalesce(oldk,newk))) then
      raise exception 'This Lift ID already has a QMS serial number, so it cannot be a test entry.';
    end if;
  end if;
  result := wlf_private.rpc_before_v282(a,args);
  if a='saveQmsLift' and jsonb_typeof(result)='object' and result ? 'id' then
    lid := (result->>'id')::uuid;
    if is_t is not null then
      insert into wlf_private.qms_lift_extra(lift_id,is_test) values(lid,is_t)
        on conflict (lift_id) do update set is_test=excluded.is_test;
    else
      is_t := coalesce((select e.is_test from wlf_private.qms_lift_extra e where e.lift_id=lid),false);
    end if;
    -- a renamed Lift ID keeps its serial
    if not is_t and oldk is not null and oldk<>newk
       and exists(select 1 from wlf_private.qms_serial_keys where lift_key=oldk)
       and not exists(select 1 from wlf_private.qms_serial_keys where lift_key=newk) then
      update wlf_private.qms_serial_keys set lift_key=newk where lift_key=oldk;
    end if;
    ser := case when is_t then '' else wlf_private.qms_serial_issue(lid) end;
    result := result||jsonb_build_object('qmsSerial',case when is_t then wlf_private.qms_serial_of(newk) else ser end,'isTest',is_t);
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.8.2');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v282(text,jsonb), wlf_private.qms_lift_view_before_v282(wlf_private.qms_lifts,boolean),
  wlf_private.qms_serial_of(text), wlf_private.qms_serial_issue(uuid) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';

commit;

select to_regprocedure('wlf_private.rpc_before_v282(text,jsonb)') is not null as v282_ready,
  (select serial from wlf_private.qms_serial_keys where lift_key='312743') as serial_312743,
  (select count(*) from wlf_private.qms_serial_keys) as serials_given,
  (select count(*) from wlf_private.qms_lift_extra where is_test) as test_entries;


-- ==================== UPDATE_V283.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.8.3
--   * QMS: new fields Brake voltage (mandatory: 110 V DC / 207 V DC / 104 V DC), First / Second time auto tune value (optional)
--   * QMS Change history keeps the OLD and the NEW value of every changed item, with who and when
-- Needs UPDATE_V282.sql (v2.8.2). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v282(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V282.sql (v2.8.2) first. Nothing was changed.';
  end if;
end $pre$;

alter table wlf_private.qms_lift_extra add column if not exists brake_voltage text;
alter table wlf_private.qms_lift_extra add column if not exists tune1 text;
alter table wlf_private.qms_lift_extra add column if not exists tune2 text;

-- ---------------------------------------------------------------- old -> new values for the Change history
create or replace function wlf_private.qms_txt(x jsonb) returns text
language sql immutable set search_path='' as $$
  select case when x is null or jsonb_typeof(x)='null' then ''
              when jsonb_typeof(x)='boolean' then case when (x#>>'{}')::boolean then 'Yes' else 'No' end
              when jsonb_typeof(x) in ('string','number') then btrim(x#>>'{}')
              else x::text end
$$;

create or replace function wlf_private.qms_diff_add(res jsonb, f text, o text, n text) returns jsonb
language sql immutable set search_path='' as $$
  select case when coalesce(o,'')=coalesce(n,'') or jsonb_array_length(res)>=80 then res
    else res||jsonb_build_array(jsonb_build_object('f',f,'o',left(coalesce(o,''),300),'n',left(coalesce(n,''),300))) end
$$;

create or replace function wlf_private.qms_part_label(p jsonb) returns text
language sql immutable set search_path='' as $$
  select btrim(coalesce(nullif(p->>'name',''),nullif(p->>'model',''),nullif(p->>'grp',''),'item')||case when coalesce(p->>'code','')<>'' then ' · '||(p->>'code') else '' end)
$$;

create or replace function wlf_private.qms_diff(o jsonb, n jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare res jsonb := '[]'::jsonb; k text; l text; ov text; nv text; hidden boolean;
begin
  for k,l in select * from (values ('liftId','Lift ID'),('project','Project name'),('address','Address'),('deliveryDate','Production date'),
      ('panelBy','Control panel created by'),('motorType','Motor type'),('liftType','Lift type'),('brakeVoltage','Brake voltage'),
      ('tune1','First time auto tune value'),('tune2','Second time auto tune value'),('system','Control system'),
      ('controllerModel','Controller model'),('specialNote','Special note'),('isTest','Test entry')) v(a,b) loop
    res := wlf_private.qms_diff_add(res,l,wlf_private.qms_txt(o->k),wlf_private.qms_txt(n->k));
  end loop;
  -- motor selection
  for k,l in select * from (values ('capacity','Lift capacity (kg)'),('speed','Lift speed (m/s)'),('usageType','Usage type'),('roping','Roping')) v(a,b) loop
    res := wlf_private.qms_diff_add(res,l,wlf_private.qms_txt(o#>array['selection','inputs',k]),wlf_private.qms_txt(n#>array['selection','inputs',k]));
  end loop;
  res := wlf_private.qms_diff_add(res,'Custom selection',wlf_private.qms_txt(o#>array['selection','custom']),wlf_private.qms_txt(n#>array['selection','custom']));
  select coalesce(max(i->>'value'),'') into ov from jsonb_array_elements(coalesce(o#>'{selection,categories,0,items}','[]')) i where i->>'label'='Motor Model';
  select coalesce(max(i->>'value'),'') into nv from jsonb_array_elements(coalesce(n#>'{selection,categories,0,items}','[]')) i where i->>'label'='Motor Model';
  res := wlf_private.qms_diff_add(res,'Motor model',ov,nv);
  -- serial numbers (not compared when the person may not see them)
  hidden := coalesce((o->>'serialsHidden')::boolean,false) or coalesce((n->>'serialsHidden')::boolean,false);
  if not hidden then
    for k in select jsonb_object_keys(coalesce(o->'serials','{}')) union select jsonb_object_keys(coalesce(n->'serials','{}')) order by 1 loop
      l := case k when 'motor' then 'Motor SL' when 'encoder' then 'Encoder SL' when 'drive' then 'Drive SL' when 'ups' then 'UPS / ARD SL'
                  when 'cartop' then 'Cartop PCB SL' when 'cop' then 'COP PCB SL' when 'copDisplay' then 'COP Display SL' when 'avr' then 'AVR SL'
                  when 'battery' then 'Battery SL' else k end;
      res := wlf_private.qms_diff_add(res,l,wlf_private.qms_txt(o->'serials'->k),wlf_private.qms_txt(n->'serials'->k));
    end loop;
  end if;
  -- N/A ticks and the extra fields
  res := wlf_private.qms_diff_add(res,'AVR: N/A',wlf_private.qms_txt(o#>'{extra,avrNa}'),wlf_private.qms_txt(n#>'{extra,avrNa}'));
  res := wlf_private.qms_diff_add(res,'Paid feature: N/A',wlf_private.qms_txt(o#>'{extra,paidNa}'),wlf_private.qms_txt(n#>'{extra,paidNa}'));
  for k in select jsonb_object_keys(coalesce(o#>'{extra,fields}','{}')) union select jsonb_object_keys(coalesce(n#>'{extra,fields}','{}')) order by 1 loop
    select coalesce((select r->>'label' from jsonb_array_elements(coalesce(n#>'{extra,rows}','[]')||coalesce(o#>'{extra,rows}','[]')) r where r->>'id'=k limit 1),'Extra field') into l;
    res := wlf_private.qms_diff_add(res,l,wlf_private.qms_txt(o#>array['extra','fields',k]),wlf_private.qms_txt(n#>array['extra','fields',k]));
  end loop;
  -- components: what was taken out and what was put in, per group
  for k in select distinct (p->>'section')||'|'||coalesce(p->>'grp','') from jsonb_array_elements(coalesce(o->'parts','[]')||coalesce(n->'parts','[]')) p order by 1 loop
    select string_agg(wlf_private.qms_part_label(p),'; ' order by wlf_private.qms_part_label(p)) into ov from jsonb_array_elements(coalesce(o->'parts','[]')) p
      where (p->>'section')||'|'||coalesce(p->>'grp','')=k
        and not exists(select 1 from jsonb_array_elements(coalesce(n->'parts','[]')) q where (q->>'section')||'|'||coalesce(q->>'grp','')=k and wlf_private.qms_part_label(q)=wlf_private.qms_part_label(p));
    select string_agg(wlf_private.qms_part_label(p),'; ' order by wlf_private.qms_part_label(p)) into nv from jsonb_array_elements(coalesce(n->'parts','[]')) p
      where (p->>'section')||'|'||coalesce(p->>'grp','')=k
        and not exists(select 1 from jsonb_array_elements(coalesce(o->'parts','[]')) q where (q->>'section')||'|'||coalesce(q->>'grp','')=k and wlf_private.qms_part_label(q)=wlf_private.qms_part_label(p));
    l := case split_part(k,'|',1) when 'avr' then 'AVR items' when 'other' then 'Other components' when 'paid' then 'Paid features'
           else coalesce(nullif(split_part(k,'|',2),''),'Components') end;
    res := wlf_private.qms_diff_add(res,l,ov,nv);
  end loop;
  return res;
end
$$;

-- ---------------------------------------------------------------- lift view: the new fields
do $r$ begin
  if to_regprocedure('wlf_private.qms_lift_view_before_v283(wlf_private.qms_lifts,boolean)') is null then
    alter function wlf_private.qms_lift_view(wlf_private.qms_lifts,boolean) rename to qms_lift_view_before_v283;
  end if;
end $r$;
create or replace function wlf_private.qms_lift_view(r wlf_private.qms_lifts, detailed boolean) returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.qms_lift_view_before_v283(r,detailed)||jsonb_build_object(
    'brakeVoltage',coalesce((select e.brake_voltage from wlf_private.qms_lift_extra e where e.lift_id=r.id),''),
    'tune1',coalesce((select e.tune1 from wlf_private.qms_lift_extra e where e.lift_id=r.id),''),
    'tune2',coalesce((select e.tune2 from wlf_private.qms_lift_extra e where e.lift_id=r.id),''))
$$;

-- ---------------------------------------------------------------- API wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v283(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v283;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb; p jsonb := coalesce(args->0,'{}'::jsonb); has_extra boolean := false; bv text; t1 text; t2 text;
  oldq wlf_private.qms_lifts; newq wlf_private.qms_lifts; lid uuid; oldv jsonb; newv jsonb; diff jsonb; last_i int;
begin
  if a='saveQmsLift' then
    has_extra := p ? 'extra' and jsonb_typeof(p->'extra')='object';
    if has_extra then
      bv := btrim(coalesce(p->'extra'->>'brakeVoltage',''));
      if bv not in ('110 V DC','207 V DC','104 V DC') then raise exception 'Select: Brake voltage.'; end if;
      t1 := left(btrim(coalesce(p->'extra'->>'tune1','')),80);
      t2 := left(btrim(coalesce(p->'extra'->>'tune2','')),80);
    end if;
    if coalesce(p->>'id','') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      select * into oldq from wlf_private.qms_lifts where id=(p->>'id')::uuid and deleted_at is null;
      if found then oldv := wlf_private.qms_lift_view(oldq,true); end if;
    end if;
  end if;
  result := wlf_private.rpc_before_v283(a,args);
  if a='saveQmsLift' and jsonb_typeof(result)='object' and result ? 'id' then
    lid := (result->>'id')::uuid;
    if has_extra then
      insert into wlf_private.qms_lift_extra(lift_id,brake_voltage,tune1,tune2) values(lid,bv,nullif(t1,''),nullif(t2,''))
        on conflict (lift_id) do update set brake_voltage=excluded.brake_voltage,tune1=excluded.tune1,tune2=excluded.tune2;
    end if;
    if oldv is not null then
      select * into newq from wlf_private.qms_lifts where id=lid;
      newv := wlf_private.qms_lift_view(newq,true);
      diff := wlf_private.qms_diff(oldv,newv);
      last_i := jsonb_array_length(newq.history)-1;
      if jsonb_array_length(diff)>0 and last_i>=0 and newq.history->last_i->>'action'='edited' and not (newq.history->last_i ? 'changes') then
        update wlf_private.qms_lifts set history=jsonb_set(history,array[last_i::text,'changes'],diff) where id=lid;
      end if;
    end if;
    select * into newq from wlf_private.qms_lifts where id=lid;
    result := result||wlf_private.qms_lift_view(newq,true);   -- the saved record is shown with the new history and the new boxes
    result := result||jsonb_build_object('brakeVoltage',coalesce(bv,''),'tune1',coalesce(t1,''),'tune2',coalesce(t2,''));
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.8.3');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v283(text,jsonb), wlf_private.qms_lift_view_before_v283(wlf_private.qms_lifts,boolean),
  wlf_private.qms_diff(jsonb,jsonb), wlf_private.qms_diff_add(jsonb,text,text,text), wlf_private.qms_txt(jsonb), wlf_private.qms_part_label(jsonb)
  from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';

commit;

select to_regprocedure('wlf_private.rpc_before_v283(text,jsonb)') is not null as v283_ready;


-- ==================== UPDATE_V284.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.8.4
--   * Damage Demand can also be raised from Production support requests (Factory Maintenance and Installation already could).
--   * Technical Support: Project Address is mandatory in the forms that have it (Commissioning, After Sales, Installation).
--   * Technical Support: a new call lists the requests returned to the signed-in person (shown on My Profile).
-- Needs UPDATE_V283.sql (v2.8.3). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v283(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V283.sql (v2.8.3) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- 1. Damage Demand: Production team
do $c$
declare con record;
begin
  for con in select c.conname from pg_constraint c
      where c.conrelid='wlf_private.damage_demands'::regclass and c.contype='c'
        and pg_get_constraintdef(c.oid) like '%category%' and pg_get_constraintdef(c.oid) like '%commissioning%' loop
    execute format('alter table wlf_private.damage_demands drop constraint %I',con.conname);
  end loop;
  alter table wlf_private.damage_demands add constraint damage_demands_team_check
    check (category in ('commissioning','aftersales','installation','maintenance','production'));
end $c$;

create or replace function wlf_private.damage_team(team text)
returns boolean language sql immutable set search_path='' as $$
  select team in ('commissioning','aftersales','installation','maintenance','production')
$$;

create or replace function wlf_private.damage_teams_v256() returns table(k text, s integer)
language sql immutable set search_path='' as $$
  values ('commissioning',1),('aftersales',2),('installation',3),('maintenance',4),('production',5)
$$;

-- the monthly Damage Demand report lists the same teams
do $rd$
declare def text;
begin
  def := pg_get_functiondef('wlf_private.report_data(text,date)'::regprocedure);
  if def like '%''installation'',''maintenance'')%' and def not like '%''maintenance'',''production'')%' then
    execute replace(def,'''installation'',''maintenance'')','''installation'',''maintenance'',''production'')');
  end if;
end $rd$;

-- Receive-by-team permission for Production
do $cat$ begin
  if to_regprocedure('wlf_private.catalog_before_v284()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v284;
  end if;
end $cat$;
create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select case when exists(select 1 from jsonb_array_elements(wlf_private.catalog_before_v284()) x where x->>'key'='damage:receive:production')
    then wlf_private.catalog_before_v284()
    else wlf_private.catalog_before_v284()||jsonb_build_array(jsonb_build_object('key','damage:receive:production','label','Receive demands · Production','group','Damage Demand')) end
$$;
revoke all on function wlf_private.catalog_before_v284() from public, anon, authenticated;

-- ---------------------------------------------------------------- 2. Project Address mandatory (only in the forms that have it)
-- Commissioning, After Sales and Installation have the Project Address box; it becomes mandatory there.
-- Production, Factory Maintenance and QC forms are left as they are (no Address box is added).
do $forms$
declare frm record; flds jsonb;
begin
  for frm in select category, schema from public.wlf_forms
      where category in ('commissioning','aftersales','installation') and jsonb_typeof(schema->'fields')='array'
        and exists(select 1 from jsonb_array_elements(schema->'fields') f where f->>'id'='project_address') loop
    flds := (select jsonb_agg(case when f->>'id'='project_address' then f||'{"required":true}'::jsonb else f end order by o)
               from jsonb_array_elements(frm.schema->'fields') with ordinality t(f,o));
    if flds is distinct from frm.schema->'fields' then
      update public.wlf_forms set schema=jsonb_set(schema,'{fields}',flds),revision=revision+1 where category=frm.category;
    end if;
  end loop;
end $forms$;

-- ---------------------------------------------------------------- 3. requests returned to the signed-in person
create or replace function wlf_private.returned_to_me() returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'reference',r.reference,'category',r.category,
      'project',coalesce(r.values->>'project',''),'lift',coalesce(r.values->>'lift',''),'comment',coalesce(h.comment,''),'at',h.at) order by h.at desc),'[]'::jsonb)
    from public.wlf_requests r
    join lateral (select x.comment,x.at,x.action from public.wlf_history x where x.request_id=r.id order by x.at desc,x.id desc limit 1) h on true
   where r.created_by=auth.uid() and r.deleted_at is null and r.status='Forwarded' and r.assigned_to=r.created_by and h.action='return'
$$;
revoke all on function wlf_private.returned_to_me() from public, anon, authenticated;

-- ---------------------------------------------------------------- 4. API wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v284(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v284;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  if a='getReturnedToMe' then
    if not wlf_private.approved() then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
    return jsonb_build_object('requests',wlf_private.returned_to_me());
  end if;
  result := wlf_private.rpc_before_v284(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.8.4');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v284(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';

commit;

select to_regprocedure('wlf_private.rpc_before_v284(text,jsonb)') is not null as v284_ready,
       (select count(*) from public.wlf_forms w where w.category in ('commissioning','aftersales','installation')
          and exists(select 1 from jsonb_array_elements(w.schema->'fields') f where f->>'id'='project_address' and f->>'required'='true')) as address_required_forms;


-- ==================== UPDATE_V285.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.8.5
--   * Technical Support: Commissioning "PM" and After Sales "Area CSM" become one "Area" dropdown
--       Commissioning: East, West
--       After Sales: Dhaka-Mymensingh, Dhaka-Khulna-Barishal, Dhaka-Sylhet, Chottogram, Rangpur-Rajshahi
--     The request list gets an "Area" filter in both teams. Earlier requests keep the PM / Area CSM they recorded.
--   * Technical Support request form: a Lift ID that matches a lift saved in QMS fills Project Name, Project Address,
--     Control System Brand and Control System Model. Only these four values are given out, nothing else from QMS.
-- Needs UPDATE_V284.sql (v2.8.4). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v284(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V284.sql (v2.8.4) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- 1. forms: Area dropdown
do $forms$
declare
  r record; f jsonb; nf jsonb; old_id text; area jsonb;
begin
  for r in select category, schema from public.wlf_forms where category in ('commissioning','aftersales') loop
    f := r.schema->'fields';
    if f is null or jsonb_typeof(f)<>'array' then continue; end if;
    if exists(select 1 from jsonb_array_elements(f) x where x->>'id'='area') then continue; end if;
    old_id := case r.category when 'commissioning' then 'pm' else 'area_csm' end;
    if not exists(select 1 from jsonb_array_elements(f) x where x->>'id'=old_id) then continue; end if;
    area := jsonb_build_object('id','area','label','Area','type','select','required',true,'autoFill','','help','',
      'options',case r.category when 'commissioning' then '["East","West"]'::jsonb
        else '["Dhaka-Mymensingh","Dhaka-Khulna-Barishal","Dhaka-Sylhet","Chottogram","Rangpur-Rajshahi"]'::jsonb end);
    nf := (select jsonb_agg(case when x->>'id'=old_id then area else x end order by o)
             from jsonb_array_elements(f) with ordinality z(x,o));
    update public.wlf_forms set schema=jsonb_set(schema,'{fields}',nf), revision=revision+1 where category=r.category;
  end loop;
end $forms$;

-- ---------------------------------------------------------------- 2. Area filter on the request list (and its Excel / report)
do $r$ begin
  if to_regprocedure('wlf_private.filtered_before_v285(jsonb)') is null then
    alter function wlf_private.filtered(jsonb) rename to filtered_before_v285;
  end if;
  if to_regprocedure('wlf_private.support_facets_before_v285(text)') is null then
    alter function wlf_private.support_facets(text) rename to support_facets_before_v285;
  end if;
end $r$;

create or replace function wlf_private.filtered(f jsonb) returns setof public.wlf_requests
language sql stable security definer set search_path='' as $$
  select r.* from wlf_private.filtered_before_v285(f) r
  where coalesce(f->>'area','')='' or lower(btrim(coalesce(r.values->>'area','')))=lower(btrim(f->>'area'))
  order by r.updated_at desc, r.id
$$;

create or replace function wlf_private.support_facets(team text) returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.support_facets_before_v285(team) || jsonb_build_object('area',
    coalesce((select jsonb_agg(o.choice order by o.ord)
                from public.wlf_forms w
                cross join lateral jsonb_array_elements(w.schema->'fields') fld
                cross join lateral jsonb_array_elements_text(coalesce(fld->'options','[]'::jsonb)) with ordinality o(choice,ord)
               where w.category=team and wlf_private.team(team) and fld->>'id'='area'),'[]'::jsonb))
$$;

-- ---------------------------------------------------------------- 3. QMS lookup for the request form (four values only)
create or replace function wlf_private.support_qms_lookup(p jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare u public.wlf_profiles = wlf_private.me(); key text; q record;
begin
  if not wlf_private.approved() then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
  if not (u.role='Super Admin' or exists(select 1 from unnest(coalesce(u.permissions,'{}'::text[])) x where x like 'support:%:request')) then
    return jsonb_build_object('found',false);
  end if;
  key := lower(btrim(coalesce(case when jsonb_typeof(p)='object' then p->>'lift' else p #>> '{}' end,'')));
  if key='' or length(key)>80 then return jsonb_build_object('found',false); end if;
  select l.project,l.address,l.system,l.controller_model into q
    from wlf_private.qms_lifts l where lower(btrim(l.lift_id))=key and l.deleted_at is null limit 1;
  if not found then return jsonb_build_object('found',false); end if;
  return jsonb_build_object('found',true,'project',q.project,'address',q.address,'brand',q.system,'model',q.controller_model);
end
$$;
revoke all on function wlf_private.support_qms_lookup(jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------- 4. rpc layer
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v285(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v285;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  if a='lookupSupportQmsLift' then
    return wlf_private.support_qms_lookup(coalesce(args->0,'{}'::jsonb));
  end if;
  result := wlf_private.rpc_before_v285(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.8.5');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v285(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';

commit;

select to_regprocedure('wlf_private.rpc_before_v285(text,jsonb)') is not null as v285_ready,
       (select count(*) from public.wlf_forms w where w.category in ('commissioning','aftersales')
          and exists(select 1 from jsonb_array_elements(w.schema->'fields') f where f->>'id'='area')) as area_forms;


-- ==================== UPDATE_V286.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.8.6
--   * Technical Support: "R&I working now" line + In process / Waiting strips on the request cards.
--       New read-only function lists the requests that are Received right now (section, requester, project, R&I engineer, received time).
--       Section-wise access is unchanged: this function gives no request details, only the line shown on the main page.
--   * Solve now needs Hardware Issue (Yes / No) and Duration (min) on the server as well (they were only checked on the screen).
--   * Duration (min) and Hardware Issue are added to the monthly Technical Support report data (Excel columns are added in the app / Edge Function).
-- Needs UPDATE_V285.sql (v2.8.5). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v285(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V285.sql (v2.8.5) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- 1. requests being worked on right now
create or replace function wlf_private.support_activity() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not wlf_private.approved() then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
  -- anyone who may open at least one Technical Support section sees the line; section access itself is not changed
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
                  where lower(btrim(f->>'label'))='problem category' limit 1),''),
      'engineer',coalesce(nullif(wlf_private.person_label(r.assigned_to),''),'—'),
      'receivedAt',coalesce((select max(h.at) from public.wlf_history h where h.request_id=r.id and h.action='receive'),r.updated_at)
    ) x
    from public.wlf_requests r
    join wlf_private.support_teams() t on t.id=r.category
    where r.deleted_at is null and r.status='Received' and wlf_private.team(r.category)
    order by r.updated_at desc limit 200) s),'[]'::jsonb));
end
$$;
revoke all on function wlf_private.support_activity() from public, anon, authenticated;

-- ---------------------------------------------------------------- 2. monthly report data: add Duration and Hardware Issue to each support record
do $r$ begin
  if to_regprocedure('wlf_private.report_data_before_v286(text,date)') is null then
    alter function wlf_private.report_data(text,date) rename to report_data_before_v286;
  end if;
end $r$;

create or replace function wlf_private.report_data(kind text, mon date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare out jsonb;
begin
  out := wlf_private.report_data_before_v286(kind,mon);
  if kind='support' and jsonb_typeof(out->'records')='array' then
    out := jsonb_set(out,'{records}',coalesce((
      select jsonb_agg(rec || jsonb_build_object('durationMinutes',q.duration_minutes,'hardwareIssue',q.hardware_issue) order by o)
        from jsonb_array_elements(out->'records') with ordinality z(rec,o)
        left join public.wlf_requests q on q.reference=rec->>'reference'),'[]'::jsonb));
  end if;
  return out;
end
$$;
revoke all on function wlf_private.report_data_before_v286(text,date) from public, anon, authenticated;
revoke all on function wlf_private.report_data(text,date) from public, anon, authenticated;

-- ---------------------------------------------------------------- 3. rpc layer
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v286(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v286;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb; p jsonb := coalesce(args->0,'{}'::jsonb);
begin
  if a='getSupportActivity' then
    return wlf_private.support_activity();
  end if;
  if a='transitionSupportRequest' and jsonb_typeof(p)='object' and p->>'action'='solve' then
    if jsonb_typeof(p->'review') is distinct from 'object'
       or coalesce(jsonb_typeof(p->'review'->'hardwareIssue'),'null') <> 'boolean' then
      raise exception 'Choose Yes or No for Hardware Issue before marking the request solved.';
    end if;
    if btrim(coalesce(p->'review'->>'durationMinutes',''))='' then
      raise exception 'Enter the Duration (min) before marking the request solved.';
    end if;
  end if;
  result := wlf_private.rpc_before_v286(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.8.6');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v286(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';

commit;

select to_regprocedure('wlf_private.rpc_before_v286(text,jsonb)') is not null as v286_ready,
       to_regprocedure('wlf_private.support_activity()') is not null as activity_ready;


-- ==================== UPDATE_V287.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.8.7
--   * Technical Support: Installation "PM" becomes an "Area" dropdown (East, West), like Commissioning. Earlier requests keep their PM.
--   * QMS lift record: every history entry (created / edited) now also keeps the Employee ID of the person, so the printed QMS PDF can show
--     "QC checked by" (the person who first entered the lift) and everyone who updated it later, each with name, ID, date and time.
--     Older history entries get the Employee ID filled in once, when the name matches exactly one account.
--   * User Management: who is online right now. The app's existing 1-minute check also notes "last seen" (one tiny write per user per 2 minutes).
--       Only the Super Admin can read it.
-- Needs UPDATE_V286.sql (v2.8.6). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v286(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V286.sql (v2.8.6) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- 1. Installation: PM -> Area (East, West)
do $forms$
declare
  r record; f jsonb; nf jsonb; area jsonb;
begin
  for r in select category, schema from public.wlf_forms where category='installation' loop
    f := r.schema->'fields';
    if f is null or jsonb_typeof(f)<>'array' then continue; end if;
    if exists(select 1 from jsonb_array_elements(f) x where x->>'id'='area') then continue; end if;
    if not exists(select 1 from jsonb_array_elements(f) x where x->>'id'='pm') then continue; end if;
    area := jsonb_build_object('id','area','label','Area','type','select','required',true,'autoFill','','help','','options','["East","West"]'::jsonb);
    nf := (select jsonb_agg(case when x->>'id'='pm' then area else x end order by o)
             from jsonb_array_elements(f) with ordinality z(x,o));
    update public.wlf_forms set schema=jsonb_set(schema,'{fields}',nf), revision=revision+1 where category='installation';
  end loop;
end $forms$;

-- ---------------------------------------------------------------- 2. QMS history keeps the person's Employee ID
create or replace function wlf_private.qms_stamp_history() returns trigger
language plpgsql security definer set search_path='' as $$
declare u public.wlf_profiles; n integer; o integer; last jsonb;
begin
  n := jsonb_array_length(coalesce(new.history,'[]'::jsonb));
  o := case when tg_op='UPDATE' then jsonb_array_length(coalesce(old.history,'[]'::jsonb)) else 0 end;
  if n>o and n>0 then
    u := wlf_private.me();
    last := new.history->(n-1);
    if u.id is not null and not (last ? 'emp') then
      last := last || jsonb_build_object('byId',u.id,'emp',coalesce(u.employee_id,''),'section',coalesce(u.section,''));
      new.history := jsonb_set(new.history,array[(n-1)::text],last);
    end if;
  end if;
  return new;
end
$$;
revoke all on function wlf_private.qms_stamp_history() from public, anon, authenticated;
drop trigger if exists qms_stamp_history on wlf_private.qms_lifts;
create trigger qms_stamp_history before insert or update on wlf_private.qms_lifts
  for each row execute function wlf_private.qms_stamp_history();

-- one-time fill of the older entries: the creator by account, other entries only when the name matches exactly one account
do $fill$
declare r record; ev jsonb; idx integer; out jsonb; p record; cnt integer;
begin
  for r in select id, created_by, history from wlf_private.qms_lifts
            where jsonb_typeof(history)='array' and exists(select 1 from jsonb_array_elements(history) e where not (e ? 'emp')) loop
    out := '[]'::jsonb; idx := 0;
    for ev in select e from jsonb_array_elements(r.history) e loop
      if not (ev ? 'emp') then
        if idx=0 and ev->>'action'='created' then
          select * into p from public.wlf_profiles where id=r.created_by;
          if found then ev := ev || jsonb_build_object('byId',p.id,'emp',coalesce(p.employee_id,''),'section',coalesce(p.section,'')); end if;
        else
          select count(*) into cnt from public.wlf_profiles where coalesce(nullif(name,''),email)=ev->>'by';
          if cnt=1 then
            select * into p from public.wlf_profiles where coalesce(nullif(name,''),email)=ev->>'by';
            ev := ev || jsonb_build_object('byId',p.id,'emp',coalesce(p.employee_id,''),'section',coalesce(p.section,''));
          end if;
        end if;
      end if;
      out := out || jsonb_build_array(ev); idx := idx+1;
    end loop;
    update wlf_private.qms_lifts set history=out where id=r.id;
  end loop;
end $fill$;

-- ---------------------------------------------------------------- 3. online presence
create table if not exists wlf_private.presence(
  profile uuid primary key references public.wlf_profiles(id) on delete cascade,
  seen_at timestamptz not null default now()
);
revoke all on table wlf_private.presence from public, anon, authenticated;

create or replace function wlf_private.touch_presence() returns void
language plpgsql security definer set search_path='' as $$
declare uid uuid := auth.uid();
begin
  if uid is null then return; end if;
  insert into wlf_private.presence(profile,seen_at) values(uid,now())
    on conflict (profile) do update set seen_at=now() where wlf_private.presence.seen_at < now() - interval '2 minutes';
end
$$;
revoke all on function wlf_private.touch_presence() from public, anon, authenticated;

create or replace function wlf_private.online_presence() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not wlf_private.super() then raise exception 'Only the Super Admin can see who is online.'; end if;
  return jsonb_build_object(
    'windowMinutes',5,
    'total',(select count(*) from public.wlf_profiles where status='Approved'),
    'online',(select count(*) from wlf_private.presence z join public.wlf_profiles p on p.id=z.profile
               where p.status='Approved' and z.seen_at > now() - interval '5 minutes'),
    'seen',coalesce((select jsonb_object_agg(p.email,z.seen_at) from wlf_private.presence z join public.wlf_profiles p on p.id=z.profile),'{}'::jsonb));
end
$$;
revoke all on function wlf_private.online_presence() from public, anon, authenticated;

-- ---------------------------------------------------------------- 4. rpc layer
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v287(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v287;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  if a='getOnlinePresence' then
    return wlf_private.online_presence();
  end if;
  result := wlf_private.rpc_before_v287(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.8.7');
  end if;
  if a in ('getSession','getSupportSummary') then
    perform wlf_private.touch_presence();
  end if;
  if a in ('getQmsLift','saveQmsLift') and jsonb_typeof(result)='object' and result ? 'id' then
    result := result || jsonb_build_object('createdEmp',coalesce((
      select p.employee_id from wlf_private.qms_lifts l join public.wlf_profiles p on p.id=l.created_by
       where l.id=(result->>'id')::uuid),''));
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v287(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';

commit;

select to_regprocedure('wlf_private.rpc_before_v287(text,jsonb)') is not null as v287_ready,
       exists(select 1 from public.wlf_forms w where w.category='installation'
              and exists(select 1 from jsonb_array_elements(w.schema->'fields') f where f->>'id'='area')) as installation_area;


-- ==================== UPDATE_V288.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.8.8
--   * R&I Project Manager: a task can be given to more than one person (the first stays the main Assignee, the others are saved with the task).
--   * Technical Support report (Print / Save PDF): each request now carries its Duration (min) and Hardware issue, so the PDF column is filled.
-- Needs UPDATE_V287.sql (v2.8.7). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v287(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V287.sql (v2.8.7) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- 1. project data check: several assignees per task
CREATE OR REPLACE FUNCTION wlf_private.ri_project_data(data jsonb, previous jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  proj_name text=btrim(coalesce(data->>'name','')); lead uuid; collaborator uuid; member_ids jsonb;
  old_members jsonb; task jsonb; old_task jsonb; tasks jsonb='[]'; task_id uuid; task_owner uuid; task_owners jsonb; extra uuid;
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
    -- v2.8.8: a task can have more than one assignee: the first stays in "owner", the others are in "owners"
    task_owners=coalesce(task->'owners','[]'::jsonb);
    if jsonb_typeof(task_owners)<>'array' or jsonb_array_length(task_owners)>10
       or (select count(distinct value) from jsonb_array_elements_text(task_owners))<>jsonb_array_length(task_owners) then
      raise exception 'A task can have up to 10 different assignees.';
    end if;
    for extra in select value::uuid from jsonb_array_elements_text(task_owners) loop
      if extra is null or extra is not distinct from task_owner
         or (coalesce(old_task->'owners','[]'::jsonb) ? extra::text) is not true and (
              not wlf_private.ri_person_allowed(extra) or (extra<>lead and not (member_ids ? extra::text))) then
        raise exception 'Check the task Assignees (project lead or collaborators).';
      end if;
    end loop;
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
    tasks=tasks||jsonb_build_array(jsonb_build_object('id',task_id,'name',task_name,'owner',coalesce(task_owner::text,''),'owners',task_owners,
      'start',task_start,'end',task_end,'status',task_status,'progress',task_progress));
  end loop;
  return jsonb_build_object('name',proj_name,'lead',lead,'collaborators',member_ids,'start',start_date,'end',end_date,
    'impact',data->>'impact','status',data->>'status','brief',left(coalesce(data->>'brief',''),4000),
    'financial',coalesce((data->>'financial')::boolean,false),'documentation',coalesce((data->>'documentation')::boolean,false),
    'tasks',tasks);
end
$function$;

-- ---------------------------------------------------------------- 2. rpc layer
-- ---------------------------------------------------------------- Technical Support: live status of every section (counts only, no request details)
create or replace function wlf_private.support_overview() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not wlf_private.approved() then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
  if not exists(select 1 from wlf_private.support_teams() t where wlf_private.team(t.id)) then
    return jsonb_build_object('sections','{}'::jsonb);
  end if;
  return jsonb_build_object('sections',coalesce((
    select jsonb_object_agg(t.id,jsonb_build_object(
      'unsolved',(select count(*) from public.wlf_requests r where r.category=t.id and r.deleted_at is null and r.status<>'Solved'),
      'working',(select count(*) from public.wlf_requests r where r.category=t.id and r.deleted_at is null and r.status='Received')))
    from wlf_private.support_teams() t),'{}'::jsonb));
end
$$;
revoke all on function wlf_private.support_overview() from public, anon, authenticated;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v288(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v288;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  if a='getSupportOverview' then
    return wlf_private.support_overview();
  end if;
  result := wlf_private.rpc_before_v288(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.8.8');
  end if;
  if a='getSupportReport' and jsonb_typeof(result->'tickets')='array' then
    result := jsonb_set(result,'{tickets}',coalesce((
      select jsonb_agg(t || jsonb_build_object('durationMinutes',q.duration_minutes,'hardwareIssue',q.hardware_issue) order by o)
        from jsonb_array_elements(result->'tickets') with ordinality z(t,o)
        left join public.wlf_requests q on q.id::text=t->>'id'),'[]'::jsonb));
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v288(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';

commit;

select to_regprocedure('wlf_private.rpc_before_v288(text,jsonb)') is not null as v288_ready,
       position('task_owners' in pg_get_functiondef('wlf_private.ri_project_data(jsonb,jsonb)'::regprocedure))>0 as multi_assignee;


-- ==================== UPDATE_V289.sql ====================

-- =====================================================================
-- WLF Electrical Solution v2.8.9
--   * QMS test entries (only Super Admin sets the tick) are left out of every QMS dashboard figure.
--   * QMS dashboard: control systems, hardware groups (controller, AVR, COP display, LOP display, transom display)
--     with every catalogue model and its delivery percentage by lifts and projects.
--   * Damage Demand: Super Admin can delete the damage demand part only (it goes to the Recycle bin; the Technical
--     Support request stays). The optional receive comment is kept on the damage demand.
--   * R&I Team Activity and R&I Project Manager show only R&I users who have that access.
--   * R&I project task: status Done = 100 %, Pending = 0 %; the percentage changes only while In Progress.
-- Needs UPDATE_V288.sql. Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v288(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V288.sql (v2.8.8) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- 1. Damage Demand: received comment and recycle bin kind
alter table wlf_private.damage_demands add column if not exists received_comment text;
do $c$ begin
  if not exists(select 1 from pg_constraint where conname='damage_demands_received_comment_len') then
    alter table wlf_private.damage_demands add constraint damage_demands_received_comment_len check (received_comment is null or length(received_comment)<=500);
  end if;
end $c$;
do $c$ declare k record; begin
  for k in select conname from pg_constraint where conrelid='wlf_private.recycle_bin'::regclass and contype='c'
           and pg_get_constraintdef(oid) like '%kind%' loop
    execute format('alter table wlf_private.recycle_bin drop constraint %I',k.conname);
  end loop;
  alter table wlf_private.recycle_bin add constraint recycle_bin_kind_v289
    check (kind in ('request','ri-entry','project','task','troubleshooting','document','doc-category','doc-folder','announcement','qms-lift','damage-demand'));
end $c$;


create or replace function wlf_private.ri_has(u uuid, module text) returns boolean
language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.wlf_profiles p where p.id=u and p.status='Approved' and (p.role='Super Admin' or module=any(p.permissions)))
$$;
revoke all on function wlf_private.ri_has(uuid,text) from public, anon, authenticated;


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
      'status',case when d.confirm_at is null then null when d.sc_received_at is null then 'Pending' else 'Received' end)
  )
$$;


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
    or (r.kind='troubleshooting' and not exists(select 1 from public.wlf_troubleshooting q where q.id=r.ref and q.deleted)
    or (r.kind='qms-lift' and not exists(select 1 from wlf_private.qms_lifts q where q.id::text=r.ref and q.deleted_at is not null)));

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
      elsif b.kind='qms-lift' then
        update wlf_private.qms_lifts set deleted_at=null,deleted_by=null,revision=revision+1,updated_at=now(),
          history=history||jsonb_build_array(jsonb_build_object('at',now(),'by',coalesce(u.name,''),'action','restored from the recycle bin'))
          where id=b.ref::uuid and deleted_at is not null;
      elsif b.kind='damage-demand' then
        insert into wlf_private.damage_demands select * from jsonb_populate_record(null::wlf_private.damage_demands,x);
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
      elsif b.kind='damage-demand' then
        delete from wlf_private.damage_demands where request_id=b.ref::uuid;
      elsif b.kind='ri-entry' then
        if exists(select 1 from public.wlf_ri_entries where id=b.ref::uuid and deleted_at is not null) then
          insert into wlf_private.ri_entry_archive(id) values(b.ref::uuid) on conflict do nothing;
          delete from public.wlf_ri_entries where id=b.ref::uuid;
        end if;
      elsif b.kind='project' then
        delete from public.wlf_ri_projects where id=b.ref::uuid and deleted_at is not null;
      elsif b.kind='troubleshooting' then
        delete from public.wlf_troubleshooting where id=b.ref and deleted;
      elsif b.kind='qms-lift' then
        delete from wlf_private.qms_lifts where id=b.ref::uuid and deleted_at is not null;
      end if;  -- tasks, documents, sub menus, folders, announcements live only in the bin row
      counts := counts||jsonb_build_object(b.kind,coalesce((counts->>b.kind)::integer,0)+1);
    end loop;
    delete from wlf_private.recycle_bin where id=any(ids);
    if coalesce((counts->>'qms-lift')::integer,0)>0 then perform wlf_private.hw_snap_gc(); end if;
    insert into wlf_private.purge_log(actor,what,counts)
      values(u.id,case when everything then 'Empty bin' else 'Delete permanently' end,counts);
    return jsonb_build_object('deleted',cardinality(ids),'counts',counts);
  end if;
  raise exception 'Unsupported recycle bin action';
end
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
  where (e.section not in ('activity','projects') or wlf_private.ri_has(e.actor, case when e.section='activity' then 'ri:activity' else 'ri:projects' end))
    and (not own or e.actor=u.id)
    and (since_at is null or e.happened_at>=since_at)
    and (until_at is null or e.happened_at<until_at)
$$;


create or replace function wlf_private.admin_insights(p jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare pr record; all_lifts boolean;
begin
  if not wlf_private.ri_enabled('workspace:dashboard') then raise exception 'Admin Panel access required'; end if;
  select * into pr from wlf_private.period(p);
  all_lifts := coalesce(p->>'qmsScope','')='all';
  return jsonb_build_object('from',pr.d_from,'to',pr.d_to,'qmsScope',case when all_lifts then 'all' else 'period' end,
    'qms',(
      with lifts as (
        select l.id, btrim(l.lift_id) lift_id, btrim(l.project) project, coalesce(nullif(btrim(l.system),''),'Not set') sys,
               coalesce(nullif(btrim(l.controller_model),''),'') controller, l.created_at, l.parts, l.selection
          from wlf_private.qms_lifts l
         where l.deleted_at is null and not exists(select 1 from wlf_private.qms_lift_extra x where x.lift_id=l.id and x.is_test)
           and (all_lifts or (l.created_at>=pr.t_from and l.created_at<pr.t_to))),
      used as (
        -- one row per lift, category and model (an AVR model has many rows of its own: counted once)
        select distinct x.lift, x.lift_id, x.project, x.sys, x.at, x.category, x.model, x.code, x.brand from (
          select l.id lift, l.lift_id, l.project, l.sys, l.created_at at, 'Controller' category, l.controller model, '' code, l.sys brand
            from lifts l where l.controller<>''
          union all
          select l.id, l.lift_id, l.project, l.sys, l.created_at, 'Motor',
                 coalesce((select it->>'value' from jsonb_array_elements(coalesce(s.sel->'categories'->0->'items','[]'::jsonb)) it where it->>'label' ~* '^\s*motor model\s*$' limit 1),
                          (select it->>'value' from jsonb_array_elements(coalesce(s.sel->'categories'->0->'items','[]'::jsonb)) it where it->>'label' ~* 'model' limit 1),''),
                 '',
                 coalesce((select it->>'value' from jsonb_array_elements(coalesce(s.sel->'categories'->0->'items','[]'::jsonb)) it where it->>'label' ~* 'brand' limit 1),'')
            from lifts l cross join lateral (select wlf_private.qms_sel_open(l.selection) sel) s
           where jsonb_typeof(s.sel)='object'
          union all
          select l.id, l.lift_id, l.project, l.sys, l.created_at,
                 case when e->>'section'='avr' then 'AVR'
                      else coalesce(nullif(btrim(e->>'grp'),''), nullif(btrim(e->>'hardware'),''), initcap(coalesce(e->>'section','Other'))) end,
                 case when e->>'section'='avr' then coalesce(nullif(btrim(e->>'model'),''),'AVR')
                      else concat_ws(' · ', nullif(btrim(e->>'hardware'),''), nullif(btrim(e->>'spec'),''), nullif(btrim(e->>'name'),'')) end,
                 case when e->>'section'='avr' then '' else coalesce(e->>'code','') end,
                 case when e->>'section'='avr' then '' else coalesce(e->>'brand','') end
            from lifts l cross join lateral jsonb_array_elements(wlf_private.qms_parts_open(l.parts)) e
        ) x where coalesce(x.model,'')<>''),
      models as (
        -- v2.7.8: the 300 newest sites per model come from one ranked pass (before, every model re-read the whole list)
        select u.category, u.model, max(u.code) code, max(u.brand) brand,
               count(distinct u.lift) lifts, count(distinct lower(u.project)) projects,
               jsonb_agg(jsonb_build_object('liftId',u.lift_id,'project',u.project,'system',u.sys,'at',u.at) order by u.at desc, u.lift_id) filter (where u.rn<=300) sites
          from (select x.*, row_number() over (partition by x.category, x.model order by x.at desc, x.lift_id) rn from used x) u
         group by u.category, u.model)
      select jsonb_build_object(
        'lifts',(select count(*) from lifts),
        'projects',(select count(distinct lower(project)) from lifts),
        'allLifts',(select count(*) from wlf_private.qms_lifts q where q.deleted_at is null and not exists(select 1 from wlf_private.qms_lift_extra x where x.lift_id=q.id and x.is_test)),
        'systems',coalesce((select jsonb_agg(jsonb_build_object('system',s.sys,'projects',s.projects,'lifts',s.lifts,'controllers',s.controllers) order by s.lifts desc, s.sys)
          from (select l.sys, count(distinct lower(l.project)) projects, count(*) lifts,
                       (select jsonb_agg(jsonb_build_object('model',c.controller,'lifts',c.n) order by c.n desc, c.controller)
                          from (select controller, count(*) n from lifts z where z.sys=l.sys and z.controller<>'' group by controller) c) controllers
                  from lifts l group by l.sys) s),'[]'::jsonb),
        'categories',coalesce((select jsonb_agg(jsonb_build_object('category',c.category,'lifts',c.lifts,'projects',c.projects,'models',c.models) order by c.ord, c.category)
          from (select m.category,
                       (select count(distinct v.lift) from used v where v.category=m.category) lifts,
                       (select count(distinct lower(v.project)) from used v where v.category=m.category) projects,
                       case m.category when 'Controller' then 0 when 'Motor' then 1 when 'AVR' then 2 else 3 end ord,
                       jsonb_agg(jsonb_build_object('model',m.model,'code',m.code,'brand',m.brand,'lifts',m.lifts,'projects',m.projects,'sites',m.sites) order by m.lifts desc, m.model) models
                  from models m group by m.category) c),'[]'::jsonb),
'bigParts',coalesce((
          select jsonb_agg(jsonb_build_object('group',g.grp,'models',g.models) order by g.ord)
          from (
            select x.grp, case x.grp when 'Controller' then 0 when 'AVR' then 1 when 'COP display' then 2 when 'LOP display' then 3 else 4 end ord,
                   jsonb_agg(jsonb_build_object('name',x.name,'system',x.system,'code',x.code,'lifts',x.lifts,'projects',x.projects,
                     'pctLifts',case when (select count(*) from lifts)>0 then round(x.lifts*100.0/(select count(*) from lifts),1) else 0 end,
                     'pctProjects',case when (select count(distinct lower(project)) from lifts)>0 then round(x.projects*100.0/(select count(distinct lower(project)) from lifts),1) else 0 end)
                     order by x.lifts desc, x.name) models
              from (
                select i.grp, i.name, i.system, i.code, count(distinct m.lift) lifts, count(distinct lower(m.project)) projects
                  from (
                    select distinct 'Controller'::text grp, h.model name, h.system, ''::text code
                      from wlf_private.hw_catalogue h where h.deleted_at is null and h.system in ('MOT','NICE3000+')
                    union
                    select distinct 'AVR'::text, h.model, h.system, ''::text
                      from wlf_private.hw_catalogue h where h.deleted_at is null and h.system='AVR'
                    union
                    select distinct case when h.grp ~* 'cop\s*display' then 'COP display' when h.grp ~* '^\s*lop' then 'LOP display' else 'Transom display' end,
                           concat_ws(' · ', nullif(btrim(h.hardware),''), nullif(btrim(h.spec),'')), h.system, h.item_code
                      from wlf_private.hw_catalogue h
                     where h.deleted_at is null and h.item_code<>'' and (h.grp ~* 'cop\s*display' or h.grp ~* '^\s*lop' or h.grp ~* 'transom')
                  ) i
                  left join used m on (i.grp in ('Controller','AVR') and m.category=i.grp and m.model=i.name)
                                   or (i.grp not in ('Controller','AVR') and m.code=i.code)
                 where coalesce(i.name,'')<>''
                 group by i.grp, i.name, i.system, i.code
              ) x
             group by x.grp
          ) g
        ),'[]'::jsonb))),
    'claims',(
      with c as (
        select d.demand_no, coalesce(nullif(btrim(d.claim_supplier),''), nullif(btrim(d.supplier),''), 'Not named') supplier,
               concat_ws(' · ', nullif(btrim(d.item_name),''), nullif(btrim(coalesce(d.component_model,'')),''), nullif(btrim(d.item_spec),'')) item,
               coalesce(d.quantity,0) qty, d.sc_received_at is not null received
          from wlf_private.damage_demands d
         where d.confirm_at is not null and d.confirm_at>=pr.t_from and d.confirm_at<pr.t_to)
      select jsonb_build_object(
        'claims',(select count(*) from c),
        'pending',(select count(*) from c where not received),
        'received',(select count(*) from c where received),
        'units',(select coalesce(sum(qty),0) from c),
        'waiting',(select count(*) from wlf_private.damage_demands d where d.claim_at is not null and d.confirm_at is null and d.claim_at>=pr.t_from and d.claim_at<pr.t_to),
        'pendingNow',(select count(*) from wlf_private.damage_demands d where d.confirm_at is not null and d.sc_received_at is null),
        'suppliers',coalesce((select jsonb_agg(jsonb_build_object('supplier',s.supplier,'claims',s.n,'pending',s.p,'received',s.r,'units',s.u,'topItem',s.top_item,'topUnits',s.top_units) order by s.n desc, s.u desc, s.supplier)
          from (select x.supplier, count(*) n, count(*) filter (where not x.received) p, count(*) filter (where x.received) r, coalesce(sum(x.qty),0) u,
                       (select t.item from c t where t.supplier=x.supplier group by t.item order by sum(t.qty) desc, count(*) desc, t.item limit 1) top_item,
                       (select sum(t.qty) from c t where t.supplier=x.supplier group by t.item order by sum(t.qty) desc, count(*) desc, t.item limit 1) top_units
                  from c x group by x.supplier) s),'[]'::jsonb),
        'components',coalesce((select jsonb_agg(jsonb_build_object('item',k.item,'supplier',k.supplier,'claims',k.n,'units',k.u,'pending',k.p) order by k.u desc, k.n desc, k.item)
          from (select x.item, x.supplier, count(*) n, coalesce(sum(x.qty),0) u, count(*) filter (where not x.received) p
                  from c x group by x.item, x.supplier order by u desc, n desc, x.item limit 20) k),'[]'::jsonb))));
end
$$;


-- ---------------------------------------------------------------- 5. RPC wrapper: test entries, task progress, damage demand delete and comment
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v289(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v289;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  result jsonb;
  p jsonb := coalesce(args->0,'{}'::jsonb);
  me public.wlf_profiles := wlf_private.me();
  sup boolean := me.role='Super Admin';
  was_test boolean := false;
  cmt text;
  d wlf_private.damage_demands;
begin
  -- a test entry tick can only be set or cleared by the Super Admin; other users keep the saved value
  if a='saveQmsLift' and jsonb_typeof(p)='object' and p ? 'extra' and jsonb_typeof(p->'extra')='object' and not sup then
    if coalesce(p->>'id','') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      select coalesce((select e.is_test from wlf_private.qms_lift_extra e where e.lift_id=(p->>'id')::uuid),false) into was_test;
    end if;
    args := jsonb_set(args,'{0,extra,isTest}',to_jsonb(coalesce(was_test,false)));
  end if;

  -- R&I project task: Done = 100 %, Pending = 0 %
  if a='saveRiProject' and jsonb_typeof(p->'data'->'tasks')='array' then
    args := jsonb_set(args,'{0,data,tasks}',coalesce((
      select jsonb_agg(case when t->>'status'='Done' then t||'{"progress":100}'::jsonb
                            when t->>'status'='Pending' then t||'{"progress":0}'::jsonb
                            else t end order by o)
        from jsonb_array_elements(p->'data'->'tasks') with ordinality z(t,o)),'[]'::jsonb));
  end if;

  -- Super Admin deletes only the damage demand part; the Technical Support request stays
  if a='deleteDamageDemand' then
    if not sup then raise exception 'Only the Super Admin can delete a damage demand.'; end if;
    select * into d from wlf_private.damage_demands where request_id=(p->>'id')::uuid for update;
    if not found then raise exception 'Damage demand not found. Refresh the list.'; end if;
    perform wlf_private.bin_add('damage-demand', d.request_id::text, 'DD-'||d.demand_no||' · '||coalesce(d.item_name,''),
      coalesce(d.project,'')||' · '||coalesce(d.lift_id,''), to_jsonb(d), me.id);
    delete from wlf_private.damage_demands where request_id=d.request_id;
    return jsonb_build_object('deleted',true,'reference','DD-'||d.demand_no);
  end if;

  cmt := left(btrim(coalesce(case when a='receiveDamageDemand' then p->>'comment' end,'')),500);
  result := wlf_private.rpc_before_v289(a,args);

  if a='receiveDamageDemand' and cmt<>'' and jsonb_typeof(result)='object' then
    update wlf_private.damage_demands set received_comment=cmt
      where request_id=(p->>'id')::uuid and received_by=me.id and received_comment is distinct from cmt
      returning * into d;
    if found then result := wlf_private.damage_demand_detail(d); end if;
  end if;

  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.8.9');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v289(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;


notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v289(text,jsonb)') is not null as v289_ready,
       position('bigParts' in pg_get_functiondef('wlf_private.admin_insights(jsonb)'::regprocedure))>0 as qms_groups_ready,
       position('ri_has' in pg_get_functiondef('wlf_private.workspace_activity(boolean,timestamp with time zone,timestamp with time zone)'::regprocedure))>0 as ri_access_ready;
