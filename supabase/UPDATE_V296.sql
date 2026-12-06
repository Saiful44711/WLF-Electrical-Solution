-- =====================================================================
-- WLF Electrical Solution v2.9.6
--   * Support forms: Sales "Problem" sub-category list gets "Customer Complaint"; the Installation
--     Problem Sub-Category now depends on Problem Category (Electrical / Mechanical lists).
--   * Waiting for site data (every Technical Support section): the assigned R&I engineer starts a wait,
--     the requester is notified; "Site data sent" (requester) or "Site data received" (R&I) ends it.
--     Each wait is kept, so the waiting time adds up and the working time leaves it out.
--   * Chat inside a support request (requester, R&I, Super Admin) with photos in the private Storage
--     bucket "support-chat". No push for chat: an unread count on the card. Chat is never in a report.
--     Super Admin: backup / delete the chat of one request or of a period (Storage & Backup).
--   * Super Admin action log keeps 7 days; search a user to see their access and its change history.
--   * Usage Dashboard: search the activity log by user ID or name.
--   * Every earlier record keeps its data. Re-runnable.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v295(text,jsonb)') is null then
    raise exception 'apply UPDATE_V295.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. form lists
do $f$
declare
  fs jsonb; nf jsonb; cat_id text; sub_id text; parent jsonb; elec text; mech text; newmap jsonb := '{}'::jsonb;
  elec_list jsonb := '["Motor related issue","Vibration","Bumping","Electrical layout","Slow speed issue","SDB requirement","Others"]';
  mech_list jsonb := '["Aesthetic","Steel Rope","Motor related issue","Door related issue","Others"]';
begin
  -- Installation: Problem Sub-Category follows Problem Category
  select schema->'fields' into fs from public.wlf_forms where category='installation';
  if fs is not null then
    select f into parent from jsonb_array_elements(fs) f
      where lower(btrim(f->>'label'))='problem category' and f->>'type' in ('select','radio') limit 1;
    cat_id := parent->>'id';
    select f->>'id' into sub_id from jsonb_array_elements(fs) with ordinality x(f,o)
      where f->>'type'='select' and f->>'id' is distinct from cat_id
        and (f->>'id'='sub' or lower(f->>'label') like '%sub%categor%')
      order by (f->>'id'='sub') desc, o limit 1;
    if cat_id is not null and sub_id is not null then
      select o into elec from jsonb_array_elements_text(parent->'options') o where lower(btrim(o))='electrical' limit 1;
      select o into mech from jsonb_array_elements_text(parent->'options') o where lower(btrim(o))='mechanical' limit 1;
      if elec is not null then newmap := newmap||jsonb_build_object(elec,elec_list); end if;
      if mech is not null then newmap := newmap||jsonb_build_object(mech,mech_list); end if;
      if newmap<>'{}'::jsonb then
        select jsonb_agg(case when f->>'id'=sub_id then
                 (f-'options'-'optionMap'-'dependsOn')||jsonb_build_object('options','[]'::jsonb,'dependsOn',cat_id,
                   'optionMap',coalesce(case when f->>'dependsOn'=cat_id then f->'optionMap' end,'{}'::jsonb)||newmap)
               else f end order by o)
          into nf from jsonb_array_elements(fs) with ordinality x(f,o);
        nf := wlf_private.form_fields(nf);
        if nf is distinct from fs then
          update public.wlf_forms set schema=jsonb_set(schema,'{fields}',nf), revision=revision+1 where category='installation';
        end if;
      end if;
    end if;
  end if;

  -- Sales: "Customer Complaint" in every "Problem" sub-category list (before "Others" when there is one)
  select schema->'fields' into fs from public.wlf_forms where category='sales';
  if fs is not null then
    select jsonb_agg(case
        when jsonb_typeof(f->'optionMap')='object' and exists(select 1 from jsonb_object_keys(f->'optionMap') k where lower(btrim(k)) like 'problem%') then
          f||jsonb_build_object('optionMap',(select jsonb_object_agg(k,
              case when lower(btrim(k)) like 'problem%' and not exists(select 1 from jsonb_array_elements_text(v) z where lower(btrim(z))='customer complaint')
                   then (select coalesce(jsonb_agg(z order by n),'[]'::jsonb) from (
                           select z, case when lower(btrim(z)) in ('others','other') then 2*i+1 else 2*i end n
                             from jsonb_array_elements_text(v) with ordinality y(z,i)
                           union all
                           select 'Customer Complaint', coalesce((select 2*min(i) from jsonb_array_elements_text(v) with ordinality y(z,i) where lower(btrim(z)) in ('others','other')),2*jsonb_array_length(v)+2)
                         ) q)
                   else v end) from jsonb_each(f->'optionMap') e(k,v)))
        when coalesce(f->>'dependsOn','')='' and f->>'type' in ('select','multi','radio') and lower(f->>'label') like '%problem%'
             and not exists(select 1 from jsonb_array_elements_text(f->'options') z where lower(btrim(z))='customer complaint') then
          f||jsonb_build_object('options',(f->'options')||'["Customer Complaint"]'::jsonb)
        else f end order by o)
      into nf from jsonb_array_elements(fs) with ordinality x(f,o);
    nf := wlf_private.form_fields(nf);
    if nf is distinct from fs then
      update public.wlf_forms set schema=jsonb_set(schema,'{fields}',nf), revision=revision+1 where category='sales';
    else
      raise notice 'Sales form: no "Problem" sub-category list found; add "Customer Complaint" in Manage form fields.';
    end if;
  end if;
