const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const upTo = eval(readFileSync('tests/v297-update.test.cjs', 'utf8').match(/const upTo = (\[[^\]]*\]);/)[1].replace('...chain',
  '...' + JSON.stringify(eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]))));
const sql = f => readFileSync('supabase/' + f + '.sql', 'utf8');
const op = () => crypto.randomUUID();
const C = require('../shared/troubleshooting-core.js');

async function prepare(t) {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of [...upTo, 'UPDATE_V297', 'UPDATE_V298', 'UPDATE_V299', 'UPDATE_V300', 'UPDATE_V310', 'UPDATE_V311']) await h.db.exec(sql(file));
  await h.db.query('alter table public.wlf_profiles disable trigger wlf_deletion_guard');
  for (const [who, emp, section] of [['sa', 'SA-1', 'R&I Electrical'], ['rni', 'RN-3', 'R&I Electrical'], ['user', 'US-5', 'Commissioning']])
    await h.db.query('update public.wlf_profiles set employee_id=$2, section=$3 where id=$1', [IDS[who], emp, section]);
  await h.db.query('alter table public.wlf_profiles enable trigger wlf_deletion_guard');
  const ready = (await h.db.exec(sql('UPDATE_V320'))).at(-1).rows[0];
  return {h, ready};
}
async function request(h, category, problemSub) {
  const form = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).forms.commissioning;
  const values = Object.fromEntries(form.fields.filter(f => (!f.autoFill || f.autoFill === 'none') && !f.dependsOn && f.type !== 'checkbox').map(f => [f.id,
    f.type === 'multi' ? f.options.slice(0, 1) : f.type === 'date' ? '2026-12-13' : f.type === 'number' ? '141443' : f.options?.[0] || 'Fixture']));
  for (const f of form.fields.filter(f => f.dependsOn && f.optionMap)) {
    const list = (Object.entries(f.optionMap).find(([k]) => k.split('||')[0] === values[f.dependsOn]) || [, []])[1];
    values[f.id] = list[0] || 'Fixture';
  }
  Object.assign(values, {project: 'Door Tower', lift: '141443', problem: 'Door stops', problem_category: category, problem_sub: problemSub});
  return (await h.rpc('user', 'createSupportRequest', [{category: 'commissioning', formRevision: form.revision, values, mutationId: op()}])).ticket;
}

test('v3.2.0 needs v3.1.1, is repeatable, seeds 22 + 26 door errors and reports its build', async t => {
  const {h, ready} = await prepare(t);
  assert.deepEqual(ready, {v320_ready: true, nice900_errors: 22, g220_errors: 26});
  await h.db.query("update public.wlf_troubleshooting set content=jsonb_set(content,'{description}','\"Edited\"') where id='nice900-er02'");
  await h.db.exec(sql('UPDATE_V320'));
  assert.equal((await h.db.query("select content->>'description' d from public.wlf_troubleshooting where id='nice900-er02'")).rows[0].d, 'Edited', 'a re-run keeps edits');
  assert.equal((await h.rpc('sa', 'getSession', [])).build, '3.2.0');
  const h2 = await makeDB();
  t.after(() => h2.close());
  await assert.rejects(h2.db.exec(sql('UPDATE_V320')), /apply UPDATE_V310.sql and UPDATE_V311.sql first/);
});

test('v3.2.0 the codes match the support form lists; every entry passes the editor check and has Bangla steps', async t => {
  const {h} = await prepare(t);
  const om = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).forms.commissioning.fields.find(f => f.id === 'problem_sub').optionMap;
  const rows = (await h.rpc('sa', 'getTroubleshooting', [])).entries;
  for (const [cat, ctl, n] of [['NICE900 door drive error', 'NICE900', 22], ['NBSL-G220 door drive error', 'NBSL-G220', 26]]) {
    const codes = rows.filter(e => e.controller === ctl).map(e => e.code).sort();
    assert.equal(codes.length, n);
    assert.deepEqual(codes, [...om[cat]].sort(), ctl + ' codes = the Sub-Category list');
    for (const e of rows.filter(x => x.controller === ctl)) {
      const v = C.validate(e);
      assert.equal(v.code, e.code);
      assert.ok(v.bn.solution.length >= 1 && v.bn.description, e.code + ' has Bangla');
      assert.ok(e.solution.length >= 1, e.code + ' has English');
    }
  }
  assert.match(rows.find(e => e.id === 'g220-e16-0').sourceNote, /no troubleshooting table/);
});

