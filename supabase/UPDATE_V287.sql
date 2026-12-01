-- =====================================================================
-- WLF Electrical Solution v2.8.7
--   * Technical Support: Installation "PM" becomes an "Area" dropdown (East, West), like Commissioning. Earlier requests keep their PM.
--   * QMS lift record: every history entry (created / edited) now also keeps the Employee ID of the person, so the printed QMS PDF can show
--     "QC checked by" (the person who first entered the lift) and everyone who updated it later, each with name, ID, date and time.
--     Older history entries get the Employee ID filled in once, when the name matches exactly one account.
--   * User Management: who is online right now. The app's existing 1-minute check also notes "last seen" (one tiny write per user per 2 minutes).
--       Only the Super Admin can read it.
-- Needs UPDATE_V286.sql (v2.8.6). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v286(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V286.sql (v2.8.6) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- 1. Installation: PM -> Area (East, West)
do $forms$
declare
  r record; f jsonb; nf jsonb; area jsonb;
begin
  for r in select category, schema from public.wlf_forms where category='installation' loop
    f := r.schema->'fields';
    if f is null or jsonb_typeof(f)<>'array' then continue; end if;
    if exists(select 1 from jsonb_array_elements(f) x where x->>'id'='area') then continue; end if;
    if not exists(select 1 from jsonb_array_elements(f) x where x->>'id'='pm') then continue; end if;
    area := jsonb_build_object('id','area','label','Area','type','select','required',true,'autoFill','','help','','options','["East","West"]'::jsonb);
    nf := (select jsonb_agg(case when x->>'id'='pm' then area else x end order by o)
             from jsonb_array_elements(f) with ordinality z(x,o));
    update public.wlf_forms set schema=jsonb_set(schema,'{fields}',nf), revision=revision+1 where category='installation';
  end loop;
end $forms$;

-- ---------------------------------------------------------------- 2. QMS history keeps the person's Employee ID
create or replace function wlf_private.qms_stamp_history() returns trigger
language plpgsql security definer set search_path='' as $$
declare u public.wlf_profiles; n integer; o integer; last jsonb;
begin
  n := jsonb_array_length(coalesce(new.history,'[]'::jsonb));
  o := case when tg_op='UPDATE' then jsonb_array_length(coalesce(old.history,'[]'::jsonb)) else 0 end;
  if n>o and n>0 then
    u := wlf_private.me();
    last := new.history->(n-1);
    if u.id is not null and not (last ? 'emp') then
      last := last || jsonb_build_object('byId',u.id,'emp',coalesce(u.employee_id,''),'section',coalesce(u.section,''));
      new.history := jsonb_set(new.history,array[(n-1)::text],last);
    end if;
  end if;
  return new;
end
$$;
revoke all on function wlf_private.qms_stamp_history() from public, anon, authenticated;
drop trigger if exists qms_stamp_history on wlf_private.qms_lifts;
create trigger qms_stamp_history before insert or update on wlf_private.qms_lifts
  for each row execute function wlf_private.qms_stamp_history();

-- one-time fill of the older entries: the creator by account, other entries only when the name matches exactly one account
do $fill$
declare r record; ev jsonb; idx integer; out jsonb; p record; cnt integer;
begin
  for r in select id, created_by, history from wlf_private.qms_lifts
            where jsonb_typeof(history)='array' and exists(select 1 from jsonb_array_elements(history) e where not (e ? 'emp')) loop
    out := '[]'::jsonb; idx := 0;
    for ev in select e from jsonb_array_elements(r.history) e loop
      if not (ev ? 'emp') then
        if idx=0 and ev->>'action'='created' then
          select * into p from public.wlf_profiles where id=r.created_by;
          if found then ev := ev || jsonb_build_object('byId',p.id,'emp',coalesce(p.employee_id,''),'section',coalesce(p.section,'')); end if;
        else
          select count(*) into cnt from public.wlf_profiles where coalesce(nullif(name,''),email)=ev->>'by';
          if cnt=1 then
            select * into p from public.wlf_profiles where coalesce(nullif(name,''),email)=ev->>'by';
            ev := ev || jsonb_build_object('byId',p.id,'emp',coalesce(p.employee_id,''),'section',coalesce(p.section,''));
          end if;
        end if;
      end if;
      out := out || jsonb_build_array(ev); idx := idx+1;
    end loop;
    update wlf_private.qms_lifts set history=out where id=r.id;
  end loop;
end $fill$;

-- ---------------------------------------------------------------- 3. online presence
create table if not exists wlf_private.presence(
  profile uuid primary key references public.wlf_profiles(id) on delete cascade,
  seen_at timestamptz not null default now()
);
revoke all on table wlf_private.presence from public, anon, authenticated;

create or replace function wlf_private.touch_presence() returns void
language plpgsql security definer set search_path='' as $$
declare uid uuid := auth.uid();
begin
  if uid is null then return; end if;
  insert into wlf_private.presence(profile,seen_at) values(uid,now())
    on conflict (profile) do update set seen_at=now() where wlf_private.presence.seen_at < now() - interval '2 minutes';
end
$$;
revoke all on function wlf_private.touch_presence() from public, anon, authenticated;

create or replace function wlf_private.online_presence() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not wlf_private.super() then raise exception 'Only the Super Admin can see who is online.'; end if;
  return jsonb_build_object(
    'windowMinutes',5,
    'total',(select count(*) from public.wlf_profiles where status='Approved'),
    'online',(select count(*) from wlf_private.presence z join public.wlf_profiles p on p.id=z.profile
               where p.status='Approved' and z.seen_at > now() - interval '5 minutes'),
    'seen',coalesce((select jsonb_object_agg(p.email,z.seen_at) from wlf_private.presence z join public.wlf_profiles p on p.id=z.profile),'{}'::jsonb));
end
$$;
revoke all on function wlf_private.online_presence() from public, anon, authenticated;

-- ---------------------------------------------------------------- 4. rpc layer
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v287(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v287;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  if a='getOnlinePresence' then
    return wlf_private.online_presence();
  end if;
  result := wlf_private.rpc_before_v287(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.8.7');
  end if;
  if a in ('getSession','getSupportSummary') then
    perform wlf_private.touch_presence();
  end if;
  if a in ('getQmsLift','saveQmsLift') and jsonb_typeof(result)='object' and result ? 'id' then
    result := result || jsonb_build_object('createdEmp',coalesce((
      select p.employee_id from wlf_private.qms_lifts l join public.wlf_profiles p on p.id=l.created_by
       where l.id=(result->>'id')::uuid),''));
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v287(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';

commit;

select to_regprocedure('wlf_private.rpc_before_v287(text,jsonb)') is not null as v287_ready,
       exists(select 1 from public.wlf_forms w where w.category='installation'
              and exists(select 1 from jsonb_array_elements(w.schema->'fields') f where f->>'id'='area')) as installation_area;
