const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const upToV291 = [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274', 'UPDATE_V275', 'UPDATE_V276', 'UPDATE_V277', 'UPDATE_V278', 'UPDATE_V280', 'UPDATE_V281', 'UPDATE_V282', 'UPDATE_V283', 'UPDATE_V284', 'UPDATE_V285', 'UPDATE_V286', 'UPDATE_V287', 'UPDATE_V288', 'UPDATE_V289', 'UPDATE_V290', 'UPDATE_V291'];
const sql = f => readFileSync('supabase/' + f + '.sql', 'utf8');
const op = () => crypto.randomUUID();
const give = (h, who, ...keys) => h.db.query('update public.wlf_profiles set permissions=array_cat(permissions,$2) where id=$1', [IDS[who], keys]);

async function prepare(t, before) {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of upToV291) await h.db.exec(sql(file));
  await h.db.query('alter table public.wlf_profiles disable trigger wlf_deletion_guard');
  for (const [who, emp, section] of [['sa', 'SA-1', 'R&I Electrical'], ['rni', 'RN-3', 'R&I Electrical'], ['rni2', 'RN-4', 'R&I Mechanical'], ['user', 'US-5', 'Commissioning'], ['other', 'SL-6', 'Sales']])
    await h.db.query('update public.wlf_profiles set employee_id=$2, section=$3 where id=$1', [IDS[who], emp, section]);
  await h.db.query('alter table public.wlf_profiles enable trigger wlf_deletion_guard');
  await give(h, 'rni', 'damage:demand', 'damage:receive:commissioning');
  if (before) await before(h);
  await h.db.exec(sql('UPDATE_V292'));
  const ready = (await h.db.exec(sql('UPDATE_V293'))).at(-1).rows[0];
  return {h, ready};
}

// a received Commissioning request of the ordinary user, ready for a damage demand
async function receivedRequest(h, project = 'Flow Tower') {
  const form = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).forms.commissioning;
  const values = Object.fromEntries(form.fields.filter(f => (!f.autoFill || f.autoFill === 'none') && !f.dependsOn && f.type !== 'checkbox').map(f => [f.id,
    f.type === 'multi' ? f.options.slice(0, 1) : f.type === 'date' ? '2026-12-03' : f.type === 'number' ? '141443' : f.options?.[0] || 'Fixture']));
  for (const f of form.fields.filter(f => f.dependsOn && f.optionMap)) {
    const list = (Object.entries(f.optionMap).find(([k]) => k.split('||')[0] === values[f.dependsOn]) || [, []])[1];
    values[f.id] = list[0] || 'Fixture';
  }
  Object.assign(values, {project, lift: '141443', problem: 'Encoder fault'});
  const made = (await h.rpc('user', 'createSupportRequest', [{category: 'commissioning', formRevision: form.revision, values, mutationId: op()}])).ticket;
  return (await h.rpc('rni', 'transitionSupportRequest', [{id: made.id, revision: made.revision, action: 'receive', mutationId: op()}])).ticket;
}

async function part(h) {
  return (await h.rpc('sa', 'getCatalogue')).rows.find(r => (r.itemName || r.hardware) && r.model);
}
async function demand(h, extraItems = [], project, primary) {
  const ticket = await receivedRequest(h, project);
  const p = await part(h);
  const payload = {id: ticket.id, revision: ticket.revision, operation: op(), quantity: '1', durationMinutes: '5',
    solutionStatement: 'Replace the encoder.', ...(primary || {catalogId: p.id}), extraItems};
  await h.rpc('rni', 'createDamageDemand', [payload]);
  return {id: ticket.id, payload, part: p};
}
const manual = (name, quantity = '1', itemPrice) => ({manual: 'true', supplierName: 'Arkel', itemName: name, itemCode: '', itemSpec: '', quantity, ...(itemPrice ? {itemPrice} : {})});
const detail = (h, id, who = 'sa') => h.rpc(who, 'getDamageDemand', [{id}]);
const setWarranty = (h, id, v) => h.db.query("update wlf_private.damage_demands set form_values=form_values||jsonb_build_object('project_status',$2::text) where request_id=$1", [id, v]);

