-- =====================================================================
-- WLF Electrical Solution v2.8.1
--   * Technical Support: new sub-category lists that follow the Control System Brand (COP / LOP / Transom display, UPS, ARD, Encoder);
--     new "LOP display issue" and "Transom display issue"; the four old controller-specific LOP / transom categories are removed
--     from the forms (earlier requests keep what they recorded). Categories with a sub-category list come first.
--   * QMS: automatic unique serial number (production date YYMMDD + running number from 2036), new field "Control panel created by".
-- Needs UPDATE_V280.sql (v2.8.0). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v280(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V280.sql (v2.8.0) first. Nothing was changed.';
  end if;
end $pre$;

-- ---------------------------------------------------------------- 1. sub-category lists keyed "Category||Control System Brand"
do $r$ begin
  if to_regprocedure('wlf_private.form_values_before_v281(jsonb,jsonb,text,date,jsonb)') is null then
    alter function wlf_private.form_values(jsonb,jsonb,text,date,jsonb) rename to form_values_before_v281;
  end if;
  if to_regprocedure('wlf_private.form_fields_before_v281(jsonb)') is null then
    alter function wlf_private.form_fields(jsonb) rename to form_fields_before_v281;
  end if;
end $r$;

-- the brand-wise list for the chosen brand is used as the category's list
create or replace function wlf_private.form_resolve_v281(form jsonb, vals jsonb) returns jsonb
language sql immutable set search_path='' as $$
  select case when jsonb_typeof(form->'fields')<>'array' then form else
    jsonb_set(form,'{fields}',(select coalesce(jsonb_agg(
      case when f ? 'dependsOn' and jsonb_typeof(f->'optionMap')='object'
             and exists(select 1 from jsonb_object_keys(f->'optionMap') k where position('||' in k)>0)
        then jsonb_set(f,'{optionMap}',
          coalesce((select jsonb_object_agg(k,v) from jsonb_each(f->'optionMap') e(k,v) where position('||' in k)=0),'{}'::jsonb)
          ||coalesce((select jsonb_object_agg(split_part(k,'||',1),v) from jsonb_each(f->'optionMap') e(k,v)
                      where position('||' in k)>0 and split_part(k,'||',2)=btrim(coalesce(vals->>'controller',''))),'{}'::jsonb))
        else f end order by o),'[]'::jsonb)
      from jsonb_array_elements(form->'fields') with ordinality t(f,o))) end
$$;

create or replace function wlf_private.form_values(form jsonb, vals jsonb, identity_name text, submitted_on date, previous jsonb default '{}'::jsonb)
returns jsonb language sql immutable set search_path='' as $$
  select wlf_private.form_values_before_v281(wlf_private.form_resolve_v281(form,vals),vals,identity_name,submitted_on,previous)
$$;

-- the Super Admin's form editor: brand-wise lists are checked here and kept
create or replace function wlf_private.form_fields(fields jsonb) returns jsonb
language plpgsql stable set search_path='' as $$
declare plain jsonb; result jsonb; f jsonb; k text; lst jsonb; extra jsonb; parent jsonb; brands jsonb; out jsonb='[]';
begin
  if jsonb_typeof(fields)<>'array' then return wlf_private.form_fields_before_v281(fields); end if;
  select coalesce(jsonb_agg(case when x ? 'optionMap' and jsonb_typeof(x->'optionMap')='object'
      then jsonb_set(x,'{optionMap}',coalesce((select jsonb_object_agg(k2,v) from jsonb_each(x->'optionMap') e(k2,v) where position('||' in k2)=0),'{}'::jsonb))
      else x end order by o),'[]') into plain
    from jsonb_array_elements(fields) with ordinality t(x,o);
  result := wlf_private.form_fields_before_v281(plain);
  select coalesce(e->'options','[]') into brands from jsonb_array_elements(result) e where e->>'id'='controller';
  for f in select value from jsonb_array_elements(result) loop
    extra := '{}';
    if f ? 'dependsOn' then
      select x->'optionMap' into lst from jsonb_array_elements(fields) x where x->>'id'=f->>'id' limit 1;
      select e into parent from jsonb_array_elements(result) e where e->>'id'=f->>'dependsOn';
      if jsonb_typeof(lst)='object' then
        for k in select key from jsonb_each(lst) where position('||' in key)>0 loop
          if not (parent->'options' @> jsonb_build_array(split_part(k,'||',1))) or not (coalesce(brands,'[]') @> jsonb_build_array(split_part(k,'||',2))) then
            raise exception 'Sub-category list "%" does not match a % option and a Control System Brand.', replace(k,'||',' / '), parent->>'label';
          end if;
          if jsonb_typeof(lst->k)<>'array' or jsonb_array_length(lst->k)>400
             or exists(select 1 from jsonb_array_elements(lst->k) c where jsonb_typeof(c)<>'string' or length(btrim(c#>>'{}')) not between 1 and 300) then
            raise exception 'Check the sub-category list for "%".', replace(k,'||',' / ');
          end if;
          if jsonb_array_length(lst->k)>0 then
            extra := extra||jsonb_build_object(k,(select jsonb_agg(x order by mo) from (select btrim(c) x,min(o) mo from jsonb_array_elements_text(lst->k) with ordinality t(c,o) group by btrim(c)) q));
          end if;
        end loop;
      end if;
      if extra<>'{}' then f := jsonb_set(f,'{optionMap}',coalesce(f->'optionMap','{}')||extra); end if;
    end if;
    out := out||jsonb_build_array(f);
  end loop;
  return out;
end
$$;

-- the saved support forms: new lists, new categories, new order
do $forms$
declare
  frm record; flds jsonb; pc jsonb; ps jsonb; opts text[]; heads text[]; mid text[] := array['COP display issue','LOP display issue','Transom display issue','UPS related problem','ARD related problem','Encoder problem'];
  gone text[] := array['MOT compatible LOP issue','NICE3000+ compatible LOP issue','MOT compatible transom display issue','NICE3000+ compatible transom display issue'];
  lists jsonb := $json${"COP display issue||MOT": ["7\" TFT PICTURE", "8\" TFT VIDEO", "RGB LCD", "RED DOT MATRIX"], "COP display issue||MOTCUBE": ["7\" TFT PICTURE", "8\" TFT VIDEO", "RGB LCD", "RED DOT MATRIX"], "COP display issue||NICE3000+": ["TFT PICTURE-T647S", "TFT VIDEO-M618S"], "LOP display issue||MOT": ["FM-RED DOT MATRIX", "WM-LOP-208", "LOP- J Model LCD", "LOP- J Model TFT"], "LOP display issue||MOTCUBE": ["FM-RED DOT MATRIX", "WM-LOP-208", "LOP- J Model LCD", "LOP- J Model TFT"], "LOP display issue||NICE3000+": ["WLOP - D634S FLAT", "WLOP - D634S CURVE", "WLOP - LCD", "WLOP - TFT"], "Transom display issue||MOT": ["7\" LCD BLACK", "7\" LCD BLUE", "RGB"], "Transom display issue||MOTCUBE": ["7\" LCD BLACK", "7\" LCD BLUE", "RGB"], "Transom display issue||NICE3000+": ["6.4\" LED Black", "6.4\" LCD BLUE", "6.4\" LCD BLACK"], "UPS related problem||MOT": ["Adalift-1500 VA", "Servosan-1500 VA", "Servosan-3000 VA", "Arkel-1500 VA", "Ups- CN-1000 W", "Ups- CN-2000 W"], "UPS related problem||MOTCUBE": ["Adalift-1500 VA", "Servosan-1500 VA", "Servosan-3000 VA", "Arkel-1500 VA", "Ups- CN-1000 W", "Ups- CN-2000 W"], "ARD related problem||NICE3000+": ["ARD-32 A", "ARD-50 A", "ARD-80 A"], "Encoder problem||MOT": ["ECN-1313", "ERN-1387"], "Encoder problem||MOTCUBE": ["ECN-1313", "ERN-1387"], "Encoder problem||NICE3000+": ["ECN-1313", "ERN-1387"]}$json$::jsonb; neworder text[]; map jsonb;
begin
  for frm in select category, schema from public.wlf_forms
      where exists(select 1 from jsonb_array_elements(schema->'fields') f where f->>'id'='problem_category')
        and exists(select 1 from jsonb_array_elements(schema->'fields') f where f->>'id'='problem_sub' and f->>'dependsOn'='problem_category')
        and exists(select 1 from jsonb_array_elements(schema->'fields') f where f->>'id'='controller') loop
    flds := frm.schema->'fields';
    select f into pc from jsonb_array_elements(flds) f where f->>'id'='problem_category';
    select f into ps from jsonb_array_elements(flds) f where f->>'id'='problem_sub';
    select array_agg(x order by o) into opts from jsonb_array_elements_text(pc->'options') with ordinality t(x,o);
    map := coalesce(ps->'optionMap','{}')||lists;
    -- categories that already had a plain list keep their place at the top (drive errors, AVR ...)
    select coalesce(array_agg(x order by o),'{}') into heads from unnest(opts) with ordinality t(x,o)
      where jsonb_typeof(map->x)='array' and jsonb_array_length(map->x)>0 and not (x = any(mid));
    neworder := heads || mid
      || coalesce((select array_agg(x order by o) from unnest(opts) with ordinality t(x,o) where not (x = any(heads)) and not (x = any(mid)) and not (x = any(gone))),'{}');
    map := (select coalesce(jsonb_object_agg(k,v),'{}') from jsonb_each(map) e(k,v) where not (split_part(k,'||',1) = any(gone)));
    flds := (select jsonb_agg(case
        when f->>'id'='problem_category' then jsonb_set(f,'{options}',to_jsonb(neworder))
        when f->>'id'='problem_sub' then jsonb_set(jsonb_set(f,'{optionMap}',map),'{help}',
          to_jsonb('Opens a list when the chosen Problem Category has sub-categories. For COP / LOP / Transom display, UPS, ARD and Encoder the list follows the Control System Brand.'::text))
        else f end order by o) from jsonb_array_elements(flds) with ordinality t(f,o));
    if flds is distinct from frm.schema->'fields' then
      update public.wlf_forms set schema=jsonb_set(schema,'{fields}',flds),revision=revision+1 where category=frm.category;
    end if;
  end loop;
end $forms$;

-- ---------------------------------------------------------------- 2. QMS serial number and "Control panel created by"
create sequence if not exists wlf_private.qms_serial_seq start with 2036 minvalue 1;
revoke all on sequence wlf_private.qms_serial_seq from public, anon, authenticated;
create table if not exists wlf_private.qms_lift_serial(
  lift_id uuid primary key,
  seq bigint not null unique,
  serial text not null unique,
  created_at timestamptz not null default now()
);
alter table wlf_private.qms_lift_serial enable row level security;
revoke all on wlf_private.qms_lift_serial from public, anon, authenticated;
alter table wlf_private.qms_lift_extra add column if not exists panel_by text not null default '';

create or replace function wlf_private.qms_serial_text(d date, n bigint) returns text
language sql immutable set search_path='' as $$
  select to_char(coalesce(d,current_date),'YYMMDD')||case when n<10000 then lpad(n::text,4,'0') else n::text end
$$;

-- one number per lift, given once and never changed
create or replace function wlf_private.qms_serial_give() returns trigger
language plpgsql security definer set search_path='' as $$
declare n bigint;
begin
  if not exists(select 1 from wlf_private.qms_lift_serial where lift_id=new.id) then
    n := nextval('wlf_private.qms_serial_seq');
    insert into wlf_private.qms_lift_serial(lift_id,seq,serial) values(new.id,n,wlf_private.qms_serial_text(new.delivery_date,n))
      on conflict (lift_id) do nothing;
  end if;
  return new;
end
$$;
drop trigger if exists wlf_qms_serial on wlf_private.qms_lifts;
create trigger wlf_qms_serial after insert on wlf_private.qms_lifts for each row execute function wlf_private.qms_serial_give();

-- lifts saved before v2.8.1 get their numbers in the order they were recorded
do $b$
declare r record; n bigint;
begin
  perform pg_advisory_xact_lock(hashtextextended('wlf-qms-serial',0));
  for r in select q.id,q.delivery_date from wlf_private.qms_lifts q
      where not exists(select 1 from wlf_private.qms_lift_serial s where s.lift_id=q.id) order by q.created_at,q.id loop
    n := nextval('wlf_private.qms_serial_seq');
    insert into wlf_private.qms_lift_serial(lift_id,seq,serial) values(r.id,n,wlf_private.qms_serial_text(r.delivery_date,n));
  end loop;
end $b$;

do $r$ begin
  if to_regprocedure('wlf_private.qms_lift_view_before_v281(wlf_private.qms_lifts,boolean)') is null then
    alter function wlf_private.qms_lift_view(wlf_private.qms_lifts,boolean) rename to qms_lift_view_before_v281;
  end if;
end $r$;
create or replace function wlf_private.qms_lift_view(r wlf_private.qms_lifts, detailed boolean) returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.qms_lift_view_before_v281(r,detailed)||jsonb_build_object(
    'qmsSerial',coalesce((select s.serial from wlf_private.qms_lift_serial s where s.lift_id=r.id),''),
    'panelBy',coalesce((select e.panel_by from wlf_private.qms_lift_extra e where e.lift_id=r.id),''))
$$;

-- ---------------------------------------------------------------- 3. API wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v281(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v281;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb; p jsonb := coalesce(args->0,'{}'::jsonb); who text;
begin
  if a='saveQmsLift' and p ? 'extra' and jsonb_typeof(p->'extra')='object' then
    who := left(btrim(coalesce(p->'extra'->>'panelBy','')),120);
    if who='' then raise exception 'Enter: Control panel created by.'; end if;
  end if;
  result := wlf_private.rpc_before_v281(a,args);
  if a='saveQmsLift' and who is not null and jsonb_typeof(result)='object' and result ? 'id' then
    update wlf_private.qms_lift_extra set panel_by=who where lift_id=(result->>'id')::uuid;
    result := result||jsonb_build_object('panelBy',who,
      'qmsSerial',coalesce((select s.serial from wlf_private.qms_lift_serial s where s.lift_id=(result->>'id')::uuid),''));
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.8.1');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v281(text,jsonb), wlf_private.qms_lift_view_before_v281(wlf_private.qms_lifts,boolean),
  wlf_private.form_values_before_v281(jsonb,jsonb,text,date,jsonb), wlf_private.form_fields_before_v281(jsonb),
  wlf_private.form_resolve_v281(jsonb,jsonb), wlf_private.qms_serial_text(date,bigint), wlf_private.qms_serial_give()
  from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';

commit;

select to_regprocedure('wlf_private.rpc_before_v281(text,jsonb)') is not null as v281_ready,
  (select count(*) from public.wlf_forms where schema::text like '%Transom display issue||NICE3000+%') as forms_with_new_lists,
  (select count(*) from wlf_private.qms_lift_serial) as qms_serials;
