const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const upTo286 = [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274', 'UPDATE_V275', 'UPDATE_V276', 'UPDATE_V277', 'UPDATE_V278', 'UPDATE_V280', 'UPDATE_V281', 'UPDATE_V282', 'UPDATE_V283', 'UPDATE_V284', 'UPDATE_V285', 'UPDATE_V286'];
const sql = f => readFileSync('supabase/' + f + '.sql', 'utf8');
const op = () => crypto.randomUUID();

async function prepare(t) {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of upTo286) await h.db.exec(sql(file));
  await h.db.query('alter table public.wlf_profiles disable trigger wlf_deletion_guard');
  for (const [who, emp, section] of [['sa', 'SA-1', 'R&I Electrical'], ['rni', 'RN-3', 'R&I Electrical'], ['user', 'US-5', 'Commissioning']])
    await h.db.query('update public.wlf_profiles set employee_id=$2, section=$3 where id=$1', [IDS[who], emp, section]);
  await h.db.query('alter table public.wlf_profiles enable trigger wlf_deletion_guard');
  await h.db.exec(sql('UPDATE_V287'));
  return h;
}

async function request(h, area) {
  const form = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).forms.commissioning;
  const values = Object.fromEntries(form.fields.filter(f => (!f.autoFill || f.autoFill === 'none') && !f.dependsOn && f.type !== 'checkbox').map(f => [f.id,
    f.type === 'multi' ? f.options.slice(0, 1) : f.type === 'date' ? '2026-11-17' : f.type === 'number' ? '12' : f.options?.[0] || 'Fixture']));
  return h.rpc('user', 'createSupportRequest', [{category: 'commissioning', formRevision: form.revision,
    values: {...values, area, controller: 'NICE3000+', controller_model: 'NICE3000+ 11 kW', problem_category: 'MOTCUBE drive error', problem_sub: 'H6'}, mutationId: op()}]);
}



const actAs = (h, who) => h.db.query("select set_config('request.jwt.claim.sub',$1,false)", [IDS[who]]);
const insertLift = (h, id, liftId, by, history) => h.db.query(`insert into wlf_private.qms_lifts(id,lift_id,project,created_by,created_name,updated_by,updated_name,history)
  values($1,$2,'Tower',$3,$4,$3,$4,$5::jsonb)`, [id, liftId, IDS[by], by, JSON.stringify(history)]);

test('v2.8.7 needs v2.8.6 and is repeatable', async t => {
  const h = await makeDB(); t.after(() => h.close());
  for (const file of upTo286.slice(0, -1)) await h.db.exec(sql(file));
  await assert.rejects(() => h.db.exec(sql('UPDATE_V287')), /apply UPDATE_V286\.sql/);
  await h.db.exec('rollback');
  await h.db.exec(sql('UPDATE_V286'));
  await h.db.exec(sql('UPDATE_V287'));
  await h.db.exec(sql('UPDATE_V287'));
  assert.equal((await h.rpc('sa', 'getSession')).build, '2.8.7');
});

test('v2.8.7 Installation PM becomes Area (East, West); other forms are untouched', async t => {
  const h = await prepare(t);
  const forms = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'installation'}])).forms;
  const ids = forms.installation.fields.map(f => f.id);
  const area = forms.installation.fields.find(f => f.id === 'area');
  assert.deepEqual(area.options, ['East', 'West']); assert.equal(area.label, 'Area'); assert.equal(area.required, true);
  assert.ok(!ids.includes('pm'), 'PM is gone from Installation');
  const c = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).forms.commissioning.fields;
  assert.deepEqual(c.find(f => f.id === 'area').options, ['East', 'West']);
  const f = await h.rpc('sa', 'getSupportWorkspace', [{category: 'installation'}]);
  assert.deepEqual(f.facets.area, ['East', 'West'], 'the Area filter lists the choices');
});

