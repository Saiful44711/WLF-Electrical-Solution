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
  await h.db.exec(sql('UPDATE_V293'));
  const ready = (await h.db.exec(sql('UPDATE_V294'))).at(-1).rows[0];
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


const newRequest = async (h, project) => {
  const form = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).forms.commissioning;
  const values = Object.fromEntries(form.fields.filter(f => (!f.autoFill || f.autoFill === 'none') && !f.dependsOn && f.type !== 'checkbox').map(f => [f.id,
    f.type === 'multi' ? f.options.slice(0, 1) : f.type === 'date' ? '2026-12-03' : f.type === 'number' ? '141443' : f.options?.[0] || 'Fixture']));
  for (const f of form.fields.filter(f => f.dependsOn && f.optionMap)) {
    const list = (Object.entries(f.optionMap).find(([k]) => k.split('||')[0] === values[f.dependsOn]) || [, []])[1];
    values[f.id] = list[0] || 'Fixture';
  }
  Object.assign(values, {project, lift: '141443', problem: 'Encoder fault'});
  return (await h.rpc('user', 'createSupportRequest', [{category: 'commissioning', formRevision: form.revision, values, mutationId: op()}])).ticket;
};
const move = (h, t, action, who = 'rni') => h.rpc(who, 'transitionSupportRequest', [{id: t.id, revision: t.revision, action, comment: 'x', solution: 'Fixed it.', review: {hardwareIssue: false, durationMinutes: '25'}, mutationId: op()}]).then(r => r.ticket);

test('v2.9.4 needs v2.9.3, is repeatable, protects presence and renames Supplier Claimed', async t => {
  const {h, ready} = await prepare(t);
  assert.deepEqual(ready, {v294_ready: true, presence_protected: true, admin_log_ready: true});
  await h.db.exec(sql('UPDATE_V294'));
  assert.equal((await h.rpc('sa', 'getSession')).build, '2.9.4');
  const cat = (await h.db.query("select x from jsonb_array_elements(wlf_private.catalog()) x")).rows.map(r => r.x);
  assert.match(cat.find(x => x.key === 'supplier:claim').label, /Supplier Claimed/);
  assert.equal(cat.filter(x => x.key === 'damage:wastedone').length, 1, 'the v2.9.3 tick is still there');
});

test('Technical Support list: Pending (oldest first), In Process, Under Observation, then Solved and Not Solved', async t => {
  const {h} = await prepare(t);
  const solved = await move(h, await move(h, await newRequest(h, 'S1'), 'receive'), 'solve');
  const pendingOld = await newRequest(h, 'P-old');
  const received = await move(h, await newRequest(h, 'R1'), 'receive');
  const notSolved = await move(h, await move(h, await newRequest(h, 'N1'), 'receive'), 'notSolved');
  const observed = await move(h, await move(h, await newRequest(h, 'O1'), 'receive'), 'observe');
  const pendingNew = await newRequest(h, 'P-new');
  await h.db.query("update public.wlf_requests set created_at=now()-interval '3 days' where id=$1", [pendingOld.id]);
  const ws = await h.rpc('rni', 'getSupportWorkspace', [{category: 'commissioning', order: 'open', pageSize: 25}]);
  const order = ws.tickets.map(x => x.status);
  const rank = s => ({Pending: 0, Received: 1, Forwarded: 1, Hold: 2, 'Under Observation': 3, Solved: 4, 'Not Solved': 4}[s] ?? 5);
  assert.deepEqual(order, [...order].sort((a, b) => rank(a) - rank(b)), 'grouped: ' + order.join(', '));
  const pend = ws.tickets.filter(x => x.status === 'Pending').map(x => x.id);
  assert.deepEqual(pend, [pendingOld.id, pendingNew.id], 'the oldest Pending first');
  assert.ok(order.indexOf('Under Observation') > order.indexOf('Received'));
  assert.equal(ws.tickets.at(-1).status === 'Solved' || ws.tickets.at(-1).status === 'Not Solved', true);
  // without the flag the old order stays (reports)
  const plain = await h.rpc('rni', 'getSupportWorkspace', [{category: 'commissioning', pageSize: 25}]);
  assert.equal(plain.tickets[0].id, pendingNew.id, 'newest change first');
  // the lean status menu is ordered the same way
  await give(h, 'user', 'support:commissioning:status');
  const cards = await h.rpc('user', 'getSupportCards', [{category: 'commissioning'}]);
  const cs = cards.cards.map(c => c.status);
  assert.deepEqual(cs, [...cs].sort((a, b) => rank(a) - rank(b)), 'cards grouped: ' + cs.join(', '));
  assert.equal(cards.cards[0].id, pendingOld.id);
  for (const x of [solved, received, notSolved]) assert.ok(ws.tickets.some(y => y.id === x.id));
});

