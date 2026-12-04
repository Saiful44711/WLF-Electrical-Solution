-- =====================================================================
-- WLF Electrical Solution v2.9.4
--   * Technical Support cards: Pending first (oldest first), then In Process (Received / Forwarded), Hold,
--     Under Observation; Solved, Not Solved and Cancelled move to the bottom (newest change first).
--   * Damage Repair / Damage Waste red counts: an item of a deleted demand is no longer counted.
--   * Monthly Damage Demand report and the Excel backup carry every item of a demand
--     (item status, warranty status, price).
--   * System status: database size, file storage size and the largest tables (Super Admin).
--   * Super Admin action log: deletes, restores, undo, imports, settings and access changes in one list.
--   * "Claim Sent to Supplier" is now "Supplier Claimed" in the access list.
--   * Row Level Security on the online-presence table (extra safety; it was never reachable from a browser).
--   * Every earlier record keeps its data. Re-runnable.
-- =====================================================================
begin;

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v293(text,jsonb)') is null then
    raise exception 'apply UPDATE_V293.sql first';
  end if;
end $r$;

-- ---------------------------------------------------------------- 1. presence: Row Level Security
alter table wlf_private.presence enable row level security;
revoke all on table wlf_private.presence from public, anon, authenticated;

-- ---------------------------------------------------------------- 2. Technical Support: open requests first
do $r$ begin
  if to_regprocedure('wlf_private.filtered_before_v294(jsonb)') is null then
    alter function wlf_private.filtered(jsonb) rename to filtered_before_v294;
  end if;
end $r$;

create or replace function wlf_private.support_rank(st text) returns integer
language sql immutable set search_path='' as $$
  select case st when 'Pending' then 0 when 'Received' then 1 when 'Forwarded' then 1 when 'Hold' then 2
                 when 'Under Observation' then 3 when 'Solved' then 4 when 'Not Solved' then 4 else 5 end
$$;

-- the list of the Technical Support page asks for {order:'open'}; reports keep the newest change first
create or replace function wlf_private.filtered(f jsonb)
returns setof public.wlf_requests language sql stable security definer set search_path='' as $$
  select r.* from wlf_private.filtered_before_v294(f) r
  order by case when f->>'order'='open' then wlf_private.support_rank(r.status) else 0 end,
           case when f->>'order'='open' and r.status='Pending' then r.created_at end asc nulls last,
           r.updated_at desc, r.id
$$;

-- ---------------------------------------------------------------- 3. monthly Damage Demand report: every item
do $r$ begin
  if to_regprocedure('wlf_private.report_data_before_v294(text,date)') is null then
    alter function wlf_private.report_data(text,date) rename to report_data_before_v294;
  end if;
end $r$;

create or replace function wlf_private.damage_items_export(rid uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(jsonb_build_object('position',i.position,'item',i.item_name,'code',i.item_code,'spec',i.item_spec,
      'supplier',coalesce(i.supplier,''),'brand',coalesce(i.brand,''),'model',coalesce(i.component_model,''),'price',i.item_price,
      'quantity',i.quantity,'stage',i.stage,'sentAt',i.sent_at,'factoryAt',i.factory_at,'repairedAt',i.repaired_at,
      'storeAt',i.store_at,'wastedAt',i.wasted_at,'wasteDoneAt',i.waste_done_at) order by i.position),'[]'::jsonb)
  from wlf_private.damage_items i where i.demand_id=rid
$$;

