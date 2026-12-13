-- =====================================================================
-- WLF Electrical Solution v3.3.0
--   Technical Support: for a Non-warranty request (After Sales, Factory Maintenance ...) R&I can keep
--   Hardware Issue = Yes without a Damage Demand (the app asks "Raise a Damage Demand?" first).
--   Warranty requests and requests with no warranty answer are unchanged: Yes still needs the demand.
--   QMS: optional "rear side too" ticks for LOP, COP display and Transom display (same model as the front),
--   saved with the lift record and shown on the record and its PDF. They are not in the QR code.
--   Re-runnable.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v320(text,jsonb)') is null then
    raise exception 'apply UPDATE_V310.sql, UPDATE_V311.sql and UPDATE_V320.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. Hardware Issue Yes without a demand (Non-warranty only)
create or replace function wlf_private.save_support_review(request_id uuid, review jsonb)
returns void language plpgsql set search_path='' as $$
declare
  team text;
  vals jsonb;
  has_demand boolean;
  issue boolean;
  duration numeric;
begin
  if jsonb_typeof(review) is distinct from 'object'
     or coalesce(jsonb_typeof(review->'hardwareIssue'),'null') not in ('boolean','null') then
    raise exception 'Choose Yes or No for Hardware Issue.';
  end if;
  issue := (review->>'hardwareIssue')::boolean;
  duration := wlf_private.damage_duration(review->>'durationMinutes');
  select r.category, r.values into team, vals from public.wlf_requests r where r.id=request_id;
  select exists(select 1 from wlf_private.damage_demands d where d.request_id=save_support_review.request_id) into has_demand;
  if has_demand and issue is distinct from true then
    raise exception 'Hardware Issue is Yes because a demand already exists.';
  end if;
  if not has_demand and issue and wlf_private.damage_team(team)
     and wlf_private.damage_warranty(vals) is distinct from 'Non-warranty' then
    raise exception 'Submit the Damage Demand before saving Hardware Issue as Yes.';
  end if;
  update public.wlf_requests set duration_minutes=duration,hardware_issue=issue where id=request_id;
end
$$;
revoke all on function wlf_private.save_support_review(uuid,jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------- 2. QMS rear-side acknowledgement
alter table wlf_private.qms_lift_extra add column if not exists rear jsonb not null default '{}'::jsonb;

create or replace function wlf_private.qms_rear_clean(v jsonb) returns jsonb
language sql immutable set search_path='' as $$
  select coalesce((select jsonb_object_agg(k,true) from unnest(array['lop','cop','transom']) k
                    where jsonb_typeof(v)='object' and v->k='true'::jsonb),'{}'::jsonb)
$$;

do $r$ begin
  if to_regprocedure('wlf_private.qms_lift_view_before_v330(wlf_private.qms_lifts,boolean)') is null then
    alter function wlf_private.qms_lift_view(wlf_private.qms_lifts,boolean) rename to qms_lift_view_before_v330;
  end if;
end $r$;
create or replace function wlf_private.qms_lift_view(r wlf_private.qms_lifts, detailed boolean) returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.qms_lift_view_before_v330(r,detailed)
      || jsonb_build_object('rear',coalesce((select e.rear from wlf_private.qms_lift_extra e where e.lift_id=r.id),'{}'::jsonb))
$$;

-- ---------------------------------------------------------------- 3. RPC
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v330(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v330;
  end if;
end $r$;
create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  rear jsonb;
  result jsonb;
begin
  if a='saveQmsLift' and jsonb_typeof(p->'extra')='object' then
    rear := wlf_private.qms_rear_clean(p->'extra'->'rear');
  end if;
  result := wlf_private.rpc_before_v330(a,args);
  if rear is not null and jsonb_typeof(result)='object' and result ? 'id' then
    insert into wlf_private.qms_lift_extra(lift_id,rear) values((result->>'id')::uuid,rear)
      on conflict (lift_id) do update set rear=excluded.rear;
    result := result||jsonb_build_object('rear',rear);
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('build','3.3.0');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.rpc_before_v330(text,jsonb), wlf_private.qms_lift_view_before_v330(wlf_private.qms_lifts,boolean),
  wlf_private.qms_lift_view(wlf_private.qms_lifts,boolean), wlf_private.qms_rear_clean(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

-- ---------------------------------------------------------------- 4. version on the report status (System status card)
do $r$ begin
  if to_regprocedure('public.wlf_report_admin_before_v330(text,uuid,jsonb)') is null then
    alter function public.wlf_report_admin(text,uuid,jsonb) rename to wlf_report_admin_before_v330;
  end if;
end $r$;
create or replace function public.wlf_report_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare out jsonb;
begin
  out := public.wlf_report_admin_before_v330(action,actor,payload);
  if action='status' and jsonb_typeof(out)='object' then out := out||jsonb_build_object('build','3.3.0'); end if;
  return out;
end
$$;
alter function public.wlf_report_admin(text,uuid,jsonb) set jit = 'off';
revoke all on function public.wlf_report_admin_before_v330(text,uuid,jsonb) from public, anon, authenticated, service_role;
revoke all on function public.wlf_report_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_report_admin(text,uuid,jsonb) to service_role;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v330(text,jsonb)') is not null as v330_ready,
       exists(select 1 from information_schema.columns where table_schema='wlf_private' and table_name='qms_lift_extra' and column_name='rear') as qms_rear_ready;
