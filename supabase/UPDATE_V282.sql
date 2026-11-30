-- =====================================================================
-- WLF Electrical Solution v2.8.2
--   * QMS serial number is tied to the Lift ID for good: a lift that is deleted and entered again with the same Lift ID gets the SAME serial.
--   * New "This is a test entry" tick in QMS Input: a test entry gets no serial number and uses up no number.
--   * One-time clean-up: Lift ID 312743 becomes serial ...2035 (production date + 2035), every other lift saved so far is marked as a test entry
--     (its serial is removed) and the next real lift gets ...2036.
-- Needs UPDATE_V281.sql (v2.8.1). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v281(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V281.sql (v2.8.1) first. Nothing was changed.';
  end if;
end $pre$;

alter table wlf_private.qms_lift_extra add column if not exists is_test boolean not null default false;

create table if not exists wlf_private.qms_serial_keys(
  lift_key text primary key,
  seq bigint not null unique,
  serial text not null unique,
  created_at timestamptz not null default now()
);
alter table wlf_private.qms_serial_keys enable row level security;
revoke all on wlf_private.qms_serial_keys from public, anon, authenticated;

-- the serial is no longer handed out the moment a row is inserted (the save call decides: test entries get none)
drop trigger if exists wlf_qms_serial on wlf_private.qms_lifts;

-- ---------------------------------------------------------------- one-time clean-up
do $m$
declare q wlf_private.qms_lifts;
begin
  perform pg_advisory_xact_lock(hashtextextended('wlf-qms-serial',0));
  if not exists(select 1 from wlf_private.qms_serial_keys) then
    if exists(select 1 from wlf_private.qms_lifts) then
      select * into q from wlf_private.qms_lifts where lower(btrim(lift_id))='312743' order by (deleted_at is null) desc, created_at limit 1;
      if not found then
        raise exception 'STOP: Lift ID 312743 was not found, so the serial numbers were not changed. Nothing was changed.';
      end if;
      insert into wlf_private.qms_lift_extra(lift_id,is_test)
        select x.id,true from wlf_private.qms_lifts x where x.id<>q.id
        on conflict (lift_id) do update set is_test=true;
      insert into wlf_private.qms_lift_extra(lift_id,is_test) values(q.id,false)
        on conflict (lift_id) do update set is_test=false;
      insert into wlf_private.qms_serial_keys(lift_key,seq,serial)
        values('312743',2035,to_char(coalesce(q.delivery_date,current_date),'YYMMDD')||'2035');
    end if;
    delete from wlf_private.qms_lift_serial;
    perform setval('wlf_private.qms_serial_seq',2035,true);
  end if;
end $m$;

-- ---------------------------------------------------------------- serial helpers
create or replace function wlf_private.qms_serial_of(lid text) returns text
language sql stable security definer set search_path='' as $$
  select coalesce((select s.serial from wlf_private.qms_serial_keys s where s.lift_key=lower(btrim(coalesce(lid,'')))),'')
$$;

create or replace function wlf_private.qms_serial_issue(p_id uuid) returns text
language plpgsql security definer set search_path='' as $$
declare q wlf_private.qms_lifts; k text; s text; n bigint;
begin
  select * into q from wlf_private.qms_lifts where id=p_id;
  if not found then return ''; end if;
  k := lower(btrim(q.lift_id));
  select serial into s from wlf_private.qms_serial_keys where lift_key=k;
  if s is not null then return s; end if;
  perform pg_advisory_xact_lock(hashtextextended('wlf-qms-serial',0));
  select serial into s from wlf_private.qms_serial_keys where lift_key=k;
  if s is not null then return s; end if;
  n := nextval('wlf_private.qms_serial_seq');
  s := wlf_private.qms_serial_text(q.delivery_date,n);
  insert into wlf_private.qms_serial_keys(lift_key,seq,serial) values(k,n,s);
  return s;
end
$$;

-- ---------------------------------------------------------------- lift view
do $r$ begin
  if to_regprocedure('wlf_private.qms_lift_view_before_v282(wlf_private.qms_lifts,boolean)') is null then
    alter function wlf_private.qms_lift_view(wlf_private.qms_lifts,boolean) rename to qms_lift_view_before_v282;
  end if;
end $r$;
create or replace function wlf_private.qms_lift_view(r wlf_private.qms_lifts, detailed boolean) returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.qms_lift_view_before_v282(r,detailed)||jsonb_build_object(
    'qmsSerial',wlf_private.qms_serial_of(r.lift_id),
    'isTest',coalesce((select e.is_test from wlf_private.qms_lift_extra e where e.lift_id=r.id),false))
$$;

-- ---------------------------------------------------------------- API wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v282(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v282;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb; p jsonb := coalesce(args->0,'{}'::jsonb); is_t boolean; oldk text; newk text; lid uuid; ser text;
begin
  if a='saveQmsLift' then
    if p ? 'extra' and jsonb_typeof(p->'extra')='object' then is_t := coalesce(p->'extra'->>'isTest','')='true'; end if;
    if coalesce(p->>'id','') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      select lower(btrim(lift_id)) into oldk from wlf_private.qms_lifts where id=(p->>'id')::uuid;
    end if;
    newk := lower(btrim(coalesce(p->>'liftId','')));
    if is_t is true and exists(select 1 from wlf_private.qms_serial_keys where lift_key in (newk,coalesce(oldk,newk))) then
      raise exception 'This Lift ID already has a QMS serial number, so it cannot be a test entry.';
    end if;
  end if;
  result := wlf_private.rpc_before_v282(a,args);
  if a='saveQmsLift' and jsonb_typeof(result)='object' and result ? 'id' then
    lid := (result->>'id')::uuid;
    if is_t is not null then
      insert into wlf_private.qms_lift_extra(lift_id,is_test) values(lid,is_t)
        on conflict (lift_id) do update set is_test=excluded.is_test;
    else
      is_t := coalesce((select e.is_test from wlf_private.qms_lift_extra e where e.lift_id=lid),false);
    end if;
    -- a renamed Lift ID keeps its serial
    if not is_t and oldk is not null and oldk<>newk
       and exists(select 1 from wlf_private.qms_serial_keys where lift_key=oldk)
       and not exists(select 1 from wlf_private.qms_serial_keys where lift_key=newk) then
      update wlf_private.qms_serial_keys set lift_key=newk where lift_key=oldk;
    end if;
    ser := case when is_t then '' else wlf_private.qms_serial_issue(lid) end;
    result := result||jsonb_build_object('qmsSerial',case when is_t then wlf_private.qms_serial_of(newk) else ser end,'isTest',is_t);
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.8.2');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v282(text,jsonb), wlf_private.qms_lift_view_before_v282(wlf_private.qms_lifts,boolean),
  wlf_private.qms_serial_of(text), wlf_private.qms_serial_issue(uuid) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';

commit;

select to_regprocedure('wlf_private.rpc_before_v282(text,jsonb)') is not null as v282_ready,
  (select serial from wlf_private.qms_serial_keys where lift_key='312743') as serial_312743,
  (select count(*) from wlf_private.qms_serial_keys) as serials_given,
  (select count(*) from wlf_private.qms_lift_extra where is_test) as test_entries;