end $f$;

-- ---------------------------------------------------------------- 2. waiting for site data
create table if not exists wlf_private.site_waits(
  id bigint generated always as identity primary key,
  request_id uuid not null references public.wlf_requests(id) on delete cascade,
  started_at timestamptz not null default now(),
  started_by uuid,
  note text not null default '',
  ended_at timestamptz,
  ended_by uuid,
  end_kind text
);
create index if not exists site_waits_request_idx on wlf_private.site_waits(request_id, started_at);
create unique index if not exists site_waits_open_idx on wlf_private.site_waits(request_id) where ended_at is null;
alter table wlf_private.site_waits enable row level security;
revoke all on wlf_private.site_waits from public, anon, authenticated;

-- the timers of one request: received at, the running wait (if any) and the waiting seconds that are already closed
create or replace function wlf_private.site_wait(r public.wlf_requests) returns jsonb
language sql stable security definer set search_path='' as $$
  with rec as (select coalesce((select max(h.at) from public.wlf_history h where h.request_id=r.id and h.action='receive'),r.updated_at) at),
  w as (select * from wlf_private.site_waits s where s.request_id=r.id)
  select case when not exists(select 1 from w) and r.status<>'Received' then null else jsonb_strip_nulls(jsonb_build_object(
    'receivedAt',case when r.status='Received' then (select at from rec) end,
    'since',(select started_at from w where ended_at is null),
    'note',(select nullif(note,'') from w where ended_at is null),
    'requester',coalesce(nullif(wlf_private.person_label(r.created_by),''),'—'),
    'requesterEmail',(select email from public.wlf_profiles where id=r.created_by),
    'count',(select count(*) from w),
    'seconds',(select coalesce(sum(extract(epoch from ended_at-started_at)),0)::bigint from w where ended_at is not null),
    'secondsSinceReceive',(select coalesce(sum(extract(epoch from ended_at-greatest(started_at,(select at from rec)))),0)::bigint
                             from w where ended_at is not null and ended_at>(select at from rec))
  )) end
$$;

-- ---------------------------------------------------------------- 3. chat inside a support request
create table if not exists wlf_private.support_chat(
  id bigint generated always as identity primary key,
  request_id uuid not null references public.wlf_requests(id) on delete cascade,
  author uuid,
  author_name text not null default '',
  body text not null default '' check (length(body)<=2000),
  photo text check (photo is null or length(photo)<=300),
  photo_w integer, photo_h integer, photo_bytes integer,
  at timestamptz not null default now()
);
create index if not exists support_chat_request_idx on wlf_private.support_chat(request_id, id);
create index if not exists support_chat_at_idx on wlf_private.support_chat(at);
alter table wlf_private.support_chat enable row level security;
revoke all on wlf_private.support_chat from public, anon, authenticated;

create table if not exists wlf_private.support_chat_reads(
  profile uuid not null,
  request_id uuid not null references public.wlf_requests(id) on delete cascade,
  last_id bigint not null default 0,
  primary key(profile, request_id)
);
alter table wlf_private.support_chat_reads enable row level security;
revoke all on wlf_private.support_chat_reads from public, anon, authenticated;

