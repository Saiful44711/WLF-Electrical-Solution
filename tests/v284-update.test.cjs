const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const m281 = readFileSync('supabase/UPDATE_V281.sql', 'utf8');
const upTo280 = [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274', 'UPDATE_V275', 'UPDATE_V276', 'UPDATE_V277', 'UPDATE_V278', 'UPDATE_V280', 'UPDATE_V281', 'UPDATE_V282', 'UPDATE_V283'];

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

async function request(h, who = 'user', overrides = {}) {
  const form = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).forms.commissioning;
  const values = Object.fromEntries(form.fields.filter(f => (!f.autoFill || f.autoFill === 'none') && !f.dependsOn && f.type !== 'checkbox').map(f => [f.id,
    f.type === 'multi' ? f.options.slice(0, 1) : f.type === 'date' ? '2026-11-17' : f.type === 'number' ? '12' : f.options?.[0] || 'Fixture']));
  return (await h.rpc(who, 'createSupportRequest', [{category: 'commissioning', formRevision: form.revision, values: {...values, controller: 'NICE3000+', controller_model: 'NICE3000+ 11 kW', problem_category: 'MOTCUBE drive error', problem_sub: 'H6', ...overrides}, mutationId: crypto.randomUUID()}])).ticket;
}
const op = () => crypto.randomUUID();

test('v2.8.4 needs v2.8.3 and is repeatable', async t => {
  const h = await makeDB(); t.after(() => h.close());
  for (const file of upTo280.slice(0, -1)) await h.db.exec(readFileSync('supabase/' + file + '.sql', 'utf8'));
  await assert.rejects(() => h.db.exec(readFileSync('supabase/UPDATE_V284.sql', 'utf8')), /apply UPDATE_V283\.sql/);
  await h.db.exec('rollback');
  await h.db.exec(readFileSync('supabase/UPDATE_V283.sql', 'utf8'));
  await h.db.exec(readFileSync('supabase/UPDATE_V284.sql', 'utf8'));
  const first = JSON.stringify((await h.db.query("select category,revision from public.wlf_forms order by category")).rows);
  await h.db.exec(readFileSync('supabase/UPDATE_V284.sql', 'utf8'));
  assert.equal(JSON.stringify((await h.db.query("select category,revision from public.wlf_forms order by category")).rows), first, 'a second run changes no form');
  assert.equal((await h.rpc('sa', 'getSession')).build, '2.8.4');
});

test('v2.8.4 Project Address is mandatory where the form has it; Production can raise Damage Demand', async t => {
  const h = await prepare(t); await h.db.exec(readFileSync('supabase/UPDATE_V284.sql', 'utf8'));
  const forms = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).forms;
  for (const c of ['commissioning', 'aftersales', 'installation']) {
    const f = forms[c].fields.filter(x => x.id === 'project_address');
    assert.equal(f.length, 1, c + ' has exactly one Project Address');
    assert.equal(f[0].required, true, c + ' Project Address is required');
  }
  for (const c of ['production', 'maintenance', 'qc']) assert.equal(forms[c].fields.filter(x => x.id === 'project_address').length, 0, c + ' gets no Address box');
  const ver = JSON.stringify((await h.db.query('select category,revision from public.wlf_forms order by category')).rows);
  await h.db.exec(readFileSync('supabase/UPDATE_V284.sql', 'utf8'));
  assert.equal(JSON.stringify((await h.db.query('select category,revision from public.wlf_forms order by category')).rows), ver, 'a second run changes nothing');
  assert.equal((await h.db.query("select wlf_private.damage_team('production') a, wlf_private.damage_team('qc') b")).rows[0].a, true);
  assert.equal((await h.db.query("select wlf_private.damage_team('qc') b")).rows[0].b, false);
  assert.equal((await h.db.query('select count(*)::int n from wlf_private.damage_teams_v256()')).rows[0].n, 5);
  assert.match((await h.db.query("select pg_get_constraintdef(c.oid) d from pg_constraint c where c.conrelid='wlf_private.damage_demands'::regclass and c.conname='damage_demands_team_check'")).rows[0].d, /production/);
  const cat = await h.rpc('sa', 'getPermissionCatalog').catch(() => null);
  const keys = (await h.db.query("select x->>'key' k from jsonb_array_elements(wlf_private.catalog()) x")).rows.map(r => r.k);
  assert.ok(keys.includes('damage:receive:production'));
  // an empty Project Address is refused
  const form = forms.commissioning;
  const values = Object.fromEntries(form.fields.filter(f => (!f.autoFill || f.autoFill === 'none') && !f.dependsOn && f.type !== 'checkbox').map(f => [f.id,
    f.type === 'multi' ? f.options.slice(0, 1) : f.type === 'date' ? '2026-11-17' : f.type === 'number' ? '12' : f.options?.[0] || 'Fixture']));
  await assert.rejects(h.rpc('user', 'createSupportRequest', [{category: 'commissioning', formRevision: form.revision,
    values: {...values, project_address: '', controller: 'NICE3000+', controller_model: 'NICE3000+ 11 kW', problem_category: 'MOTCUBE drive error', problem_sub: 'H6'}, mutationId: op()}]), /Project Address|required/i);
});

test('v2.8.4 a returned request is listed for its requester until it is resubmitted', async t => {
  const h = await prepare(t); await h.db.exec(readFileSync('supabase/UPDATE_V284.sql', 'utf8'));
  assert.deepEqual((await h.rpc('user', 'getReturnedToMe')).requests, []);
  const ticket = await request(h);
  assert.deepEqual((await h.rpc('user', 'getReturnedToMe')).requests, [], 'nothing is returned yet');
  const returned = await h.rpc('rni', 'returnSupportRequest', [{id: ticket.id, revision: ticket.revision, comment: 'Project name is wrong', mutationId: op()}]);
  const mine = (await h.rpc('user', 'getReturnedToMe')).requests;
  assert.equal(mine.length, 1); assert.equal(mine[0].id, ticket.id); assert.equal(mine[0].comment, 'Project name is wrong'); assert.equal(mine[0].category, 'commissioning');
  assert.deepEqual((await h.rpc('rni', 'getReturnedToMe')).requests, [], 'other people do not see it');
  const detail = (await h.rpc('user', 'getSupportRequest', [ticket.id])).ticket || (await h.rpc('user', 'getSupportRequest', [ticket.id]));
  const vals = detail.values || ticket.values;
  await h.rpc('user', 'resubmitSupportRequest', [{id: ticket.id, revision: returned.revision, values: vals, mutationId: op()}]);
  assert.deepEqual((await h.rpc('user', 'getReturnedToMe')).requests, [], 'gone after resubmit');
});