test('v2.8.7 QMS history keeps the Employee ID of the creator and of every updater (new and older entries)', async t => {
  const h = await makeDB(); t.after(() => h.close());
  for (const file of upTo286) await h.db.exec(sql(file));
  await h.db.query('alter table public.wlf_profiles disable trigger wlf_deletion_guard');
  for (const [who, emp, section] of [['sa', 'SA-1', 'R&I Electrical'], ['rni', 'RN-3', 'R&I Electrical'], ['user', 'QC-5', 'Commissioning']])
    await h.db.query('update public.wlf_profiles set employee_id=$2, section=$3 where id=$1', [IDS[who], emp, section]);
  await h.db.query('alter table public.wlf_profiles enable trigger wlf_deletion_guard');
  const old = crypto.randomUUID();
  await insertLift(h, old, 'OLD-1', 'user', [{at: '2026-11-20T04:00:00Z', by: 'user', action: 'created'}, {at: '2026-11-21T05:00:00Z', by: 'rni', action: 'edited', changed: ['Project']}, {at: '2026-11-22T05:00:00Z', by: 'Nobody Known', action: 'edited', changed: []}]);
  await h.db.exec(sql('UPDATE_V287'));
  let hist = (await h.db.query('select history from wlf_private.qms_lifts where id=$1', [old])).rows[0].history;
  assert.equal(hist[0].emp, 'QC-5', 'creator by account');
  assert.equal(hist[1].emp, 'RN-3', 'updater whose name matches one account');
  assert.equal(hist[2].emp, undefined, 'unknown name stays name only');
  // new entries are stamped by the database from the logged-in account
  await actAs(h, 'user');
  const fresh = crypto.randomUUID();
  await insertLift(h, fresh, 'NEW-1', 'user', [{at: new Date().toISOString(), by: 'user', action: 'created'}]);
  await actAs(h, 'rni');
  await h.db.query(`update wlf_private.qms_lifts set history=history||jsonb_build_array(jsonb_build_object('at',now(),'by','rni','action','edited')) where id=$1`, [fresh]);
  await actAs(h, 'sa');
  await h.db.query(`update wlf_private.qms_lifts set history=history||jsonb_build_array(jsonb_build_object('at',now(),'by','sa','action','edited')) where id=$1`, [fresh]);
  hist = (await h.db.query('select history from wlf_private.qms_lifts where id=$1', [fresh])).rows[0].history;
  assert.deepEqual(hist.map(x => x.emp), ['QC-5', 'RN-3', 'SA-1']);
  assert.deepEqual(hist.map(x => x.by), ['user', 'rni', 'sa']);
  // a change that adds no history entry does not touch the stamp
  await h.db.query(`update wlf_private.qms_lifts set address='X' where id=$1`, [fresh]);
  assert.deepEqual((await h.db.query('select history from wlf_private.qms_lifts where id=$1', [fresh])).rows[0].history.map(x => x.emp), ['QC-5', 'RN-3', 'SA-1']);
});

test('v2.8.7 online presence: only the Super Admin reads it, a person counts as online for 5 minutes, writes are rate limited', async t => {
  const h = await prepare(t);
  let p = await h.rpc('sa', 'getOnlinePresence', []);
  assert.equal(p.online, 0); assert.equal(p.windowMinutes, 5); assert.ok(p.total >= 4);
  await h.rpc('user', 'getSupportSummary', []);
  await h.rpc('rni', 'getSession', []);
  p = await h.rpc('sa', 'getOnlinePresence', []);
  assert.equal(p.online, 2);
  assert.deepEqual(Object.keys(p.seen).sort(), ['rni@example.test', 'user@example.test']);
  await assert.rejects(h.rpc('user', 'getOnlinePresence', []), /Super Admin/);
  await assert.rejects(h.rpc('rni', 'getOnlinePresence', []), /Super Admin/);
  // a second check within 2 minutes does not write again
  const before = (await h.db.query('select seen_at from wlf_private.presence where profile=$1', [IDS.user])).rows[0].seen_at;
  await h.rpc('user', 'getSupportSummary', []);
  assert.equal(String((await h.db.query('select seen_at from wlf_private.presence where profile=$1', [IDS.user])).rows[0].seen_at), String(before));
  // after 10 minutes of silence the person is not online any more, but is still listed with the time
  await h.db.query(`update wlf_private.presence set seen_at=now()-interval '10 minutes' where profile=$1`, [IDS.user]);
  p = await h.rpc('sa', 'getOnlinePresence', []);
  assert.equal(p.online, 1); assert.ok(p.seen['user@example.test']);
  // and the next check after more than 2 minutes writes again
  await h.rpc('user', 'getSupportSummary', []);
  assert.equal((await h.rpc('sa', 'getOnlinePresence', [])).online, 2);
});
