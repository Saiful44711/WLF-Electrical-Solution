const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const upToV289 = [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274', 'UPDATE_V275', 'UPDATE_V276', 'UPDATE_V277', 'UPDATE_V278', 'UPDATE_V280', 'UPDATE_V281', 'UPDATE_V282', 'UPDATE_V283', 'UPDATE_V284', 'UPDATE_V285', 'UPDATE_V286', 'UPDATE_V287', 'UPDATE_V288', 'UPDATE_V289'];
const sql = f => readFileSync('supabase/' + f + '.sql', 'utf8');
const op = () => crypto.randomUUID();
const addPermission = (h, who, key) => h.db.query('update public.wlf_profiles set permissions=array_append(permissions,$2) where id=$1', [IDS[who], key]);
const review = {hardwareIssue: false, durationMinutes: '25'};
const step = (h, who, ticket, action, extra = {}) => h.rpc(who, 'transitionSupportRequest', [{id: ticket.id, revision: ticket.revision, action, mutationId: op(), comment: 'tested', ...extra}]);

async function prepare(t) {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of upToV289) await h.db.exec(sql(file));
  await h.db.query('alter table public.wlf_profiles disable trigger wlf_deletion_guard');
  for (const [who, emp, section] of [['sa', 'SA-1', 'R&I Electrical'], ['rni', 'RN-3', 'R&I Electrical'], ['rni2', 'RN-4', 'R&I Mechanical'], ['user', 'US-5', 'Commissioning'], ['other', 'SL-6', 'Sales']])
    await h.db.query('update public.wlf_profiles set employee_id=$2, section=$3 where id=$1', [IDS[who], emp, section]);
  await h.db.query('alter table public.wlf_profiles enable trigger wlf_deletion_guard');
  await h.db.exec(sql('UPDATE_V290'));
  return h;
}

async function commissioning(h) {
  const form = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).forms.commissioning;
  const values = Object.fromEntries(form.fields.filter(f => (!f.autoFill || f.autoFill === 'none') && !f.dependsOn && f.type !== 'checkbox').map(f => [f.id,
    f.type === 'multi' ? f.options.slice(0, 1) : f.type === 'date' ? '2026-12-02' : f.type === 'number' ? '12' : f.options?.[0] || 'Fixture']));
  return h.rpc('user', 'createSupportRequest', [{category: 'commissioning', formRevision: form.revision,
    values: {...values, area: 'East', controller: 'NICE3000+', controller_model: 'NICE3000+ 11 kW', problem_category: 'MOTCUBE drive error', problem_sub: 'H6'}, mutationId: op()}]);
}

async function sales(h, values = {}) {
  const form = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'sales'}])).forms.sales;
  return h.rpc('other', 'createSupportRequest', [{category: 'sales', formRevision: form.revision,
    values: {project: 'Sales Tower', sales_wing: 'Tender Sales', sales_category: 'Layout', problem: 'Need a layout', ...values}, mutationId: op()}]);
}

async function salesPeople(h) {
  await addPermission(h, 'other', 'support:sales:request');
  await addPermission(h, 'rni', 'support:sales:request');
}

test('v2.9.0 needs v2.8.9, is repeatable, adds the Sales form once and reports its build', async t => {
  const h = await makeDB(); t.after(() => h.close());
  for (const file of upToV289.slice(0, -1)) await h.db.exec(sql(file));
  await assert.rejects(() => h.db.exec(sql('UPDATE_V290')), /apply UPDATE_V289\.sql/);
  await h.db.exec('rollback');
  await h.db.exec(sql('UPDATE_V289'));
  await h.db.exec(sql('UPDATE_V290'));
  // the Super Admin changes the Sales form; running the update again keeps the change
  await h.db.query(`update public.wlf_forms set schema=jsonb_set(schema,'{title}','"Changed"'),revision=revision+1 where category='sales'`);
  await h.db.exec(sql('UPDATE_V290'));
  assert.equal((await h.db.query(`select schema->>'title' t from public.wlf_forms where category='sales'`)).rows[0].t, 'Changed');
  assert.equal((await h.rpc('sa', 'getSession')).build, '2.9.0');
  const catalog = (await h.db.query(`select x->>'label' l from jsonb_array_elements(wlf_private.catalog()) x where x->>'key'='support:sales:request'`)).rows;
  assert.equal(catalog.length, 1, 'Super Admin can give Sales access per user');
});

