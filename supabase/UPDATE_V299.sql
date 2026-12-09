-- =====================================================================
-- WLF Electrical Solution v2.9.9
--   1. Auto check from Troubleshooting: a support request whose Problem Category is
--      "MOT drive Error", "NICE3000+ drive error" or "MOTCUBE drive error" gets the
--      solution steps of that error (and NICE3000+ subcode) in the chat, one step at a time,
--      in Bangla (English where no current Bangla text exists). The requester answers
--      "OK, next step" or "This fixed it". The request is never closed by itself.
--      The steps are copied when the request is submitted, so later Troubleshooting
--      edits apply to new requests. R&I writing in the chat stops the auto check.
--   2. QMS: a serial number already used in another lift record gives a warning
--      (the user can fix it or save anyway).
--   3. Damage Demand: the items fitted in the lift (QMS record) can be picked; the
--      item's serial number is kept with the demand item.
--   Every earlier record keeps its data. Re-runnable.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v298(text,jsonb)') is null then
    raise exception 'apply UPDATE_V298.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. Troubleshooting text, with the Bangla freshness rule of the app
-- FNV-1a 32-bit over the UTF-8 JSON text, the same as TroubleCore.fp in the browser
create or replace function wlf_private.tb_fp(t text) returns text
language plpgsql immutable set search_path='' as $$
declare b bytea := convert_to(coalesce(t,''),'UTF8'); h bigint := 2166136261; i integer;
begin
  for i in 0..length(b)-1 loop
    h := ((h # get_byte(b,i)) * 16777619) % 4294967296;
  end loop;
  return lpad(to_hex(h),8,'0');
end
$$;

create or replace function wlf_private.tb_json(v jsonb) returns text
language sql immutable set search_path='' as $$
  -- compact JSON like JSON.stringify for strings and (nested) arrays of strings
  select case jsonb_typeof(v)
    when 'string' then to_json(v#>>'{}')::text
    when 'array' then '['||coalesce((select string_agg(wlf_private.tb_json(e),',' order by o) from jsonb_array_elements(v) with ordinality x(e,o)),'')||']'
    when 'null' then '""'
    else coalesce(v::text,'""') end
$$;

create or replace function wlf_private.tb_lines(v jsonb) returns jsonb
language sql immutable set search_path='' as $$
  select coalesce((select jsonb_agg(to_jsonb(left(btrim(e#>>'{}'),1800)) order by o)
    from jsonb_array_elements(case when jsonb_typeof(v)='array' then v else '[]'::jsonb end) with ordinality x(e,o)
    where jsonb_typeof(e)='string' and btrim(e#>>'{}')<>''),'[]'::jsonb)
$$;

-- the steps of one error (and subcode) for the auto check: {code, sub, title, steps:[...]}
create or replace function wlf_private.autocheck_plan(ctl text, code text, sub text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  c jsonb; b jsonb; s_en jsonb; s_bn jsonb; steps jsonb; title text; src jsonb;
begin
  select t.content into c from public.wlf_troubleshooting t
   where t.controller=ctl and not t.deleted and coalesce(t.content->>'kind','')<>'procedure'
     and lower(coalesce(t.content->>'code',t.option_key))=lower(code)
   order by t.id limit 1;
  if c is null then return null; end if;
  b := case when jsonb_typeof(c->'bn')='object' then c->'bn' end;
  src := coalesce(b->'src','{}'::jsonb);
  if nullif(sub,'') is not null then
    select e into s_en from jsonb_array_elements(coalesce(c->'subcodes','[]')) e where e->>'code'=sub limit 1;
    if s_en is null then return null; end if;
    select e into s_bn from jsonb_array_elements(coalesce(b->'subcodes','[]')) e where e->>'code'=sub limit 1;
    -- Bangla only while its English source is unchanged
    if s_bn is not null and jsonb_array_length(wlf_private.tb_lines(s_bn->'solution'))>0
       and (src->'sub'->>sub is null or src->'sub'->>sub = wlf_private.tb_fp(wlf_private.tb_json(jsonb_build_array(coalesce(s_en->>'description',''),coalesce(s_en->'solution','[]')))))
    then steps := wlf_private.tb_lines(s_bn->'solution'); title := coalesce(nullif(s_bn->>'description',''),s_en->>'description');
    else steps := wlf_private.tb_lines(s_en->'solution'); title := s_en->>'description';
    end if;
  else
    if b is not null and jsonb_array_length(wlf_private.tb_lines(b->'solution'))>0
       and (src->>'s' is null or src->>'s' = wlf_private.tb_fp(wlf_private.tb_json(coalesce(c->'solution','[]')))) then
      steps := wlf_private.tb_lines(b->'solution');
    elsif jsonb_array_length(coalesce(c->'checks','[]'))>0 then
      steps := coalesce((select jsonb_agg(to_jsonb(left(btrim(coalesce(k->>'cause','')||case when jsonb_array_length(coalesce(k->'solution','[]'))>0
                  then ' | '||(select string_agg(x#>>'{}',' ' order by o) from jsonb_array_elements(k->'solution') with ordinality y(x,o)) else '' end),1800)) order by n)
               from jsonb_array_elements(c->'checks') with ordinality z(k,n)),'[]'::jsonb);
    else
      steps := wlf_private.tb_lines(c->'solution');
    end if;
    title := case when b is not null and nullif(b->>'description','') is not null
                   and (src->>'d' is null or src->>'d' = wlf_private.tb_fp(wlf_private.tb_json(to_jsonb(coalesce(c->>'description','')))))
                  then b->>'description' else c->>'description' end;
  end if;
  if jsonb_array_length(coalesce(steps,'[]'))=0 then return null; end if;
  return jsonb_build_object('code',coalesce(c->>'code',code),'sub',nullif(sub,''),'title',coalesce(title,''),'steps',steps);
end
$$;

-- ---------------------------------------------------------------- 2. auto check state per request
create table if not exists wlf_private.support_autocheck(
  request_id uuid primary key references public.wlf_requests(id) on delete cascade,
  controller text not null,
  code text not null,
  sub text,
  title text not null default '',
  steps jsonb not null check (jsonb_typeof(steps)='array'),
  step integer not null default 0,
  state text not null default 'run' check (state in ('run','done','fixed','stopped')),
  fixed_step integer,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table wlf_private.support_autocheck enable row level security;
revoke all on wlf_private.support_autocheck from public, anon, authenticated;

create or replace function wlf_private.autocheck_json(a wlf_private.support_autocheck, viewer uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select case when a.request_id is null then null else jsonb_strip_nulls(jsonb_build_object(
    'state',a.state,'step',a.step,'total',jsonb_array_length(a.steps),'code',a.code,'sub',a.sub,'controller',a.controller,
    'fixedStep',a.fixed_step,
    'fixedText',case when a.state='fixed' then a.steps->>a.fixed_step end,
    'canAnswer',a.state='run' and exists(select 1 from public.wlf_requests r where r.id=a.request_id and r.created_by=viewer
                    and r.deleted_at is null and r.status not in ('Solved','Not Solved','Cancelled','Hold','Under Observation')))) end
$$;

create or replace function wlf_private.autocheck_say(rid uuid, txt text) returns void
language sql volatile security definer set search_path='' as $$
  insert into wlf_private.support_chat(request_id,author,author_name,body) values(rid,null,'Auto check (Troubleshooting)',left(txt,2000));
$$;

create or replace function wlf_private.autocheck_notify(r public.wlf_requests, p_title text, p_body text) returns void
language plpgsql volatile security definer set search_path='' as $$
begin
  if r.assigned_to is not null then
    perform wlf_private.push_enqueue(r.assigned_to,p_title,p_body,'./');
  else
    perform wlf_private.push_enqueue(p.id,p_title,p_body,'./') from public.wlf_profiles p
     where p.section='R&I Electrical' and p.status='Approved' and p.auth_user_id is not null and p.id<>r.created_by;
  end if;
end
$$;

-- start the auto check of a freshly submitted request
create or replace function wlf_private.autocheck_start(rid uuid) returns void
language plpgsql volatile security definer set search_path='' as $$
declare r public.wlf_requests; ctl text; raw text; code text; sub text; plan jsonb; n integer;
begin
  select * into r from public.wlf_requests where id=rid and deleted_at is null;
  if not found then return; end if;
  ctl := case coalesce(r.values->>'problem_category','')
           when 'MOT drive Error' then 'MOT' when 'NICE3000+ drive error' then 'NICE3000+' when 'MOTCUBE drive error' then 'MOTCUBE' end;
  if ctl is null then return; end if;
  raw := btrim(coalesce(r.values->>'problem_sub',''));
  if raw='' then return; end if;
  code := btrim(split_part(raw,'·',1));
  sub := nullif(btrim(regexp_replace(split_part(raw,'·',2),'^\s*sub\s*','','i')),'');
  plan := wlf_private.autocheck_plan(ctl,code,sub);
  if plan is null then return; end if;
  n := jsonb_array_length(plan->'steps');
  insert into wlf_private.support_autocheck(request_id,controller,code,sub,title,steps)
    values(r.id,ctl,plan->>'code',plan->>'sub',plan->>'title',plan->'steps')
    on conflict (request_id) do nothing;
  if not found then return; end if;
  perform wlf_private.autocheck_say(r.id, raw||': '||coalesce(nullif(plan->>'title',''),'')||E'\n'
    ||'নিচের '||n||'টি ধাপ একটা একটা করে চেক করুন। প্রতিটা চেক করে বোতাম চাপুন।');
  perform wlf_private.autocheck_say(r.id,'ধাপ 1/'||n||': '||(plan->'steps'->>0));
end
$$;

-- ---------------------------------------------------------------- 3. the ticket / card shows the auto check
do $r$ begin
  if to_regprocedure('wlf_private.v296_note_before_v299(jsonb,uuid)') is null then
    alter function wlf_private.v296_note(jsonb,uuid) rename to v296_note_before_v299;
  end if;
end $r$;
create or replace function wlf_private.v296_note(t jsonb, viewer uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare a wlf_private.support_autocheck;
begin
  t := wlf_private.v296_note_before_v299(t,viewer);
  if jsonb_typeof(t)='object' and coalesce(t->>'id','') ~* '^[0-9a-f-]{36}$' then
    select * into a from wlf_private.support_autocheck where request_id=(t->>'id')::uuid;
    if found then t := t||jsonb_build_object('autoCheck',wlf_private.autocheck_json(a,viewer)); end if;
  end if;
  return t;
end
$$;

-- ---------------------------------------------------------------- 4. QMS: serial numbers already used in another lift
create or replace function wlf_private.qms_serial_clash(p jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  own uuid := nullif(p->>'id','')::uuid;
  old_vals text[] := '{}';
  hits jsonb := '[]'::jsonb;
  labels jsonb := '{"motor":"Motor","encoder":"Encoder","drive":"Drive","ups":"UPS","cartop":"Cartop PCB","cop":"COP PCB","copDisplay":"COP Display","avr":"AVR","battery":"Battery"}';
begin
  if own is not null then
    select coalesce(array_agg(lower(btrim(v))),'{}') into old_vals from (
      select sv v from wlf_private.qms_lifts q, jsonb_each(coalesce(q.serials,'{}')) e, regexp_split_to_table(e.value#>>'{}','\s*[,;\n]\s*') sv where q.id=own and jsonb_typeof(e.value)='string'
      union all select x->>'serial' from wlf_private.qms_lifts q, jsonb_array_elements(case when jsonb_typeof(q.parts)='array' then q.parts else '[]' end) x where q.id=own) s;
  end if;
  with mine(label,val) as (
    select coalesce(labels->>e.key,e.key), btrim(v) from jsonb_each(case when jsonb_typeof(p->'serials')='object' then p->'serials' else '{}' end) e,
           regexp_split_to_table(e.value#>>'{}','\s*[,;\n]\s*') v
     where jsonb_typeof(e.value)='string'
    union all
    select coalesce(nullif(initcap(x->>'section'),''),'Item'), btrim(coalesce(x->>'serial',''))
      from jsonb_array_elements(case when jsonb_typeof(p->'items')='array' then p->'items' else '[]' end) x),
  wanted as (
    select distinct on (lower(val)) label, val from mine
     where length(val)>=4 and lower(val) not in ('n/a','na','nil','none','null','test','not applicable','0000')
       and not (lower(val) = any(old_vals))),
  others as (
    select q.id, q.lift_id, q.project, q.created_at, lower(btrim(sv)) v
      from wlf_private.qms_lifts q, jsonb_each(coalesce(q.serials,'{}')) e, regexp_split_to_table(e.value#>>'{}','\s*[,;\n]\s*') sv
     where q.deleted_at is null and q.id is distinct from own and jsonb_typeof(e.value)='string'
       and not exists(select 1 from wlf_private.qms_lift_extra x where x.lift_id=q.id and x.is_test)
    union all
    select q.id, q.lift_id, q.project, q.created_at, lower(btrim(coalesce(x->>'serial','')))
      from wlf_private.qms_lifts q, jsonb_array_elements(case when jsonb_typeof(q.parts)='array' then q.parts else '[]' end) x
     where q.deleted_at is null and q.id is distinct from own
       and not exists(select 1 from wlf_private.qms_lift_extra y where y.lift_id=q.id and y.is_test))
  select coalesce(jsonb_agg(distinct jsonb_build_object('label',w.label,'serial',w.val,'liftId',o.lift_id,'project',o.project,'savedAt',o.created_at)),'[]'::jsonb)
    into hits from wanted w join others o on o.v=lower(w.val);
  return hits;
end
$$;

-- ---------------------------------------------------------------- 5. Damage Demand: serial number of an item, and the items fitted in the lift
alter table wlf_private.damage_items add column if not exists serial text check (serial is null or length(serial)<=80);

do $r$ begin
  if to_regprocedure('wlf_private.damage_item_json_before_v299(wlf_private.damage_items)') is null then
    alter function wlf_private.damage_item_json(wlf_private.damage_items) rename to damage_item_json_before_v299;
  end if;
end $r$;
create or replace function wlf_private.damage_item_json(i wlf_private.damage_items) returns jsonb
language sql stable set search_path='' as $$
  select wlf_private.damage_item_json_before_v299(i)||case when nullif(i.serial,'') is not null then jsonb_build_object('serial',i.serial) else '{}'::jsonb end
$$;

create or replace function wlf_private.lift_fitted_items(lid text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare q wlf_private.qms_lifts; parts jsonb; sel jsonb; out jsonb := '[]'::jsonb; sn jsonb;
begin
  select * into q from wlf_private.qms_lifts where lower(btrim(lift_id))=lower(btrim(coalesce(lid,''))) and deleted_at is null
   order by created_at desc limit 1;
  if not found then return jsonb_build_object('found',false,'items','[]'::jsonb); end if;
  sn := coalesce(q.serials,'{}'::jsonb);
  parts := wlf_private.qms_parts_open(q.parts);
  sel := wlf_private.qms_sel_open(q.selection);
  if sel is not null and jsonb_typeof(sel)='object' then
    out := out||jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('section','Motor',
      'itemName',coalesce(nullif(concat_ws(' ',nullif(sel#>>'{inputs,brand}',''),nullif(sel#>>'{inputs,model}','')),''),'Motor'),
      'itemSpec',nullif(concat_ws(' · ',nullif(sel#>>'{inputs,capacity}','')||' kg',nullif(sel#>>'{inputs,speed}','')||' m/s'),''),
      'serial',nullif(sn->>'motor',''))));
  end if;
  out := out||coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
      'section',initcap(e->>'section'),'itemName',coalesce(nullif(e->>'name',''),e->>'hardware'),'itemCode',nullif(e->>'code',''),
      'itemSpec',nullif(e->>'spec',''),'brand',nullif(e->>'brand',''),'supplier',nullif(e->>'supplier',''),'model',nullif(e->>'model',''),
      'catalogId',case when exists(select 1 from wlf_private.hw_catalogue c where c.id=nullif(e->>'catalogueId','')::uuid and c.deleted_at is null) then e->>'catalogueId' end,
      'serial',coalesce(nullif(btrim(e->>'serial'),''),case e->>'section' when 'control' then nullif(sn->>'drive','') when 'avr' then nullif(sn->>'avr','') end)))
      order by o) from jsonb_array_elements(parts) with ordinality z(e,o) where e->>'section'<>'paid'),'[]'::jsonb);
  for sel in select jsonb_build_object('section','Serial','itemName',k.label,'serial',sn->>k.key) from (values
      ('encoder','Encoder'),('ups','UPS'),('cartop','Cartop PCB'),('cop','COP PCB'),('copDisplay','COP Display'),('battery','Battery')) k(key,label)
      where nullif(btrim(coalesce(sn->>k.key,'')),'') is not null loop
    out := out||jsonb_build_array(sel);
  end loop;
  return jsonb_build_object('found',true,'liftId',q.lift_id,'project',q.project,'items',out);
end
$$;

-- ---------------------------------------------------------------- 6. RPC wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v299(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v299;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  u public.wlf_profiles;
  r public.wlf_requests;
  ac wlf_private.support_autocheck;
  result jsonb; hits jsonb; ser jsonb; x jsonb;
  n integer; i integer; info text; rid uuid;
begin
  if a in ('autoCheckAnswer','getLiftFittedItems') then
    if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid request.'; end if;
    u := wlf_private.me();
    if u.id is null or u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
  end if;

  -- the requester answers the current auto-check step
  if a='autoCheckAnswer' then
    select * into r from public.wlf_requests where id=nullif(p->>'id','')::uuid and deleted_at is null for update;
    if not found then raise exception 'Request not found'; end if;
    if r.created_by is distinct from u.id then raise exception 'Only the requester answers the auto check.'; end if;
    select * into ac from wlf_private.support_autocheck where request_id=r.id for update;
    if not found then raise exception 'This request has no auto check.'; end if;
    if ac.state<>'run' then raise exception 'The auto check of this request has ended.'; end if;
    if r.status in ('Solved','Not Solved','Cancelled','Hold','Under Observation') then raise exception 'This request is already closed.'; end if;
    if (p->>'step') is distinct from ac.step::text then raise exception 'CONFLICT: This step was already answered. The chat is refreshed.'; end if;
    n := jsonb_array_length(ac.steps);
    info := coalesce(r.reference,'')||case when coalesce(r.values->>'project','')<>'' then ' · '||(r.values->>'project') else '' end
            ||' · '||coalesce(r.values->>'problem_sub','');
    if p->>'answer'='next' then
      insert into wlf_private.support_chat(request_id,author,author_name,body) values(r.id,u.id,coalesce(nullif(u.name,''),u.email),'OK, next step');
      if ac.step+1<n then
        update wlf_private.support_autocheck set step=step+1,updated_at=now() where request_id=r.id returning * into ac;
        perform wlf_private.autocheck_say(r.id,'ধাপ '||(ac.step+1)||'/'||n||': '||(ac.steps->>ac.step));
      else
        update wlf_private.support_autocheck set step=n,state='done',updated_at=now() where request_id=r.id returning * into ac;
        perform wlf_private.autocheck_say(r.id,'সব ধাপ চেক করা হয়েছে। সমস্যা থেকে গেছে, R&I ইঞ্জিনিয়ার দেখবেন।');
        perform wlf_private.autocheck_notify(r,'Auto check finished, not fixed',info);
      end if;
    elsif p->>'answer'='fixed' then
      insert into wlf_private.support_chat(request_id,author,author_name,body) values(r.id,u.id,coalesce(nullif(u.name,''),u.email),'This fixed it');
      update wlf_private.support_autocheck set state='fixed',fixed_step=step,step=step+1,updated_at=now() where request_id=r.id returning * into ac;
      perform wlf_private.autocheck_say(r.id,'ধন্যবাদ। ধাপ '||(ac.fixed_step+1)||'-এ সমাধান হয়েছে বলে R&I-কে জানানো হয়েছে। R&I নিশ্চিত করে রিকুয়েস্ট বন্ধ করবেন।');
      perform wlf_private.autocheck_notify(r,'Auto check: fixed at step '||(ac.fixed_step+1),info);
    else
      raise exception 'Invalid answer.';
    end if;
    insert into wlf_private.support_chat_reads(profile,request_id,last_id)
      values(u.id,r.id,(select max(id) from wlf_private.support_chat where request_id=r.id))
      on conflict (profile,request_id) do update set last_id=excluded.last_id;
    return jsonb_build_object('id',r.id,'autoCheck',wlf_private.autocheck_json(ac,u.id));
  end if;

  -- the items fitted in the lift of a support request (Damage Demand picker)
  if a='getLiftFittedItems' then
    select * into r from public.wlf_requests where id=nullif(p->>'id','')::uuid and deleted_at is null;
    if not found or not wlf_private.visible(r.category,r.created_by) then raise exception 'Request not found'; end if;
    if not (u.role in ('R&I','Super Admin') or wlf_private.ri_enabled('damage:demand')) then raise exception 'Damage Demand access required.'; end if;
    return wlf_private.lift_fitted_items(r.values->>'lift');
  end if;

  -- QMS: warn before a serial number already used in another lift is saved
  if a='saveQmsLift' and jsonb_typeof(p)='object' and coalesce(p->>'allowDuplicateSerial','') is distinct from 'true'
     -- a Lift ID that is already saved gets its own message first
     and not exists(select 1 from wlf_private.qms_lifts q where lower(btrim(q.lift_id))=lower(btrim(coalesce(p->>'liftId','')))
                     and q.deleted_at is null and q.id is distinct from nullif(p->>'id','')::uuid) then
    hits := wlf_private.qms_serial_clash(p);
    if jsonb_array_length(hits)>0 then
      raise exception 'SERIAL_DUPLICATE:%', hits::text;
    end if;
  end if;

  result := wlf_private.rpc_before_v299(a,args);

  if a='createSupportRequest' and jsonb_typeof(result)='object' then
    rid := nullif(coalesce(result#>>'{ticket,id}',result->>'id'),'')::uuid;
    if rid is not null and not exists(select 1 from wlf_private.support_autocheck where request_id=rid) then
      perform wlf_private.autocheck_start(rid);
      if result ? 'ticket' and exists(select 1 from wlf_private.support_autocheck where request_id=rid) then
        result := jsonb_set(result,'{ticket}',wlf_private.v296_note(result->'ticket',(wlf_private.me()).id));
      end if;
    end if;
  elsif a='sendSupportChat' and jsonb_typeof(result)='object' then
    -- R&I (or anyone but the requester) writing in the chat takes over from the auto check
    update wlf_private.support_autocheck c set state='stopped',updated_at=now()
      from public.wlf_requests q
     where c.request_id=q.id and q.id=nullif(p->>'id','')::uuid and c.state='run' and q.created_by is distinct from (wlf_private.me()).id;
  elsif a='getSupportChat' and jsonb_typeof(result)='object' then
    select * into ac from wlf_private.support_autocheck where request_id=nullif(p->>'id','')::uuid;
    if found then
      result := result||jsonb_build_object('autoCheck',wlf_private.autocheck_json(ac,(wlf_private.me()).id));
    end if;
    result := jsonb_set(result,'{items}',coalesce((select jsonb_agg(case when (m->>'id') ~ '^[0-9]+$' and exists(select 1 from wlf_private.support_chat c where c.id=(m->>'id')::bigint and c.author is null)
       then m||'{"auto":true}'::jsonb else m end order by o) from jsonb_array_elements(coalesce(result->'items','[]')) with ordinality z(m,o)),'[]'::jsonb));
  elsif a='createDamageDemand' and jsonb_typeof(p)='object' then
    -- keep the serial number of each item picked from the lift's QMS record
    ser := jsonb_build_array(coalesce(p->>'serial',''))||coalesce((select jsonb_agg(coalesce(e->>'serial','') order by o)
             from jsonb_array_elements(case when jsonb_typeof(p->'extraItems')='array' then p->'extraItems' else '[]' end) with ordinality z(e,o)),'[]'::jsonb);
    i := 0;
    for x in select value from jsonb_array_elements(ser) loop
      i := i+1;
      if nullif(btrim(x#>>'{}'),'') is not null then
        update wlf_private.damage_items set serial=left(btrim(x#>>'{}'),80)
         where demand_id=nullif(p->>'id','')::uuid and position=i and serial is null;
      end if;
    end loop;
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('build','2.9.9');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.tb_fp(text), wlf_private.tb_json(jsonb), wlf_private.tb_lines(jsonb),
  wlf_private.autocheck_plan(text,text,text), wlf_private.autocheck_json(wlf_private.support_autocheck,uuid),
  wlf_private.autocheck_say(uuid,text), wlf_private.autocheck_notify(public.wlf_requests,text,text), wlf_private.autocheck_start(uuid),
  wlf_private.v296_note_before_v299(jsonb,uuid), wlf_private.qms_serial_clash(jsonb), wlf_private.lift_fitted_items(text),
  wlf_private.damage_item_json_before_v299(wlf_private.damage_items), wlf_private.rpc_before_v299(text,jsonb)
  from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
alter function wlf_private.rpc(text,jsonb) set jit = 'off';

-- ---------------------------------------------------------------- 7. version on the report status (System status card)
do $r$ begin
  if to_regprocedure('public.wlf_report_admin_before_v299(text,uuid,jsonb)') is null then
    alter function public.wlf_report_admin(text,uuid,jsonb) rename to wlf_report_admin_before_v299;
  end if;
end $r$;
create or replace function public.wlf_report_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare out jsonb;
begin
  out := public.wlf_report_admin_before_v299(action,actor,payload);
  if action='status' and jsonb_typeof(out)='object' then out := out||jsonb_build_object('build','2.9.9'); end if;
  return out;
end
$$;
alter function public.wlf_report_admin(text,uuid,jsonb) set jit = 'off';
revoke all on function public.wlf_report_admin_before_v299(text,uuid,jsonb) from public, anon, authenticated, service_role;
revoke all on function public.wlf_report_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_report_admin(text,uuid,jsonb) to service_role;

notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v299(text,jsonb)') is not null as v299_ready,
       to_regclass('wlf_private.support_autocheck') is not null as auto_check_ready,
       (select count(*) from public.wlf_troubleshooting t where not t.deleted and t.controller in ('MOT','NICE3000+','MOTCUBE')
          and coalesce(t.content->>'kind','')<>'procedure') as errors_with_steps;
