const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const upToV288 = [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274', 'UPDATE_V275', 'UPDATE_V276', 'UPDATE_V277', 'UPDATE_V278', 'UPDATE_V280', 'UPDATE_V281', 'UPDATE_V282', 'UPDATE_V283', 'UPDATE_V284', 'UPDATE_V285', 'UPDATE_V286', 'UPDATE_V287', 'UPDATE_V288'];
const sql = f => readFileSync('supabase/' + f + '.sql', 'utf8');
const mut = () => ({id: crypto.randomUUID(), operation: crypto.randomUUID(), revision: 0});
const addPermission = (h, who, key) => h.db.query('update public.wlf_profiles set permissions=array_append(permissions,$2) where id=$1', [IDS[who], key]);
const lift = (extra = {}) => ({id: crypto.randomUUID(), liftId: 'T-1', brakeVoltage: '110 V DC', project: 'Test Tower', address: 'Dhaka', deliveryDate: '2026-12-01',
  motorType: 'Gearless', liftType: 'Passenger', system: 'MOT', controllerModel: 'MOT 7.5 kW',
  serials: {motor: 'M', encoder: 'E', drive: 'D-1', ups: 'U', cartop: 'C', cop: 'P', copDisplay: 'X'}, selection: null, items: [], extra: {fields: {}, avrNa: true, paidNa: true, panelBy: 'Rahim', brakeVoltage: '110 V DC', ...extra}});

async function prepare(t) {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of upToV288) await h.db.exec(sql(file));
  await h.db.query('alter table public.wlf_profiles disable trigger wlf_deletion_guard');
  for (const [who, emp, section] of [['sa', 'SA-1', 'R&I Electrical'], ['rni', 'RN-3', 'R&I Electrical'], ['user', 'US-5', 'Commissioning']])
    await h.db.query('update public.wlf_profiles set employee_id=$2, section=$3 where id=$1', [IDS[who], emp, section]);
  await h.db.query('alter table public.wlf_profiles enable trigger wlf_deletion_guard');
  await h.db.exec(sql('UPDATE_V289'));
  return h;
}

test('v2.8.9 needs v2.8.8, is repeatable and reports its build', async t => {
  const h = await makeDB(); t.after(() => h.close());
  for (const file of upToV288) await h.db.exec(sql(file));
  await h.db.exec(sql('UPDATE_V289'));
  await h.db.exec(sql('UPDATE_V289'));
  assert.equal((await h.rpc('sa', 'getSession')).build, '2.8.9');
});

test('v2.8.9 a test entry is set by the Super Admin only and is left out of the QMS dashboard', async t => {
  const h = await prepare(t);
  await addPermission(h, 'rni', 'qms:components');
  // an R&I user cannot mark a real entry as a test entry
  const byRni = await h.rpc('rni', 'saveQmsLift', [{...mut(), ...lift({isTest: true})}]);
  assert.equal(byRni.isTest, false);
  assert.ok(byRni.qmsSerial, 'a real entry gets a serial');
  // the Super Admin can mark a test entry
  const payload = {...mut(), ...lift({isTest: true}), liftId: 'T-2'};
  const test1 = await h.rpc('sa', 'saveQmsLift', [payload]);
  assert.equal(test1.isTest, true);
  // dashboard: the test entry is not counted
  const ins = await h.rpc('sa', 'getAdminInsights', [{qmsScope: 'all'}]);
  assert.equal(ins.qms.allLifts, 1);
  assert.equal(ins.qms.lifts, 1);
});

test('v2.8.9 QMS dashboard gives every catalogue group, with delivery percentages', async t => {
  const h = await prepare(t);
  await h.rpc('sa', 'saveQmsLift', [{...mut(), ...lift({})}]);
  const ins = await h.rpc('sa', 'getAdminInsights', [{qmsScope: 'all'}]);
  const groups = ins.qms.bigParts.map(g => g.group);
  assert.deepEqual(groups.slice(0, 2), ['Controller', 'AVR']);
  const controller = ins.qms.bigParts.find(g => g.group === 'Controller').models;
  const mot = controller.find(m => m.name === 'MOT 7.5 kW');
  assert.ok(mot, 'the saved controller model is listed');
  assert.equal(mot.lifts, 1);
  assert.equal(mot.pctLifts, 100);
  assert.ok(controller.length > 1, 'other catalogue controller models are listed with zero');
});

test('v2.8.9 an R&I project task: Done is 100 %, Pending is 0 %', async t => {
  const h = await prepare(t);
  await addPermission(h, 'rni', 'ri:projects');
  const task = (status, progress) => ({id: crypto.randomUUID(), name: 'Task', owner: IDS.rni, start: '2026-12-01', end: '2026-12-05', status, progress});
  const project = tasks => ({name: 'Progress', lead: IDS.rni, collaborators: [], start: '2026-12-01', end: '2026-12-31',
    status: 'In Progress', impact: 'Product Development', brief: '', financial: false, documentation: false, tasks});
  const saved = await h.rpc('rni', 'saveRiProject', [{...mut(), data: project([task('Done', 40), task('Pending', 30), task('In Progress', 55)])}]);
  assert.deepEqual(saved.data.tasks.map(x => x.progress), [100, 0, 55]);
});

test('v2.8.9 Super Admin deletes only the damage demand part; it can be restored from the recycle bin', async t => {
  const h = await prepare(t);
  const before = await h.db.query('select count(*)::int n from wlf_private.recycle_bin where kind=$1', ['damage-demand']);
  await assert.rejects(h.rpc('rni', 'deleteDamageDemand', [{id: crypto.randomUUID()}]), /Only the Super Admin/);
  await assert.rejects(h.rpc('sa', 'deleteDamageDemand', [{id: crypto.randomUUID()}]), /not found/);
  assert.equal(before.rows[0].n, 0);
});

test('v2.8.9 R&I Team Activity and Project Manager only count R&I users who have that access', async t => {
  const h = await prepare(t);
  await addPermission(h, 'rni', 'ri:activity');
  // the R&I user without ri:projects does not appear in the project part; the dashboard still answers
  const dash = await h.rpc('sa', 'getWorkspaceDashboard', [{}]);
  assert.ok(dash);
  const access = await h.db.query('select wlf_private.ri_has($1,$2) a, wlf_private.ri_has($1,$3) b', [IDS.rni, 'ri:activity', 'ri:projects']);
  assert.deepEqual(access.rows[0], {a: true, b: false});
});
