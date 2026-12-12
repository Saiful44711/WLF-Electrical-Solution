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
