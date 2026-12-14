const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const upTo = eval(readFileSync('tests/v297-update.test.cjs', 'utf8').match(/const upTo = (\[[^\]]*\]);/)[1].replace('...chain',
  '...' + JSON.stringify(eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]))));
const sql = f => readFileSync('supabase/' + f + '.sql', 'utf8');

async function prepare(t) {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of [...upTo, 'UPDATE_V297', 'UPDATE_V298', 'UPDATE_V299', 'UPDATE_V300']) await h.db.exec(sql(file));
  const ready = (await h.db.exec(sql('UPDATE_V310'))).at(-1).rows[0];
  return {h, ready};
}
const tick = (h, who, keys) => h.db.query('update public.wlf_profiles set permissions=permissions||$2::text[] where id=$1', [IDS[who], keys]);
const lift = (liftId, extra = {}) => ({id: crypto.randomUUID(), revision: 0, liftId, brakeVoltage: '110 V DC', project: 'Std Tower', address: 'Dhaka',
  deliveryDate: '2026-12-01', motorType: 'Gearless', liftType: 'Passenger', system: 'MOT', controllerModel: 'MOT 11 kW',
  serials: {motor: 'M', encoder: 'E', drive: 'D-1', ups: 'U', cartop: 'C', cop: 'P', copDisplay: 'X'}, selection: null, items: [],
  extra: {fields: {}, avrNa: true, paidNa: true, panelBy: 'Rahim', brakeVoltage: '110 V DC'}, allowDuplicateSerial: true, ...extra});

test('v3.1.0 needs v3.0.0, is repeatable, seeds the Walton Standard and reports its build', async t => {
  const {h, ready} = await prepare(t);
  assert.deepEqual(ready, {v310_ready: true, solar_standard: 'Walton Standard V1.0', qms_serial_status_ready: true});
  await h.db.exec(sql('UPDATE_V310'));
  assert.equal((await h.rpc('sa', 'getSession', [])).build, '3.1.0');
  const h2 = await makeDB();
  t.after(() => h2.close());
  await assert.rejects(h2.db.exec(sql('UPDATE_V310')), /apply UPDATE_V300.sql first/);
});

test('v3.1.0 Walton Standard values: read with the solar tick, changed only by the Super Admin, checked and logged', async t => {
  const {h} = await prepare(t);
  await h.db.query("update public.wlf_profiles set permissions=array_remove(permissions,'calc:solar') where id=$1", [IDS.user]);
  await assert.rejects(h.rpc('user', 'getSolarStandard', []), /Solar calculation access required/);
  await tick(h, 'user', ['calc:solar']);
  const r = await h.rpc('user', 'getSolarStandard', []);
  assert.equal(r.canEdit, false);
  assert.equal(r.standard.inv2A, 22.8);
  assert.equal(r.standard.panelW, 615);
  await assert.rejects(h.rpc('user', 'saveSolarStandard', [{standard: r.standard}]), /Only the Super Admin/);
  await assert.rejects(h.rpc('sa', 'saveSolarStandard', [{standard: {...r.standard, efficiency: 1.5}}]), /efficiency must be between/);
  await assert.rejects(h.rpc('sa', 'saveSolarStandard', [{standard: {...r.standard, inv2Max: 2.5}}]), /inv2Max must be a whole number/);
  await assert.rejects(h.rpc('sa', 'saveSolarStandard', [{standard: {...r.standard, panelW: ''}}]), /Enter a number for panelW/);
  const saved = await h.rpc('sa', 'saveSolarStandard', [{standard: {...r.standard, efficiency: '0.8', name: 'Walton Standard V1.1', extra: 'x'}}]);
  assert.equal(saved.standard.efficiency, 0.8);
  assert.equal(saved.standard.name, 'Walton Standard V1.1');
  assert.equal(saved.standard.extra, undefined, 'only known values are kept');
  assert.equal((await h.rpc('user', 'getSolarStandard', [])).standard.efficiency, 0.8);
  const log = (await h.db.query("select count(*)::int n from wlf_private.admin_log where action='saveSolarStandard'")).rows[0].n;
  assert.equal(log, 1);
  await h.db.exec(sql('UPDATE_V310'));
  assert.equal((await h.rpc('user', 'getSolarStandard', [])).standard.efficiency, 0.8, 'a re-run keeps the saved values');
});

