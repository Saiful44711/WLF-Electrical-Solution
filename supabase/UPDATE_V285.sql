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