create or replace function wlf_private.report_data(kind text, mon date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare out jsonb;
begin
  out := wlf_private.report_data_before_v294(kind,mon);
  if kind='damage' and jsonb_typeof(out->'records')='array' then
    out := jsonb_set(out,'{records}',coalesce((
      select jsonb_agg(case when d.request_id is null then r
               else r||jsonb_build_object('items',wlf_private.damage_items_export(d.request_id),
                 'warranty',wlf_private.damage_warranty(d.form_values),'flow',wlf_private.damage_flow_status(d),
                 'price',d.item_price) end order by o)
        from jsonb_array_elements(out->'records') with ordinality t(r,o)
        left join wlf_private.damage_demands d on 'DD-'||d.demand_no=r->>'reference'),'[]'::jsonb));
  end if;
  return out;
end
$$;

-- ---------------------------------------------------------------- 4. Excel backup of Damage Demand / Supplier Claim: every item
do $r$ begin
  if to_regprocedure('public.wlf_excel_admin_before_v294(text,uuid,jsonb)') is null then
    alter function public.wlf_excel_admin(text,uuid,jsonb) rename to wlf_excel_admin_before_v294;
  end if;
end $r$;

create or replace function public.wlf_excel_admin(action text, actor uuid, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare out jsonb;
begin
  out := public.wlf_excel_admin_before_v294(action,actor,payload);
  -- the items are added beside the stored demand; the fingerprint and the restore read only "demand"
  if jsonb_typeof(out)='object' and out->>'kind' in ('damage','claim') and jsonb_typeof(out->'records')='array' then
    out := jsonb_set(out,'{records}',coalesce((
      select jsonb_agg(r||jsonb_build_object('items',wlf_private.damage_items_export((r->>'id')::uuid),
               'warranty',wlf_private.damage_warranty(r->'demand'->'form_values')) order by o)
        from jsonb_array_elements(out->'records') with ordinality t(r,o)),'[]'::jsonb));
  end if;
  return out;
end
$$;
alter function public.wlf_excel_admin(text,uuid,jsonb) set jit = 'off';

-- ---------------------------------------------------------------- 5. Super Admin action log
create table if not exists wlf_private.admin_log(
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid,
  actor_name text not null default '',
  action text not null,
  detail jsonb not null default '{}'::jsonb
);
create index if not exists admin_log_at_idx on wlf_private.admin_log(at desc);
alter table wlf_private.admin_log enable row level security;
revoke all on wlf_private.admin_log from public, anon, authenticated;

-- only these keys of a request are kept (never a password, a token or form text)
create or replace function wlf_private.admin_log_detail(p jsonb, result jsonb) returns jsonb
language sql immutable set search_path='' as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id',left(p->>'id',80),'ids',case when jsonb_typeof(p->'ids')='array' then jsonb_array_length(p->'ids') end,
    'email',left(p->>'email',160),'reference',left(coalesce(p->>'reference',result->>'reference'),80),
    'system',left(p->>'system',80),'model',left(p->>'model',120),
    'name',left(coalesce(p->>'name',p->>'title'),160),'category',left(p->>'category',80),'kind',left(p->>'kind',80),
    'from',left(p->>'from',20),'to',left(p->>'to',20),
    'yellowDays',p->>'yellowDays','redDays',p->>'redDays',
    'rows',case when jsonb_typeof(p->'rows')='array' then jsonb_array_length(p->'rows') end,
    'removed',coalesce(result->>'removed',result->>'deleted',result->>'restored',result->>'purged'),
    'undone',result->>'undone'))
$$;

-- ---------------------------------------------------------------- 6. database size (Super Admin)
create or replace function wlf_private.db_size() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare files bigint := null; nfiles bigint := null;
begin
  if to_regclass('storage.objects') is not null then
    execute 'select coalesce(sum((metadata->>''size'')::bigint),0), count(*) from storage.objects' into files, nfiles;
  end if;
  return jsonb_build_object(
    'database',pg_database_size(current_database()),
    'files',files,'fileCount',nfiles,
    'tables',(select coalesce(jsonb_agg(jsonb_build_object('name',t.n,'bytes',t.b,'rows',t.r) order by t.b desc),'[]'::jsonb) from (
       select c.relname n, pg_total_relation_size(c.oid) b, greatest(c.reltuples,0)::bigint r
         from pg_class c join pg_namespace s on s.oid=c.relnamespace
        where c.relkind='r' and s.nspname in ('public','wlf_private')
        order by pg_total_relation_size(c.oid) desc limit 8) t));
end
$$;

-- ---------------------------------------------------------------- 7. access list: Supplier Claimed
do $r$ begin
  if to_regprocedure('wlf_private.catalog_before_v294()') is null then
    alter function wlf_private.catalog() rename to catalog_before_v294;
  end if;
end $r$;

create or replace function wlf_private.catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(case when e->>'key'='supplier:claim' then jsonb_set(e,'{label}','"Mark \"Supplier Claimed\" on a Damage Demand"'::jsonb) else e end order by o),'[]'::jsonb)
    from jsonb_array_elements(wlf_private.catalog_before_v294()) with ordinality t(e,o)
$$;

