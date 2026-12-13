const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const upTo = eval(readFileSync('tests/v297-update.test.cjs', 'utf8').match(/const upTo = (\[[^\]]*\]);/)[1].replace('...chain',
  '...' + JSON.stringify(eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]))));
const sql = f => readFileSync('supabase/' + f + '.sql', 'utf8');
const op = () => crypto.randomUUID();

async function prepare(t, apply = true) {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of [...upTo, 'UPDATE_V297', 'UPDATE_V298', 'UPDATE_V299', 'UPDATE_V300', 'UPDATE_V310', 'UPDATE_V311']) await h.db.exec(sql(file));
  await h.db.query('alter table public.wlf_profiles disable trigger wlf_deletion_guard');
  for (const [who, emp, section] of [['sa', 'SA-1', 'R&I Electrical'], ['rni', 'RN-3', 'R&I Electrical'], ['user', 'US-5', 'Commissioning']])
    await h.db.query('update public.wlf_profiles set employee_id=$2, section=$3 where id=$1', [IDS[who], emp, section]);
  await h.db.query('alter table public.wlf_profiles enable trigger wlf_deletion_guard');
  await h.db.exec(sql('UPDATE_V320'));
  const ready = apply ? (await h.db.exec(sql('UPDATE_V330'))).at(-1).rows[0] : null;
  return {h, ready};
}
async function request(h, category, warranty) {
  const form = (await h.rpc('sa', 'getSupportWorkspace', [{category}])).forms[category];
  const values = Object.fromEntries(form.fields.filter(f => (!f.autoFill || f.autoFill === 'none') && !f.dependsOn && f.type !== 'checkbox').map(f => [f.id,
    f.type === 'multi' ? f.options.slice(0, 1) : f.type === 'date' ? '2026-12-13' : f.type === 'number' ? '141443' : f.options?.[0] || 'Fixture']));
  for (const f of form.fields.filter(f => f.dependsOn && f.optionMap)) {
    const list = (Object.entries(f.optionMap).find(([k]) => k.split('||')[0] === values[f.dependsOn]) || [, []])[1];
    values[f.id] = list[0] || 'Fixture';
  }
  if (warranty) values.warranty_status = warranty;
  return (await h.rpc('sa', 'createSupportRequest', [{category, formRevision: form.revision, values, mutationId: op()}])).ticket;
}
const step = (h, who, ticket, action, extra = {}) => h.rpc(who, 'transitionSupportRequest', [{id: ticket.id, revision: ticket.revision, action, mutationId: op(), comment: 'tested', ...extra}]);
const yes = {review: {hardwareIssue: true, durationMinutes: '20'}};
const lift = (liftId, extra = {}) => ({id: crypto.randomUUID(), revision: 0, liftId, brakeVoltage: '110 V DC', project: 'Rear Tower', address: 'Dhaka',
  deliveryDate: '2026-12-01', motorType: 'Gearless', liftType: 'Passenger', system: 'MOT', controllerModel: 'MOT 11 kW',
  serials: {motor: 'M', encoder: 'E', drive: 'D-1', ups: 'U', cartop: 'C', cop: 'P', copDisplay: 'X'}, selection: null, items: [],
  extra: {fields: {}, avrNa: true, paidNa: true, panelBy: 'Rahim', brakeVoltage: '110 V DC'}, allowDuplicateSerial: true, ...extra});

test('v3.3.0 needs v3.2.0, is repeatable and reports its build', async t => {
  const {h} = await prepare(t, false);
  await h.db.query("alter function wlf_private.rpc_before_v320(text,jsonb) rename to rpc_hidden");
  await assert.rejects(() => h.db.exec(sql('UPDATE_V330')), /apply UPDATE_V310\.sql, UPDATE_V311\.sql and UPDATE_V320\.sql first/);
  await h.db.exec('rollback');
  await h.db.query("alter function wlf_private.rpc_hidden(text,jsonb) rename to rpc_before_v320");
  assert.deepEqual((await h.db.exec(sql('UPDATE_V330'))).at(-1).rows[0], {v330_ready: true, qms_rear_ready: true});
  await h.db.exec(sql('UPDATE_V330'));
  assert.equal((await h.rpc('sa', 'getSession', [])).build, '3.3.0');
  assert.equal((await h.db.query("select public.wlf_report_admin('status',$1,'{}') s", [IDS.sa])).rows[0].s.build, '3.3.0');
});

