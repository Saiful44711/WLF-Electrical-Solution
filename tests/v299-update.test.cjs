const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const upTo = eval(readFileSync('tests/v297-update.test.cjs', 'utf8').match(/const upTo = (\[[^\]]*\]);/)[1].replace('...chain',
  '...' + JSON.stringify(eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]))));
const sql = f => readFileSync('supabase/' + f + '.sql', 'utf8');
const op = () => crypto.randomUUID();
const give = (h, who, ...keys) => h.db.query('update public.wlf_profiles set permissions=array_cat(permissions,$2) where id=$1', [IDS[who], keys]);

async function prepare(t) {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of [...upTo, 'UPDATE_V297', 'UPDATE_V298']) await h.db.exec(sql(file));
  await h.db.query('alter table public.wlf_profiles disable trigger wlf_deletion_guard');
  for (const [who, emp, section] of [['sa', 'SA-1', 'R&I Electrical'], ['rni', 'RN-3', 'R&I Electrical'], ['user', 'US-5', 'Commissioning'], ['other', 'SL-6', 'After Sales']])
    await h.db.query('update public.wlf_profiles set employee_id=$2, section=$3 where id=$1', [IDS[who], emp, section]);
  await h.db.query('alter table public.wlf_profiles enable trigger wlf_deletion_guard');
  const ready = (await h.db.exec(sql('UPDATE_V299'))).at(-1).rows[0];
  return {h, ready};
}

async function request(h, category, problemSub, lift = '141443') {
  const form = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).forms.commissioning;
  const values = Object.fromEntries(form.fields.filter(f => (!f.autoFill || f.autoFill === 'none') && !f.dependsOn && f.type !== 'checkbox').map(f => [f.id,
    f.type === 'multi' ? f.options.slice(0, 1) : f.type === 'date' ? '2026-12-09' : f.type === 'number' ? lift : f.options?.[0] || 'Fixture']));
  for (const f of form.fields.filter(f => f.dependsOn && f.optionMap)) {
    const list = (Object.entries(f.optionMap).find(([k]) => k.split('||')[0] === values[f.dependsOn]) || [, []])[1];
    values[f.id] = list[0] || 'Fixture';
  }
  const om = form.fields.find(f => f.id === 'problem_sub').optionMap;
  if (!problemSub) problemSub = (om[category + '||' + values.controller] || om[category] || ['Others'])[0];
  Object.assign(values, {project: 'Auto Tower', lift, problem: 'Stops with an error', problem_category: category, problem_sub: problemSub});
  return (await h.rpc('user', 'createSupportRequest', [{category: 'commissioning', formRevision: form.revision, values, mutationId: op()}])).ticket;
}
const chat = (h, id, who = 'user') => h.rpc(who, 'getSupportChat', [{id}]);
const answer = (h, id, step, a, who = 'user') => h.rpc(who, 'autoCheckAnswer', [{id, step, answer: a}]);

test('v2.9.9 needs v2.9.8, is repeatable and reports its build', async t => {
  const {h, ready} = await prepare(t);
  assert.equal(ready.v299_ready, true);
  assert.equal(ready.auto_check_ready, true);
  assert.ok(Number(ready.errors_with_steps) > 200);
  await h.db.exec(sql('UPDATE_V299'));
  assert.equal((await h.rpc('sa', 'getSession', [])).build, '2.9.9');
  const h2 = await makeDB();
  t.after(() => h2.close());
  await assert.rejects(h2.db.exec(sql('UPDATE_V299')), /apply UPDATE_V298.sql first/);
});

test('v2.9.9 the Bangla freshness hash matches the browser (FNV-1a over JSON.stringify)', async t => {
  const {h} = await prepare(t);
  const core = new Function('module', readFileSync('shared/troubleshooting-core.js', 'utf8') + ';return typeof TroubleCore!=="undefined"?TroubleCore:module.exports;')({exports: {}});
  const fp = core.fp || (globalThis.TroubleCore && globalThis.TroubleCore.fp);
  for (const v of ['Encoder signal circuit normal কি না দেখুন।', ['a "q"', 'b\\c', 'ধাপ'], ['desc', ['x', 'y']], '']) {
    const mine = (await h.db.query('select wlf_private.tb_fp(wlf_private.tb_json($1::jsonb)) v', [JSON.stringify(v)])).rows[0].v;
    assert.equal(mine, fp(v), JSON.stringify(v));
  }
});

