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
  await h.db.exec(sql('UPDATE_V294'));
  const ready = (await h.db.exec(sql('UPDATE_V295'))).at(-1).rows[0];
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


const pushes = async h => (await h.db.query('select profile, title, body, url from wlf_private.push_outbox order by id')).rows;
const subscribe = (h, who) => h.db.query("insert into wlf_private.push_subscriptions(profile,endpoint,p256dh,auth) values($1,$2,'kkkkkkkkkkkkkkkkkkkkkkkk','aaaaaaaaaa') on conflict do nothing", [IDS[who], 'https://push.example/' + who]);

test('v2.9.5 needs v2.9.4, is repeatable and adds the Lift History tick', async t => {
  const {h, ready} = await prepare(t);
  assert.deepEqual(ready, {v295_ready: true, test_mark_ready: true, lift_history_ready: true});
  await h.db.exec(sql('UPDATE_V295'));
  assert.equal((await h.rpc('sa', 'getSession')).build, '2.9.5');
  const cat = (await h.db.query("select x from jsonb_array_elements(wlf_private.catalog()) x")).rows.map(r => r.x);
  assert.equal(cat.filter(x => x.key === 'lift:history').length, 1);
  assert.match(cat.find(x => x.key === 'supplier:claim').label, /Supplier Claimed/, 'v2.9.4 label kept');
});

test('Lift History: support requests, damage with items and QMS of one lift, by access; search offers matching lifts', async t => {
  const {h} = await prepare(t);
  const made = await demand(h, [manual('Door motor', '2', '900')], 'History Tower');
  const other = await newRequest(h, 'Elsewhere');
  await h.db.query("update public.wlf_requests set values=values||'{\"lift\":\"999001\"}' where id=$1", [other.id]);
  await assert.rejects(h.rpc('rni', 'getLiftHistory', [{lift: '141443'}]), /Lift History access required/);
  await give(h, 'rni', 'lift:history');
  const hist = await h.rpc('rni', 'getLiftHistory', [{lift: ' 141443 '}]);
  assert.ok(hist.requests.length >= 1 && hist.requests.every(r => r.reference));
  assert.ok(!hist.requests.some(r => r.id === other.id), 'only this lift');
  assert.equal(hist.damage.length, 1);
  assert.equal(hist.damage[0].items.length, 2);
  assert.equal(hist.can.damage, true);
  assert.equal(hist.summary.damage, 1); assert.equal(hist.summary.pieces, 3);
  // a user with the tick but without damage access sees no damage
  await give(h, 'user', 'lift:history');
  const mine = await h.rpc('user', 'getLiftHistory', [{lift: '141443'}]);
  assert.equal(mine.damage, null); assert.equal(mine.can.damage, false);
  // a project name gives the matching lifts
  const s = await h.rpc('rni', 'getLiftHistory', [{query: 'elsewhere'}]);
  assert.deepEqual(s.candidates.map(c => c.lift), ['999001']);
  await assert.rejects(h.rpc('rni', 'getLiftHistory', [{}]), /Enter a Lift ID/);
});

test('Repeat problems: lifts with several requests in the period; test requests are left out', async t => {
  const {h} = await prepare(t);
  for (const p of ['R1', 'R2', 'R3']) await newRequest(h, p);
  const lone = await newRequest(h, 'Lone');
  await h.db.query("update public.wlf_requests set values=values||'{\"lift\":\"777\"}' where id=$1", [lone.id]);
  await give(h, 'rni', 'lift:history');
  let rep = await h.rpc('rni', 'getRepeatLifts', [{days: 30}]);
  assert.equal(rep.rows.length, 1);
  assert.equal(rep.rows[0].lift, '141443'); assert.equal(rep.rows[0].requests, 3);
  const ids = (await h.db.query("select id from public.wlf_requests where values->>'lift'='141443' order by created_at")).rows.map(r => r.id);
  await h.rpc('sa', 'setRequestTest', [{id: ids[0], test: true}]);
  await h.rpc('sa', 'setRequestTest', [{id: ids[1], test: true}]);
  rep = await h.rpc('rni', 'getRepeatLifts', [{days: 30}]);
  assert.equal(rep.rows.length, 0, 'only one real request left');
  rep = await h.rpc('rni', 'getRepeatLifts', [{days: 90, min: 3}]);
  assert.equal(rep.days, 90); assert.equal(rep.min, 3);
});