-- who may read and write the chat of a request: Super Admin, the requester, the assigned user and R&I users of that section
create or replace function wlf_private.chat_can(rid uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.wlf_requests r join public.wlf_profiles p on p.id=auth.uid()
    where r.id=rid and r.deleted_at is null and p.status='Approved'
      and (p.role='Super Admin' or r.created_by=p.id or r.assigned_to=p.id
           or (p.role='R&I' and wlf_private.visible(r.category,r.created_by))))
$$;
-- Storage path: <request id>/<uploader id>/<file>.jpg
create or replace function wlf_private.chat_path_ok(path text) returns boolean
language sql stable security definer set search_path='' as $$
  select case when split_part(coalesce(path,''),'/',1) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
              then wlf_private.chat_can(split_part(path,'/',1)::uuid) else false end
$$;
revoke all on function wlf_private.chat_path_ok(text) from public, anon;
grant execute on function wlf_private.chat_path_ok(text) to authenticated;

create or replace function wlf_private.chat_unread(rid uuid, viewer uuid) returns integer
language sql stable security definer set search_path='' as $$
  select count(*)::integer from wlf_private.support_chat c
   where c.request_id=rid and c.author is distinct from viewer
     and c.id>coalesce((select last_id from wlf_private.support_chat_reads x where x.profile=viewer and x.request_id=rid),0)
$$;