test('v2.9.9 auto check: NICE3000+ subcode steps one by one, then R&I is told; request is not closed', async t => {
  const {h} = await prepare(t);
  for (const who of ['rni', 'sa']) await h.db.query("insert into wlf_private.push_subscriptions(endpoint,profile,p256dh,auth,device) values($1,$2,$3,$4,'Phone')",
    ['https://push.example.test/' + who, IDS[who], 'A'.repeat(87), 'B'.repeat(22)]);
  const tk = await request(h, 'NICE3000+ drive error', 'Err20 · Sub 14');
  assert.equal(tk.autoCheck.state, 'run');
  assert.equal(tk.autoCheck.total, 2);
  assert.equal(tk.autoCheck.canAnswer, true);
  let c = await chat(h, tk.id);
  assert.equal(c.items.length, 2);
  assert.ok(c.items.every(m => m.auto && !m.mine));
  assert.match(c.items[0].text, /^Err20 · Sub 14: Normal running-এর সময় Z signal/);
  assert.match(c.items[1].text, /^ধাপ 1\/2: Encoder signal circuit normal কি না দেখুন।$/);
  assert.equal(c.autoCheck.canAnswer, true);

  // only the requester answers; R&I sees the state but cannot answer
  await assert.rejects(answer(h, tk.id, 0, 'next', 'rni'), /Only the requester/);
  assert.equal((await chat(h, tk.id, 'rni')).autoCheck.canAnswer, false);

  await answer(h, tk.id, 0, 'next');
  await assert.rejects(answer(h, tk.id, 0, 'next'), /CONFLICT/, 'a double press does not skip a step');
  c = await chat(h, tk.id);
  assert.equal(c.items.at(-2).text, 'OK, next step');
  assert.equal(c.items.at(-2).mine, true);
  assert.match(c.items.at(-1).text, /^ধাপ 2\/2: PG card normal/);
  const before = (await h.db.query('select count(*)::int n from wlf_private.push_outbox')).rows[0].n;
  const last = await answer(h, tk.id, 1, 'next');
  assert.equal(last.autoCheck.state, 'done');
  c = await chat(h, tk.id);
  assert.match(c.items.at(-1).text, /সব ধাপ চেক করা হয়েছে/);
  const sent = (await h.db.query('select title from wlf_private.push_outbox order by id offset $1', [before])).rows;
  assert.ok(sent.some(r => r.title === 'Auto check finished, not fixed'), 'R&I is notified');
  await assert.rejects(answer(h, tk.id, 2, 'next'), /has ended/);
  const ws = await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}]);
  const card = (ws.requests || ws.tickets).find(x => x.id === tk.id);
  assert.equal(card.status, 'Pending', 'never closed by itself');
  assert.equal(card.autoCheck.state, 'done');
});

