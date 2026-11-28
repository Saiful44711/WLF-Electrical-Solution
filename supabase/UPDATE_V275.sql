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
