const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const upTo284 = [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274', 'UPDATE_V275', 'UPDATE_V276', 'UPDATE_V277', 'UPDATE_V278', 'UPDATE_V280', 'UPDATE_V281', 'UPDATE_V282', 'UPDATE_V283', 'UPDATE_V284'];
const sql = f => readFileSync('supabase/' + f + '.sql', 'utf8');
const op = () => crypto.randomUUID();

async function prepare(t) {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of upTo284) await h.db.exec(sql(file));
  await h.db.query('alter table public.wlf_profiles disable trigger wlf_deletion_guard');
  for (const [who, emp, section] of [['sa', 'SA-1', 'R&I Electrical'], ['rni', 'RN-3', 'R&I Electrical'], ['user', 'US-5', 'Commissioning']])
    await h.db.query('update public.wlf_profiles set employee_id=$2, section=$3 where id=$1', [IDS[who], emp, section]);
  await h.db.query('alter table public.wlf_profiles enable trigger wlf_deletion_guard');
  await h.db.exec(sql('UPDATE_V285'));
  return h;
}

async function request(h, area) {
  const form = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).forms.commissioning;
  const values = Object.fromEntries(form.fields.filter(f => (!f.autoFill || f.autoFill === 'none') && !f.dependsOn && f.type !== 'checkbox').map(f => [f.id,
    f.type === 'multi' ? f.options.slice(0, 1) : f.type === 'date' ? '2026-11-17' : f.type === 'number' ? '12' : f.options?.[0] || 'Fixture']));
  return h.rpc('user', 'createSupportRequest', [{category: 'commissioning', formRevision: form.revision,
    values: {...values, area, controller: 'NICE3000+', controller_model: 'NICE3000+ 11 kW', problem_category: 'MOTCUBE drive error', problem_sub: 'H6'}, mutationId: op()}]);
}

test('v2.8.5 needs v2.8.4 and is repeatable', async t => {
  const h = await makeDB(); t.after(() => h.close());
  for (const file of upTo284.slice(0, -1)) await h.db.exec(sql(file));
  await assert.rejects(() => h.db.exec(sql('UPDATE_V285')), /apply UPDATE_V284\.sql/);
  await h.db.exec('rollback');
  await h.db.exec(sql('UPDATE_V284'));
  await h.db.exec(sql('UPDATE_V285'));
  const first = JSON.stringify((await h.db.query('select category,revision from public.wlf_forms order by category')).rows);
  await h.db.exec(sql('UPDATE_V285'));
  assert.equal(JSON.stringify((await h.db.query('select category,revision from public.wlf_forms order by category')).rows), first, 'a second run changes no form');
  assert.equal((await h.rpc('sa', 'getSession')).build, '2.8.5');
});

test('v2.8.5 Area replaces PM (Commissioning) and Area CSM (After Sales); Installation keeps PM', async t => {
  const h = await prepare(t);
  const forms = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).forms;
  const field = (c, id) => forms[c].fields.filter(f => f.id === id);
  assert.deepEqual(field('commissioning', 'area')[0].options, ['East', 'West']);
  assert.equal(field('commissioning', 'area')[0].label, 'Area');
  assert.equal(field('commissioning', 'area')[0].required, true);
  assert.equal(field('commissioning', 'pm').length, 0);
  assert.deepEqual(field('aftersales', 'area')[0].options, ['Dhaka-Mymensingh', 'Dhaka-Khulna-Barishal', 'Dhaka-Sylhet', 'Chottogram', 'Rangpur-Rajshahi']);
  assert.equal(field('aftersales', 'area_csm').length, 0);
  assert.equal(field('installation', 'pm').length, 1, 'Installation is not part of this change');
  const ids = forms.commissioning.fields.map(f => f.id);
  assert.ok(ids.indexOf('area') > ids.indexOf('identity') && ids.indexOf('area') < ids.indexOf('project'), 'Area keeps the place of PM');
});

test('v2.8.5 the request list can be filtered by Area, with the Area list as a facet', async t => {
  const h = await prepare(t);
  await request(h, 'East'); await request(h, 'West'); await request(h, 'East');
  const all = await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}]);
  assert.deepEqual(all.facets.area, ['East', 'West']);
  assert.equal(all.total, 3);
  assert.equal((await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning', area: 'East'}])).total, 2);
  assert.equal((await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning', area: 'west'}])).total, 1, 'not case sensitive');
  assert.deepEqual((await h.rpc('sa', 'getSupportWorkspace', [{category: 'production'}])).facets.area, [], 'a team without Area has no list');
  await assert.rejects(request(h, 'North'), /Area|option|allowed|choose/i);
});

test('v2.8.5 a Lift ID saved in QMS gives its four values; nothing else', async t => {
  const h = await prepare(t);
  await h.db.query(`insert into wlf_private.qms_lifts(id,lift_id,project,address,system,controller_model,serials,created_by,created_name)
    values($1,'312743','Test Tower','Plot 5, Dhaka','NICE3000+','NICE3000+ 11 kW','{"secret":"x"}',$2,'sa')`, [crypto.randomUUID(), IDS.sa]);
  await h.db.query(`insert into wlf_private.qms_lifts(id,lift_id,project,created_by,created_name,deleted_at)
    values($1,'999','Deleted lift',$2,'sa',now())`, [crypto.randomUUID(), IDS.sa]);
  const hit = await h.rpc('user', 'lookupSupportQmsLift', [{lift: ' 312743 '}]);
  assert.deepEqual(hit, {found: true, project: 'Test Tower', address: 'Plot 5, Dhaka', brand: 'NICE3000+', model: 'NICE3000+ 11 kW'});
  assert.deepEqual(await h.rpc('user', 'lookupSupportQmsLift', [{lift: '777'}]), {found: false});
  assert.deepEqual(await h.rpc('user', 'lookupSupportQmsLift', [{lift: '999'}]), {found: false}, 'a deleted lift is not used');
  assert.deepEqual(await h.rpc('user', 'lookupSupportQmsLift', [{lift: ''}]), {found: false});
});