test('v3.1.0 QMS: a user who may not see serial numbers learns which fields are saved, never the numbers', async t => {
  const {h} = await prepare(t);
  await tick(h, 'rni', ['qms:components', 'qms:view', 'qms:serials']);
  await tick(h, 'rni2', ['qms:components', 'qms:view']);
  const d = await h.rpc('rni2', 'saveQmsDraft', [{liftId: 'S-1', project: 'Std Tower', data: {liftId: 'S-1', serials: {encoder: '0456635', drive: '1566987', ups: '  '}}}]);
  assert.deepEqual(d.serialsSet, ['drive', 'encoder'], 'the save answer names the saved fields');
  const opened = await h.rpc('rni2', 'getQmsDraft', [{id: d.id}]);
  assert.deepEqual(opened.serials, {});
  assert.deepEqual(opened.serialsSet, ['drive', 'encoder']);
  assert.ok(!JSON.stringify(opened).includes('0456635'), 'no number is sent');
  const again = await h.rpc('rni2', 'saveQmsDraft', [{id: d.id, revision: opened.revision, liftId: 'S-1', project: 'Std Tower', data: {...opened.data, serials: {cartop: '49'}}}]);
  assert.deepEqual(again.serialsSet, ['cartop', 'drive', 'encoder'], 'the earlier hidden numbers are kept');
  const full = await h.rpc('rni', 'getQmsDraft', [{id: d.id}]);
  assert.deepEqual(full.serials, {encoder: '0456635', drive: '1566987', cartop: '49'});
  assert.equal(full.serialsSet, undefined, 'users who see the numbers get them as before');

  const saved = await h.rpc('rni', 'saveQmsLift', [lift('S-2', {serials: {motor: 'M-9', encoder: 'E-9', drive: 'D-9', ups: 'U', cartop: 'C', cop: 'P', copDisplay: 'X'}})]);
  const view = await h.rpc('rni2', 'getQmsLift', [{id: saved.id}]);
  assert.equal(view.serialsHidden, true);
  assert.deepEqual(view.serialsSet, ['cartop', 'cop', 'copDisplay', 'drive', 'encoder', 'motor', 'ups']);
  assert.ok(!JSON.stringify(view).includes('M-9'));
  assert.equal((await h.rpc('rni', 'getQmsLift', [{id: saved.id}])).serialsSet, undefined);
});

test('v3.1.0 Walton Standard rule matches the standard workbook', () => {
  const S = require('../web/solar-standard.js');
  // [rated A, surge A, inverter, count, total kW, total A, surge kW, per inverter kW, batteries per, batteries, kWh, PV kW, panels, array kW] from the workbook
  const rows = [
    [10, 13, '12 kW', 1, 12, 18.2, 8.57, 8.57, 2, 2, 10.24, 3.41, 6, 3.69],
    [13, 16.9, '12 kW', 1, 12, 18.2, 11.14, 11.14, 3, 3, 15.36, 5.12, 9, 5.54],
    [16, 20.8, '15 kW', 1, 15, 22.8, 13.68, 13.68, 4, 4, 20.48, 6.83, 12, 7.38],
    [19.5, 25.4, '15 kW', 2, 30, 45.6, 16.71, 8.36, 3, 6, 30.72, 10.24, 17, 10.46],
    [34, 44.2, '15 kW', 2, 30, 45.6, 29.08, 14.54, 4, 8, 40.96, 13.65, 23, 14.15],
    [36, 46.8, '15 kW', 3, 45, 68.4, 30.79, 10.26, 3, 9, 46.08, 15.36, 25, 15.38],
    [88, 114.4, '15 kW', 6, 90, 136.8, 75.26, 12.54, 4, 24, 122.88, 40.96, 67, 41.21]];
  for (const [a, ...exp] of rows) {
    const r = S.compute(a);
    const got = [r.surgeA, r.inverterModel, r.inverters, r.totalKW, r.totalA, r.surgeKW, r.perInverterKW, r.batteriesPer, r.batteries, r.batteryKWh, r.pvKW, r.panels, r.arrayKW];
    got.forEach((g, i) => typeof exp[i] === 'number' ? assert.ok(Math.abs(g - exp[i]) < 0.011, a + ' A column ' + i + ': ' + g + ' vs ' + exp[i]) : assert.equal(g, exp[i]));
  }
  assert.equal(S.compute(110).exceeds, true, 'more than 6 inverters is outside the standard');
  assert.equal(S.compute(16, {...S.DEFAULTS, efficiency: 0.8}).panels, 14, 'a changed standard value is used');
  assert.throws(() => S.compute(''), /no rated current/);
});

test('v3.1.0 front end', () => {
  const core = readFileSync('shared/access-core.js', 'utf8');
  assert.ok(core.includes("'getSolarStandard'") && core.includes("'saveSolarStandard'"));
  const {transformSync} = require('esbuild');
  transformSync(readFileSync('web/solar-standard.js', 'utf8'));
  assert.match(readFileSync('web/index.html', 'utf8'), /solar-standard\.js/);
  assert.match(readFileSync('scripts/build-pwa.mjs', 'utf8'), /'solar-standard\.js'/);
  assert.match(readFileSync('web/hardware.js', 'utf8'), /Saved ✓ \(hidden\)/);
  assert.match(readFileSync('supabase/functions/wlf-maintenance/index.ts', 'utf8'), /EDGE_VERSION='3\.[1-4]\.[01]'/);
});