test('a deleted demand no longer counts in the Damage Repair / Waste red counts', async t => {
  const {h} = await prepare(t);
  const made = await demand(h, [manual('Door motor', '2')]);
  await h.rpc('rni', 'receiveDamageDemand', [{id: made.id}]);
  const ids = (await detail(h, made.id)).items.map(i => i.id);
  await h.rpc('sa', 'damageItemStep', [{action: 'send', ids}]);
  await h.rpc('sa', 'damageItemStep', [{action: 'factory', ids}]);
  await h.rpc('sa', 'damageItemStep', [{action: 'waste', ids: [ids[1]]}]);
  let b = await h.rpc('sa', 'getNavBadges');
  assert.equal(b.repairPending, 1); assert.equal(b.wastePending, 1);
  await h.rpc('sa', 'deleteDamageDemand', [{id: made.id}]);
  b = await h.rpc('sa', 'getNavBadges');
  assert.equal(b.repairPending, 0); assert.equal(b.wastePending, 0);
  assert.equal((await h.rpc('user', 'getNavBadges')).repairPending, null, 'still no count without access');
  // restore from the Recycle bin: the items come back with it
  const bin = await h.rpc('sa', 'getRecycleBin', [{}]);
  const entry = bin.items.find(x => x.kind === 'damage-demand');
  await h.rpc('sa', 'restoreRecycleItem', [{id: entry.id}]);
  b = await h.rpc('sa', 'getNavBadges');
  assert.equal(b.repairPending, 1); assert.equal(b.wastePending, 1);
  // the Super Admin log has the delete and the restore
  const log = await h.rpc('sa', 'getAdminLog', [{days: 30}]);
  const acts = log.rows.map(r => r.action);
  assert.ok(acts.includes('deleteDamageDemand') && acts.includes('restoreRecycleItem'), acts.join(','));
});

test('monthly report and Excel backup data carry every item, its status, warranty and price', async t => {
  const {h} = await prepare(t);
  const made = await demand(h, [manual('Door motor', '2', '1250.5')]);
  await h.db.query("update wlf_private.damage_demands set form_values=form_values||'{\"project_status\":\"Warranty\"}' where request_id=$1", [made.id]);
  const mon = (await h.db.query("select date_trunc('month', now() at time zone 'Asia/Dhaka')::date m")).rows[0].m;
  const rep = (await h.db.query('select wlf_private.report_data($1,$2) r', ['damage', mon])).rows[0].r;
  const rec = rep.records.find(r => r.reference.startsWith('DD-'));
  assert.equal(rec.items.length, 2);
  assert.equal(rec.items[1].item, 'Door motor');
  assert.equal(Number(rec.items[1].price), 1250.5);
  assert.equal(rec.items[0].stage, 'Demand');
  assert.equal(rec.warranty, 'Warranty');
  assert.equal(rec.flow, 'Pending');
  const support = (await h.db.query('select wlf_private.report_data($1,$2) r', ['support', mon])).rows[0].r;
  assert.ok(Array.isArray(support.records), 'other reports unchanged');
  const items = (await h.db.query('select wlf_private.damage_items_export($1) x', [made.id])).rows[0].x;
  assert.equal(items.length, 2);
});

test('Super Admin action log: access changes and actions are listed, others are refused, no password is stored', async t => {
  const {h} = await prepare(t);
  await h.rpc('sa', 'saveSupportAging', [{yellowDays: 3, redDays: 5}]);
  const target = (await h.rpc('sa', 'listAppUsers')).users.find(x => x.email === 'user@example.test');
  await h.rpc('sa', 'saveAppUserAccess', [{email: target.email, accessRevision: target.accessRevision ?? target.access_revision,
    name: target.name, empId: 'US-5', section: 'Commissioning', status: 'Approved', superAdmin: false,
    permissions: [...target.permissions, 'damage:repair:view']}]);
  const reset = await h.rpc('sa', 'resetAppUserPassword', [{email: 'user@example.test'}]).catch(() => null);
  const log = await h.rpc('sa', 'getAdminLog', [{days: 7}]);
  const acts = log.rows.map(r => r.action);
  assert.ok(acts.includes('saveSupportAging'));
  const acc = log.rows.find(r => r.action === 'saveAppUserAccess');
  assert.ok(acc, 'the access change is listed');
  assert.deepEqual(acc.detail.changes.added, ['damage:repair:view']);
  assert.deepEqual(log.rows.find(r => r.action === 'saveSupportAging').detail, {yellowDays: '3', redDays: '5'});
  if (reset) {
    assert.ok(acts.includes('resetAppUserPassword'));
    const raw = JSON.stringify((await h.db.query('select detail from wlf_private.admin_log')).rows);
    if (reset.tempPassword) assert.ok(!raw.includes(reset.tempPassword), 'no password in the log');
  }
  await assert.rejects(h.rpc('rni', 'getAdminLog', [{}]), /Super Admin only/);
  await assert.rejects(h.rpc('user', 'getDbSize', [{}]), /Super Admin only/);
  // an ordinary user's own actions are not written to the Super Admin log
  const n = (await h.db.query('select count(*)::int n from wlf_private.admin_log')).rows[0].n;
  await h.rpc('user', 'clearClientErrors', [{}]).catch(() => null);
  assert.equal((await h.db.query('select count(*)::int n from wlf_private.admin_log')).rows[0].n, n);
});

test('database size for the Super Admin', async t => {
  const {h} = await prepare(t);
  const s = await h.rpc('sa', 'getDbSize', [{}]);
  assert.ok(Number(s.database) > 1000000);
  assert.ok(Array.isArray(s.tables) && s.tables.length > 0 && s.tables.length <= 8);
  assert.ok(s.tables[0].bytes >= s.tables.at(-1).bytes);
});