test('v2.9.3 needs v2.9.2, is repeatable, relabels Repair Done and adds the Waste Done tick', async t => {
  const {h, ready} = await prepare(t);
  assert.deepEqual(ready, {v293_ready: true, not_solved_closed: true, tick_ready: true});
  await h.db.exec(sql('UPDATE_V293'));
  assert.equal((await h.rpc('sa', 'getSession')).build, '2.9.3');
  const cat = (await h.db.query("select x from jsonb_array_elements(wlf_private.catalog()) x")).rows.map(r => r.x);
  assert.equal(cat.filter(x => x.key === 'damage:wastedone').length, 1);
  assert.equal(cat.find(x => x.key === 'damage:repair').label, 'Damage Repair · Repair Done');
  assert.equal(cat.filter(x => x.key === 'damage:repair').length, 1);
});

test('Technical Support: Not Solved is finished work (count drops), Received stays counted, receiving a Not Solved request counts it again', async t => {
  const {h} = await prepare(t);
  const t1 = await receivedRequest(h, 'A');
  const before = await h.rpc('rni', 'getSupportSummary');
  assert.equal(before.open.commissioning, 1);
  assert.equal((await h.rpc('user', 'getSupportSummary')).mine, 1);
  const ns = (await h.rpc('rni', 'transitionSupportRequest', [{id: t1.id, revision: t1.revision, action: 'notSolved', comment: 'could not fix', mutationId: op()}])).ticket;
  assert.equal(ns.status, 'Not Solved');
  assert.equal((await h.rpc('rni', 'getSupportSummary')).open.commissioning, 0, 'Not Solved leaves the count');
  assert.equal((await h.rpc('user', 'getSupportSummary')).mine, 0, 'the requester badge drops too');
  const again = (await h.rpc('rni', 'transitionSupportRequest', [{id: t1.id, revision: ns.revision, action: 'receive', mutationId: op()}])).ticket;
  assert.equal(again.status, 'Received');
  assert.equal((await h.rpc('rni', 'getSupportSummary')).open.commissioning, 1, 'Received counts again');
});

