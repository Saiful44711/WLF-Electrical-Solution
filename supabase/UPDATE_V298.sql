-- =====================================================================
-- WLF Electrical Solution v2.9.8
--   * QMS Input drafts: a lift can be entered in parts (for example during the Q3 checks).
--     "Save draft" keeps what is entered so far; anyone with the QMS Input tick can open the draft
--     and continue. Only one draft per Lift ID. A draft is not a lift record: it gets no serial
--     number and is not in QMS Data, the dashboards, Excel or the backups.
--   * "Save lift record" (the final submit) gives the one serial number and removes the draft.
--   * Drafts older than 30 days are marked red; the Super Admin can delete a draft (action log).
--   * Draft saves keep no history. After the final submit every edit is recorded as before.
--   * Every earlier record keeps its data. Re-runnable.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v297(text,jsonb)') is null then
    raise exception 'apply UPDATE_V297.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. drafts
create table if not exists wlf_private.qms_drafts(
  id uuid primary key default gen_random_uuid(),
  lift_key text not null unique check (length(lift_key) between 1 and 80),
  lift_id text not null check (length(btrim(lift_id)) between 1 and 80),
  project text not null default '' check (length(project)<=180),
  data jsonb not null default '{}' check (jsonb_typeof(data)='object'),
  serials jsonb not null default '{}' check (jsonb_typeof(serials)='object'),
  created_by uuid,
  created_name text not null default '',
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_name text not null default '',
  updated_at timestamptz not null default now(),
  revision integer not null default 1
);
alter table wlf_private.qms_drafts enable row level security;
revoke all on wlf_private.qms_drafts from public, anon, authenticated;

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
$$;

