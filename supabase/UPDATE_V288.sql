-- =====================================================================
-- WLF Electrical Solution v2.8.8
--   * R&I Project Manager: a task can be given to more than one person (the first stays the main Assignee, the others are saved with the task).
--   * Technical Support report (Print / Save PDF): each request now carries its Duration (min) and Hardware issue, so the PDF column is filled.
-- Needs UPDATE_V287.sql (v2.8.7). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v287(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V287.sql (v2.8.7) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- 1. project data check: several assignees per task
CREATE OR REPLACE FUNCTION wlf_private.ri_project_data(data jsonb, previous jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  proj_name text=btrim(coalesce(data->>'name','')); lead uuid; collaborator uuid; member_ids jsonb;
  old_members jsonb; task jsonb; old_task jsonb; tasks jsonb='[]'; task_id uuid; task_owner uuid; task_owners jsonb; extra uuid;
  task_name text; task_progress integer; task_status text; start_date date; end_date date;
  task_start date; task_end date;
begin
  if jsonb_typeof(data) is distinct from 'object' or octet_length(data::text)>65000 or length(proj_name) not between 1 and 180
      or coalesce(data->>'impact','') not in ('Product Development','Process Improvement','Business Development')
      or coalesce(data->>'status','') not in ('In Progress','On Hold','Done','Cancelled') then
    raise exception 'Check the project name, impact type and status.';
  end if;
  start_date=nullif(data->>'start','')::date; end_date=nullif(data->>'end','')::date;
  if start_date is null or end_date is null or start_date>end_date then raise exception 'Select valid project dates'; end if;
  lead=nullif(data->>'lead','')::uuid;
  if lead is null or (not wlf_private.ri_person_allowed(lead) and lead::text is distinct from previous->>'lead') then
    raise exception 'Choose a project lead with access.';
  end if;
  member_ids=coalesce(data->'collaborators','[]'); old_members=coalesce(previous->'collaborators','[]');
  if jsonb_typeof(member_ids)<>'array' or jsonb_array_length(member_ids)>50
     or (select count(distinct value) from jsonb_array_elements_text(member_ids))<>jsonb_array_length(member_ids) then
    raise exception 'Choose up to 50 distinct collaborators.';
  end if;
  for collaborator in select value::uuid from jsonb_array_elements_text(member_ids) loop
    if collaborator is null or collaborator=lead or
      (not wlf_private.ri_person_allowed(collaborator) and not (old_members ? collaborator::text)) then
      raise exception 'Choose collaborators with project access who are different from the lead.';
    end if;
  end loop;
  if jsonb_typeof(data->'tasks') is distinct from 'array' or jsonb_array_length(data->'tasks')>150 then
    raise exception 'A project can contain up to 150 tasks.';
  end if;
  for task in select value from jsonb_array_elements(data->'tasks') loop
    task_id=(task->>'id')::uuid; task_name=btrim(coalesce(task->>'name',''));
    task_owner=nullif(task->>'owner','')::uuid;
    task_progress=(task->>'progress')::integer; task_status=task->>'status';
    task_start=nullif(task->>'start','')::date; task_end=nullif(task->>'end','')::date;
    select t into old_task from jsonb_array_elements(coalesce(previous->'tasks','[]')) t where t->>'id'=task_id::text;
    -- v2.8.8: a task can have more than one assignee: the first stays in "owner", the others are in "owners"
    task_owners=coalesce(task->'owners','[]'::jsonb);
    if jsonb_typeof(task_owners)<>'array' or jsonb_array_length(task_owners)>10
       or (select count(distinct value) from jsonb_array_elements_text(task_owners))<>jsonb_array_length(task_owners) then
      raise exception 'A task can have up to 10 different assignees.';
    end if;
    for extra in select value::uuid from jsonb_array_elements_text(task_owners) loop
      if extra is null or extra is not distinct from task_owner
         or (coalesce(old_task->'owners','[]'::jsonb) ? extra::text) is not true and (
              not wlf_private.ri_person_allowed(extra) or (extra<>lead and not (member_ids ? extra::text))) then
        raise exception 'Check the task Assignees (project lead or collaborators).';
      end if;
    end loop;
    if task_id is null or tasks @> jsonb_build_array(jsonb_build_object('id',task_id))
      or length(task_name) not between 1 and 180 or task_start is null or task_end is null or task_start>task_end
      or task_progress is null or task_progress not between 0 and 100
      or coalesce(task_status,'') not in ('Pending','In Progress','On Hold','Done','Cancelled')
      or (task_owner is not null and not wlf_private.ri_person_allowed(task_owner)
          and task_owner::text is distinct from old_task->>'owner')
      or (task_owner is null and old_task is null)
      or (task_owner is not null and task_owner<>lead and not (member_ids ? task_owner::text)
          and task_owner::text is distinct from old_task->>'owner') then
      raise exception 'Check the task name, dates, progress, status and Assignee (project lead or a collaborator).';
    end if;
    tasks=tasks||jsonb_build_array(jsonb_build_object('id',task_id,'name',task_name,'owner',coalesce(task_owner::text,''),'owners',task_owners,
      'start',task_start,'end',task_end,'status',task_status,'progress',task_progress));
  end loop;
  return jsonb_build_object('name',proj_name,'lead',lead,'collaborators',member_ids,'start',start_date,'end',end_date,
    'impact',data->>'impact','status',data->>'status','brief',left(coalesce(data->>'brief',''),4000),
    'financial',coalesce((data->>'financial')::boolean,false),'documentation',coalesce((data->>'documentation')::boolean,false),
    'tasks',tasks);
end
$function$;

-- ---------------------------------------------------------------- 2. rpc layer
-- ---------------------------------------------------------------- Technical Support: live status of every section (counts only, no request details)
create or replace function wlf_private.support_overview() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not wlf_private.approved() then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
  if not exists(select 1 from wlf_private.support_teams() t where wlf_private.team(t.id)) then
    return jsonb_build_object('sections','{}'::jsonb);
  end if;
  return jsonb_build_object('sections',coalesce((
    select jsonb_object_agg(t.id,jsonb_build_object(
      'unsolved',(select count(*) from public.wlf_requests r where r.category=t.id and r.deleted_at is null and r.status<>'Solved'),
      'working',(select count(*) from public.wlf_requests r where r.category=t.id and r.deleted_at is null and r.status='Received')))
    from wlf_private.support_teams() t),'{}'::jsonb));
end
$$;
revoke all on function wlf_private.support_overview() from public, anon, authenticated;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v288(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v288;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  if a='getSupportOverview' then
    return wlf_private.support_overview();
  end if;
  result := wlf_private.rpc_before_v288(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.8.8');
  end if;
  if a='getSupportReport' and jsonb_typeof(result->'tickets')='array' then
    result := jsonb_set(result,'{tickets}',coalesce((
      select jsonb_agg(t || jsonb_build_object('durationMinutes',q.duration_minutes,'hardwareIssue',q.hardware_issue) order by o)
        from jsonb_array_elements(result->'tickets') with ordinality z(t,o)
        left join public.wlf_requests q on q.id::text=t->>'id'),'[]'::jsonb));
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v288(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';

commit;

select to_regprocedure('wlf_private.rpc_before_v288(text,jsonb)') is not null as v288_ready,
       position('task_owners' in pg_get_functiondef('wlf_private.ri_project_data(jsonb,jsonb)'::regprocedure))>0 as multi_assignee;
