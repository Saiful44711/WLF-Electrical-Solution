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
