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

test('v2.8.3 needs v2.8.2; brake voltage is mandatory for the new app, optional auto tune values, old app still saves', async t => {
  const h = await makeDB(); t.after(() => h.close());
  for (const file of upTo280) await h.db.exec(readFileSync('supabase/' + file + '.sql', 'utf8'));
  await assert.rejects(() => h.db.exec(readFileSync('supabase/UPDATE_V283.sql', 'utf8')), /apply UPDATE_V282\.sql/);
  await h.db.exec('rollback');
  await h.db.exec(readFileSync('supabase/UPDATE_V282.sql', 'utf8'));
  await h.db.exec(readFileSync('supabase/UPDATE_V283.sql', 'utf8'));
  await h.db.exec(readFileSync('supabase/UPDATE_V283.sql', 'utf8'));
  const rows = (await h.rpc('sa', 'getCatalogue')).rows.filter(r => r.model === 'MOT 7.5 kW' && r.itemCode);
  const items = rows.slice(0, 2).map(r => ({catalogueId: r.id, section: 'control'}));
  const ex = (o = {}) => ({fields: {}, avrNa: true, paidNa: true, panelBy: 'Rahim', brakeVoltage: '110 V DC', ...o});
  await assert.rejects(h.rpc('sa', 'saveQmsLift', [lift({items, liftId: 'B-0', extra: ex({brakeVoltage: ''})})]), /Select: Brake voltage/);
  await assert.rejects(h.rpc('sa', 'saveQmsLift', [lift({items, liftId: 'B-0', extra: ex({brakeVoltage: '12 V'})})]), /Select: Brake voltage/);
  const a = await h.rpc('sa', 'saveQmsLift', [lift({items, liftId: 'B-1', extra: ex({tune1: ' 12.5 / 3 ', tune2: ''})})]);
  const g = await h.rpc('sa', 'getQmsLift', [{id: a.id}]);
  assert.equal(g.brakeVoltage, '110 V DC'); assert.equal(g.tune1, '12.5 / 3'); assert.equal(g.tune2, '');
  const old = await h.rpc('sa', 'saveQmsLift', [lift({items, liftId: 'B-2'})]);   // an old app sends no `extra`
  assert.ok(old.id);
});

test('v2.8.3 change history keeps the old and the new value, who and when', async t => {
  const h = await makeDB(); t.after(() => h.close());
  for (const file of upTo280) await h.db.exec(readFileSync('supabase/' + file + '.sql', 'utf8'));
  await h.db.exec(readFileSync('supabase/UPDATE_V282.sql', 'utf8'));
  await h.db.exec(readFileSync('supabase/UPDATE_V283.sql', 'utf8'));
  const rows = (await h.rpc('sa', 'getCatalogue')).rows.filter(r => r.model === 'MOT 7.5 kW' && r.itemCode);
  const one = rows.slice(0, 2).map(r => ({catalogueId: r.id, section: 'control'}));
  const two = rows.slice(1, 3).map(r => ({catalogueId: r.id, section: 'control'}));
  const ex = (o = {}) => ({fields: {}, avrNa: true, paidNa: true, panelBy: 'Rahim', brakeVoltage: '110 V DC', ...o});
  const a = await h.rpc('sa', 'saveQmsLift', [lift({items: one, liftId: 'H-1', extra: ex()})]);
  const edit = async (o, e, items = one) => { const cur = await h.rpc('sa', 'getQmsLift', [{id: a.id}]); return h.rpc('sa', 'saveQmsLift', [{...lift({items, liftId: 'H-1', extra: ex(e), ...o}), id: a.id, revision: cur.revision}]); };
  await edit({address: 'Chattogram', serials: {motor: 'M2', encoder: 'E', drive: 'D-1', ups: 'U', cartop: 'C', cop: 'P', copDisplay: 'X'}}, {brakeVoltage: '207 V DC', tune1: '9', panelBy: 'Karim'}, two);
  const g = await h.rpc('sa', 'getQmsLift', [{id: a.id}]);
  const last = g.history[g.history.length - 1];
  assert.equal(last.action, 'edited');
  const by = Object.fromEntries(last.changes.map(c => [c.f, c]));
  assert.deepEqual([by.Address.o, by.Address.n], ['Dhaka', 'Chattogram']);
  assert.deepEqual([by['Motor SL'].o, by['Motor SL'].n], ['M', 'M2']);
  assert.deepEqual([by['Brake voltage'].o, by['Brake voltage'].n], ['110 V DC', '207 V DC']);
  assert.deepEqual([by['First time auto tune value'].o, by['First time auto tune value'].n], ['', '9']);
  assert.deepEqual([by['Control panel created by'].o, by['Control panel created by'].n], ['Rahim', 'Karim']);
  assert.ok(Object.values(by).some(c => /code|·/.test(c.o + c.n)) , 'a changed component is listed with what went out and what came in');
  assert.ok(!by.Project && !by['Lift ID'], 'unchanged items are not listed');
  assert.ok(last.at && last.by);
  await edit({address: 'Chattogram', serials: {motor: 'M2', encoder: 'E', drive: 'D-1', ups: 'U', cartop: 'C', cop: 'P', copDisplay: 'X'}}, {brakeVoltage: '207 V DC', tune1: '9', panelBy: 'Karim'}, two);   // nothing changed on this save
  const g2 = await h.rpc('sa', 'getQmsLift', [{id: a.id}]);
  const l2 = g2.history[g2.history.length - 1];
  assert.ok(!l2.changes || l2.changes.length === 0, 'no change is invented: ' + JSON.stringify(l2.changes));
});
