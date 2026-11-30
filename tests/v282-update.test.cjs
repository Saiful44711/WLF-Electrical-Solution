const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const m281 = readFileSync('supabase/UPDATE_V281.sql', 'utf8');
const migration = readFileSync('supabase/UPDATE_V282.sql', 'utf8');
const upTo280 = [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274', 'UPDATE_V275', 'UPDATE_V276', 'UPDATE_V277', 'UPDATE_V278', 'UPDATE_V280', 'UPDATE_V281'];

async function prepare(t) {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of upTo280) await h.db.exec(readFileSync('supabase/' + file + '.sql', 'utf8'));
  await h.db.query('alter table public.wlf_profiles disable trigger wlf_deletion_guard');
  for (const [who, emp, section] of [['sa', 'SA-1', 'R&I Electrical'], ['rni', 'RN-3', 'R&I Electrical'], ['user', 'US-5', 'Commissioning']])
    await h.db.query('update public.wlf_profiles set employee_id=$2, section=$3 where id=$1', [IDS[who], emp, section]);
  await h.db.query('alter table public.wlf_profiles enable trigger wlf_deletion_guard');
  return h;
}
const lift = (extra = {}) => ({id: crypto.randomUUID(), liftId: 'L-100', project: 'Eden Tower', address: 'Dhaka', deliveryDate: '2026-11-25',
  motorType: 'Gearless', liftType: 'Passenger', system: 'MOT', controllerModel: 'MOT 7.5 kW',
  serials: {motor: 'M', encoder: 'E', drive: 'D-1', ups: 'U', cartop: 'C', cop: 'P', copDisplay: 'X'},
  selection: {inputs: {capacity: 1000}, categories: [{title: 'Selected Motor Data', items: [{label: 'Motor Model', value: 'MCK'}]}]}, items: [], ...extra});
const bin = async h => (await h.rpc('sa', 'getRecycleBin')).items;

test('v2.8.2 needs v2.8.1; 312743 becomes ...2035, every other saved lift becomes a test entry; repeatable', async t => {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of upTo280.slice(0, -1)) await h.db.exec(readFileSync('supabase/' + file + '.sql', 'utf8'));
  await assert.rejects(() => h.db.exec(migration), /apply UPDATE_V281\.sql/);
  await h.db.exec('rollback');
  await h.db.exec(m281);
  const rows = (await h.rpc('sa', 'getCatalogue')).rows.filter(r => r.model === 'MOT 7.5 kW' && r.itemCode);
  const items = rows.slice(0, 2).map(r => ({catalogueId: r.id, section: 'control'}));
  const extra = {fields: {}, avrNa: true, paidNa: true, panelBy: 'Rahim'};
  const junk = await h.rpc('sa', 'saveQmsLift', [lift({items, liftId: 'junk-1', extra})]);
  const real = await h.rpc('sa', 'saveQmsLift', [lift({items, liftId: '312743', deliveryDate: '2026-11-29', extra})]);
  const junk2 = await h.rpc('sa', 'saveQmsLift', [lift({items, liftId: 'junk-2', extra})]);
  assert.equal(real.qmsSerial, '2611292037', 'before the clean-up the real lift had the third number');
  await h.db.exec(migration);
  await h.db.exec(migration);
  const get = async x => h.rpc('sa', 'getQmsLift', [{id: x.id}]);
  assert.equal((await get(real)).qmsSerial, '2611292035');
  assert.equal((await get(real)).isTest, false);
  for (const j of [junk, junk2]) { const r = await get(j); assert.equal(r.qmsSerial, ''); assert.equal(r.isTest, true); }
  const next = await h.rpc('sa', 'saveQmsLift', [lift({items, liftId: 'R-1', deliveryDate: '2026-12-02', extra})]);
  assert.equal(next.qmsSerial, '2612022036', 'the next real lift continues after 2035');
  assert.equal((await h.db.query('select count(*) n from wlf_private.qms_serial_keys')).rows[0].n, 2);
});

