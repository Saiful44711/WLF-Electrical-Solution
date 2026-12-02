-- =====================================================================
-- WLF Electrical Solution v2.8.9
--   * QMS test entries (only Super Admin sets the tick) are left out of every QMS dashboard figure.
--   * QMS dashboard: control systems, hardware groups (controller, AVR, COP display, LOP display, transom display)
--     with every catalogue model and its delivery percentage by lifts and projects.
--   * Damage Demand: Super Admin can delete the damage demand part only (it goes to the Recycle bin; the Technical
--     Support request stays). The optional receive comment is kept on the damage demand.
--   * R&I Team Activity and R&I Project Manager show only R&I users who have that access.
--   * R&I project task: status Done = 100 %, Pending = 0 %; the percentage changes only while In Progress.
-- Needs UPDATE_V288.sql. Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v288(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V288.sql (v2.8.8) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- 1. Damage Demand: received comment and recycle bin kind
alter table wlf_private.damage_demands add column if not exists received_comment text;
do $c$ begin
  if not exists(select 1 from pg_constraint where conname='damage_demands_received_comment_len') then
    alter table wlf_private.damage_demands add constraint damage_demands_received_comment_len check (received_comment is null or length(received_comment)<=500);
  end if;
end $c$;
do $c$ declare k record; begin
  for k in select conname from pg_constraint where conrelid='wlf_private.recycle_bin'::regclass and contype='c'
           and pg_get_constraintdef(oid) like '%kind%' loop
    execute format('alter table wlf_private.recycle_bin drop constraint %I',k.conname);
  end loop;
  alter table wlf_private.recycle_bin add constraint recycle_bin_kind_v289
    check (kind in ('request','ri-entry','project','task','troubleshooting','document','doc-category','doc-folder','announcement','qms-lift','damage-demand'));
end $c$;


create or replace function wlf_private.ri_has(u uuid, module text) returns boolean
language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.wlf_profiles p where p.id=u and p.status='Approved' and (p.role='Super Admin' or module=any(p.permissions)))
$$;
revoke all on function wlf_private.ri_has(uuid,text) from public, anon, authenticated;


create or replace function wlf_private.damage_demand_row(d wlf_private.damage_demands)
returns jsonb language sql stable set search_path='' as $$
  select jsonb_build_object(
    'id',d.request_id,'number',d.demand_no,'reference','DD-'||d.demand_no,
    'category',d.category,'requestReference',d.request_reference,'requesterName',d.requester_name,
    'project',d.project,'lift',d.lift_id,'controllers',d.controllers,'problemCategories',d.problem_categories,
    'itemName',d.item_name,'itemCode',d.item_code,'itemSpec',d.item_spec,'quantity',d.quantity,
    'itemPrice',d.item_price,
    'status',case when d.received_at is null then 'Pending' else 'Received' end,
    'createdAt',d.created_at,'receivedAt',d.received_at,'receivedBy',d.received_name,'receivedComment',coalesce(d.received_comment,''),
    'confirmedBy',d.confirmed_name,'durationMinutes',d.duration_minutes,
    'demandSupplier',coalesce(d.supplier,''),
    'supplierClaim',d.claim_at is not null,
    'supplierConfirmed',d.confirm_at is not null,
    'supplier',jsonb_build_object('name',coalesce(d.claim_supplier,''),'date',d.claim_date,'note',coalesce(d.claim_note,''),
      'reference',coalesce(d.claim_ref,''),
      'claimAt',d.claim_at,'claimBy',d.claim_name,'confirmAt',d.confirm_at,'confirmBy',d.confirm_name,
      'receivedAt',d.sc_received_at,'receivedBy',d.sc_received_name,
      'undoAt',d.sc_undo_at,'undoBy',d.sc_undo_name,
      'status',case when d.confirm_at is null then null when d.sc_received_at is null then 'Pending' else 'Received' end)
  )
$$;


create or replace function wlf_private.recycle_api(a text, p jsonb, u public.wlf_profiles) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  b wlf_private.recycle_bin;
  x jsonb;
  ids bigint[];
  counts jsonb := '{}';
  n integer;
  proj public.wlf_ri_projects;
  everything boolean := coalesce(p->>'all','')='true';
