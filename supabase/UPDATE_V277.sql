-- =====================================================================
-- WLF Electrical Solution v2.7.7
--   * Damage Demand typed by hand ("Not in the catalogue"): the supplier is chosen or typed, and kept.
--   * Supplier claim form: Supplier name is filled from the demand's supplier.
-- Needs UPDATE_V276.sql (v2.7.6). Safe to run more than once.
-- =====================================================================
begin;

do $pre$ begin
  if to_regprocedure('wlf_private.rpc_before_v276(text,jsonb)') is null then
    raise exception 'STOP: apply UPDATE_V276.sql (v2.7.6) first. Nothing was changed.';
  end if;
end $pre$;

-- a hand-typed demand must carry a supplier name
create or replace function wlf_private.hw_demand_prepare(p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c wlf_private.hw_catalogue; spec text;
begin
  if nullif(p->>'catalogId','') is null then
    if coalesce(p->>'manual','')<>'true' then
      raise exception 'Select the component from the Hardware Catalogue, or choose "Not in the catalogue" and type it.';
    end if;
    if nullif(btrim(coalesce(p->>'supplierName','')),'') is null then raise exception 'Select or type the supplier name.'; end if;
    return (p - 'catalogId') || jsonb_build_object('supplierName',left(btrim(p->>'supplierName'),120));
  end if;
  select * into c from wlf_private.hw_catalogue where id=(p->>'catalogId')::uuid and deleted_at is null;
  if not found then raise exception 'This component is no longer in the catalogue. Reopen the form.'; end if;
  if coalesce(nullif(c.item_name,''),nullif(c.hardware,'')) is null then raise exception 'This catalogue row is empty.'; end if;
  spec := concat_ws(' | ',nullif(c.spec,''),'Model: '||c.model,nullif('Brand: '||c.brand,'Brand: '),nullif('Supplier: '||c.supplier,'Supplier: '));
  return p||jsonb_build_object('itemName',left(coalesce(nullif(c.item_name,''),c.hardware),180),
    'itemCode',c.item_code,'itemSpec',left(spec,240));
end
$$;

create or replace function wlf_private.hw_demand_after(p jsonb) returns void
language plpgsql security definer set search_path='' as $$
begin
  if nullif(p->>'catalogId','') is null then
    if nullif(p->>'supplierName','') is not null then
      update wlf_private.damage_demands d set supplier=p->>'supplierName' where d.request_id=(p->>'id')::uuid;
    end if;
    return;
  end if;
  update wlf_private.damage_demands d set component_model=c.model,supplier=c.supplier,brand=c.brand,catalog_id=c.id
    from wlf_private.hw_catalogue c
    where c.id=(p->>'catalogId')::uuid and d.request_id=(p->>'id')::uuid;
end
$$;

-- the demand's own supplier is shown to the app (the claim form uses it)
create or replace function wlf_private.damage_demand_row(d wlf_private.damage_demands)
returns jsonb language sql stable set search_path='' as $$
  select jsonb_build_object(
    'id',d.request_id,'number',d.demand_no,'reference','DD-'||d.demand_no,
    'category',d.category,'requestReference',d.request_reference,'requesterName',d.requester_name,
    'project',d.project,'lift',d.lift_id,'controllers',d.controllers,'problemCategories',d.problem_categories,
    'itemName',d.item_name,'itemCode',d.item_code,'itemSpec',d.item_spec,'quantity',d.quantity,
    'status',case when d.received_at is null then 'Pending' else 'Received' end,
    'createdAt',d.created_at,'receivedAt',d.received_at,'receivedBy',d.received_name,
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

do $r$ begin
  if to_regprocedure('wlf_private.rpc_before_v277(text,jsonb)') is null then
    alter function wlf_private.rpc(text,jsonb) rename to rpc_before_v277;
  end if;
end $r$;

create or replace function wlf_private.rpc(a text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  result := wlf_private.rpc_before_v277(a,args);
  if a in ('getSession','getAppContext') and jsonb_typeof(result)='object' then
    result := result || jsonb_build_object('build','2.7.7');
  end if;
  return result;
end
$$;
revoke all on function wlf_private.rpc_before_v277(text,jsonb) from public, anon, authenticated;
revoke all on function wlf_private.rpc(text,jsonb) from public, anon;
grant execute on function wlf_private.rpc(text,jsonb) to authenticated;
revoke all on function wlf_private.hw_demand_prepare(jsonb), wlf_private.hw_demand_after(jsonb) from public, anon, authenticated;

notify pgrst, 'reload schema';

commit;

select to_regprocedure('wlf_private.rpc_before_v277(text,jsonb)') is not null as v277_ready;
