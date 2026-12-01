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