test('red counts in the menu: Damage Repair and Damage Waste, only for people with that access', async t => {
  const {h} = await prepare(t);
  const made = await demand(h, [manual('Door motor', '2'), manual('Call card', '4')]);
  await h.rpc('rni', 'receiveDamageDemand', [{id: made.id}]);
  const [a, b, c] = (await detail(h, made.id)).items.map(i => i.id);
  await give(h, 'other', 'damage:send', 'damage:factory', 'damage:repair:view', 'damage:repair', 'damage:waste');
  await h.rpc('other', 'damageItemStep', [{action: 'send', ids: [a, b, c]}]);
  let sa = await h.rpc('sa', 'getNavBadges'), ot = await h.rpc('other', 'getNavBadges');
  assert.equal(sa.repairPending, 0); assert.equal(ot.repairPending, 0);
  await h.rpc('other', 'damageItemStep', [{action: 'factory', ids: [a, b, c]}]);
  sa = await h.rpc('sa', 'getNavBadges'); ot = await h.rpc('other', 'getNavBadges');
  assert.equal(sa.repairPending, 3, 'one count per item');
  assert.equal(ot.repairPending, 3);
  assert.equal(ot.wastePending, 0, 'the Waste tick opens the Damage Waste menu');
  await give(h, 'rni2', 'damage:repair:view');
  const only = await h.rpc('rni2', 'getNavBadges');
  assert.equal(only.repairPending, 3); assert.equal(only.wastePending, null, 'no Damage Waste access, no count');
  assert.equal((await h.rpc('user', 'getNavBadges')).repairPending, null, 'no access, no count');
  await h.rpc('other', 'damageItemStep', [{action: 'repair', ids: [a]}]);
  assert.equal((await h.rpc('sa', 'getNavBadges')).repairPending, 2, 'Repair Done leaves the Repair count');
  await h.rpc('other', 'damageItemStep', [{action: 'waste', ids: [b]}]);
  sa = await h.rpc('sa', 'getNavBadges');
  assert.equal(sa.repairPending, 1); assert.equal(sa.wastePending, 1, 'Waste adds to the Damage Waste count');
  await assert.rejects(h.rpc('other', 'damageItemStep', [{action: 'wastedone', ids: [b]}]), /access to "Waste Done"/);
  await give(h, 'other', 'damage:wastedone');
  assert.equal((await h.rpc('other', 'getNavBadges')).wastePending, 1, 'the Waste Done tick also opens the Waste count');
  await assert.rejects(h.rpc('other', 'damageItemStep', [{action: 'wastedone', ids: [c]}]), /now/);
  const res = await h.rpc('other', 'damageItemStep', [{action: 'wastedone', ids: [b]}]);
  assert.equal(res.done, 1);
  sa = await h.rpc('sa', 'getNavBadges');
  assert.equal(sa.wastePending, 0, 'Waste Done clears the count');
  const waste = await h.rpc('sa', 'getDamageFlow', [{view: 'waste'}]);
  assert.equal(waste.rows[0].stage, 'Waste Done');
  assert.equal(waste.stats.wasted, 2); assert.equal(waste.stats.wasteDone, 2); assert.equal(waste.stats.wastePending, 0);
  assert.equal(waste.can.wastedone, true);
  assert.equal((await h.rpc('sa', 'getDamageFlow', [{view: 'waste', status: 'Wasted'}])).rows.length, 0);
  // undo: one step back, the count returns
  await h.rpc('sa', 'undoDamageItem', [{id: b}]);
  assert.equal((await h.rpc('sa', 'getNavBadges')).wastePending, 1);
  assert.equal((await detail(h, made.id)).items.find(i => i.id === b).stage, 'Wasted');
  assert.equal((await detail(h, made.id)).flow, 'Returned to Factory');
});

test('Warranty / Non-warranty: filter on demands, dashboard, report and Damage Repair; not specified is kept', async t => {
  const {h} = await prepare(t);
  const w = await demand(h, [manual('Door motor', '2')], 'W1');
  const n = await demand(h, [], 'N1');
  const m = await demand(h, [], 'M1');
  await setWarranty(h, w.id, 'Warranty');
  await setWarranty(h, n.id, 'Non-warranty');
  assert.equal((await detail(h, w.id)).warranty, 'Warranty');
  assert.equal((await detail(h, m.id)).warranty, '');
  const ids = async f => (await h.rpc('sa', 'getDamageDemands', [f])).rows.map(r => r.id).sort();
  assert.deepEqual(await ids({warranty: 'warranty'}), [w.id]);
  assert.deepEqual(await ids({warranty: 'non'}), [n.id]);
  assert.deepEqual(await ids({warranty: 'missing'}), [m.id]);
  assert.equal((await ids({})).length, 3);
  const dash = await h.rpc('sa', 'getDamageDashboard', [{}]);
  assert.deepEqual(dash.warrantyUnits, {warranty: 3, nonWarranty: 1, notSpecified: 1});
  assert.equal((await h.rpc('sa', 'getDamageDashboard', [{warranty: 'warranty'}])).units, 3);
  const rep = await h.rpc('sa', 'getDamageReport', [{warranty: 'non'}]);
  assert.deepEqual(rep.rows.map(r => r.warranty), ['Non-warranty']);
  for (const x of [w, n, m]) await h.rpc('rni', 'receiveDamageDemand', [{id: x.id}]);
  await give(h, 'other', 'damage:send', 'damage:factory');
  const all = [];
  for (const x of [w, n, m]) all.push(...(await detail(h, x.id)).items.map(i => i.id));
  await h.rpc('other', 'damageItemStep', [{action: 'send', ids: all}]);
  await h.rpc('other', 'damageItemStep', [{action: 'factory', ids: all}]);
  const flow = await h.rpc('sa', 'getDamageFlow', [{view: 'repair'}]);
  assert.equal(flow.total, 4);
  assert.equal(flow.stats.pending, 5, 'pieces');
  assert.deepEqual(flow.warrantyUnits, {warranty: 3, nonWarranty: 1, notSpecified: 1});
  assert.ok(flow.rows.every(r => ['Warranty', 'Non-warranty', ''].includes(r.warranty)));
  assert.equal((await h.rpc('sa', 'getDamageFlow', [{view: 'repair', warranty: 'warranty'}])).total, 2);
  assert.equal((await h.rpc('sa', 'getDamageFlow', [{view: 'repair', warranty: 'non'}])).total, 1);
  assert.equal((await h.rpc('sa', 'getDamageFlowReport', [{view: 'repair', warranty: 'missing'}])).total, 1);
});

