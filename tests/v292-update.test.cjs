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
  const ready = (await h.db.exec(sql('UPDATE_V292'))).at(-1).rows[0];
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

async function demand(h, extraItems = [], project) {
  const ticket = await receivedRequest(h, project);
  const p = await part(h);
  const payload = {id: ticket.id, revision: ticket.revision, operation: op(), quantity: '1', durationMinutes: '5',
    solutionStatement: 'Replace the encoder.', catalogId: p.id, extraItems};
  await h.rpc('rni', 'createDamageDemand', [payload]);
  return {id: ticket.id, payload, part: p};
}

const manual = (name, quantity = '1') => ({manual: 'true', supplierName: 'Arkel', itemName: name, itemCode: '', itemSpec: '', quantity});
const detail = (h, id, who = 'sa') => h.rpc(who, 'getDamageDemand', [{id}]);

test('v2.9.2 needs v2.9.1, is repeatable, gives every existing demand one item and offers the new ticks', async t => {
  let oldId;
  const {h, ready} = await prepare(t, async h => { oldId = (await demand(h)).id; });
  assert.deepEqual(ready, {v292_ready: true, items_ready: true, ticks_ready: true});
  await h.db.exec(sql('UPDATE_V292'));
  assert.equal((await h.rpc('sa', 'getSession')).build, '2.9.2');
  const d = await detail(h, oldId);
  assert.equal(d.items.length, 1, 'the old demand has one item');
  assert.equal(d.items[0].stage, 'Demand');
  assert.equal(d.flow, 'Pending');
  const keys = (await h.db.query("select x->>'key' k from jsonb_array_elements(wlf_private.catalog()) x")).rows.map(x => x.k);
  for (const k of ['damage:send', 'damage:factory', 'damage:repair:view', 'damage:repair', 'damage:store', 'damage:waste', 'damage:waste:view'])
    assert.equal(keys.filter(x => x === k).length, 1, k);
});

test('a demand can hold several items; a wrong extra item stops the whole demand; a retry does not add items twice', async t => {
  const {h} = await prepare(t);
  const bad = await receivedRequest(h, 'Bad Tower');
  const p = await part(h);
  await assert.rejects(h.rpc('rni', 'createDamageDemand', [{id: bad.id, revision: bad.revision, operation: op(), quantity: '1', durationMinutes: '5',
    solutionStatement: 'x', catalogId: p.id, extraItems: [manual('Door motor', '0')]}]), /Item 2: quantity/);
  assert.equal((await h.db.query('select count(*)::int n from wlf_private.damage_demands where request_id=$1', [bad.id])).rows[0].n, 0, 'no partial demand');
  await assert.rejects(h.rpc('rni', 'createDamageDemand', [{id: bad.id, revision: bad.revision, operation: op(), quantity: '1', durationMinutes: '5',
    solutionStatement: 'x', catalogId: p.id, extraItems: [{manual: 'true', supplierName: 'Arkel', quantity: '1'}]}]), /Item 2: enter an item name/);

  const made = await demand(h, [manual('Door motor', '2'), {catalogId: p.id, quantity: '3'}]);
  await h.rpc('rni', 'createDamageDemand', [made.payload]);    // same operation again
  const d = await detail(h, made.id);
  assert.deepEqual(d.items.map(i => [i.position, i.quantity]), [[1, 1], [2, 2], [3, 3]]);
  assert.equal(d.items[1].itemName, 'Door motor');
  assert.equal(d.items[1].supplier, 'Arkel');
  assert.equal(d.items[2].itemCode, made.part.itemCode);
  const list = await h.rpc('rni', 'getDamageDemands', [{}]);
  assert.equal(list.rows.find(r => r.id === made.id).items.length, 3, 'the list row carries the items');
});