test('Test mark: Super Admin only, labelled in the list, left out of reports and damage totals, logged', async t => {
  const {h} = await prepare(t);
  const real = await demand(h, [], 'Real');
  const fake = await demand(h, [manual('Door motor', '5')], 'Fake');
  await assert.rejects(h.rpc('rni', 'setRequestTest', [{id: fake.id, test: true}]), /Super Admin only/);
  const res = await h.rpc('sa', 'setRequestTest', [{id: fake.id, test: true}]);
  assert.equal(res.test, true);
  const ws = await h.rpc('rni', 'getSupportWorkspace', [{category: 'commissioning', order: 'open'}]);
  assert.equal(ws.tickets.find(x => x.id === fake.id).isTest, true, 'still in the list, labelled');
  assert.equal(ws.tickets.find(x => x.id === real.id).isTest, false);
  const report = await h.rpc('sa', 'getSupportReport', [{category: 'commissioning'}]);
  assert.ok(!report.tickets.some(x => x.id === fake.id), 'left out of the report');
  const one = await h.rpc('rni', 'getSupportRequest', [fake.id]);
  assert.equal(one.isTest, true);
  // damage: list keeps it, dashboard and report leave it out
  const list = await h.rpc('sa', 'getDamageDemands', [{}]);
  assert.equal(list.rows.length, 2);
  assert.equal(list.rows.find(r => r.id === fake.id).test, true);
  const dash = await h.rpc('sa', 'getDamageDashboard', [{}]);
  assert.equal(dash.total, 1);
  assert.equal(dash.units, 1, 'only the real demand counts');
  // Damage Repair: the list shows the test item, the totals and Excel leave it out
  for (const x of [real, fake]) await h.rpc('rni', 'receiveDamageDemand', [{id: x.id}]);
  const ids = [...(await detail(h, real.id)).items, ...(await detail(h, fake.id)).items].map(i => i.id);
  await h.rpc('sa', 'damageItemStep', [{action: 'send', ids}]);
  await h.rpc('sa', 'damageItemStep', [{action: 'factory', ids}]);
  const flow = await h.rpc('sa', 'getDamageFlow', [{view: 'repair'}]);
  assert.equal(flow.total, 3, 'all items listed');
  assert.ok(flow.rows.some(r => r.test === true));
  assert.equal(flow.stats.received, 1, 'totals without the test demand');
  const xl = await h.rpc('sa', 'getDamageFlowReport', [{view: 'repair'}]);
  assert.equal(xl.total, 1);
  // monthly report
  const mon = (await h.db.query("select date_trunc('month', now() at time zone 'Asia/Dhaka')::date m")).rows[0].m;
  const r = (await h.db.query('select wlf_private.report_data($1,$2) r', ['damage', mon])).rows[0].r;
  assert.equal(r.records.length, 1);
  const sr = (await h.db.query('select wlf_private.report_data($1,$2) r', ['support', mon])).rows[0].r;
  assert.ok(sr.records.every(x => x.reference !== (one.reference)));
  const log = await h.rpc('sa', 'getAdminLog', [{days: 7}]);
  assert.ok(log.rows.some(x => x.action === 'setRequestTest'));
  await h.rpc('sa', 'setRequestTest', [{id: fake.id, test: false}]);
  assert.equal((await h.rpc('sa', 'getDamageDashboard', [{}])).total, 2, 'unmarked counts again');
});

test('damage push notifications go to the right people and never stop the step', async t => {
  const {h} = await prepare(t);
  const made = await demand(h, [manual('Door motor', '2')]);
  await h.rpc('rni', 'receiveDamageDemand', [{id: made.id}]);
  const ids = (await detail(h, made.id)).items.map(i => i.id);
  await give(h, 'other', 'damage:repair:view');
  await give(h, 'rni2', 'damage:wastedone');
  for (const w of ['user', 'other', 'rni2', 'sa']) await subscribe(h, w);
  await h.rpc('sa', 'damageItemStep', [{action: 'send', ids}]);
  let p = await pushes(h);
  assert.equal(p.length, 1); assert.equal(p[0].profile, IDS.user, 'the requester hears of Send to Site');
  assert.match(p[0].title, /sent to site/);
  await h.rpc('sa', 'damageItemStep', [{action: 'factory', ids}]);
  p = await pushes(h);
  assert.equal(p.length, 2); assert.equal(p[1].profile, IDS.other); assert.match(p[1].body, /2 item\(s\) waiting for repair/);
  await h.rpc('sa', 'damageItemStep', [{action: 'waste', ids: [ids[0]]}]);
  p = await pushes(h);
  assert.equal(p.length, 3); assert.equal(p[2].profile, IDS.rni2); assert.equal(p[2].url, './#damage-waste');
  // the actor is not told about his own step
  await give(h, 'sa', 'damage:repair');
  await h.rpc('sa', 'damageItemStep', [{action: 'repair', ids: [ids[1]]}]);
  assert.equal((await pushes(h)).length, 3, 'Repair Done sends nothing');
});

test('damage quality: pieces, warranty split and cost by component and supplier, tests left out', async t => {
  const {h} = await prepare(t);
  const a = await demand(h, [manual('Door motor', '2', '1000'), manual('Call card', '1')], 'Q1');
  const b = await demand(h, [manual('Door motor', '3', '1000')], 'Q2');
  await h.db.query("update wlf_private.damage_demands set form_values=form_values||'{\"project_status\":\"Warranty\"}' where request_id=$1", [a.id]);
  await assert.rejects(h.rpc('rni', 'getDamageQuality', [{}]), /Dashboard access required/);
  const q = await h.rpc('sa', 'getDamageQuality', [{}]);
  const door = q.rows.find(r => r.component === 'Door motor' && r.supplier === 'Arkel');
  assert.equal(door.pieces, 5); assert.equal(door.warranty, 2); assert.equal(door.nonWarranty, 0); assert.equal(door.notSpecified, 3);
  assert.equal(Number(door.cost), 5000); assert.equal(door.demands, 2);
  assert.equal(q.suppliers.find(s => s.supplier === 'Arkel').pieces, 6);
  assert.equal(q.totals.unpriced >= 1, true);
  assert.equal((await h.rpc('sa', 'getDamageQuality', [{warranty: 'warranty'}])).totals.pieces >= 3, true);
  await h.rpc('sa', 'setRequestTest', [{id: b.id, test: true}]);
  assert.equal((await h.rpc('sa', 'getDamageQuality', [{}])).rows.find(r => r.component === 'Door motor' && r.supplier === 'Arkel').pieces, 2);
});