test('the warranty value is read from the Factory Maintenance field, from project status, or a field with a plain Warranty value', async t => {
  const {h} = await prepare(t);
  const w = async v => (await h.db.query('select wlf_private.damage_warranty($1::jsonb) r', [JSON.stringify(v)])).rows[0].r;
  assert.equal(await w({warranty_status: 'Warranty'}), 'Warranty');
  assert.equal(await w({warranty_status: 'Non-warranty'}), 'Non-warranty');
  assert.equal(await w({project_status: 'Warranty'}), 'Warranty');
  assert.equal(await w({project_status: 'Non warranty'}), 'Non-warranty');
  assert.equal(await w({other_field: 'Non-warranty'}), 'Non-warranty');
  assert.equal(await w({project_status: ['Warranty']}), 'Warranty');
  assert.equal(await w({project_status: 'Running', problem: 'Warranty claim by site'}), '');
  assert.equal(await w({}), '');
  assert.equal(await w({warranty_status: 'Non-warranty', project_status: 'Warranty'}), 'Non-warranty', 'the Factory Maintenance field wins');
});

test('a hand-typed item can carry a price; a bad price stops the demand; the Hardware Database price is unchanged', async t => {
  const {h} = await prepare(t);
  const made = await demand(h, [manual('Door motor', '2', '1250.5')]);
  let d = await detail(h, made.id);
  assert.equal(Number(d.items[1].itemPrice), 1250.5);
  assert.equal(d.items[0].itemPrice == null ? null : Number(d.items[0].itemPrice), made.part.value == null ? null : Number(made.part.value));
  const t2 = await receivedRequest(h, 'P2');
  await h.rpc('rni', 'createDamageDemand', [{id: t2.id, revision: t2.revision, operation: op(), quantity: '2', durationMinutes: '5', solutionStatement: 'x',
    manual: 'true', supplierName: 'Sightfly', itemName: 'COP TFT 07 Inch', itemCode: '417142', itemSpec: '', itemPrice: '3200', extraItems: []}]);
  d = await detail(h, t2.id);
  assert.equal(Number(d.itemPrice), 3200);
  assert.equal(Number(d.items[0].itemPrice), 3200);
  const bad = await receivedRequest(h, 'P3');
  await assert.rejects(h.rpc('rni', 'createDamageDemand', [{id: bad.id, revision: bad.revision, operation: op(), quantity: '1', durationMinutes: '5', solutionStatement: 'x',
    manual: 'true', supplierName: 'Sightfly', itemName: 'COP', itemPrice: 'abc', extraItems: []}]), /price/i);
  await assert.rejects(h.rpc('rni', 'createDamageDemand', [{id: bad.id, revision: bad.revision, operation: op(), quantity: '1', durationMinutes: '5', solutionStatement: 'x',
    catalogId: made.part.id, extraItems: [manual('Door', '1', '-5')]}]), /price/i);
  assert.equal((await h.db.query('select count(*)::int n from wlf_private.damage_demands where request_id=$1', [bad.id])).rows[0].n, 0);
});