begin
  if u.role is distinct from 'Super Admin' then raise exception 'Permission denied: Super Admin only'; end if;
  -- forget rows whose item is gone or was brought back some other way
  delete from wlf_private.recycle_bin r where
       (r.kind='request' and not exists(select 1 from public.wlf_requests q where q.id::text=r.ref and q.deleted_at is not null))
    or (r.kind='ri-entry' and not exists(select 1 from public.wlf_ri_entries q where q.id::text=r.ref and q.deleted_at is not null))
    or (r.kind='project' and not exists(select 1 from public.wlf_ri_projects q where q.id::text=r.ref and q.deleted_at is not null))
    or (r.kind='troubleshooting' and not exists(select 1 from public.wlf_troubleshooting q where q.id=r.ref and q.deleted)
    or (r.kind='qms-lift' and not exists(select 1 from wlf_private.qms_lifts q where q.id::text=r.ref and q.deleted_at is not null)));

  if a='getRecycleBin' then
    return jsonb_build_object(
      'items',coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'kind',r.kind,'label',r.label,'detail',r.detail,
          'deletedBy',coalesce(wlf_private.person_label(r.deleted_by),''),'deletedAt',r.deleted_at) order by r.deleted_at desc, r.id desc)
        from wlf_private.recycle_bin r),'[]'::jsonb),
      'purges',coalesce((select jsonb_agg(jsonb_build_object('at',l.at,'by',coalesce(wlf_private.person_label(l.actor),''),
          'what',l.what,'counts',l.counts) order by l.at desc, l.id desc)
        from (select * from wlf_private.purge_log order by at desc, id desc limit 30) l),'[]'::jsonb));

  elsif a='restoreRecycleItem' then
    select * into b from wlf_private.recycle_bin where id=nullif(p->>'id','')::bigint for update;
    if not found then raise exception 'This item is no longer in the recycle bin. Refresh the list.'; end if;
    x := b.payload;
    begin
      if b.kind='request' then
        update public.wlf_requests set deleted_at=null, revision=revision+1, updated_at=now() where id=b.ref::uuid;
        insert into public.wlf_history(request_id,actor,action,comment) values(b.ref::uuid,u.id,'restore','Restored from the recycle bin');
      elsif b.kind='ri-entry' then
        update public.wlf_ri_entries set deleted_at=null, revision=revision+1, updated_at=now() where id=b.ref::uuid;
      elsif b.kind='project' then
        update public.wlf_ri_projects set deleted_at=null, revision=revision+1, updated_at=now() where id=b.ref::uuid;
      elsif b.kind='task' then
        select * into proj from public.wlf_ri_projects where id=(x->>'project')::uuid for update;
        if not found then raise exception 'The project of this task no longer exists. Delete the task permanently instead.'; end if;
        if proj.deleted_at is not null then raise exception 'Restore the project "%" first.', proj.data->>'name'; end if;
        if not exists(select 1 from jsonb_array_elements(proj.data->'tasks') t where t->>'id'=x->'task'->>'id') then
          if jsonb_array_length(proj.data->'tasks')>=150 then raise exception 'This project already has 150 tasks.'; end if;
          update public.wlf_ri_projects set data=jsonb_set(data,'{tasks}',(data->'tasks')||jsonb_build_array(x->'task')),
            revision=revision+1, updated_at=now() where id=proj.id;
        end if;
      elsif b.kind='troubleshooting' then
        update public.wlf_troubleshooting set deleted=false, revision=revision+1,
          content=jsonb_set(content,'{revision}',to_jsonb(revision+1)) where id=b.ref;
      elsif b.kind='document' then
        if not exists(select 1 from public.wlf_document_categories where id=(x->>'category')::uuid) then
          raise exception 'Its sub menu was deleted. Restore the sub menu first.';
        end if;
        if not exists(select 1 from public.wlf_document_folders where id=nullif(x->>'folder','')::uuid) then
          x := x||jsonb_build_object('folder',null);
        end if;
        insert into public.wlf_documents select * from jsonb_populate_record(null::public.wlf_documents,x) on conflict (id) do nothing;
      elsif b.kind='doc-folder' then
        if not exists(select 1 from public.wlf_document_categories where id=(x->>'category')::uuid) then
          raise exception 'Its sub menu was deleted. Restore the sub menu first.';
        end if;
        if not exists(select 1 from public.wlf_document_folders where id=nullif(x->>'parent','')::uuid) then
          x := x||jsonb_build_object('parent',null);
        end if;
        insert into public.wlf_document_folders select * from jsonb_populate_record(null::public.wlf_document_folders,x) on conflict (id) do nothing;
      elsif b.kind='doc-category' then
        insert into public.wlf_document_categories select * from jsonb_populate_record(null::public.wlf_document_categories,x->'category') on conflict (id) do nothing;
        loop  -- parents first
          insert into public.wlf_document_folders
          select r.* from jsonb_populate_recordset(null::public.wlf_document_folders,coalesce(x->'folders','[]')) r
          where not exists(select 1 from public.wlf_document_folders z where z.id=r.id)
            and (r.parent is null or exists(select 1 from public.wlf_document_folders z where z.id=r.parent));
          get diagnostics n = row_count;
          exit when n=0;
        end loop;
        insert into public.wlf_documents select r.* from jsonb_populate_recordset(null::public.wlf_documents,coalesce(x->'documents','[]')) r
          on conflict (id) do nothing;
      elsif b.kind='qms-lift' then
        update wlf_private.qms_lifts set deleted_at=null,deleted_by=null,revision=revision+1,updated_at=now(),
          history=history||jsonb_build_array(jsonb_build_object('at',now(),'by',coalesce(u.name,''),'action','restored from the recycle bin'))
          where id=b.ref::uuid and deleted_at is not null;
      elsif b.kind='damage-demand' then
        insert into wlf_private.damage_demands select * from jsonb_populate_record(null::wlf_private.damage_demands,x);
      elsif b.kind='announcement' then
        insert into wlf_private.announcements select * from jsonb_populate_record(null::wlf_private.announcements,x) on conflict (id) do nothing;
      end if;
    exception when unique_violation then
      raise exception 'Cannot restore "%": another item with the same name or code exists now. Rename or delete that one first.', b.label;
    end;
    delete from wlf_private.recycle_bin where id=b.id;
    return jsonb_build_object('restored',b.kind,'label',b.label);

  elsif a='purgeRecycleItems' then
    if everything then
      if p->>'confirm' is distinct from 'DELETE' then raise exception 'Type DELETE to empty the recycle bin.'; end if;
      select array_agg(id) into ids from wlf_private.recycle_bin;
    else
      if jsonb_typeof(p->'ids') is distinct from 'array' or jsonb_array_length(p->'ids') not between 1 and 1000 then
        raise exception 'Select the items to delete.';
      end if;
      select array_agg(r.id) into ids from wlf_private.recycle_bin r
        where r.id::text in (select jsonb_array_elements_text(p->'ids'));
    end if;
    if ids is null then raise exception 'Nothing to delete. Refresh the list.'; end if;
    for b in select * from wlf_private.recycle_bin where id=any(ids) order by id for update loop
      if b.kind='request' then
        if exists(select 1 from public.wlf_requests where id=b.ref::uuid and deleted_at is not null) then
          insert into wlf_private.archived_operations select o.actor,o.mutation_id,o.request_id
            from public.wlf_operations o where o.request_id=b.ref::uuid on conflict do nothing;
          delete from public.wlf_operations where request_id=b.ref::uuid;
          delete from public.wlf_history where request_id=b.ref::uuid;
          delete from wlf_private.damage_demands where request_id=b.ref::uuid;
          delete from public.wlf_requests where id=b.ref::uuid;
        end if;
      elsif b.kind='damage-demand' then
        delete from wlf_private.damage_demands where request_id=b.ref::uuid;
      elsif b.kind='ri-entry' then
        if exists(select 1 from public.wlf_ri_entries where id=b.ref::uuid and deleted_at is not null) then
          insert into wlf_private.ri_entry_archive(id) values(b.ref::uuid) on conflict do nothing;
          delete from public.wlf_ri_entries where id=b.ref::uuid;
        end if;
      elsif b.kind='project' then
        delete from public.wlf_ri_projects where id=b.ref::uuid and deleted_at is not null;
      elsif b.kind='troubleshooting' then
        delete from public.wlf_troubleshooting where id=b.ref and deleted;
      elsif b.kind='qms-lift' then
        delete from wlf_private.qms_lifts where id=b.ref::uuid and deleted_at is not null;
      end if;  -- tasks, documents, sub menus, folders, announcements live only in the bin row
      counts := counts||jsonb_build_object(b.kind,coalesce((counts->>b.kind)::integer,0)+1);
    end loop;
    delete from wlf_private.recycle_bin where id=any(ids);
    if coalesce((counts->>'qms-lift')::integer,0)>0 then perform wlf_private.hw_snap_gc(); end if;
    insert into wlf_private.purge_log(actor,what,counts)
      values(u.id,case when everything then 'Empty bin' else 'Delete permanently' end,counts);
    return jsonb_build_object('deleted',cardinality(ids),'counts',counts);
  end if;
  raise exception 'Unsupported recycle bin action';
