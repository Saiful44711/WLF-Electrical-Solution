-- =====================================================================
-- WLF Electrical Solution v2.9.7
--   * New access tick "chat:delete": the Super Admin can let a user back up and delete, or delete,
--     the chat (text and photos) of one support request — only requests whose chat that user can open.
--     The period backup / delete in Storage & Backup stays Super Admin only.
--     A delete by a tick holder is written in the Super Admin action log with their name.
--   * A chat message with a photo is deleted only after the server sees that the photo is gone from
--     Storage (Storage does not report a refused delete).
--   * Backup and delete removes only the messages that were backed up; a message whose photo is still
--     in Storage is kept.
--   * Super Admin: find and clean chat photos that belong to no message (an upload whose message failed).
--   * The server time goes with the support lists, so the timers do not follow a wrong phone clock.
--   * Monthly chat backup (Super Admin switch): once a month the chat of closed requests up to the end of the
--     last month is saved in Google Drive (Support Chat Backup › Chat / Photos, named by month), then deleted.
--   * Every earlier record keeps its data. Re-runnable.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v296(text,jsonb)') is null then
    raise exception 'apply UPDATE_V296.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. access list
do $r$ begin
  if to_regprocedure('wlf_private.catalog_before_v297()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v297;
  end if;
end $r$;

create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.catalog_before_v297()
      || '[{"key":"chat:delete","label":"Support chat · Backup and delete / Delete the chat and photos of a request (only requests whose chat the user can open)","group":"Technical Support"}]'::jsonb
$$;

-- ---------------------------------------------------------------- 2. who may delete the whole chat of a request
create or replace function wlf_private.chat_purge_ok(rid uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select rid is not null and (wlf_private.super() or (wlf_private.can('chat:delete') and wlf_private.chat_can(rid)))
$$;

create or replace function wlf_private.chat_del_path_ok(path text) returns boolean
language sql stable security definer set search_path='' as $$
  select case when split_part(coalesce(path,''),'/',1) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
              then wlf_private.chat_purge_ok(split_part(path,'/',1)::uuid) else false end
$$;
revoke all on function wlf_private.chat_del_path_ok(text) from public, anon;
grant execute on function wlf_private.chat_del_path_ok(text) to authenticated;

-- which of these chat photos are still in Storage (none where Supabase Storage is not installed)
create or replace function wlf_private.chat_photos_left(paths text[]) returns text[]
language plpgsql stable security definer set search_path='' as $$
declare left_ text[];
begin
  if paths is null or cardinality(paths)=0 or to_regclass('storage.objects') is null then return '{}'; end if;
  execute 'select coalesce(array_agg(o.name),''{}'') from storage.objects o where o.bucket_id=''support-chat'' and o.name=any($1)'
    into left_ using paths;
  return left_;
end
$$;

-- Storage: the uploader, the Super Admin, or a "chat:delete" holder for a request whose chat they can open
do $s$ begin
  if to_regclass('storage.objects') is not null then
    execute 'drop policy if exists wlf_chat_delete on storage.objects';
    execute $p$create policy wlf_chat_delete on storage.objects for delete to authenticated
      using (bucket_id='support-chat' and (split_part(name,'/',2)=(select auth.uid())::text or (select wlf_private.super())
             or wlf_private.chat_del_path_ok(name)))$p$;
  end if;
end $s$;

-- ---------------------------------------------------------------- 3. RPC wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v297(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v297;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  u public.wlf_profiles;
  result jsonb;
  c wlf_private.support_chat;
  pr record;
  n bigint; np bigint; nk bigint;
  rid uuid;
  only_ids bigint[];
  scope_ids bigint[];
  scope_photos text[];
  left_ text[];
  orphan jsonb;
begin
  if a in ('deleteSupportChat','getChatExport','countChat','purgeChat','chatOrphans') then
    if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid request.'; end if;
    u := wlf_private.me();
    if u.id is null or u.status is distinct from 'Approved' then raise exception 'SESSION_EXPIRED: Account is pending approval or inactive'; end if;
  end if;

  -- ---- one message: the sender or the Super Admin; a photo must be gone from Storage first
  if a='deleteSupportChat' then
    select * into c from wlf_private.support_chat where id=nullif(p->>'msgId','')::bigint for update;
    if not found then return jsonb_build_object('deleted',0); end if;
    if not (c.author=u.id or u.role='Super Admin') then raise exception 'Only the sender or the Super Admin can delete this.'; end if;
    if c.photo is not null and cardinality(wlf_private.chat_photos_left(array[c.photo]))>0 then
      raise exception 'The photo could not be deleted from Storage. Nothing was deleted. Try again.';
    end if;
    delete from wlf_private.support_chat where id=c.id;
    if c.author is distinct from u.id then
      insert into wlf_private.admin_log(actor,actor_name,action,detail) values(u.id,coalesce(u.name,''),'deleteSupportChat',
        jsonb_build_object('reference',(select reference from public.wlf_requests where id=c.request_id),'photo',c.photo is not null));
    end if;
    return jsonb_build_object('deleted',1,'photo',c.photo);
  end if;

  -- ---- the chat of one request (Super Admin or a "chat:delete" holder) or of a period (Super Admin)
  if a in ('getChatExport','countChat','purgeChat') then
    rid := nullif(p->>'requestId','')::uuid;
    if rid is null then
      if u.role<>'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
      select * into pr from wlf_private.period(p);
    else
      if not wlf_private.chat_purge_ok(rid) then raise exception 'Permission denied: you cannot delete the chat of this request.'; end if;
      select null::date d_from, null::date d_to, null::timestamptz t_from, null::timestamptz t_to into pr;
    end if;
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
    -- purgeChat: only the messages the client backed up / read ("ids"), and never one whose photo is still in Storage
    if p->>'confirm' is distinct from 'DELETE' then raise exception 'Type DELETE to remove the chat.'; end if;
    if jsonb_typeof(p->'ids')='array' then
      select coalesce(array_agg(v::bigint),'{}') into only_ids from jsonb_array_elements_text(p->'ids') v where v ~ '^[0-9]{1,18}$';
    end if;
    select coalesce(array_agg(x.id),'{}'), coalesce(array_agg(x.photo) filter (where x.photo is not null),'{}') into scope_ids, scope_photos
      from wlf_private.support_chat x
     where ((rid is not null and x.request_id=rid) or (rid is null and x.at>=pr.t_from and x.at<pr.t_to))
       and (only_ids is null or x.id=any(only_ids));
    left_ := wlf_private.chat_photos_left(scope_photos);
    with gone as (delete from wlf_private.support_chat x
       where x.id=any(scope_ids) and (x.photo is null or not x.photo=any(left_)) returning photo)
    select count(*), count(photo) into n, np from gone;
    nk := cardinality(scope_ids)-n;
    if n>0 or nk>0 then
      insert into wlf_private.admin_log(actor,actor_name,action,detail) values(u.id,coalesce(u.name,''),'purgeChat',
        jsonb_strip_nulls(jsonb_build_object('reference',(select reference from public.wlf_requests where id=rid),
          'from',pr.d_from,'to',pr.d_to,'messages',n,'photos',np,'kept',nullif(nk,0),'backup',coalesce((p->>'backup')::boolean,false),
          'role',u.role)));
    end if;
    return jsonb_build_object('deleted',n,'photos',np,'kept',nk);
  end if;

  -- ---- Super Admin: chat photos in Storage that belong to no message (older than one hour)
  if a='chatOrphans' then
    if u.role<>'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
    if to_regclass('storage.objects') is null then return jsonb_build_object('storage',false,'count',0,'bytes',0,'paths','[]'::jsonb); end if;
    execute $q$
      with o as (select o.name, coalesce((o.metadata->>'size')::bigint,0) b from storage.objects o
                  where o.bucket_id='support-chat' and o.created_at<now()-interval '1 hour'
                    and not exists(select 1 from wlf_private.support_chat c where c.photo=o.name))
      select jsonb_build_object('storage',true,'count',(select count(*) from o),'bytes',(select coalesce(sum(b),0) from o),
        'paths',coalesce((select jsonb_agg(name) from (select name from o order by name limit 1000) z),'[]'::jsonb))$q$
      into orphan;
    if coalesce((p->>'cleaned')::integer,0)>0 then
      insert into wlf_private.admin_log(actor,actor_name,action,detail) values(u.id,coalesce(u.name,''),'chatOrphans',
        jsonb_build_object('photos',(p->>'cleaned')::integer,'left',orphan->'count'));
    end if;
    return orphan;
  end if;

  result := wlf_private.rpc_before_v297(a,args);

  if a='getSupportChat' and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('purge',wlf_private.chat_purge_ok(nullif(p->>'id','')::uuid),'serverNow',now());
  elsif a in ('getSupportWorkspace','getSupportCards','getSupportActivity','siteData') and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('serverNow',now());
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result||jsonb_build_object('build','2.9.7','serverNow',now());
  end if;
  return result;
end
$$;

revoke all on function wlf_private.chat_purge_ok(uuid), wlf_private.chat_photos_left(text[]) from public, anon, authenticated;
revoke all on function wlf_private.catalog_before_v297() from public, anon, authenticated;
revoke all on function wlf_private.rpc_before_v297(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

-- ---------------------------------------------------------------- 4. monthly chat backup to Google Drive, then delete
-- Once a month (the schedule of the monthly reports, 02:00-05:00 Bangladesh time) the server saves the chat of the
-- previous months as Excel (Drive: Support Chat Backup › Chat › "Chat <Month YYYY>.xlsx") and the photos
-- (Support Chat Backup › Photos › "<Month YYYY>"), then deletes them. Chat of a request that is still open
-- (Pending / In process) stays until that request is closed; it goes with a later month.
alter table wlf_private.report_settings add column if not exists chat_enabled boolean not null default false;

create table if not exists wlf_private.chat_backup_runs(
  id uuid primary key default gen_random_uuid(),
  month date not null,
  cutoff timestamptz not null,
  status text not null default 'photos' check (status in ('photos','excel','delete','done')),
  source text not null default 'schedule' check (source in ('schedule','manual')),
  actor uuid,
  messages integer not null default 0,
  photos integer not null default 0,
  photos_saved integer not null default 0,
  photos_missing integer not null default 0,
  excel_file_id text, excel_name text, photos_folder_id text,
  deleted integer not null default 0, kept integer not null default 0,
  last_error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  done_at timestamptz
);
create index if not exists chat_backup_runs_month_idx on wlf_private.chat_backup_runs(month, created_at);
create unique index if not exists chat_backup_runs_open_idx on wlf_private.chat_backup_runs((true)) where status<>'done';
alter table wlf_private.chat_backup_runs enable row level security;
revoke all on wlf_private.chat_backup_runs from public, anon, authenticated;

create table if not exists wlf_private.chat_backup_items(
  run uuid not null references wlf_private.chat_backup_runs(id) on delete cascade,
  msg_id bigint not null,
  photo text,
  file_id text,
  missing boolean not null default false,
  primary key(run, msg_id)
);
alter table wlf_private.chat_backup_items enable row level security;
revoke all on wlf_private.chat_backup_items from public, anon, authenticated;

create or replace function wlf_private.chat_run_json(r wlf_private.chat_backup_runs) returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_build_object('id',r.id,'month',to_char(r.month,'YYYY-MM'),'cutoff',r.cutoff,'status',r.status,'source',r.source,
    'messages',r.messages,'photos',r.photos,'photosSaved',r.photos_saved,'photosMissing',r.photos_missing,
    'excelFileId',r.excel_file_id,'excelName',r.excel_name,'photosFolderId',r.photos_folder_id,
    'deleted',r.deleted,'kept',r.kept,'lastError',r.last_error,'createdAt',r.created_at,'doneAt',r.done_at,
    'by',case when r.actor is null then '' else coalesce(wlf_private.person_label(r.actor),'') end)
$$;

create or replace function public.wlf_chat_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  s wlf_private.report_settings; r wlf_private.chat_backup_runs; mon date; cut timestamptz; who uuid;
  n integer; np integer; left_ text[]; photos_ text[];
begin
  select * into s from wlf_private.report_settings where id=1;
  if actor is null then
    if s.token is null or payload->>'token' is distinct from s.token then raise exception 'Monthly chat backup is not allowed'; end if;
    if not coalesce(s.chat_enabled,false) then
      if action='pending' then return jsonb_build_object('run',null,'off',true); end if;
      raise exception 'Monthly chat backup is not allowed';
    end if;
    if action not in ('pending','photos','photoSaved','rows','excelSaved','photoPaths','purge','error') then raise exception 'Not allowed for the schedule'; end if;
    who := s.updated_by;
  elsif not exists(select 1 from public.wlf_profiles where id=actor and status='Approved' and role='Super Admin') then
    raise exception 'Super Admin only';
  else
    who := actor;
  end if;
  if nullif(payload->>'run','') is not null then
    select * into r from wlf_private.chat_backup_runs where id=(payload->>'run')::uuid;
    if not found then raise exception 'Chat backup run not found'; end if;
  end if;

  if action='history' then
    return coalesce((select jsonb_agg(wlf_private.chat_run_json(x) order by x.created_at desc)
      from (select * from wlf_private.chat_backup_runs order by created_at desc limit 24) x),'[]'::jsonb);
  elsif action='pending' then
    -- the run still going on, else a new run for the last month (the schedule makes one per month; a Super Admin any time)
    select * into r from wlf_private.chat_backup_runs where status<>'done';
    if found then return jsonb_build_object('run',wlf_private.chat_run_json(r)); end if;
    mon := wlf_private.report_last_month();
    if actor is null and exists(select 1 from wlf_private.chat_backup_runs where month=mon) then return jsonb_build_object('run',null); end if;
    cut := ((mon + interval '1 month')::timestamp at time zone 'Asia/Dhaka');
    insert into wlf_private.chat_backup_runs(month,cutoff,source,actor) values(mon,cut,case when actor is null then 'schedule' else 'manual' end,who)
      returning * into r;
    insert into wlf_private.chat_backup_items(run,msg_id,photo)
      select r.id, c.id, c.photo from wlf_private.support_chat c join public.wlf_requests q on q.id=c.request_id
       where c.at<cut and (q.deleted_at is not null or q.status in ('Solved','Not Solved'));
    select count(*), count(photo) into n, np from wlf_private.chat_backup_items where run=r.id;
    update wlf_private.chat_backup_runs set messages=n, photos=np,
           status=case when n=0 then 'done' when np=0 then 'excel' else 'photos' end,
           done_at=case when n=0 then now() end, updated_at=now()
     where id=r.id returning * into r;
    return jsonb_build_object('run',wlf_private.chat_run_json(r));
  elsif action='photos' then
    return jsonb_build_object('run',wlf_private.chat_run_json(r),'items',coalesce((select jsonb_agg(jsonb_build_object('id',i.msg_id,'photo',i.photo,
        'name',regexp_replace(coalesce(q.reference,'request'),'[^A-Za-z0-9_-]+','-','g')||'_'||i.msg_id||'.jpg') order by i.msg_id)
      from (select * from wlf_private.chat_backup_items i where i.run=r.id and i.photo is not null and i.file_id is null and not i.missing
             order by i.msg_id limit greatest(1,least(500,coalesce((payload->>'limit')::integer,200)))) i
      left join wlf_private.support_chat c on c.id=i.msg_id
      left join public.wlf_requests q on q.id=c.request_id),'[]'::jsonb));
  elsif action='photoSaved' then
    if r.status<>'photos' then raise exception 'This run is not saving photos.'; end if;
    if coalesce((payload->>'missing')::boolean,false) then
      update wlf_private.chat_backup_items set missing=true where run=r.id and msg_id=(payload->>'msgId')::bigint and file_id is null;
    else
      if coalesce(payload->>'fileId','') !~ '^[-a-zA-Z0-9_]{5,200}$' then raise exception 'Photo receipt rejected'; end if;
      update wlf_private.chat_backup_items set file_id=payload->>'fileId' where run=r.id and msg_id=(payload->>'msgId')::bigint;
    end if;
    update wlf_private.chat_backup_runs x set photos_saved=(select count(*) from wlf_private.chat_backup_items where run=r.id and file_id is not null),
           photos_missing=(select count(*) from wlf_private.chat_backup_items where run=r.id and missing),
           photos_folder_id=coalesce(nullif(payload->>'folderId',''),photos_folder_id), updated_at=now(), last_error=null
     where x.id=r.id returning * into r;
    if not exists(select 1 from wlf_private.chat_backup_items where run=r.id and photo is not null and file_id is null and not missing) then
      update wlf_private.chat_backup_runs set status='excel', updated_at=now() where id=r.id returning * into r;
    end if;
    return jsonb_build_object('run',wlf_private.chat_run_json(r));
  elsif action='rows' then
    return jsonb_build_object('run',wlf_private.chat_run_json(r),'rows',coalesce((select jsonb_agg(jsonb_build_object(
        'id',c.id,'at',c.at,'reference',q.reference,'section',q.category,
        'project',coalesce(wlf_private.field_display(q.form_schema,q.values,'project'),''),
        'by',coalesce(nullif(wlf_private.person_label(c.author),''),c.author_name),'text',c.body,
        'photo',case when i.photo is null then '' when i.missing then '(photo was missing)'
                     else regexp_replace(coalesce(q.reference,'request'),'[^A-Za-z0-9_-]+','-','g')||'_'||c.id||'.jpg' end) order by c.id)
      from wlf_private.chat_backup_items i join wlf_private.support_chat c on c.id=i.msg_id join public.wlf_requests q on q.id=c.request_id
      where i.run=r.id),'[]'::jsonb));
  elsif action='excelSaved' then
    if r.status<>'excel' then raise exception 'This run is not saving the Excel file.'; end if;
    if coalesce(payload->>'fileId','') !~ '^[-a-zA-Z0-9_]{5,200}$' or coalesce(payload->>'sha256','') !~ '^[a-f0-9]{64}$' then raise exception 'Excel receipt rejected'; end if;
    update wlf_private.chat_backup_runs set status='delete', excel_file_id=payload->>'fileId', excel_name=left(coalesce(payload->>'name',''),200),
           updated_at=now(), last_error=null where id=r.id returning * into r;
    return jsonb_build_object('run',wlf_private.chat_run_json(r));
  elsif action='photoPaths' then
    if r.status<>'delete' then raise exception 'This run is not deleting yet.'; end if;
    return jsonb_build_object('paths',coalesce((select jsonb_agg(i.photo) from wlf_private.chat_backup_items i
      where i.run=r.id and i.photo is not null and exists(select 1 from wlf_private.support_chat c where c.id=i.msg_id)),'[]'::jsonb));
  elsif action='purge' then
    -- only the messages of this run that are in the Excel file, and never one whose photo is still in Storage
    if r.status<>'delete' or r.excel_file_id is null then raise exception 'This run is not deleting yet.'; end if;
    select coalesce(array_agg(i.photo) filter (where i.photo is not null),'{}') into photos_ from wlf_private.chat_backup_items i where i.run=r.id;
    left_ := wlf_private.chat_photos_left(photos_);
    with gone as (delete from wlf_private.support_chat c using wlf_private.chat_backup_items i
       where i.run=r.id and c.id=i.msg_id and (c.photo is null or not c.photo=any(left_)) returning c.photo)
    select count(*), count(photo) into n, np from gone;
    update wlf_private.chat_backup_runs set status='done', deleted=n,
           kept=(select count(*) from wlf_private.chat_backup_items i join wlf_private.support_chat c on c.id=i.msg_id where i.run=r.id),
           done_at=now(), updated_at=now(), last_error=null where id=r.id returning * into r;
    insert into wlf_private.admin_log(actor,actor_name,action,detail) values(who,coalesce((select name from public.wlf_profiles where id=who),''),'chatMonthly',
      jsonb_strip_nulls(jsonb_build_object('month',to_char(r.month,'YYYY-MM'),'messages',n,'photos',np,'kept',nullif(r.kept,0),
        'source',r.source,'file',r.excel_name)));
    return jsonb_build_object('run',wlf_private.chat_run_json(r));
  elsif action='error' then
    update wlf_private.chat_backup_runs set last_error=left(coalesce(payload->>'error',''),500), updated_at=now() where id=r.id returning * into r;
    return jsonb_build_object('run',wlf_private.chat_run_json(r));
  end if;
  raise exception 'Unsupported chat backup action';
end
$$;
revoke all on function public.wlf_chat_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_chat_admin(text,uuid,jsonb) to service_role;
revoke all on function wlf_private.chat_run_json(wlf_private.chat_backup_runs) from public, anon, authenticated;

-- the schedule switch knows the chat backup too (payload.chat); the schedule runs while any of the three is on
do $r$ begin
  if to_regprocedure('public.wlf_report_admin_before_v297(text,uuid,jsonb)') is null then
    alter function public.wlf_report_admin(text,uuid,jsonb) rename to wlf_report_admin_before_v297;
  end if;
end $r$;

create or replace function public.wlf_report_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare s wlf_private.report_settings; out jsonb; job_url text; cmd text; on_now boolean; bk boolean; ch boolean;
begin
  select * into s from wlf_private.report_settings where id=1;
  if action='schedule' then
    if actor is null or not exists(select 1 from public.wlf_profiles where id=actor and status='Approved' and role='Super Admin') then
      raise exception 'Super Admin only';
    end if;
    on_now := coalesce((payload->>'enable')::boolean, s.enabled);
    bk := coalesce((payload->>'backup')::boolean, s.backup_enabled);
    ch := coalesce((payload->>'chat')::boolean, s.chat_enabled);
    if on_now or bk or ch then
      if to_regnamespace('cron') is null or to_regnamespace('net') is null then
        raise exception 'Turn on the extensions pg_cron and pg_net first (Supabase: Database > Extensions), then try again.';
      end if;
      job_url := payload->>'url';
      if coalesce(job_url,'') !~ '^https://[a-z0-9-]+\.supabase\.co/functions/v1/wlf-maintenance$' then raise exception 'Schedule address rejected'; end if;
      update wlf_private.report_settings set enabled=on_now, backup_enabled=bk, chat_enabled=ch,
             token=coalesce(token,encode(extensions.gen_random_bytes(24),'hex')),updated_at=now(),updated_by=actor,last_error=null
        where id=1 returning * into s;
      cmd := format('select net.http_post(url:=%L, headers:=jsonb_build_object(%L,%L,%L,%L), body:=jsonb_build_object(%L,%L,%L,jsonb_build_object(%L,%L)), timeout_milliseconds:=120000)',
        job_url,'Content-Type','application/json','x-wlf-cron',s.token,'action','monthlyReports','payload','token',s.token);
      execute 'select cron.schedule($1,$2,$3)' using 'wlf-monthly-reports','0 20-23 * * *',cmd;
    else
      update wlf_private.report_settings set enabled=false,backup_enabled=false,chat_enabled=false,token=null,updated_at=now(),updated_by=actor where id=1;
      if to_regnamespace('cron') is not null then
        execute 'select cron.unschedule(jobid) from cron.job where jobname=$1' using 'wlf-monthly-reports';
      end if;
    end if;
    select * into s from wlf_private.report_settings where id=1;
    return jsonb_build_object('enabled',s.enabled,'backupEnabled',s.backup_enabled,'chatEnabled',s.chat_enabled);
  end if;
  -- the schedule with only the chat backup on: nothing to make for reports / Excel backups
  if actor is null and coalesce(s.chat_enabled,false) and not (coalesce(s.enabled,false) or coalesce(s.backup_enabled,false)) then
    if s.token is null or payload->>'token' is distinct from s.token then raise exception 'Monthly report schedule is not allowed'; end if;
    if action='pending' then
      return jsonb_build_object('month',to_char(wlf_private.report_last_month(),'YYYY-MM'),'kinds','[]'::jsonb,'backups','[]'::jsonb,
        'from',wlf_private.report_last_month(),'to',(wlf_private.report_last_month() + interval '1 month' - interval '1 day')::date);
    elsif action='checked' then
      update wlf_private.report_settings set last_check=now(),last_error=nullif(left(coalesce(payload->>'error',''),500),'') where id=1;
      return 'true';
    end if;
    raise exception 'Not allowed for the schedule';
  end if;
  out := public.wlf_report_admin_before_v297(action,actor,payload);
  if action='status' and jsonb_typeof(out)='object' then
    out := out||jsonb_build_object('chatEnabled',coalesce(s.chat_enabled,false),'build','2.9.7');
  end if;
  return out;
end
$$;
alter function public.wlf_report_admin(text,uuid,jsonb) set jit = 'off';
revoke all on function public.wlf_report_admin_before_v297(text,uuid,jsonb) from public, anon, authenticated, service_role;
revoke all on function public.wlf_report_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_report_admin(text,uuid,jsonb) to service_role;

commit;

select to_regprocedure('wlf_private.rpc_before_v297(text,jsonb)') is not null as v297_ready,
       exists (select 1 from jsonb_array_elements(wlf_private.catalog()) e where e->>'key'='chat:delete') as chat_tick_ready,
       exists (select 1 from pg_policies where schemaname='storage' and policyname='wlf_chat_delete'
               and qual like '%chat_del_path_ok%') as photo_delete_rule_ready,
       to_regprocedure('public.wlf_chat_admin(text,uuid,jsonb)') is not null as monthly_chat_ready;