-- ---------------------------------------------------------------- 2. RPC wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v298(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v298;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  u public.wlf_profiles;
  d wlf_private.qms_drafts;
  other wlf_private.qms_drafts;
  result jsonb;
  lid text; k text; who text; incoming jsonb; kept jsonb; body jsonb;
begin
  if a in ('getQmsDrafts','getQmsDraft','saveQmsDraft','deleteQmsDraft') then
    if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid request.'; end if;
    u := wlf_private.me();
    if u.id is null or u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
    if a='deleteQmsDraft' then
      if u.role is distinct from 'Super Admin' then raise exception 'Only the Super Admin can delete a draft.'; end if;
    elsif not wlf_private.hw_has('qms:components') then
      raise exception 'QMS access required.';
    end if;
    who := coalesce(nullif(u.name,''),u.email,'');

    if a='getQmsDrafts' then
      return jsonb_build_object('rows',coalesce((select jsonb_agg(wlf_private.qms_draft_row(x,false) order by x.updated_at desc)
        from wlf_private.qms_drafts x),'[]'::jsonb),'canDelete',u.role='Super Admin');
    end if;

    if a='getQmsDraft' then
      select * into d from wlf_private.qms_drafts where id=nullif(p->>'id','')::uuid;
      if not found then raise exception 'This draft is no longer there. It may have been submitted or deleted.'; end if;
      return wlf_private.qms_draft_row(d,true);
    end if;

    if a='deleteQmsDraft' then
      delete from wlf_private.qms_drafts where id=nullif(p->>'id','')::uuid returning * into d;
      if not found then raise exception 'This draft is no longer there.'; end if;
      insert into wlf_private.admin_log(actor,actor_name,action,detail)
        values(u.id,who,'deleteQmsDraft',jsonb_build_object('liftId',d.lift_id,'project',d.project,'startedBy',d.created_name));
      return jsonb_build_object('ok',true,'liftId',d.lift_id);
    end if;

    -- saveQmsDraft
    lid := btrim(coalesce(p->>'liftId',''));
    if lid='' then raise exception 'Enter the Lift ID first. A draft is kept per Lift ID.'; end if;
    if length(lid)>80 then raise exception 'The Lift ID is too long.'; end if;
    k := lower(lid);
    body := coalesce(p->'data','{}'::jsonb);
    if jsonb_typeof(body)<>'object' then raise exception 'Invalid draft.'; end if;
    if octet_length(body::text)>300000 then raise exception 'The draft is too large.'; end if;
    incoming := coalesce(body->'serials','{}'::jsonb);
    if jsonb_typeof(incoming)<>'object' then incoming := '{}'; end if;
    incoming := coalesce((select jsonb_object_agg(e.key,left(btrim(e.value#>>'{}'),200)) from jsonb_each(incoming) e
      where jsonb_typeof(e.value)='string' and btrim(e.value#>>'{}')<>''),'{}'::jsonb);
    body := body - 'serials' - 'serialsHidden' - 'draftId' - 'draftRevision' - 'draftInfo';
    if exists(select 1 from wlf_private.qms_lifts q where lower(btrim(q.lift_id))=k and q.deleted_at is null) then
      raise exception 'Lift ID % is already saved as a lift record. Open it in QMS Data to change it.', lid;
    end if;
    if nullif(p->>'id','') is not null then
      select * into d from wlf_private.qms_drafts where id=(p->>'id')::uuid for update;
      if not found then raise exception 'This draft is no longer there. It may have been submitted or deleted. Save it again as a new draft.'; end if;
      if d.revision is distinct from (p->>'revision')::integer then
        raise exception 'CONFLICT: Someone else saved this draft after you opened it. Open the draft again and add your entries.';
      end if;
    end if;
    select * into other from wlf_private.qms_drafts where lift_key=k and (d.id is null or id<>d.id);
    if found then
      raise exception 'DRAFT_EXISTS:%: A draft for Lift ID % already exists (started by %). Open that draft from the list.', other.id, other.lift_id, coalesce(nullif(other.created_name,''),'someone');
    end if;
    -- a user who may not see serial numbers keeps the saved ones; what they type is added
    kept := case when d.id is null then '{}'::jsonb when wlf_private.hw_has('qms:serials') then '{}'::jsonb else d.serials end;
    if d.id is null then
      insert into wlf_private.qms_drafts(lift_key,lift_id,project,data,serials,created_by,created_name,updated_by,updated_name)
        values(k,lid,left(btrim(coalesce(p->>'project','')),180),body,incoming,u.id,who,u.id,who) returning * into d;
    else
      update wlf_private.qms_drafts set lift_key=k,lift_id=lid,project=left(btrim(coalesce(p->>'project','')),180),data=body,
        serials=kept||incoming,updated_by=u.id,updated_name=who,updated_at=now(),revision=revision+1
        where id=d.id returning * into d;
    end if;
    return wlf_private.qms_draft_row(d,false);
  end if;

  -- final submit of a draft: the serial numbers saved in the draft that this user cannot see are put back
  if a='saveQmsLift' and jsonb_typeof(p)='object' and nullif(p->>'draftId','') is not null and not wlf_private.hw_has('qms:serials') then
    select q.serials into kept from wlf_private.qms_drafts q where q.id=(p->>'draftId')::uuid;
    if kept is not null and kept<>'{}'::jsonb then
      args := jsonb_set(args,'{0,serials}',kept||coalesce((select jsonb_object_agg(e.key,e.value) from jsonb_each(coalesce(p->'serials','{}')) e
        where jsonb_typeof(e.value)='string' and btrim(e.value#>>'{}')<>''),'{}'::jsonb));
    end if;
  end if;

  result := wlf_private.rpc_before_v298(a,args);

  if a='saveQmsLift' and jsonb_typeof(result)='object' and result ? 'liftId' then
    -- the lift is a record now: its draft (and any other draft of the same Lift ID) is no longer needed
    delete from wlf_private.qms_drafts where lift_key=lower(btrim(result->>'liftId'))
      or (nullif(p->>'draftId','') is not null and id=(p->>'draftId')::uuid);
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('build','2.9.8');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.qms_draft_row(wlf_private.qms_drafts,boolean) from public, anon, authenticated;
revoke all on function wlf_private.rpc_before_v298(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
alter function wlf_private.rpc(text,jsonb) set jit = 'off';

-- ---------------------------------------------------------------- 3. version on the report status (System status card)
do $r$ begin
  if to_regprocedure('public.wlf_report_admin_before_v298(text,uuid,jsonb)') is null then
    alter function public.wlf_report_admin(text,uuid,jsonb) rename to wlf_report_admin_before_v298;
  end if;
end $r$;

create or replace function public.wlf_report_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare out jsonb;
begin
  out := public.wlf_report_admin_before_v298(action,actor,payload);
  if action='status' and jsonb_typeof(out)='object' then
    out := out||jsonb_build_object('build','2.9.8');
  end if;
  return out;
end
$$;
alter function public.wlf_report_admin(text,uuid,jsonb) set jit = 'off';
revoke all on function public.wlf_report_admin_before_v298(text,uuid,jsonb) from public, anon, authenticated, service_role;
revoke all on function public.wlf_report_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_report_admin(text,uuid,jsonb) to service_role;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v298(text,jsonb)') is not null as v298_ready,
       to_regclass('wlf_private.qms_drafts') is not null as qms_drafts_ready;