end
$$;


create or replace function wlf_private.workspace_activity(own boolean, since_at timestamptz, until_at timestamptz)
returns table(actor uuid,happened_at timestamptz,section text,entry text,outcome text,minutes numeric,completed boolean)
language sql stable set search_path='' as $$
  with viewer as (select * from wlf_private.me()), allowed as materialized (
    select s.section from wlf_private.workspace_sections(own) s
  ), support as not materialized (
    select r.* from public.wlf_requests r cross join viewer u
    where r.deleted_at is null and exists(select 1 from allowed a where a.section='support')
      and wlf_private.team(r.category) and (u.role<>'User' or r.created_by=u.id)
  ), usage_codes(action,option_key,section) as (values
    ('Component Selection','selection','selection'),
    ('Travel Time Calculation','calc:travel','calculations'),
    ('Power Calculation','calc:power','calculations'),
    ('Speed & Slip Calculation','calc:speed','calculations'),
    ('Motor Power Justification','calc:motor','calculations'),
    ('Energy Bill Calculation','calc:energy','calculations'),
    ('Solar Sizing Calculation','calc:solar','calculations')
  ), entries(actor,happened_at,section,entry,outcome,minutes,completed) as not materialized (
    select r.created_by,r.created_at,'support',r.reference||' · '||t.title,'Submitted',null::numeric,false
    from support r join wlf_private.support_teams() t on t.id=r.category
    union all
    select h.actor,h.at,'support',r.reference||' · '||t.title,
      case h.action when 'receive' then 'Received' when 'solve' then 'Solved' when 'notSolved' then 'Not Solved'
      when 'forward' then 'Forwarded' else 'Kept pending' end,
      case when h.action='solve' and h.actor=r.solved_by and h.at=r.solved_at then r.duration_minutes end,
      h.action='solve'
    from public.wlf_history h join support r on r.id=h.request_id
    join wlf_private.support_teams() t on t.id=r.category
    where h.action in ('receive','solve','notSolved','forward','pending')
    union all
    select e.owner,e.created_at,'activity',coalesce(
      (select nullif(e.values->>(f->>'id'),'')||' · '||c.name
        from jsonb_array_elements(e.form_schema->'fields') f
        where lower(btrim(f->>'label')) in ('task name','project name','report title')
          and coalesce(e.values->>(f->>'id'),'')<>'' limit 1),c.name),e.status,
      (select (e.values->>(f->>'id'))::numeric
        from jsonb_array_elements(e.form_schema->'fields') f
        where lower(regexp_replace(f->>'label','[^a-zA-Z]','','g')) in ('durationmin','durationminute','durationminutes')
          and (e.values->>(f->>'id')) ~ '^[0-9]{1,8}([.][0-9]{1,2})?$' limit 1),
      e.status in ('Completed','Solved','Done')
    from public.wlf_ri_entries e join public.wlf_ri_categories c on c.id=e.category
    where e.deleted_at is null and exists(select 1 from allowed a where a.section='activity')
    union all
    select r.owner,r.created_at,'projects',r.data->>'name',r.data->>'status',null::numeric,r.data->>'status'='Done'
    from public.wlf_ri_projects r where r.deleted_at is null and exists(select 1 from allowed a where a.section='projects')
    union all
    select e.actor,e.event_at,'damage','DD-'||d.demand_no||' · '||d.item_name,e.outcome,null::numeric,e.outcome='Received'
    from wlf_private.damage_demands d cross join lateral
      (values(d.confirmed_by,d.created_at,'Demand raised'),(d.received_by,d.received_at,'Received')) e(actor,event_at,outcome)
    where e.event_at is not null and exists(select 1 from allowed a where a.section='damage')
    union all
    select q.owner,q.created_at,'qms',q.project||' · '||q.component,q.status,null::numeric,q.status='Verified'
    from wlf_private.qms_components q where exists(select 1 from allowed a where a.section='qms')
    union all
    select l.actor,l.at,k.section,l.action,'Used',null::numeric,false
    from public.wlf_usage l join usage_codes k on k.action=l.action
    where wlf_private.can(k.option_key)
    union all
    select l.actor,l.at,'troubleshooting',l.action,'Viewed',null::numeric,false
    from public.wlf_usage l where l.action like 'Troubleshooting / %' and exists(
      select 1 from public.wlf_troubleshooting t
      where not t.deleted and t.controller=split_part(l.action,' / ',2)
        and (case when t.controller='GENERAL' or t.content->>'kind'='procedure'
          then t.content->>'category' else 'Error Solution' end)=split_part(l.action,' / ',3)
        and wlf_private.can(case when t.controller='GENERAL' then 'tb:general:'||t.id
          when t.content->>'kind'='procedure' then 'tb:option:'||t.id else 'tb:'||t.controller||':error' end))
    union all
    select l.actor,l.at,'documents',l.details,'Link opened',null::numeric,false
    from public.wlf_usage l where l.action='Documents Links'
      and exists(select 1 from allowed a where a.section='documents')
  )
  select e.* from entries e cross join viewer u
  where (e.section not in ('activity','projects') or wlf_private.ri_has(e.actor, case when e.section='activity' then 'ri:activity' else 'ri:projects' end))
    and (not own or e.actor=u.id)
    and (since_at is null or e.happened_at>=since_at)
    and (until_at is null or e.happened_at<until_at)