test('v2.9.0 Under Observation: recorded, not busy, not unsolved, filtered, then closed as Solved or Not Solved', async t => {
  const h = await prepare(t);
  let a = await commissioning(h), b = await commissioning(h);
  a = await step(h, 'rni', a.ticket, 'receive');
  b = await step(h, 'rni', b.ticket, 'receive');
  assert.equal((await h.rpc('rni', 'getSupportActivity', [])).items.length, 2);
  // a solution statement and Duration are needed
  await assert.rejects(step(h, 'rni', a.ticket, 'observe', {comment: '', review}), /solution statement/);
  await assert.rejects(step(h, 'rni', a.ticket, 'observe', {review: {hardwareIssue: false, durationMinutes: ''}}), /Duration/);
  await assert.rejects(step(h, 'rni2', a.ticket, 'observe', {review}), /assigned R&I|Request not found|Permission/);
  a = await step(h, 'rni', a.ticket, 'observe', {comment: 'Changed the encoder; watching for a week', review});
  assert.equal(a.ticket.status, 'Under Observation');
  assert.equal(a.ticket.solution, 'Changed the encoder; watching for a week');
  assert.equal(a.ticket.durationMinutes, 25);
  assert.equal(a.ticket.history.at(-1).action, 'observe');
  // not being worked on now, not in the R&I WORKING NOW line, not unsolved
  const items = (await h.rpc('rni', 'getSupportActivity', [])).items;
  assert.deepEqual(items.map(i => i.id), [b.ticket.id]);
  const overview = (await h.rpc('rni', 'getSupportOverview', [])).sections.commissioning;
  assert.equal(overview.working, 1);
  assert.equal(overview.unsolved, 1);
  assert.equal(a.summary.open.commissioning, 1);
  // the status filter finds it
  const list = await h.rpc('rni', 'getSupportWorkspace', [{category: 'commissioning', status: 'Under Observation'}]);
  assert.deepEqual(list.tickets.map(x => x.id), [a.ticket.id]);
  // forward, keep pending and return are not possible while under observation
  await assert.rejects(step(h, 'rni', a.ticket, 'pending'), /Receive this request/);
  // Solved after observation (Hardware Issue still asked)
  await assert.rejects(step(h, 'rni', a.ticket, 'solve', {comment: 'Confirmed', review: {durationMinutes: '5'}}), /Hardware Issue/);
  const solved = await step(h, 'rni', a.ticket, 'solve', {comment: 'Confirmed permanent', review: {hardwareIssue: false, durationMinutes: '5'}});
  assert.equal(solved.ticket.status, 'Solved');
  assert.equal(solved.ticket.solution, 'Confirmed permanent');
  // Not Solved after observation
  b = await step(h, 'rni', b.ticket, 'observe', {review});
  const notSolved = await step(h, 'rni', b.ticket, 'notSolved', {comment: 'Came back', review});
  assert.equal(notSolved.ticket.status, 'Not Solved');
  // receiving again after observation
  let c = await commissioning(h);
  c = await step(h, 'rni', c.ticket, 'receive');
  c = await step(h, 'rni', c.ticket, 'observe', {review});
  const again = await step(h, 'rni', c.ticket, 'receive', {comment: ''});
  assert.equal(again.ticket.status, 'Received');
  // Hold and Cancel are for Sales only
  await assert.rejects(step(h, 'rni', again.ticket, 'hold', {review}), /Sales section only/);
  await assert.rejects(step(h, 'rni', again.ticket, 'cancel', {review}), /Sales section only/);
  // a retried request returns the same receipt
  const payload = {id: again.ticket.id, revision: again.ticket.revision, action: 'observe', mutationId: op(), comment: 'retry', review};
  const first = await h.rpc('rni', 'transitionSupportRequest', [payload]);
  const second = await h.rpc('rni', 'transitionSupportRequest', [payload]);
  assert.equal(second.duplicate, true);
  assert.equal(second.revision, first.revision);
});