test('v2.9.9 auto check: "This fixed it" gives R&I the step text; MOT without subcode; MOTCUBE; others get nothing', async t => {
  const {h} = await prepare(t);
  const mot = await request(h, 'MOT drive Error', 'Er17');
  assert.equal(mot.autoCheck.total, 4);
  await answer(h, mot.id, 0, 'next');
  const fixed = await answer(h, mot.id, 1, 'fixed');
  assert.equal(fixed.autoCheck.state, 'fixed');
  assert.equal(fixed.autoCheck.fixedStep, 1);
  const rv = await chat(h, mot.id, 'rni');
  assert.match(rv.autoCheck.fixedText, /encoder-এর mounting/);
  assert.match(rv.items.at(-1).text, /ধাপ 2-এ সমাধান হয়েছে/);

  const cube = await request(h, 'MOTCUBE drive error', 'H17');
  assert.equal(cube.autoCheck.total, 1);
  assert.match((await chat(h, cube.id)).items.at(-1).text, /^ধাপ 1\/1: "5\.24: PTC/);

  const other = await request(h, 'Encoder problem', '');
  assert.equal(other.autoCheck, undefined);
  assert.equal((await chat(h, other.id)).items.length, 0);

  // R&I writing in the chat takes over
  const n = await request(h, 'NICE3000+ drive error', 'Err20 · Sub 1');
  await h.rpc('rni', 'sendSupportChat', [{id: n.id, text: 'Send me the drive parameter photo'}]);
  assert.equal((await chat(h, n.id)).autoCheck.state, 'stopped');
  await assert.rejects(answer(h, n.id, 0, 'next'), /has ended/);
  // the requester's own message does not stop it
  const m = await request(h, 'NICE3000+ drive error', 'Err20 · Sub 1');
  await h.rpc('user', 'sendSupportChat', [{id: m.id, text: 'Checking now'}]);
  assert.equal((await chat(h, m.id)).autoCheck.state, 'run');
  // a closed request cannot be answered
  const r1 = (await h.rpc('rni', 'transitionSupportRequest', [{id: m.id, revision: m.revision, action: 'receive', mutationId: op()}])).ticket;
  await h.rpc('rni', 'transitionSupportRequest', [{id: r1.id, revision: r1.revision, action: 'solve', comment: 'x', solution: 'Fixed', review: {hardwareIssue: false, durationMinutes: '5'}, mutationId: op()}]);
  await assert.rejects(answer(h, m.id, 0, 'next'), /already closed/);
});

test('v2.9.9 auto check uses English when the Bangla text is older than the English one', async t => {
  const {h} = await prepare(t);
  await h.db.query(`update public.wlf_troubleshooting set content=jsonb_set(content,'{solution}','["Check the new English step."]')
     where controller='MOT' and content->>'code'='Er17'`);
  const tk = await request(h, 'MOT drive Error', 'Er17');
  assert.equal(tk.autoCheck.total, 1);
  assert.match((await chat(h, tk.id)).items.at(-1).text, /^ধাপ 1\/1: Check the new English step\.$/);
});

test('v2.9.9 QMS serial clash warning and Damage Demand items from the lift', async t => {
  const {h} = await prepare(t);
  await give(h, 'rni', 'qms:components', 'qms:view', 'qms:serials', 'qms:edit', 'damage:demand');
  const lift = (liftId, serials, extra = {}) => ({id: crypto.randomUUID(), revision: 0, liftId, brakeVoltage: '110 V DC', project: 'Clash Tower', address: 'Dhaka',
    deliveryDate: '2026-12-01', motorType: 'Gearless', liftType: 'Passenger', system: 'MOT', controllerModel: 'MOT 11 kW',
    serials, selection: {inputs: {brand: 'Torin', model: 'WTM-630', capacity: 630, speed: 1}, categories: [{title: 'Motor', items: []}]}, items: [],
    extra: {fields: {}, avrNa: true, paidNa: true, panelBy: 'Rahim', brakeVoltage: '110 V DC'}, ...extra});
  const s1 = {motor: 'MTR-1001', encoder: 'ENC-2002', drive: 'DRV-3003', ups: 'UPS-4004', cartop: 'CT-5005', cop: 'COP-6006', copDisplay: 'CD-7007'};
  const first = await h.rpc('rni', 'saveQmsLift', [lift('141443', s1)]);
  // same drive serial in another lift: warning with where it is
  const p2 = lift('141444', {...s1, motor: 'MTR-9', encoder: 'ENC-9', ups: 'UPS-9', cartop: 'CT-9', cop: 'COP-9', copDisplay: 'CD-9', drive: ' drv-3003 '});
  await assert.rejects(h.rpc('rni', 'saveQmsLift', [p2]), err => {
    const m = /SERIAL_DUPLICATE:(\[.*\])/.exec(err.message);
    assert.ok(m, err.message);
    const hits = JSON.parse(m[1]);
    assert.equal(hits.length, 1);
    assert.deepEqual([hits[0].label, hits[0].liftId, hits[0].project], ['Drive', '141443', 'Clash Tower']);
    return true;
  });
  // "Save anyway"
  const saved = await h.rpc('rni', 'saveQmsLift', [{...p2, allowDuplicateSerial: true}]);
  assert.equal(saved.liftId, '141444');
  // a box with several serials (Battery) is compared one serial at a time; a Lift ID that already exists keeps its own message
  await h.rpc('rni', 'saveQmsLift', [lift('141446', {motor: 'MB-1', encoder: 'EB-1', drive: 'DB-1', ups: 'UB-1', cartop: 'CB-1', cop: 'PB-1', copDisplay: 'XB-1', battery: 'BAT-A1, BAT-A2'})]);
  await assert.rejects(h.rpc('rni', 'saveQmsLift', [lift('141447', {motor: 'MB-2', encoder: 'EB-2', drive: 'DB-2', ups: 'UB-2', cartop: 'CB-2', cop: 'PB-2', copDisplay: 'XB-2', battery: 'BAT-A9\nBAT-A2'})]),
    /SERIAL_DUPLICATE:.*BAT-A2/);
  await assert.rejects(h.rpc('rni', 'saveQmsLift', [lift(' 141446 ', {motor: 'MB-1', encoder: 'EB-1', drive: 'DB-1', ups: 'UB-1', cartop: 'CB-1', cop: 'PB-1', copDisplay: 'XB-1'})]), /already exists/);
  // editing a lift whose own serials did not change gives no warning; short or N/A values are ignored
  const rec = await h.rpc('rni', 'getQmsLift', [{id: first.id}]);
  await h.rpc('rni', 'saveQmsLift', [lift('141443', s1, {id: first.id, revision: rec.revision, specialNote: 'edit'})]);
  await h.rpc('rni', 'saveQmsLift', [lift('141445', {motor: 'N/A', encoder: 'NA', drive: '12', ups: 'UPS-x1', cartop: 'CT-x1', cop: 'COP-x1', copDisplay: 'CD-x1'})]);

  // Damage Demand: the items fitted in the lift of the request
  const form = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).forms.commissioning;
  const tk = await request(h, 'Encoder problem', '', '141443');
  const got = await h.rpc('rni', 'getLiftFittedItems', [{id: tk.id}]);
  assert.equal(got.found, true);
  assert.equal(got.liftId, '141443');
  const motor = got.items.find(i => i.section === 'Motor');
  assert.equal(motor.itemName, 'Torin WTM-630');
  assert.equal(motor.serial, 'MTR-1001');
  assert.ok(got.items.some(i => i.itemName === 'Encoder' && i.serial === 'ENC-2002'));
  await assert.rejects(h.rpc('other', 'getLiftFittedItems', [{id: tk.id}]), /Request not found|access required/);
  const none = await request(h, 'Encoder problem', '', '999999');
  assert.equal((await h.rpc('rni', 'getLiftFittedItems', [{id: none.id}])).found, false);
  assert.ok(form);

  // the serial goes with the demand item
  const r = (await h.rpc('rni', 'transitionSupportRequest', [{id: tk.id, revision: tk.revision, action: 'receive', mutationId: op()}])).ticket;
  await h.rpc('rni', 'createDamageDemand', [{id: r.id, revision: r.revision, operation: op(), quantity: '1', durationMinutes: '5', solutionStatement: 'Replace the encoder.',
    manual: 'true', supplierName: 'Heidenhain', itemName: 'Encoder', itemCode: '', itemSpec: '', serial: 'ENC-2002',
    extraItems: [{manual: 'true', supplierName: 'Torin', itemName: 'Motor', itemCode: '', itemSpec: '', quantity: '1', serial: 'MTR-1001'}]}]);
  const d = await h.rpc('sa', 'getDamageDemand', [{id: r.id}]);
  assert.deepEqual(d.items.map(i => i.serial), ['ENC-2002', 'MTR-1001']);
});

test('v2.9.9 access list and front end', async () => {
  const core = readFileSync('shared/access-core.js', 'utf8');
  for (const a of ['autoCheckAnswer', 'getLiftFittedItems']) assert.ok(core.includes("'" + a + "'"), a);
  const {transformSync} = require('esbuild');
  for (const f of ['web/hardware.js', 'web/support-extras.js', 'web/damage-demand.js']) transformSync(readFileSync(f, 'utf8'));
  assert.match(readFileSync('web/support-extras.js', 'utf8'), /OK, next step/);
  assert.match(readFileSync('web/hardware.js', 'utf8'), /SERIAL_DUPLICATE/);
  assert.match(readFileSync('web/hardware.js', 'utf8'), /getLiftFittedItems/);
  assert.match(readFileSync('supabase/functions/wlf-maintenance/index.ts', 'utf8'), /EDGE_VERSION='(2\.9\.9|3\.[0-3]\.[01])'/);
});
