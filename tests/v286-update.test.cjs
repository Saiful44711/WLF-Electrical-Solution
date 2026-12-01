const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const upTo285 = [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274', 'UPDATE_V275', 'UPDATE_V276', 'UPDATE_V277', 'UPDATE_V278', 'UPDATE_V280', 'UPDATE_V281', 'UPDATE_V282', 'UPDATE_V283', 'UPDATE_V284', 'UPDATE_V285'];
const sql = f => readFileSync('supabase/' + f + '.sql', 'utf8');
const op = () => crypto.randomUUID();

async function prepare(t) {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of upTo285) await h.db.exec(sql(file));
  await h.db.query('alter table public.wlf_profiles disable trigger wlf_deletion_guard');
  for (const [who, emp, section] of [['sa', 'SA-1', 'R&I Electrical'], ['rni', 'RN-3', 'R&I Electrical'], ['user', 'US-5', 'Commissioning']])
    await h.db.query('update public.wlf_profiles set employee_id=$2, section=$3 where id=$1', [IDS[who], emp, section]);
  await h.db.query('alter table public.wlf_profiles enable trigger wlf_deletion_guard');
  await h.db.exec(sql('UPDATE_V286'));
  return h;
}

async function request(h, area) {
  const form = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).forms.commissioning;
  const values = Object.fromEntries(form.fields.filter(f => (!f.autoFill || f.autoFill === 'none') && !f.dependsOn && f.type !== 'checkbox').map(f => [f.id,
    f.type === 'multi' ? f.options.slice(0, 1) : f.type === 'date' ? '2026-11-17' : f.type === 'number' ? '12' : f.options?.[0] || 'Fixture']));
  return h.rpc('user', 'createSupportRequest', [{category: 'commissioning', formRevision: form.revision,
    values: {...values, area, controller: 'NICE3000+', controller_model: 'NICE3000+ 11 kW', problem_category: 'MOTCUBE drive error', problem_sub: 'H6'}, mutationId: op()}]);
}


const act = (h, who) => h.rpc(who, 'getSupportActivity', []);
const step = (h, who, ticket, action, extra = {}) => h.rpc(who, 'transitionSupportRequest', [{id: ticket.id, revision: ticket.revision, action, mutationId: op(), comment: 'tested', ...extra}]);
const review = {hardwareIssue: false, durationMinutes: '25'};

test('v2.8.6 needs v2.8.5 and is repeatable', async t => {
  const h = await makeDB(); t.after(() => h.close());
  for (const file of upTo285.slice(0, -1)) await h.db.exec(sql(file));
  await assert.rejects(() => h.db.exec(sql('UPDATE_V286')), /apply UPDATE_V285\.sql/);
  await h.db.exec('rollback');
  await h.db.exec(sql('UPDATE_V285'));
  await h.db.exec(sql('UPDATE_V286'));
  await h.db.exec(sql('UPDATE_V286'));
  assert.equal((await h.rpc('sa', 'getSession')).build, '2.8.6');
});

test('v2.8.6 Solve needs Hardware Issue and Duration on the server too', async t => {
  const h = await prepare(t);
  let r = await request(h, 'East'); r = await step(h, 'rni', r.ticket, 'receive');
  await assert.rejects(step(h, 'rni', r.ticket, 'solve'), /Hardware Issue/);
  await assert.rejects(step(h, 'rni', r.ticket, 'solve', {review: {hardwareIssue: null, durationMinutes: '25'}}), /Hardware Issue/);
  await assert.rejects(step(h, 'rni', r.ticket, 'solve', {review: {durationMinutes: '25'}}), /Hardware Issue/);
  await assert.rejects(step(h, 'rni', r.ticket, 'solve', {review: {hardwareIssue: true, durationMinutes: ''}}), /Duration/);
  const ok = await step(h, 'rni', r.ticket, 'solve', {review});
  assert.equal(ok.ticket.status, 'Solved');
  assert.equal(ok.ticket.durationMinutes, 25);
  assert.equal(ok.ticket.hardwareIssue, false);
});

test('v2.8.6 the working-now list shows only Received requests, and a forwarded one restarts its time', async t => {
  const h = await prepare(t);
  assert.deepEqual((await act(h, 'sa')).items, []);
  let a = await request(h, 'East'), b = await request(h, 'West');
  assert.deepEqual((await act(h, 'rni')).items, [], 'Pending requests are not listed');
  a = await step(h, 'rni', a.ticket, 'receive'); b = await step(h, 'rni', b.ticket, 'receive');
  let items = (await act(h, 'rni')).items;
  assert.equal(items.length, 2);
  const x = items.find(i => i.id === a.ticket.id);
  assert.equal(x.section, 'Commissioning'); assert.equal(x.category, 'commissioning');
  assert.ok(x.engineer && x.engineer !== '—'); assert.ok(x.requester && x.requester !== '—'); assert.ok(x.receivedAt);
  assert.equal(items.length, new Set(items.map(i => i.id)).size);
  // a requester of any section with access sees the same line
  assert.equal((await act(h, 'user')).items.length, 2);
  // solved leaves the list; forwarded leaves the list
  await step(h, 'rni', a.ticket, 'solve', {review});
  assert.deepEqual((await act(h, 'rni')).items.map(i => i.id), [b.ticket.id]);
  const f = await step(h, 'rni', b.ticket, 'forward', {to: 'rni2@example.test'});
  assert.deepEqual((await act(h, 'rni')).items, [], 'a forwarded request has no running time');
  const again = await step(h, 'rni2', f.ticket, 'receive');
  items = (await act(h, 'rni2')).items;
  assert.equal(items.length, 1);
  assert.equal(items[0].id, again.ticket.id);
  const second = await h.db.query("select count(*) n from public.wlf_history where request_id=$1 and action='receive'", [b.ticket.id]);
  assert.equal(Number(second.rows[0].n), 2);
  assert.ok(Date.parse(items[0].receivedAt) >= Date.parse(x.receivedAt), 'the new time starts at the second Receive');
});

test('v2.8.6 the working-now list gives nothing to a person without any Technical Support access', async t => {
  const h = await prepare(t);
  let r = await request(h, 'East'); await step(h, 'rni', r.ticket, 'receive');
  await h.db.query("update public.wlf_profiles set permissions='{}'::text[] where id=$1", [IDS.user]);
  assert.deepEqual((await act(h, 'user')).items, []);
});

test('v2.8.6 the monthly support report data carries Duration and Hardware Issue', async t => {
  const h = await prepare(t);
  let r = await request(h, 'East'); r = await step(h, 'rni', r.ticket, 'receive');
  await step(h, 'rni', r.ticket, 'solve', {review: {hardwareIssue: false, durationMinutes: '40.5'}});
  const data = (await h.db.query("select wlf_private.report_data('support', date_trunc('month', now() at time zone 'Asia/Dhaka')::date) d")).rows[0].d;
  assert.ok(data.records.length >= 1);
  assert.ok(data.records.every(x => 'durationMinutes' in x && 'hardwareIssue' in x));
  assert.equal(data.records.find(x => x.reference === r.ticket.reference).durationMinutes, 40.5);
});