test('v2.9.0 Sales section: own form, R&I receives, Hold, Cancel, Duration and statement needed, no Hardware Issue', async t => {
  const h = await prepare(t);
  // without access nobody sees or submits Sales requests
  await assert.rejects(sales(h), /Permission denied/);
  await salesPeople(h);
  let r = await sales(h, {lift: ''});
  assert.equal(r.ticket.status, 'Pending');
  assert.match(r.ticket.reference, /NO-LIFT/);
  // an R&I user without Sales access cannot process it
  await addPermission(h, 'rni2', 'support:commissioning:request');
  await assert.rejects(step(h, 'rni2', r.ticket, 'receive'), /not found|Permission/);
  r = await step(h, 'rni', r.ticket, 'receive');
  assert.equal((await h.rpc('rni', 'getSupportActivity', [])).items[0].problem, 'Layout', 'Support Category shows in the working line');
  const held = await step(h, 'rni', r.ticket, 'hold', {comment: 'Waiting for the client drawing', review: {durationMinutes: '15'}});
  assert.equal(held.ticket.status, 'Hold');
  assert.equal((await h.rpc('rni', 'getSupportActivity', [])).items.length, 0, 'Hold is not busy');
  assert.equal(held.summary.open.sales, 1, 'Hold is still unsolved');
  r = await step(h, 'rni', held.ticket, 'receive');
  assert.equal(r.ticket.status, 'Received');
  await assert.rejects(step(h, 'rni', r.ticket, 'solve', {comment: 'Done', review: {durationMinutes: ''}}), /Duration/);
  await assert.rejects(step(h, 'rni', r.ticket, 'solve', {comment: ' ', review: {durationMinutes: '20'}}), /solution statement|Describe/);
  await assert.rejects(step(h, 'rni', r.ticket, 'notSolved', {comment: 'No', review: {}}), /Duration/);
  const solved = await step(h, 'rni', r.ticket, 'solve', {comment: 'Layout sent', review: {hardwareIssue: null, durationMinutes: '20'}});
  assert.equal(solved.ticket.status, 'Solved');
  assert.equal(solved.ticket.hardwareIssue, null, 'Sales has no Hardware Issue');
  assert.equal(solved.ticket.durationMinutes, 20);
  assert.equal((await h.db.query('select hardware_issue from public.wlf_requests where id=$1', [r.ticket.id])).rows[0].hardware_issue, null);
  // Cancel from Hold
  let c = await sales(h, {sales_category: 'Others: Site survey', sales_wing: 'CSD'});
  c = await step(h, 'rni', c.ticket, 'receive');
  c = await step(h, 'rni', c.ticket, 'hold', {review: {durationMinutes: '3'}});
  await assert.rejects(step(h, 'rni', c.ticket, 'cancel', {comment: '', review: {durationMinutes: '3'}}), /reason/);
  const cancelled = await step(h, 'rni', c.ticket, 'cancel', {comment: 'Client cancelled', review: {durationMinutes: '3'}});
  assert.equal(cancelled.ticket.status, 'Cancelled');
  assert.equal(cancelled.summary.open.sales, 0, 'Cancelled is closed');
  await assert.rejects(step(h, 'rni', cancelled.ticket, 'receive'), /already assigned/);
  // Return to the requester works like the other sections
  let d = await sales(h);
  d = await h.rpc('rni', 'returnSupportRequest', [{id: d.ticket.id, revision: d.ticket.revision, mutationId: op(), comment: 'Add the project address'}]);
  assert.equal(d.ticket.assignedTo, 'other@example.test');
  // filters: Sales Wing and Support Category (an "Others: ..." answer is found under Others)
  const facets = (await h.rpc('rni', 'getSupportWorkspace', [{category: 'sales'}])).facets;
  assert.deepEqual(facets.salesWing, ['General Sales', 'Tender Sales', 'CSD']);
  assert.ok(facets.salesCategory.includes('Others'));
  const byWing = await h.rpc('rni', 'getSupportWorkspace', [{category: 'sales', salesWing: 'CSD'}]);
  assert.deepEqual(byWing.tickets.map(x => x.id), [c.ticket.id]);
  const byOthers = await h.rpc('rni', 'getSupportWorkspace', [{category: 'sales', salesCategory: 'Others'}]);
  assert.deepEqual(byOthers.tickets.map(x => x.id), [c.ticket.id]);
  const byCancelled = await h.rpc('rni', 'getSupportWorkspace', [{category: 'sales', status: 'Cancelled'}]);
  assert.equal(byCancelled.tickets.length, 1);
  // Sales is not a Damage Demand team
  assert.equal((await h.db.query(`select wlf_private.damage_team('sales') x`)).rows[0].x, false);
});

test('v2.9.0 Admin Panel marks which R&I users have Team Activity and Project Manager access', async t => {
  const h = await prepare(t);
  const users = async () => (await h.rpc('sa', 'getAdminPanel', [{}])).users;
  let rni = (await users()).find(u => u.id === IDS.rni);
  assert.equal(rni.riActivity, false);
  assert.equal(rni.riProjects, false);
  await addPermission(h, 'rni', 'ri:activity');
  rni = (await users()).find(u => u.id === IDS.rni);
  assert.equal(rni.riActivity, true);
  assert.equal(rni.riProjects, false);
  assert.ok(rni.support, 'support figures stay for every R&I user');
});

