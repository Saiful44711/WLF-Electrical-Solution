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