test('v3.3.0 Non-warranty: Hardware Issue Yes can be saved without a Damage Demand; Warranty still needs it', async t => {
  const {h} = await prepare(t);
  const rni = 'rni';
  await h.db.query('update public.wlf_profiles set permissions=permissions||$2::text[] where id=$1', [IDS.rni, ['support:maintenance:request', 'support:commissioning:request']]);
  let nw = await request(h, 'maintenance', 'Non-warranty');
  nw = (await step(h, rni, nw, 'receive')).ticket;
  const solved = (await step(h, rni, nw, 'solve', yes)).ticket;
  assert.equal(solved.status, 'Solved');
  assert.equal(solved.hardwareIssue, true);
  assert.equal(solved.damageDemand ?? null, null);

  let w = await request(h, 'maintenance', 'Warranty');
  w = (await step(h, rni, w, 'receive')).ticket;
  await assert.rejects(step(h, rni, w, 'solve', yes), /Submit the Damage Demand/);
  assert.equal((await step(h, rni, w, 'solve', {review: {hardwareIssue: false, durationMinutes: '20'}})).ticket.status, 'Solved');

  let c = await request(h, 'commissioning');
  c = (await step(h, rni, c, 'receive')).ticket;
  await assert.rejects(step(h, rni, c, 'solve', yes), /Submit the Damage Demand/, 'no warranty answer = unchanged rule');
});

test('v3.3.0 QMS rear-side ticks are saved, cleaned, shown and changed; not given for unticked records', async t => {
  const {h} = await prepare(t);
  await h.db.query('update public.wlf_profiles set permissions=permissions||$2::text[] where id=$1', [IDS.rni, ['qms:components', 'qms:view', 'qms:serials', 'qms:edit']]);
  const one = await h.rpc('rni', 'saveQmsLift', [lift('R-1', {extra: {...lift('x').extra, rear: {cop: true, lop: true, transom: false, hack: true, faceplate: 'yes'}}})]);
  assert.deepEqual(one.rear, {cop: true, lop: true});
  assert.deepEqual((await h.rpc('rni', 'getQmsLift', [{id: one.id}])).rear, {cop: true, lop: true});
  const two = await h.rpc('rni', 'saveQmsLift', [lift('R-2')]);
  assert.deepEqual((await h.rpc('rni', 'getQmsLift', [{id: two.id}])).rear, {});
  const back = await h.rpc('rni', 'getQmsLift', [{id: one.id}]);
  const edited = await h.rpc('rni', 'saveQmsLift', [{...lift('R-1'), id: one.id, revision: back.revision, extra: {...lift('x').extra, rear: {transom: true}}}]);
  assert.deepEqual(edited.rear, {transom: true});
  assert.deepEqual((await h.rpc('rni', 'getQmsLift', [{id: one.id}])).rear, {transom: true});
});

test('v3.3.0 web: popup, rear ticks on record and PDF but not in the QR text, QR label size', () => {
  const dd = readFileSync('web/damage-demand.js', 'utf8'), hw = readFileSync('web/hardware.js', 'utf8');
  assert.match(dd, /Raise a Damage Demand\?/);
  assert.match(dd, /data-nw="no"/);
  assert.match(dd, /warrantyOf\(ticket\) === 'Non-warranty'/);
  for (const k of ['lop', 'cop', 'transom']) assert.match(hw, new RegExp(`name="rear-\\$\\{key\\}"|rear-${k}`));
  assert.match(hw, /Rear side also/);
  assert.match(hw, /same model as the front/);
  const qr = hw.slice(hw.indexOf('function qrFacts'), hw.indexOf('function qrPanel'));
  assert.ok(qr.length > 50 && !/rear/i.test(qr), 'QR text has no rear-side line');
  assert.match(hw, /<option value="45">45 mm<\/option>/);
  assert.match(hw, /Number\(localStorage\.getItem\('wlf-qr-mm'\)\) \|\| 45/);
  assert.match(hw, /width:' \+ mm \+ 'mm/);
});

test('v3.3.0 warrantyOf matches the server rule', () => {
  global.window = global.window || {};
  const src = readFileSync('web/damage-demand.js', 'utf8');
  const fn = new Function('return ' + src.slice(src.indexOf('function warrantyOf'), src.indexOf('/* v3.3.0: Non-warranty + Hardware')))();
  assert.equal(fn({values: {warranty_status: 'Non-warranty'}}), 'Non-warranty');
  assert.equal(fn({values: {warranty_status: 'Warranty'}}), 'Warranty');
  assert.equal(fn({values: {project_status: 'Expired (out of warranty)'}}), 'Non-warranty');
  assert.equal(fn({values: {other: 'Out of warranty'}}), 'Non-warranty');
  assert.equal(fn({values: {problem: 'Door'}}), '');
  assert.equal(fn({}), '');
});