$$;


create or replace function wlf_private.admin_insights(p jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare pr record; all_lifts boolean;
begin
  if not wlf_private.ri_enabled('workspace:dashboard') then raise exception 'Admin Panel access required'; end if;
  select * into pr from wlf_private.period(p);
  all_lifts := coalesce(p->>'qmsScope','')='all';
  return jsonb_build_object('from',pr.d_from,'to',pr.d_to,'qmsScope',case when all_lifts then 'all' else 'period' end,
    'qms',(
      with lifts as (
        select l.id, btrim(l.lift_id) lift_id, btrim(l.project) project, coalesce(nullif(btrim(l.system),''),'Not set') sys,
               coalesce(nullif(btrim(l.controller_model),''),'') controller, l.created_at, l.parts, l.selection
          from wlf_private.qms_lifts l
         where l.deleted_at is null and not exists(select 1 from wlf_private.qms_lift_extra x where x.lift_id=l.id and x.is_test)
           and (all_lifts or (l.created_at>=pr.t_from and l.created_at<pr.t_to))),
      used as (
        -- one row per lift, category and model (an AVR model has many rows of its own: counted once)
        select distinct x.lift, x.lift_id, x.project, x.sys, x.at, x.category, x.model, x.code, x.brand from (
          select l.id lift, l.lift_id, l.project, l.sys, l.created_at at, 'Controller' category, l.controller model, '' code, l.sys brand
            from lifts l where l.controller<>''
          union all
          select l.id, l.lift_id, l.project, l.sys, l.created_at, 'Motor',
                 coalesce((select it->>'value' from jsonb_array_elements(coalesce(s.sel->'categories'->0->'items','[]'::jsonb)) it where it->>'label' ~* '^\s*motor model\s*$' limit 1),
                          (select it->>'value' from jsonb_array_elements(coalesce(s.sel->'categories'->0->'items','[]'::jsonb)) it where it->>'label' ~* 'model' limit 1),''),
                 '',
                 coalesce((select it->>'value' from jsonb_array_elements(coalesce(s.sel->'categories'->0->'items','[]'::jsonb)) it where it->>'label' ~* 'brand' limit 1),'')
            from lifts l cross join lateral (select wlf_private.qms_sel_open(l.selection) sel) s
           where jsonb_typeof(s.sel)='object'
          union all
          select l.id, l.lift_id, l.project, l.sys, l.created_at,
                 case when e->>'section'='avr' then 'AVR'
                      else coalesce(nullif(btrim(e->>'grp'),''), nullif(btrim(e->>'hardware'),''), initcap(coalesce(e->>'section','Other'))) end,
                 case when e->>'section'='avr' then coalesce(nullif(btrim(e->>'model'),''),'AVR')
                      else concat_ws(' · ', nullif(btrim(e->>'hardware'),''), nullif(btrim(e->>'spec'),''), nullif(btrim(e->>'name'),'')) end,
                 case when e->>'section'='avr' then '' else coalesce(e->>'code','') end,
                 case when e->>'section'='avr' then '' else coalesce(e->>'brand','') end
            from lifts l cross join lateral jsonb_array_elements(wlf_private.qms_parts_open(l.parts)) e
        ) x where coalesce(x.model,'')<>''),
      models as (
        -- v2.7.8: the 300 newest sites per model come from one ranked pass (before, every model re-read the whole list)
        select u.category, u.model, max(u.code) code, max(u.brand) brand,
               count(distinct u.lift) lifts, count(distinct lower(u.project)) projects,
               jsonb_agg(jsonb_build_object('liftId',u.lift_id,'project',u.project,'system',u.sys,'at',u.at) order by u.at desc, u.lift_id) filter (where u.rn<=300) sites
          from (select x.*, row_number() over (partition by x.category, x.model order by x.at desc, x.lift_id) rn from used x) u
         group by u.category, u.model)
      select jsonb_build_object(
        'lifts',(select count(*) from lifts),
        'projects',(select count(distinct lower(project)) from lifts),
        'allLifts',(select count(*) from wlf_private.qms_lifts q where q.deleted_at is null and not exists(select 1 from wlf_private.qms_lift_extra x where x.lift_id=q.id and x.is_test)),
        'systems',coalesce((select jsonb_agg(jsonb_build_object('system',s.sys,'projects',s.projects,'lifts',s.lifts,'controllers',s.controllers) order by s.lifts desc, s.sys)
          from (select l.sys, count(distinct lower(l.project)) projects, count(*) lifts,
                       (select jsonb_agg(jsonb_build_object('model',c.controller,'lifts',c.n) order by c.n desc, c.controller)
                          from (select controller, count(*) n from lifts z where z.sys=l.sys and z.controller<>'' group by controller) c) controllers
                  from lifts l group by l.sys) s),'[]'::jsonb),
        'categories',coalesce((select jsonb_agg(jsonb_build_object('category',c.category,'lifts',c.lifts,'projects',c.projects,'models',c.models) order by c.ord, c.category)
          from (select m.category,
                       (select count(distinct v.lift) from used v where v.category=m.category) lifts,
                       (select count(distinct lower(v.project)) from used v where v.category=m.category) projects,
                       case m.category when 'Controller' then 0 when 'Motor' then 1 when 'AVR' then 2 else 3 end ord,
                       jsonb_agg(jsonb_build_object('model',m.model,'code',m.code,'brand',m.brand,'lifts',m.lifts,'projects',m.projects,'sites',m.sites) order by m.lifts desc, m.model) models
                  from models m group by m.category) c),'[]'::jsonb),
'bigParts',coalesce((
          select jsonb_agg(jsonb_build_object('group',g.grp,'models',g.models) order by g.ord)
          from (
            select x.grp, case x.grp when 'Controller' then 0 when 'AVR' then 1 when 'COP display' then 2 when 'LOP display' then 3 else 4 end ord,
                   jsonb_agg(jsonb_build_object('name',x.name,'system',x.system,'code',x.code,'lifts',x.lifts,'projects',x.projects,
                     'pctLifts',case when (select count(*) from lifts)>0 then round(x.lifts*100.0/(select count(*) from lifts),1) else 0 end,
                     'pctProjects',case when (select count(distinct lower(project)) from lifts)>0 then round(x.projects*100.0/(select count(distinct lower(project)) from lifts),1) else 0 end)
                     order by x.lifts desc, x.name) models
              from (
                select i.grp, i.name, i.system, i.code, count(distinct m.lift) lifts, count(distinct lower(m.project)) projects
                  from (
                    select distinct 'Controller'::text grp, h.model name, h.system, ''::text code
                      from wlf_private.hw_catalogue h where h.deleted_at is null and h.system in ('MOT','NICE3000+')
                    union
                    select distinct 'AVR'::text, h.model, h.system, ''::text
                      from wlf_private.hw_catalogue h where h.deleted_at is null and h.system='AVR'
                    union
                    select distinct case when h.grp ~* 'cop\s*display' then 'COP display' when h.grp ~* '^\s*lop' then 'LOP display' else 'Transom display' end,
                           concat_ws(' · ', nullif(btrim(h.hardware),''), nullif(btrim(h.spec),'')), h.system, h.item_code
                      from wlf_private.hw_catalogue h
                     where h.deleted_at is null and h.item_code<>'' and (h.grp ~* 'cop\s*display' or h.grp ~* '^\s*lop' or h.grp ~* 'transom')
                  ) i
                  left join used m on (i.grp in ('Controller','AVR') and m.category=i.grp and m.model=i.name)
                                   or (i.grp not in ('Controller','AVR') and m.code=i.code)
                 where coalesce(i.name,'')<>''
                 group by i.grp, i.name, i.system, i.code
              ) x
             group by x.grp
          ) g
        ),'[]'::jsonb))),
    'claims',(
      with c as (
        select d.demand_no, coalesce(nullif(btrim(d.claim_supplier),''), nullif(btrim(d.supplier),''), 'Not named') supplier,
               concat_ws(' · ', nullif(btrim(d.item_name),''), nullif(btrim(coalesce(d.component_model,'')),''), nullif(btrim(d.item_spec),'')) item,
               coalesce(d.quantity,0) qty, d.sc_received_at is not null received
          from wlf_private.damage_demands d
         where d.confirm_at is not null and d.confirm_at>=pr.t_from and d.confirm_at<pr.t_to)
      select jsonb_build_object(
        'claims',(select count(*) from c),
        'pending',(select count(*) from c where not received),
        'received',(select count(*) from c where received),
        'units',(select coalesce(sum(qty),0) from c),
        'waiting',(select count(*) from wlf_private.damage_demands d where d.claim_at is not null and d.confirm_at is null and d.claim_at>=pr.t_from and d.claim_at<pr.t_to),
        'pendingNow',(select count(*) from wlf_private.damage_demands d where d.confirm_at is not null and d.sc_received_at is null),
        'suppliers',coalesce((select jsonb_agg(jsonb_build_object('supplier',s.supplier,'claims',s.n,'pending',s.p,'received',s.r,'units',s.u,'topItem',s.top_item,'topUnits',s.top_units) order by s.n desc, s.u desc, s.supplier)
          from (select x.supplier, count(*) n, count(*) filter (where not x.received) p, count(*) filter (where x.received) r, coalesce(sum(x.qty),0) u,
                       (select t.item from c t where t.supplier=x.supplier group by t.item order by sum(t.qty) desc, count(*) desc, t.item limit 1) top_item,
                       (select sum(t.qty) from c t where t.supplier=x.supplier group by t.item order by sum(t.qty) desc, count(*) desc, t.item limit 1) top_units
                  from c x group by x.supplier) s),'[]'::jsonb),
        'components',coalesce((select jsonb_agg(jsonb_build_object('item',k.item,'supplier',k.supplier,'claims',k.n,'units',k.u,'pending',k.p) order by k.u desc, k.n desc, k.item)
          from (select x.item, x.supplier, count(*) n, coalesce(sum(x.qty),0) u, count(*) filter (where not x.received) p
                  from c x group by x.item, x.supplier order by u desc, n desc, x.item limit 20) k),'[]'::jsonb))));
end
$$;


-- ---------------------------------------------------------------- 5. RPC wrapper: test entries, task progress, damage demand delete and comment
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v289(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v289;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  result jsonb;
  p jsonb := coalesce(args->0,'{}'::jsonb);
  me public.wlf_profiles := wlf_private.me();
  sup boolean := me.role='Super Admin';
  was_test boolean := false;
  cmt text;
  d wlf_private.damage_demands;
begin
  -- a test entry tick can only be set or cleared by the Super Admin; other users keep the saved value
  if a='saveQmsLift' and jsonb_typeof(p)='object' and p ? 'extra' and jsonb_typeof(p->'extra')='object' and not sup then
    if coalesce(p->>'id','') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      select coalesce((select e.is_test from wlf_private.qms_lift_extra e where e.lift_id=(p->>'id')::uuid),false) into was_test;
    end if;
    args := jsonb_set(args,'{0,extra,isTest}',to_jsonb(coalesce(was_test,false)));
  end if;

  -- R&I project task: Done = 100 %, Pending = 0 %
  if a='saveRiProject' and jsonb_typeof(p->'data'->'tasks')='array' then
    args := jsonb_set(args,'{0,data,tasks}',coalesce((
      select jsonb_agg(case when t->>'status'='Done' then t||'{"progress":100}'::jsonb
                            when t->>'status'='Pending' then t||'{"progress":0}'::jsonb
                            else t end order by o)
        from jsonb_array_elements(p->'data'->'tasks') with ordinality z(t,o)),'[]'::jsonb));
  end if;

  -- Super Admin deletes only the damage demand part; the Technical Support request stays
  if a='deleteDamageDemand' then
    if not sup then raise exception 'Only the Super Admin can delete a damage demand.'; end if;
    select * into d from wlf_private.damage_demands where request_id=(p->>'id')::uuid for update;
    if not found then raise exception 'Damage demand not found. Refresh the list.'; end if;
    perform wlf_private.bin_add('damage-demand', d.request_id::text, 'DD-'||d.demand_no||' · '||coalesce(d.item_name,''),
      coalesce(d.project,'')||' · '||coalesce(d.lift_id,''), to_jsonb(d), me.id);
    delete from wlf_private.damage_demands where request_id=d.request_id;
    return jsonb_build_object('deleted',true,'reference','DD-'||d.demand_no);
  end if;

  cmt := left(btrim(coalesce(case when a='receiveDamageDemand' then p->>'comment' end,'')),500);
  result := wlf_private.rpc_before_v289(a,args);

  if a='receiveDamageDemand' and cmt<>'' and jsonb_typeof(result)='object' then
    update wlf_private.damage_demands set received_comment=cmt
      where request_id=(p->>'id')::uuid and received_by=me.id and received_comment is distinct from cmt
      returning * into d;
    if found then result := wlf_private.damage_demand_detail(d); end if;
  end if;

  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.8.9');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v289(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;


notify pgrst, 'reload schema';
commit;

select to_regprocedure('wlf_private.rpc_before_v289(text,jsonb)') is not null as v289_ready,
       position('bigParts' in pg_get_functiondef('wlf_private.admin_insights(jsonb)'::regprocedure))>0 as qms_groups_ready,
       position('ri_has' in pg_get_functiondef('wlf_private.workspace_activity(boolean,timestamp with time zone,timestamp with time zone)'::regprocedure))>0 as ri_access_ready;