test('v2.8.2 stops when lifts exist but Lift ID 312743 does not', async t => {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of upTo280) await h.db.exec(readFileSync('supabase/' + file + '.sql', 'utf8'));
  const rows = (await h.rpc('sa', 'getCatalogue')).rows.filter(r => r.model === 'MOT 7.5 kW' && r.itemCode);
  const items = rows.slice(0, 2).map(r => ({catalogueId: r.id, section: 'control'}));
  await h.rpc('sa', 'saveQmsLift', [lift({items, liftId: 'X-1', extra: {fields: {}, avrNa: true, paidNa: true, panelBy: 'A'}})]);
  await assert.rejects(() => h.db.exec(migration), /312743 was not found/);
});

test('v2.8.2 serial belongs to the Lift ID; test entries get none and use up no number', async t => {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of upTo280) await h.db.exec(readFileSync('supabase/' + file + '.sql', 'utf8'));
  await h.db.exec(migration);
  const rows = (await h.rpc('sa', 'getCatalogue')).rows.filter(r => r.model === 'MOT 7.5 kW' && r.itemCode);
  const items = rows.slice(0, 2).map(r => ({catalogueId: r.id, section: 'control'}));
  const ex = (o = {}) => ({fields: {}, avrNa: true, paidNa: true, panelBy: 'Rahim', ...o});
  const save = (o, e) => h.rpc('sa', 'saveQmsLift', [lift({items, extra: ex(e), ...o})]);
  const a = await save({liftId: 'A-1', deliveryDate: '2026-12-01'});
  assert.equal(a.qmsSerial, '2612012036');
  const t1 = await save({liftId: 'TEST-1'}, {isTest: true});
  assert.equal(t1.qmsSerial, ''); assert.equal(t1.isTest, true);
  const b = await save({liftId: 'B-1', deliveryDate: '2026-12-03'});
  assert.equal(b.qmsSerial, '2612032037', 'the test entry used up no number');
  // a test entry becomes a real lift: it gets a number then
  const t2 = await h.rpc('sa', 'saveQmsLift', [{...lift({items, liftId: 'TEST-1', deliveryDate: '2026-12-04', extra: ex()}), id: t1.id, revision: t1.revision}]);
  assert.equal(t2.qmsSerial, '2612042038'); assert.equal(t2.isTest, false);
  // a lift that has a serial cannot be turned into a test entry
  await assert.rejects(h.rpc('sa', 'saveQmsLift', [{...lift({items, liftId: 'A-1', extra: ex({isTest: true})}), id: a.id, revision: a.revision}]), /cannot be a test entry/);
  // wrongly entered lift: deleted, removed from the bin, entered again with the same Lift ID -> same serial, no new number
  await h.rpc('sa', 'deleteQmsLift', [{id: b.id}]);
  const item = (await bin(h)).find(i => i.kind === 'qms' || /B-1/.test(JSON.stringify(i)));
  await h.rpc('sa', 'purgeRecycleItems', [{ids: [item.id]}]);
  const again = await save({liftId: ' b-1 ', deliveryDate: '2026-12-09'});
  assert.equal(again.qmsSerial, '2612032037');
  const c = await save({liftId: 'C-1', deliveryDate: '2026-12-10'});
  assert.equal(c.qmsSerial, '2612102039');
  // renaming a Lift ID keeps its serial
  const renamed = await h.rpc('sa', 'saveQmsLift', [{...lift({items, liftId: 'C-1-fixed', deliveryDate: '2026-12-10', extra: ex()}), id: c.id, revision: c.revision}]);
  assert.equal(renamed.qmsSerial, '2612102039');
  assert.equal((await h.rpc('sa', 'getQmsLift', [{id: c.id}])).qmsSerial, '2612102039');
  const list = await h.rpc('sa', 'getQmsLifts', [{}]);
  assert.ok(list.rows.find(r => r.liftId === 'TEST-1') && !list.rows.some(r => r.isTest));
  await assert.rejects(h.as('user', () => h.db.query('select * from wlf_private.qms_serial_keys')), /permission denied/);
});