test('the item flow: receive, send to site, receive at factory, repair, warranty store and waste, each with its own tick', async t => {
  const {h} = await prepare(t);
  const made = await demand(h, [manual('Door motor', '2'), manual('Call card', '4')]);
  await h.rpc('rni', 'receiveDamageDemand', [{id: made.id}]);
  let d = await detail(h, made.id);
  assert.ok(d.items.every(i => i.stage === 'In Process'));
  assert.equal(d.flow, 'In Process');
  const [a, b, c] = d.items.map(i => i.id);

  await assert.rejects(h.rpc('other', 'damageItemStep', [{action: 'send', ids: [a]}]), /access to "Send to Site"/);
  await give(h, 'other', 'damage:send', 'damage:factory');
  let res = await h.rpc('other', 'damageItemStep', [{action: 'send', ids: [a, b]}]);
  assert.equal(res.demands[0].flow, 'Partly sent');
  await h.rpc('other', 'damageItemStep', [{action: 'send', ids: [a]}]);     // a double click does nothing
  await assert.rejects(h.rpc('other', 'damageItemStep', [{action: 'factory', ids: [c]}]), /now In Process/);
  res = await h.rpc('other', 'damageItemStep', [{action: 'send', ids: [c]}]);
  assert.equal(res.demands[0].flow, 'Sent to Site');
  res = await h.rpc('other', 'damageItemStep', [{action: 'factory', ids: [a, b, c]}]);
  assert.equal(res.demands[0].flow, 'Returned to Factory');
  assert.equal(res.demands[0].items[0].factoryBy, 'other');

  await assert.rejects(h.rpc('other', 'getDamageFlow', [{view: 'repair'}]), /Damage Repair access/);
  await give(h, 'rni2', 'damage:repair:view');
  let repair = await h.rpc('rni2', 'getDamageFlow', [{view: 'repair'}]);
  assert.equal(repair.total, 3);
  assert.equal(repair.stats.received, 7);
  assert.equal(repair.stats.pending, 7);
  assert.equal(repair.rows[0].reference, d.reference);
  assert.deepEqual(repair.can, {repair: false, store: false, waste: false, undo: false});
  await assert.rejects(h.rpc('rni2', 'damageItemStep', [{action: 'repair', ids: [a]}]), /access to "Repair Receive"/);
  await give(h, 'rni2', 'damage:repair', 'damage:store', 'damage:waste');
  await h.rpc('rni2', 'damageItemStep', [{action: 'repair', ids: [a]}]);
  await assert.rejects(h.rpc('rni2', 'damageItemStep', [{action: 'waste', ids: [a]}]), /now Repaired/);
  await h.rpc('rni2', 'damageItemStep', [{action: 'store', ids: [a]}]);
  await h.rpc('rni2', 'damageItemStep', [{action: 'waste', ids: [b]}]);
  repair = await h.rpc('rni2', 'getDamageFlow', [{view: 'repair'}]);
  assert.equal(repair.total, 2, 'the wasted item left the repair list');
  assert.deepEqual([repair.stats.repaired, repair.stats.store, repair.stats.wasted, repair.stats.pending, repair.stats.sent], [1, 1, 2, 4, 7]);
  assert.equal((await h.rpc('rni2', 'getDamageFlow', [{view: 'repair', status: 'In Warranty Store'}])).rows[0].id, a);

  await assert.rejects(h.rpc('user', 'getDamageFlow', [{view: 'waste'}]), /Damage Waste access/);
  await give(h, 'user', 'damage:waste:view');
  const waste = await h.rpc('user', 'getDamageFlow', [{view: 'waste'}]);
  assert.equal(waste.total, 1);
  assert.equal(waste.rows[0].itemName, 'Door motor');
  assert.equal(waste.stats.wastedDemands, 1);
  assert.ok(waste.components.some(x => x.component === 'Door motor' && x.wasted === 2));
  const report = await h.rpc('user', 'getDamageFlowReport', [{view: 'waste', from: '2000-01-01', to: '2100-01-01'}]);
  assert.equal(report.rows.length, 1);
  await assert.rejects(h.rpc('user', 'getDamageFlow', [{view: 'waste', from: '2026-12-05', to: '2026-12-01'}]), /From date/);
});

