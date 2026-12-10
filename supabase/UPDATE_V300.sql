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