-- ---------------------------------------------------------------- 8. RPC wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v294(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v294;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  p jsonb := coalesce(args->0,'{}'::jsonb);
  u public.wlf_profiles;
  result jsonb;
  days integer;
begin
  if a in ('getDbSize','getAdminLog') then
    u := wlf_private.me();
    if u.role is distinct from 'Super Admin' or u.status is distinct from 'Approved' then raise exception 'Permission denied: Super Admin only'; end if;
    if a='getDbSize' then return wlf_private.db_size(); end if;
    days := case when coalesce(p->>'days','') ~ '^[0-9]{1,3}$' then least(366,greatest(1,(p->>'days')::integer)) else 30 end;
    return jsonb_build_object('days',days,'rows',coalesce((select jsonb_agg(z.x order by z.at desc) from (
      select l.at, jsonb_build_object('at',l.at,'by',coalesce(nullif(wlf_private.person_label(l.actor),''),l.actor_name,''),
               'action',l.action,'detail',l.detail) x
        from wlf_private.admin_log l where l.at>=now()-make_interval(days=>days)
      union all
      select l.at, jsonb_build_object('at',l.at,'by',case when l.actor is null then '' else coalesce(wlf_private.person_label(l.actor),'') end,
               'action','saveAppUserAccess','detail',jsonb_build_object('user',coalesce(wlf_private.person_label(l.target),''),'changes',l.changes)) x
        from wlf_private.access_log l where l.at>=now()-make_interval(days=>days)
      order by 1 desc limit 500) z),'[]'::jsonb));
  end if;

  if a in ('deleteDocumentCategory','deleteDocument','deleteDocumentFolder','resetAppUserPassword','deleteSupportRequest','saveSupportSchema',
           'deleteRiEntry','deleteRiProject','deleteDamageDemand','undoDamageItem','undoDamageReceive','clearClientErrors','deleteCatalogueRow',
           'renameCatalogueModel','deleteCatalogueModel','importCatalogue','deleteQmsLift','deleteQmsField','saveSupportAging','deleteAnnouncement',
           'restoreRecycleItem','purgeRecycleItems','purgeUsageLog','purgeUsageRange','undoSupplierReceive','adminImportData','adminImportComponents') then
    u := wlf_private.me();
  end if;

  result := wlf_private.rpc_before_v294(a,args);

  if u.id is not null and u.role='Super Admin' then
    insert into wlf_private.admin_log(actor,actor_name,action,detail)
      values(u.id,coalesce(u.name,''),a,wlf_private.admin_log_detail(p,case when jsonb_typeof(result)='object' then result else '{}'::jsonb end));
    delete from wlf_private.admin_log where at<now()-interval '400 days';
  end if;

  if a='getNavBadges' and jsonb_typeof(result)='object' then
    -- an item counts only while its demand exists (a deleted demand keeps its items for the Recycle bin / Excel restore)
    if result->>'repairPending' is not null then
      result := result||jsonb_build_object('repairPending',(select count(*) from wlf_private.damage_items i
        join wlf_private.damage_demands d on d.request_id=i.demand_id where i.stage='Repair Pending'));
    end if;
    if result->>'wastePending' is not null then
      result := result||jsonb_build_object('wastePending',(select count(*) from wlf_private.damage_items i
        join wlf_private.damage_demands d on d.request_id=i.demand_id where i.stage='Wasted'));
    end if;
  elsif a='getSupportCards' and jsonb_typeof(result->'cards')='array' then
    result := jsonb_set(result,'{cards}',coalesce((select jsonb_agg(c order by wlf_private.support_rank(c->>'status'),
        case when c->>'status'='Pending' then c->>'submittedAt' end asc nulls last, c->>'updatedAt' desc, o)
      from jsonb_array_elements(result->'cards') with ordinality t(c,o)),'[]'::jsonb));
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.9.4');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.support_rank(text), wlf_private.filtered(jsonb), wlf_private.filtered_before_v294(jsonb) from public, anon, authenticated;
revoke all on function wlf_private.damage_items_export(uuid), wlf_private.report_data(text,date), wlf_private.report_data_before_v294(text,date) from public, anon, authenticated;
revoke all on function public.wlf_excel_admin_before_v294(text,uuid,jsonb), public.wlf_excel_admin(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.wlf_excel_admin(text,uuid,jsonb) to service_role;
revoke all on function wlf_private.admin_log_detail(jsonb,jsonb), wlf_private.db_size() from public, anon, authenticated;
revoke all on function wlf_private.catalog_before_v294() from public, anon, authenticated;
revoke all on function wlf_private.rpc_before_v294(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

commit;

select to_regprocedure('wlf_private.rpc_before_v294(text,jsonb)') is not null as v294_ready,
       (select relrowsecurity from pg_class where oid='wlf_private.presence'::regclass) as presence_protected,
       to_regclass('wlf_private.admin_log') is not null as admin_log_ready;
