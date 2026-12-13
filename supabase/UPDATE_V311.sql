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
