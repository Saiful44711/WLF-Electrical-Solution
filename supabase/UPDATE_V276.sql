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