test('v2.9.0 QMS delivery share per category: real controller models, small to big, matched by section and control system', async t => {
  const h = await prepare(t);
  const cat = async (system, model, grp, hardware) => (await h.db.query('select id from wlf_private.hw_catalogue where system=$1 and model=$2 and grp=$3 and hardware=$4 and deleted_at is null limit 1', [system, model, grp, hardware])).rows[0].id;
  const avr = (await h.db.query("select id from wlf_private.hw_catalogue where system='AVR' and model='AVR 20 KVA' limit 1")).rows[0].id;
  const lift = async (liftId, project, system, controllerModel, items) => h.rpc('sa', 'saveQmsLift', [{id: crypto.randomUUID(), operation: crypto.randomUUID(), revision: 0, liftId, brakeVoltage: '110 V DC',
    project, address: 'Dhaka', deliveryDate: '2026-12-01', motorType: 'Gearless', liftType: 'Passenger', system, controllerModel,
    serials: {motor: 'M', encoder: 'E', drive: 'D-1', ups: 'U', cartop: 'C', cop: 'P', copDisplay: 'X', avr: 'A'}, selection: null, items,
    extra: {fields: {}, avrNa: !items.some(i => i.section === 'avr'), paidNa: !items.some(i => i.section === 'paid'), panelBy: 'Rahim', brakeVoltage: '110 V DC'}}]);
  // code 139845 is both a MOT COP display and a MOT LOP; it must count only where it was picked
  await lift('L-1', 'Tower A', 'MOT', 'MOT 7.5 kW', [{catalogueId: await cat('MOT', 'LOP', 'LOP', 'FM-Red dot matrix'), section: 'lop'},
    {catalogueId: await cat('MOT', 'COP', 'COP Display', 'RGB'), section: 'cop'}, {catalogueId: avr, section: 'avr'},
    {catalogueId: await cat('MOT', 'Other components', 'Other', 'Traveling cable'), section: 'cable'}]);
  await lift('L-2', 'Tower A', 'MOT', 'MOT 11 kW', []);
  await lift('L-3', 'Tower B', 'NICE3000+', 'NICE3000+ 15 kW', [{catalogueId: avr, section: 'avr'}]);
  const bd = (await h.rpc('sa', 'getAdminInsights', [{qmsScope: 'all'}])).qms.breakdown;
  assert.deepEqual(bd.map(g => g.key), ['mot-controller', 'nice-controller', 'mot-cop', 'nice-cop', 'mot-lop', 'nice-lop', 'mot-transom', 'nice-transom',
    'mot-other', 'nice-other', 'mot-paid', 'nice-paid', 'avr']);
  const g = k => bd.find(x => x.key === k);
  const motCtl = g('mot-controller');
  assert.deepEqual(motCtl.models.map(m => m.name), ['MOT 5.5 kW', 'MOT 7.5 kW', 'MOT 11 kW', 'MOT 15 kW', 'MOT 22 kW', 'MOT 37 kW'], 'only controllers, small to big');
  assert.equal(motCtl.baseLifts, 2);
  assert.deepEqual(motCtl.models.find(m => m.name === 'MOT 7.5 kW'), {name: 'MOT 7.5 kW', code: '', lifts: 1, projects: 1, pctLifts: 50, pctProjects: 100});
  assert.equal(g('nice-controller').models.find(m => m.name === 'NICE3000+ 15 kW').pctLifts, 100);
  const red = c => g(c).models.find(m => m.code === '139845');
  assert.equal(red('mot-lop').lifts, 1);
  assert.equal(red('mot-cop').lifts, 0, 'the same code picked as LOP is not a COP');
  assert.equal(g('mot-cop').models.find(m => m.name === 'RGB').lifts, 1);
  assert.equal(g('nice-cop').models.every(m => m.lifts === 0), true);
  assert.ok(!g('mot-other').models.some(m => /travel/i.test(m.name)), 'travelling cable is left out');
  const avrRow = g('avr').models.find(m => m.name === 'AVR 20 KVA');
  assert.equal(g('avr').baseLifts, 3);
  assert.equal(avrRow.lifts, 2);
  assert.equal(avrRow.pctLifts, 66.7);
  assert.deepEqual(g('avr').models.slice(0, 2).map(m => m.name), ['AVR 15 KVA', 'AVR 20 KVA']);
  // period scope: nothing recorded in an old month
  const old = (await h.rpc('sa', 'getAdminInsights', [{from: '2020-01-01', to: '2020-01-31'}])).qms.breakdown;
  assert.equal(old.find(x => x.key === 'avr').baseLifts, 0);
});
