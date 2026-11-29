const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const migration = readFileSync('supabase/UPDATE_V281.sql', 'utf8');
const upTo280 = [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274', 'UPDATE_V275', 'UPDATE_V276', 'UPDATE_V277', 'UPDATE_V278', 'UPDATE_V280'];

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
async function form(h) { return (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).forms.commissioning; }
function values(f, extra) {
  return {...Object.fromEntries(f.fields.filter(x => !x.autoFill && !x.dependsOn && x.type !== 'checkbox').map(x => [x.id,
    x.type === 'multi' ? x.options.slice(0, 1) : x.type === 'date' ? '2026-11-17' : x.type === 'number' ? '12' : x.options?.[0] || 'Fixture'])),
    controller: 'NICE3000+', controller_model: 'NICE3000+ 11 kW', ...extra};
}

test('v2.8.1 needs v2.8.0, is repeatable, reorders the problem categories and keeps old requests', async t => {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of upTo280.slice(0, -1)) await h.db.exec(readFileSync('supabase/' + file + '.sql', 'utf8'));
  await assert.rejects(() => h.db.exec(migration), /apply UPDATE_V280\.sql/);
  await h.db.exec('rollback');
  await h.db.exec(readFileSync('supabase/UPDATE_V280.sql', 'utf8'));
  const before = await form(h);
  await h.db.exec(migration);
  const once = await form(h);
  await h.db.exec(migration);
  const twice = await form(h);
  assert.deepEqual(twice.fields, once.fields, 'running again changes nothing');
  assert.equal(twice.revision, once.revision);
  assert.equal((await h.rpc('sa', 'getSession')).build, '2.8.1');
  const opts = once.fields.find(f => f.id === 'problem_category').options;
  assert.deepEqual(opts.slice(0, 12), ['MOT drive Error', 'NICE3000+ drive error', 'MOTCUBE drive error', 'NICE900 door drive error', 'NBSL-G220 door drive error', 'AVR related issue',
    'COP display issue', 'LOP display issue', 'Transom display issue', 'UPS related problem', 'ARD related problem', 'Encoder problem']);
  for (const gone of ['MOT compatible LOP issue', 'NICE3000+ compatible LOP issue', 'MOT compatible transom display issue', 'NICE3000+ compatible transom display issue'])
    assert.ok(!opts.includes(gone), gone + ' is removed');
  assert.equal(opts.length, before.fields.find(f => f.id === 'problem_category').options.length - 4 + 2);
  const map = once.fields.find(f => f.id === 'problem_sub').optionMap;
  assert.deepEqual(map['COP display issue||NICE3000+'], ['TFT PICTURE-T647S', 'TFT VIDEO-M618S']);
  assert.deepEqual(map['UPS related problem||MOTCUBE'].length, 6);
  assert.ok(!map['UPS related problem||NICE3000+'] && !map['ARD related problem||MOT']);
  assert.deepEqual(map['Encoder problem||MOT'], ['ECN-1313', 'ERN-1387']);
  assert.equal(map['MOT drive Error'].length, 100, 'the old lists stay');
});

test('v2.8.1 the sub-category follows the Control System Brand', async t => {
  const h = await prepare(t);
  await h.db.exec(migration);
  const f = await form(h);
  const send = v => h.rpc('user', 'createSupportRequest', [{category: 'commissioning', formRevision: f.revision, values: values(f, v), mutationId: crypto.randomUUID()}]);
  await assert.rejects(send({problem_category: 'COP display issue'}), /Required: Problem Sub-Category/);
  await assert.rejects(send({problem_category: 'COP display issue', problem_sub: 'RGB LCD'}), /Invalid choice/, 'an MOT item is not allowed for NICE3000+');
  const ok = (await send({problem_category: 'COP display issue', problem_sub: 'TFT VIDEO-M618S'})).ticket;
  assert.equal(ok.values.problem_sub, 'TFT VIDEO-M618S');
  const mot = (await send({controller: 'MOT', controller_model: 'MOT 7.5 kW', problem_category: 'UPS related problem', problem_sub: 'Arkel-1500 VA'})).ticket;
  assert.equal(mot.values.problem_sub, 'Arkel-1500 VA');
  const none = (await send({problem_category: 'UPS related problem'})).ticket;   // NICE3000+ has no UPS list
  assert.equal(none.values.problem_sub, '');
  const plain = (await send({problem_category: 'Vibration'})).ticket;
  assert.equal(plain.values.problem_sub, '');
  // the Super Admin's form editor keeps the brand-wise lists
  const saved = await h.rpc('sa', 'saveSupportSchema', [{category: 'commissioning', revision: f.revision, schema: {fields: f.fields}}]);
  assert.deepEqual(saved.fields.find(x => x.id === 'problem_sub').optionMap['ARD related problem||NICE3000+'], ['ARD-32 A', 'ARD-50 A', 'ARD-80 A']);
  const bad = structuredClone(f.fields); bad.find(x => x.id === 'problem_sub').optionMap['Vibration||Nowhere'] = ['x'];
  await assert.rejects(h.rpc('sa', 'saveSupportSchema', [{category: 'commissioning', revision: saved.revision, schema: {fields: bad}}]), /does not match/);
});

test('v2.8.1 QMS serial numbers: production date + running number from 2036, never changed; Control panel created by', async t => {
  const h = await prepare(t);
  const rows = (await h.rpc('sa', 'getCatalogue')).rows.filter(r => r.model === 'MOT 7.5 kW' && r.itemCode);
  const items = rows.slice(0, 2).map(r => ({catalogueId: r.id, section: 'control'}));
  const old = await h.rpc('sa', 'saveQmsLift', [lift({items, liftId: 'OLD-1', deliveryDate: '2026-11-20'})]);
  await h.db.exec(migration);
  assert.equal((await h.rpc('sa', 'getQmsLift', [{id: old.id}])).qmsSerial, '2611202036', 'a lift saved before the update gets the first number');
  const extra = {fields: {}, avrNa: true, paidNa: true};
  await assert.rejects(h.rpc('sa', 'saveQmsLift', [lift({items, extra})]), /Control panel created by/);
  const a = await h.rpc('sa', 'saveQmsLift', [lift({items, extra: {...extra, panelBy: ' Rahim '}})]);
  assert.equal(a.qmsSerial, '2611252037');
  assert.equal(a.panelBy, 'Rahim');
  const b = await h.rpc('sa', 'saveQmsLift', [lift({items, liftId: 'L-2', deliveryDate: '2027-01-05', extra: {...extra, panelBy: 'Karim'}})]);
  assert.equal(b.qmsSerial, '2701052038');
  const again = await h.rpc('sa', 'saveQmsLift', [{...lift({items, extra: {...extra, panelBy: 'Rahim'}}), id: a.id, revision: a.revision, deliveryDate: '2026-12-01'}]);
  assert.equal(again.qmsSerial, '2611252037', 'the number never changes, even when the production date is edited');
  const list = await h.rpc('sa', 'getQmsLifts', [{}]);
  assert.deepEqual(list.rows.map(r => r.qmsSerial).sort(), ['2611202036', '2611252037', '2701052038']);
  const detail = await h.rpc('sa', 'getQmsLift', [{id: b.id}]);
  assert.equal(detail.panelBy, 'Karim');
  assert.equal((await h.db.query('select count(distinct serial) n from wlf_private.qms_lift_serial')).rows[0].n, 3);
  await assert.rejects(h.as('user', () => h.db.query('select * from wlf_private.qms_lift_serial')), /permission denied/);
});