create or replace function wlf_private.chat_row(c wlf_private.support_chat, viewer uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_strip_nulls(jsonb_build_object('id',c.id,'at',c.at,
    'by',coalesce(nullif(wlf_private.person_label(c.author),''),nullif(c.author_name,''),'—'),
    'mine',c.author is not distinct from viewer,'text',nullif(c.body,''),
    'photo',case when c.photo is not null then jsonb_build_object('path',c.photo,'w',c.photo_w,'h',c.photo_h,'bytes',c.photo_bytes) end))
$$;

-- the private Storage bucket and its rules (skipped where Supabase Storage is not installed, e.g. a local test database)
do $s$ begin
  if to_regclass('storage.buckets') is not null and to_regclass('storage.objects') is not null then
    insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
    values('support-chat','support-chat',false,1048576,array['image/jpeg','image/webp','image/png'])
    on conflict (id) do update set public=false, file_size_limit=1048576, allowed_mime_types=array['image/jpeg','image/webp','image/png'];
    execute 'drop policy if exists wlf_chat_read on storage.objects';
    execute 'drop policy if exists wlf_chat_upload on storage.objects';
    execute 'drop policy if exists wlf_chat_delete on storage.objects';
    execute $p$create policy wlf_chat_read on storage.objects for select to authenticated
      using (bucket_id='support-chat' and wlf_private.chat_path_ok(name))$p$;
    execute $p$create policy wlf_chat_upload on storage.objects for insert to authenticated
      with check (bucket_id='support-chat' and split_part(name,'/',2)=(select auth.uid())::text and wlf_private.chat_path_ok(name))$p$;
    execute $p$create policy wlf_chat_delete on storage.objects for delete to authenticated
      using (bucket_id='support-chat' and (split_part(name,'/',2)=(select auth.uid())::text or (select wlf_private.super())))$p$;
  end if;
end $s$;

-- ---------------------------------------------------------------- 4. annotate a ticket / card with the timers and the unread chat count
create or replace function wlf_private.v296_note(t jsonb, viewer uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare r public.wlf_requests; w jsonb; can boolean;
begin
  if jsonb_typeof(t) is distinct from 'object' or coalesce(t->>'id','') !~* '^[0-9a-f-]{36}$' then return t; end if;
  select * into r from public.wlf_requests where id=(t->>'id')::uuid;
  if not found then return t; end if;
  w := wlf_private.site_wait(r);
  if w is not null then t := t||jsonb_build_object('siteWait',w); end if;
  can := exists(select 1 from public.wlf_profiles p where p.id=viewer and p.status='Approved'
                and (p.role in ('Super Admin','R&I') or r.created_by=p.id or r.assigned_to=p.id));
  if can then
    t := t||jsonb_build_object('chatUnread',wlf_private.chat_unread(r.id,viewer),
                               'chatCount',(select count(*) from wlf_private.support_chat c where c.request_id=r.id));
  end if;
  return t;
end
$$;

-- ---------------------------------------------------------------- 5. RPC wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v296(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v296;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  u public.wlf_profiles;
  result jsonb;
  r public.wlf_requests;
  w wlf_private.site_waits;
  c wlf_private.support_chat;
  pr record;
  n bigint; np bigint;
  txt text; ph jsonb; rid uuid; step text; who text; info text; q text;
  ids uuid[];
begin
  if a in ('siteData','getSupportChat','sendSupportChat','deleteSupportChat','getChatExport','countChat','purgeChat','findUserAccess','getAdminLog')
     or (a='getUsageLog' and btrim(coalesce(p->>'q',''))<>'') then
    if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid request.'; end if;
    u := wlf_private.me();
    if u.id is null or u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
  end if;

  -- ---- waiting for site data
  if a='siteData' then
    step := p->>'step';
    select * into r from public.wlf_requests where id=nullif(p->>'id','')::uuid and deleted_at is null for update;
    if not found or not wlf_private.visible(r.category,r.created_by) then raise exception 'Request not found'; end if;
    select * into w from wlf_private.site_waits where request_id=r.id and ended_at is null;
    if step='wait' then
      if u.role<>'R&I' or r.assigned_to is distinct from u.id then raise exception 'Only the assigned R&I user can ask for site data.'; end if;
      if r.status<>'Received' then raise exception 'Receive this request first.'; end if;
      if w.id is not null then raise exception 'Already waiting for site data.'; end if;
      txt := btrim(left(coalesce(p->>'note',''),1000));
      insert into wlf_private.site_waits(request_id,started_by,note) values(r.id,u.id,txt);
      insert into public.wlf_history(request_id,actor,action,comment,to_user) values(r.id,u.id,'siteWait',txt,r.created_by);
      info := coalesce(r.reference,'')||case when coalesce(r.values->>'project','')<>'' then ' · '||(r.values->>'project') else '' end
              ||' · by '||coalesce(nullif(u.name,''),u.email)||case when txt<>'' then ' · '||txt else '' end;
      perform wlf_private.push_enqueue(r.created_by,'Site data needed for your support request',info,'./');
    elsif step in ('sent','received') then
      if w.id is null then raise exception 'This request is not waiting for site data.'; end if;
      if step='sent' and not (r.created_by=u.id or u.role='Super Admin') then raise exception 'Only the requester can send the site data.'; end if;
      if step='received' and not ((u.role='R&I' and r.assigned_to=u.id) or u.role='Super Admin') then raise exception 'Only the assigned R&I user can mark the site data received.'; end if;
      update wlf_private.site_waits set ended_at=now(), ended_by=u.id, end_kind=step where id=w.id;
      txt := btrim(left(coalesce(p->>'note',''),1000));
      insert into public.wlf_history(request_id,actor,action,comment,to_user)
        values(r.id,u.id,case when step='sent' then 'siteDataSent' else 'siteDataReceived' end,txt,r.assigned_to);
      if step='sent' and r.assigned_to is not null and r.assigned_to<>u.id then
        info := coalesce(r.reference,'')||case when coalesce(r.values->>'project','')<>'' then ' · '||(r.values->>'project') else '' end
                ||' · from '||coalesce(nullif(u.name,''),u.email)||case when txt<>'' then ' · '||txt else '' end;
        perform wlf_private.push_enqueue(r.assigned_to,'Site data sent',info,'./');
      end if;
    else
      raise exception 'Invalid step';
    end if;
    return jsonb_build_object('id',r.id,'ticket',wlf_private.v296_note(wlf_private.damage_support_ticket(wlf_private.ticket(r))
             ||jsonb_build_object('isTest',r.is_test),u.id));
  end if;

  -- ---- chat
  if a='getSupportChat' then
    rid := nullif(p->>'id','')::uuid;
    if not wlf_private.chat_can(rid) then raise exception 'Chat is not available for this request.'; end if;
    select max(id) into n from wlf_private.support_chat where request_id=rid;
    if n is not null then
      insert into wlf_private.support_chat_reads(profile,request_id,last_id) values(u.id,rid,n)
      on conflict (profile,request_id) do update set last_id=greatest(wlf_private.support_chat_reads.last_id,excluded.last_id);
    end if;
    return jsonb_build_object('id',rid,'super',u.role='Super Admin','me',u.id,
      'items',coalesce((select jsonb_agg(wlf_private.chat_row(x,u.id) order by x.id)
        from (select * from wlf_private.support_chat where request_id=rid order by id desc limit 300) x),'[]'::jsonb));
  end if;
  if a='sendSupportChat' then
    rid := nullif(p->>'id','')::uuid;
    if not wlf_private.chat_can(rid) then raise exception 'Chat is not available for this request.'; end if;
    txt := btrim(left(coalesce(p->>'text',''),2000));
    ph := case when jsonb_typeof(p->'photo')='object' then p->'photo' end;
    if ph is not null and (coalesce(ph->>'path','') !~ ('^'||rid::text||'/'||u.id::text||'/[A-Za-z0-9_-]{8,80}\.(jpg|jpeg|webp|png)$')) then
      raise exception 'Invalid photo.';
    end if;
    if txt='' and ph is null then raise exception 'Write a message or add a photo.'; end if;
    if (select count(*) from wlf_private.support_chat where author=u.id and at>now()-interval '1 minute')>=30 then
      raise exception 'Too many messages. Wait a minute.';
    end if;
    insert into wlf_private.support_chat(request_id,author,author_name,body,photo,photo_w,photo_h,photo_bytes)
    values(rid,u.id,coalesce(nullif(u.name,''),u.email),txt,ph->>'path',
           case when coalesce(ph->>'w','') ~ '^[0-9]{1,5}$' then (ph->>'w')::integer end,
           case when coalesce(ph->>'h','') ~ '^[0-9]{1,5}$' then (ph->>'h')::integer end,
           case when coalesce(ph->>'bytes','') ~ '^[0-9]{1,8}$' then (ph->>'bytes')::integer end)
    returning * into c;
    insert into wlf_private.support_chat_reads(profile,request_id,last_id) values(u.id,rid,c.id)
    on conflict (profile,request_id) do update set last_id=greatest(wlf_private.support_chat_reads.last_id,excluded.last_id);
    return wlf_private.chat_row(c,u.id);
  end if;
  if a='deleteSupportChat' then
    select * into c from wlf_private.support_chat where id=nullif(p->>'msgId','')::bigint;
    if not found then return jsonb_build_object('deleted',0); end if;
    if not (c.author=u.id or u.role='Super Admin') then raise exception 'Only the sender or the Super Admin can delete this.'; end if;
    delete from wlf_private.support_chat where id=c.id;
    if u.role='Super Admin' and c.author is distinct from u.id then
      insert into wlf_private.admin_log(actor,actor_name,action,detail) values(u.id,coalesce(u.name,''),'deleteSupportChat',
        jsonb_build_object('reference',(select reference from public.wlf_requests where id=c.request_id),'photo',c.photo is not null));
    end if;
    return jsonb_build_object('deleted',1,'photo',c.photo);
  end if;
  if a in ('getChatExport','countChat','purgeChat') then
    if u.role<>'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
    rid := nullif(p->>'requestId','')::uuid;
    if rid is null then select * into pr from wlf_private.period(p);
    else select null::date d_from, null::date d_to, null::timestamptz t_from, null::timestamptz t_to into pr; end if;
    if a='countChat' then
      select count(*), count(photo) into n, np from wlf_private.support_chat x
       where (rid is not null and x.request_id=rid) or (rid is null and x.at>=pr.t_from and x.at<pr.t_to);
      return jsonb_build_object('from',pr.d_from,'to',pr.d_to,'messages',n,'photos',np,
        'requests',(select count(distinct request_id) from wlf_private.support_chat x
          where (rid is not null and x.request_id=rid) or (rid is null and x.at>=pr.t_from and x.at<pr.t_to)));
    end if;
    if a='getChatExport' then
      return jsonb_build_object('from',pr.d_from,'to',pr.d_to,'rows',coalesce((select jsonb_agg(jsonb_build_object(
          'id',x.id,'at',x.at,'reference',q2.reference,'section',q2.category,
          'project',coalesce(wlf_private.field_display(q2.form_schema,q2.values,'project'),''),
          'by',coalesce(nullif(wlf_private.person_label(x.author),''),x.author_name),'text',x.body,'photo',x.photo) order by x.id)
        from (select * from wlf_private.support_chat x
               where ((rid is not null and x.request_id=rid) or (rid is null and x.at>=pr.t_from and x.at<pr.t_to))
                 and x.id>coalesce(nullif(p->>'afterId','')::bigint,0)
               order by x.id limit 2000) x
        join public.wlf_requests q2 on q2.id=x.request_id),'[]'::jsonb));
    end if;
    -- purgeChat: the client has already removed the photos from Storage (and saved the backup, when chosen)
    if p->>'confirm' is distinct from 'DELETE' then raise exception 'Type DELETE to remove the chat.'; end if;
    with gone as (delete from wlf_private.support_chat x
       where (rid is not null and x.request_id=rid) or (rid is null and x.at>=pr.t_from and x.at<pr.t_to) returning photo)
    select count(*), count(photo) into n, np from gone;
    insert into wlf_private.admin_log(actor,actor_name,action,detail) values(u.id,coalesce(u.name,''),'purgeChat',
      jsonb_strip_nulls(jsonb_build_object('reference',(select reference from public.wlf_requests where id=rid),
        'from',pr.d_from,'to',pr.d_to,'messages',n,'photos',np,'backup',coalesce((p->>'backup')::boolean,false))));
    return jsonb_build_object('deleted',n,'photos',np);
  end if;

  -- ---- Super Admin action log: 7 days; user access search
  if a in ('getAdminLog','findUserAccess') then
    if u.role<>'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
    delete from wlf_private.admin_log where at<now()-interval '7 days';
    if a='getAdminLog' then
      return jsonb_build_object('days',7,'rows',coalesce((select jsonb_agg(z.x order by z.at desc) from (
        select l.at, jsonb_build_object('at',l.at,'by',coalesce(nullif(wlf_private.person_label(l.actor),''),l.actor_name,''),
                 'action',l.action,'detail',l.detail) x
          from wlf_private.admin_log l where l.at>=now()-interval '7 days'
        union all
        select l.at, jsonb_build_object('at',l.at,'by',case when l.actor is null then '' else coalesce(wlf_private.person_label(l.actor),'') end,
                 'action','saveAppUserAccess','detail',jsonb_build_object('user',coalesce(wlf_private.person_label(l.target),''),'changes',l.changes)) x
          from wlf_private.access_log l where l.at>=now()-interval '7 days'
        order by 1 desc limit 500) z),'[]'::jsonb));
    end if;
    q := lower(btrim(left(coalesce(p->>'q',''),80)));
    if length(q)<2 then raise exception 'Type at least 2 letters of the ID or name.'; end if;
    return jsonb_build_object('labels',(select jsonb_object_agg(e->>'key',e->>'label') from jsonb_array_elements(wlf_private.catalog()) e where e ? 'key'),
      'users',coalesce((select jsonb_agg(jsonb_build_object(
        'name',x.name,'empId',coalesce(x.employee_id,''),'email',x.email,'section',coalesce(x.section,''),'role',x.role,'status',x.status,
        'permissions',coalesce((select jsonb_agg(coalesce((select e->>'label' from jsonb_array_elements(wlf_private.catalog()) e where e->>'key'=k limit 1),k) order by k)
                                from unnest(x.permissions) k),'[]'::jsonb),
        'history',coalesce((select jsonb_agg(jsonb_build_object('at',l.at,
              'by',case when l.actor is null then '' else coalesce(wlf_private.person_label(l.actor),'') end,'changes',l.changes) order by l.at desc, l.id desc)
            from (select * from wlf_private.access_log l where l.target=x.id order by at desc, id desc limit 100) l),'[]'::jsonb))
        order by x.name)
      from (select * from public.wlf_profiles x
             where x.email not like 'deleted/%'
               and (lower(coalesce(x.employee_id,'')) like '%'||q||'%' or lower(coalesce(x.name,'')) like '%'||q||'%' or lower(x.email) like '%'||q||'%')
             order by x.name limit 10) x),'[]'::jsonb));
  end if;

  -- ---- Usage Dashboard: search by user ID or name
  if a='getUsageLog' and btrim(coalesce(p->>'q',''))<>'' then
    result := wlf_private.rpc_before_v296(a,jsonb_build_array(p-'q'));   -- the usual access check and the people list
    q := lower(btrim(left(p->>'q',80)));
    select array_agg(x.id) into ids from public.wlf_profiles x
     where lower(coalesce(x.employee_id,'')) like '%'||q||'%' or lower(coalesce(x.name,'')) like '%'||q||'%' or lower(x.email) like '%'||q||'%';
    ids := coalesce(ids,'{}');
    return result||jsonb_build_object('q',q,
      'total',(select count(*) from public.wlf_usage l where l.at>=now()-interval '7 days' and l.actor=any(ids)),
      'rows',coalesce((select jsonb_agg(jsonb_build_object('id',l.id,'at',l.at,'who',coalesce(wlf_private.person_label(l.actor),''),
          'action',l.action,'details',coalesce(l.details,'')) order by l.at desc, l.id desc)
        from (select * from public.wlf_usage l where l.at>=now()-interval '7 days' and l.actor=any(ids)
              order by l.at desc, l.id desc limit 200 offset greatest(0,coalesce(nullif(p->>'offset','')::integer,0))) l),'[]'::jsonb));
  end if;

  result := wlf_private.rpc_before_v296(a,args);

  -- a request that leaves "In process" ends its running wait
  if a in ('transitionSupportRequest','returnSupportRequest','deleteSupportRequest') and coalesce(p->>'id','') ~* '^[0-9a-f-]{36}$' then
    update wlf_private.site_waits s set ended_at=now(), ended_by=auth.uid(), end_kind='closed'
     where s.request_id=(p->>'id')::uuid and s.ended_at is null
       and not exists(select 1 from public.wlf_requests q2 where q2.id=s.request_id and q2.status='Received' and q2.deleted_at is null);
  end if;

  if a in ('getSupportWorkspace','getSupportCards','getSupportRequest','transitionSupportRequest','editSupportRequest','getSupportActivity','getSession','getAppContext') then
    u := coalesce(u,wlf_private.me());
  end if;
  if a='getSupportWorkspace' and jsonb_typeof(result->'tickets')='array' then
    result := jsonb_set(result,'{tickets}',coalesce((select jsonb_agg(wlf_private.v296_note(t,u.id) order by o)
      from jsonb_array_elements(result->'tickets') with ordinality x(t,o)),'[]'::jsonb));
  elsif a='getSupportCards' and jsonb_typeof(result->'cards')='array' then
    result := jsonb_set(result,'{cards}',coalesce((select jsonb_agg(wlf_private.v296_note(t,u.id) order by o)
      from jsonb_array_elements(result->'cards') with ordinality x(t,o)),'[]'::jsonb));
  elsif a in ('getSupportRequest','transitionSupportRequest','editSupportRequest') and jsonb_typeof(result)='object' then
    if result ? 'reference' and result ? 'id' then
      result := wlf_private.v296_note(result,u.id);
    elsif jsonb_typeof(result->'ticket')='object' then
      result := jsonb_set(result,'{ticket}',wlf_private.v296_note(result->'ticket',u.id));
    end if;
  elsif a='getSupportActivity' and jsonb_typeof(result->'items')='array' then
    result := jsonb_set(result,'{items}',coalesce((select jsonb_agg(case when s.id is null then t
        else t||jsonb_build_object('waitSince',s.started_at) end order by o)
      from jsonb_array_elements(result->'items') with ordinality x(t,o)
      left join wlf_private.site_waits s on s.request_id::text=t->>'id' and s.ended_at is null),'[]'::jsonb));
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.9.6');
    if u.role='Super Admin' and a='getSession' then delete from wlf_private.admin_log where at<now()-interval '7 days'; end if;
  end if;
  return result;
end
$$;

revoke all on function wlf_private.site_wait(public.wlf_requests), wlf_private.v296_note(jsonb,uuid) from public, anon, authenticated;
revoke all on function wlf_private.chat_can(uuid), wlf_private.chat_unread(uuid,uuid), wlf_private.chat_row(wlf_private.support_chat,uuid) from public, anon, authenticated;
revoke all on function wlf_private.rpc_before_v296(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

-- the action log keeps 7 days from now on
delete from wlf_private.admin_log where at<now()-interval '7 days';

commit;

select to_regprocedure('wlf_private.rpc_before_v296(text,jsonb)') is not null as v296_ready,
       to_regclass('wlf_private.site_waits') is not null as site_wait_ready,
       to_regclass('wlf_private.support_chat') is not null as chat_ready,
       exists (select 1 from pg_policies where schemaname='storage' and policyname='wlf_chat_upload') as photo_storage_ready;
