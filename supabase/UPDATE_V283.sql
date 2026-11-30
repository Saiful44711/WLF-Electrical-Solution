-- =====================================================================
-- WLF Electrical Solution v2.8.3
--   * QMS: new fields Brake voltage (mandatory: 110 V DC / 207 V DC / 104 V DC), First / Second time auto tune value (optional)
--   * QMS Change history keeps the OLD and the NEW value of every changed item, with who and when
-- Needs UPDATE_V282.sql (v2.8.2). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v282(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V282.sql (v2.8.2) first. Nothing was changed.';
  end if;
end $pre$;

alter table wlf_private.qms_lift_extra add column if not exists brake_voltage text;
alter table wlf_private.qms_lift_extra add column if not exists tune1 text;
alter table wlf_private.qms_lift_extra add column if not exists tune2 text;

-- ---------------------------------------------------------------- old -> new values for the Change history
create or replace function wlf_private.qms_txt(x jsonb) returns text
language sql immutable set search_path='' as $$
  select case when x is null or jsonb_typeof(x)='null' then ''
              when jsonb_typeof(x)='boolean' then case when (x#>>'{}')::boolean then 'Yes' else 'No' end
              when jsonb_typeof(x) in ('string','number') then btrim(x#>>'{}')
              else x::text end
$$;

create or replace function wlf_private.qms_diff_add(res jsonb, f text, o text, n text) returns jsonb
language sql immutable set search_path='' as $$
  select case when coalesce(o,'')=coalesce(n,'') or jsonb_array_length(res)>=80 then res
    else res||jsonb_build_array(jsonb_build_object('f',f,'o',left(coalesce(o,''),300),'n',left(coalesce(n,''),300))) end
$$;

create or replace function wlf_private.qms_part_label(p jsonb) returns text
language sql immutable set search_path='' as $$
  select btrim(coalesce(nullif(p->>'name',''),nullif(p->>'model',''),nullif(p->>'grp',''),'item')||case when coalesce(p->>'code','')<>'' then ' · '||(p->>'code') else '' end)
$$;

create or replace function wlf_private.qms_diff(o jsonb, n jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare res jsonb := '[]'::jsonb; k text; l text; ov text; nv text; hidden boolean;
begin
  for k,l in select * from (values ('liftId','Lift ID'),('project','Project name'),('address','Address'),('deliveryDate','Production date'),
      ('panelBy','Control panel created by'),('motorType','Motor type'),('liftType','Lift type'),('brakeVoltage','Brake voltage'),
      ('tune1','First time auto tune value'),('tune2','Second time auto tune value'),('system','Control system'),
      ('controllerModel','Controller model'),('specialNote','Special note'),('isTest','Test entry')) v(a,b) loop
    res := wlf_private.qms_diff_add(res,l,wlf_private.qms_txt(o->k),wlf_private.qms_txt(n->k));
  end loop;
  -- motor selection
  for k,l in select * from (values ('capacity','Lift capacity (kg)'),('speed','Lift speed (m/s)'),('usageType','Usage type'),('roping','Roping')) v(a,b) loop
    res := wlf_private.qms_diff_add(res,l,wlf_private.qms_txt(o#>array['selection','inputs',k]),wlf_private.qms_txt(n#>array['selection','inputs',k]));
  end loop;
  res := wlf_private.qms_diff_add(res,'Custom selection',wlf_private.qms_txt(o#>array['selection','custom']),wlf_private.qms_txt(n#>array['selection','custom']));
  select coalesce(max(i->>'value'),'') into ov from jsonb_array_elements(coalesce(o#>'{selection,categories,0,items}','[]')) i where i->>'label'='Motor Model';
  select coalesce(max(i->>'value'),'') into nv from jsonb_array_elements(coalesce(n#>'{selection,categories,0,items}','[]')) i where i->>'label'='Motor Model';
  res := wlf_private.qms_diff_add(res,'Motor model',ov,nv);
  -- serial numbers (not compared when the person may not see them)
  hidden := coalesce((o->>'serialsHidden')::boolean,false) or coalesce((n->>'serialsHidden')::boolean,false);
  if not hidden then
    for k in select jsonb_object_keys(coalesce(o->'serials','{}')) union select jsonb_object_keys(coalesce(n->'serials','{}')) order by 1 loop
      l := case k when 'motor' then 'Motor SL' when 'encoder' then 'Encoder SL' when 'drive' then 'Drive SL' when 'ups' then 'UPS / ARD SL'
                  when 'cartop' then 'Cartop PCB SL' when 'cop' then 'COP PCB SL' when 'copDisplay' then 'COP Display SL' when 'avr' then 'AVR SL'
                  when 'battery' then 'Battery SL' else k end;
      res := wlf_private.qms_diff_add(res,l,wlf_private.qms_txt(o->'serials'->k),wlf_private.qms_txt(n->'serials'->k));
    end loop;
  end if;
  -- N/A ticks and the extra fields
  res := wlf_private.qms_diff_add(res,'AVR: N/A',wlf_private.qms_txt(o#>'{extra,avrNa}'),wlf_private.qms_txt(n#>'{extra,avrNa}'));
  res := wlf_private.qms_diff_add(res,'Paid feature: N/A',wlf_private.qms_txt(o#>'{extra,paidNa}'),wlf_private.qms_txt(n#>'{extra,paidNa}'));
  for k in select jsonb_object_keys(coalesce(o#>'{extra,fields}','{}')) union select jsonb_object_keys(coalesce(n#>'{extra,fields}','{}')) order by 1 loop
    select coalesce((select r->>'label' from jsonb_array_elements(coalesce(n#>'{extra,rows}','[]')||coalesce(o#>'{extra,rows}','[]')) r where r->>'id'=k limit 1),'Extra field') into l;
    res := wlf_private.qms_diff_add(res,l,wlf_private.qms_txt(o#>array['extra','fields',k]),wlf_private.qms_txt(n#>array['extra','fields',k]));
  end loop;
  -- components: what was taken out and what was put in, per group
  for k in select distinct (p->>'section')||'|'||coalesce(p->>'grp','') from jsonb_array_elements(coalesce(o->'parts','[]')||coalesce(n->'parts','[]')) p order by 1 loop
    select string_agg(wlf_private.qms_part_label(p),'; ' order by wlf_private.qms_part_label(p)) into ov from jsonb_array_elements(coalesce(o->'parts','[]')) p
      where (p->>'section')||'|'||coalesce(p->>'grp','')=k
        and not exists(select 1 from jsonb_array_elements(coalesce(n->'parts','[]')) q where (q->>'section')||'|'||coalesce(q->>'grp','')=k and wlf_private.qms_part_label(q)=wlf_private.qms_part_label(p));
    select string_agg(wlf_private.qms_part_label(p),'; ' order by wlf_private.qms_part_label(p)) into nv from jsonb_array_elements(coalesce(n->'parts','[]')) p
      where (p->>'section')||'|'||coalesce(p->>'grp','')=k
        and not exists(select 1 from jsonb_array_elements(coalesce(o->'parts','[]')) q where (q->>'section')||'|'||coalesce(q->>'grp','')=k and wlf_private.qms_part_label(q)=wlf_private.qms_part_label(p));
    l := case split_part(k,'|',1) when 'avr' then 'AVR items' when 'other' then 'Other components' when 'paid' then 'Paid features'
           else coalesce(nullif(split_part(k,'|',2),''),'Components') end;
    res := wlf_private.qms_diff_add(res,l,ov,nv);
  end loop;
  return res;
end
$$;

-- ---------------------------------------------------------------- lift view: the new fields
do $r$ begin
  if to_regprocedure('wlf_private.qms_lift_view_before_v283(wlf_private.qms_lifts,boolean)') is null then
    alter function wlf_private.qms_lift_view(wlf_private.qms_lifts,boolean) rename to qms_lift_view_before_v283;
  end if;
end $r$;
create or replace function wlf_private.qms_lift_view(r wlf_private.qms_lifts, detailed boolean) returns jsonb
language sql stable security definer set search_path='' as $$
  select wlf_private.qms_lift_view_before_v283(r,detailed)||jsonb_build_object(
    'brakeVoltage',coalesce((select e.brake_voltage from wlf_private.qms_lift_extra e where e.lift_id=r.id),''),
    'tune1',coalesce((select e.tune1 from wlf_private.qms_lift_extra e where e.lift_id=r.id),''),
    'tune2',coalesce((select e.tune2 from wlf_private.qms_lift_extra e where e.lift_id=r.id),''))
$$;

-- ---------------------------------------------------------------- API wrapper
do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v283(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v283;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb; p jsonb := coalesce(args->0,'{}'::jsonb); has_extra boolean := false; bv text; t1 text; t2 text;
  oldq wlf_private.qms_lifts; newq wlf_private.qms_lifts; lid uuid; oldv jsonb; newv jsonb; diff jsonb; last_i int;
begin
  if a='saveQmsLift' then
    has_extra := p ? 'extra' and jsonb_typeof(p->'extra')='object';
    if has_extra then
      bv := btrim(coalesce(p->'extra'->>'brakeVoltage',''));
      if bv not in ('110 V DC','207 V DC','104 V DC') then raise exception 'Select: Brake voltage.'; end if;
      t1 := left(btrim(coalesce(p->'extra'->>'tune1','')),80);
      t2 := left(btrim(coalesce(p->'extra'->>'tune2','')),80);
    end if;
    if coalesce(p->>'id','') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      select * into oldq from wlf_private.qms_lifts where id=(p->>'id')::uuid and deleted_at is null;
      if found then oldv := wlf_private.qms_lift_view(oldq,true); end if;
    end if;
  end if;
  result := wlf_private.rpc_before_v283(a,args);
  if a='saveQmsLift' and jsonb_typeof(result)='object' and result ? 'id' then
    lid := (result->>'id')::uuid;
    if has_extra then
      insert into wlf_private.qms_lift_extra(lift_id,brake_voltage,tune1,tune2) values(lid,bv,nullif(t1,''),nullif(t2,''))
        on conflict (lift_id) do update set brake_voltage=excluded.brake_voltage,tune1=excluded.tune1,tune2=excluded.tune2;
    end if;
    if oldv is not null then
      select * into newq from wlf_private.qms_lifts where id=lid;
      newv := wlf_private.qms_lift_view(newq,true);
      diff := wlf_private.qms_diff(oldv,newv);
      last_i := jsonb_array_length(newq.history)-1;
      if jsonb_array_length(diff)>0 and last_i>=0 and newq.history->last_i->>'action'='edited' and not (newq.history->last_i ? 'changes') then
        update wlf_private.qms_lifts set history=jsonb_set(history,array[last_i::text,'changes'],diff) where id=lid;
      end if;
    end if;
    select * into newq from wlf_private.qms_lifts where id=lid;
    result := result||wlf_private.qms_lift_view(newq,true);   -- the saved record is shown with the new history and the new boxes
    result := result||jsonb_build_object('brakeVoltage',coalesce(bv,''),'tune1',coalesce(t1,''),'tune2',coalesce(t2,''));
  elsif a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.8.3');
  end if;
  return result;
end
$$;

revoke all on function wlf_private.rpc_before_v283(text,jsonb), wlf_private.qms_lift_view_before_v283(wlf_private.qms_lifts,boolean),
  wlf_private.qms_diff(jsonb,jsonb), wlf_private.qms_diff_add(jsonb,text,text,text), wlf_private.qms_txt(jsonb), wlf_private.qms_part_label(jsonb)
  from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;

notify pgrst, 'reload schema';

commit;

select to_regprocedure('wlf_private.rpc_before_v283(text,jsonb)') is not null as v283_ready;