test('v3.2.0 auto check runs for the two door drives; Super Admin edits; ticks for users', async t => {
  const {h} = await prepare(t);
  const a = await request(h, 'NICE900 door drive error', 'Er20');
  assert.equal(a.autoCheck.state, 'run');
  assert.equal(a.autoCheck.total, 3);
  const c = await h.rpc('user', 'getSupportChat', [{id: a.id}]);
  assert.match(c.items.map(m => m.text).join('\n'), /^Er20: এনকোডার ফল্ট[\s\S]*ধাপ 1\/3: এনকোডারের ধরন ঠিক কিনা/);
  const b = await request(h, 'NBSL-G220 door drive error', 'E16.0');
  assert.equal(b.autoCheck.state, 'run');
  assert.equal(b.autoCheck.total, 4);
  await h.db.query("update public.wlf_troubleshooting set deleted=true where id='g220-e08-0'");
  const none = await request(h, 'NBSL-G220 door drive error', 'E08.0');
  assert.ok(!none.autoCheck, 'no entry, no auto check');

  // Super Admin edits an entry (English + Bangla); the auto check uses the new Bangla text
  const e = (await h.rpc('sa', 'getTroubleshooting', [])).entries.find(x => x.id === 'g220-e18-0');
  const saved = await h.rpc('sa', 'saveTroubleshootingEntry', [C.validate({...e, bn: {...e.bn, solution: ['নতুন ধাপ ১', 'নতুন ধাপ ২']}, mutationId: op()})]);
  assert.equal(saved.revision, 2);
  const d = await request(h, 'NBSL-G220 door drive error', 'E18.0');
  assert.equal(d.autoCheck.total, 2);
  await assert.rejects(h.rpc('rni', 'saveTroubleshootingEntry', [C.validate({...e, revision: 2, mutationId: op()})]), /Permission denied/);
  await assert.rejects(h.rpc('sa', 'saveTroubleshootingEntry', [{...C.validate({...e, id: 'g220-bad-1', revision: 0}), code: 'E7'}]), /Code and description required/);
  // new code added by the Super Admin
  const added = await h.rpc('sa', 'saveTroubleshootingEntry', [C.validate({id: 'g220-e22-0x', controller: 'NBSL-G220', kind: 'error', code: 'e22', description: 'New fault', solution: ['Check X'], revision: 0})]);
  assert.equal(added.code, 'E22.0');
  // a user sees the section only with the tick
  const userRows = async () => (await h.rpc('user', 'getTroubleshooting', [])).entries.filter(x => x.controller === 'NICE900').length;
  await h.db.query("update public.wlf_profiles set permissions=array_remove(permissions,'tb:NICE900:error') where id=$1", [IDS.user]);
  assert.equal(await userRows(), 0);
  await h.db.query("update public.wlf_profiles set permissions=array_append(permissions,'tb:NICE900:error') where id=$1", [IDS.user]);
  assert.equal(await userRows(), 22);
  const cat = await h.db.query("select e->>'label' l from jsonb_array_elements(wlf_private.catalog()) e where e->>'key' in ('tb:NICE900:error','tb:NBSL-G220:error') order by 1");
  assert.deepEqual(cat.rows.map(r => r.l), ['NBSL-G220 / Error Solution', 'NICE900 / Error Solution']);
});

test('v3.2.0 front end', () => {
  assert.equal(C.errorCode('NBSL-G220', 'e2.1'), 'E02.1');
  assert.equal(C.errorCode('NICE900', '7'), 'Er07');
  const ui = readFileSync('web/troubleshooting.js', 'utf8');
  assert.match(ui, /NICE900 Door Inverter/);
  assert.match(ui, /NBSL G220 Door Inverter/);
  assert.match(readFileSync('supabase/functions/wlf-maintenance/index.ts', 'utf8'), /EDGE_VERSION='3\.[2-4]\.0'/);
});