test('the Super Admin undoes one step at a time; nobody else can; every step stays in the history', async t => {
  const {h} = await prepare(t);
  const made = await demand(h, [manual('Door motor')]);
  await h.rpc('rni', 'receiveDamageDemand', [{id: made.id}]);
  const [a, b] = (await detail(h, made.id)).items.map(i => i.id);
  await h.rpc('sa', 'damageItemStep', [{action: 'send', ids: [a]}]);
  await h.rpc('sa', 'damageItemStep', [{action: 'factory', ids: [a]}]);
  await h.rpc('sa', 'damageItemStep', [{action: 'waste', ids: [a]}]);
  await give(h, 'rni', 'damage:send', 'damage:factory', 'damage:repair', 'damage:waste');
  await assert.rejects(h.rpc('rni', 'undoDamageItem', [{id: a}]), /Only the Super Admin/);
  await assert.rejects(h.rpc('rni', 'undoDamageReceive', [{id: made.id}]), /Only the Super Admin/);
  await assert.rejects(h.rpc('sa', 'undoDamageReceive', [{id: made.id}]), /Undo the item steps first/);

  let res = await h.rpc('sa', 'undoDamageItem', [{id: a}]);
  assert.equal(res.undone, 'Waste');
  assert.equal(res.demands[0].items[0].stage, 'Repair Pending');
  assert.equal(res.demands[0].items[0].wastedAt, null);
  res = await h.rpc('sa', 'undoDamageItem', [{id: a}]);
  assert.equal(res.demands[0].items[0].stage, 'Sent to Site');
  res = await h.rpc('sa', 'undoDamageItem', [{id: a}]);
  assert.equal(res.demands[0].items[0].stage, 'In Process');
  await assert.rejects(h.rpc('sa', 'undoDamageItem', [{id: a}]), /Nothing to undo/);
  await assert.rejects(h.rpc('sa', 'undoDamageItem', [{id: b}]), /Nothing to undo/);

  const back = await h.rpc('sa', 'undoDamageReceive', [{id: made.id}]);
  assert.equal(back.status, 'Pending');
  assert.equal(back.flow, 'Pending');
  assert.ok(back.items.every(i => i.stage === 'Demand'));
  const actions = back.flowHistory.map(e => e.label);
  for (const label of ['Send to Site', 'Receive at Factory', 'Waste', 'Undo', 'Undo Receive demand']) assert.ok(actions.includes(label), label);
  assert.equal(back.flowHistory.filter(e => e.undoneAt).length, 3, 'the undone steps are marked, not deleted');
  // it can be received again
  await h.rpc('rni', 'receiveDamageDemand', [{id: made.id}]);
  assert.equal((await detail(h, made.id)).flow, 'In Process');
});

test('a deleted demand keeps its items for the Recycle bin; a new demand for the same request starts clean', async t => {
  const {h} = await prepare(t);
  const made = await demand(h, [manual('Door motor')]);
  await h.rpc('sa', 'deleteDamageDemand', [{id: made.id}]);
  assert.equal((await h.db.query('select count(*)::int n from wlf_private.damage_items where demand_id=$1', [made.id])).rows[0].n, 2, 'items wait for a restore');
  const bin = (await h.db.query("select id from wlf_private.recycle_bin where kind='damage-demand' and ref=$1", [made.id])).rows[0];
  await h.rpc('sa', 'restoreRecycleItem', [{id: bin.id}]);
  assert.equal((await detail(h, made.id)).items.length, 2, 'restored with both items');
  await h.rpc('sa', 'deleteDamageDemand', [{id: made.id}]);
  // raise the demand again for the same request: the old items are replaced
  const ticket = (await h.rpc('rni', 'getSupportRequest', [made.id]));
  await h.db.query("update wlf_private.damage_items set created_at=created_at-interval '1 minute' where demand_id=$1", [made.id]);
  await h.rpc('rni', 'createDamageDemand', [{...made.payload, revision: ticket.revision, operation: op(), extraItems: []}]);
  const d = await detail(h, made.id);
  assert.equal(d.items.length, 1);
});

test('the Damage Demand dashboard counts the units of every item of a demand', async t => {
  const {h} = await prepare(t);
  await give(h, 'rni', 'damage:dashboard');
  await demand(h, [manual('Door motor', '2'), manual('Call card', '4')]);
  const dash = await h.rpc('rni', 'getDamageDashboard', [{}]);
  assert.equal(Number(dash.units), 7);
  assert.equal(dash.components.find(c => c.label === 'Door motor').units, 2);
  const report = await h.rpc('rni', 'getDamageReport', [{status: 'Pending'}]);
  assert.equal(Number(report.units), 7);
  assert.equal((await h.rpc('rni', 'getDamageReport', [{status: 'Received'}])).components.length, 0);
});
