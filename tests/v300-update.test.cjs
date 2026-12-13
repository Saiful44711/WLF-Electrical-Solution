const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const upTo = eval(readFileSync('tests/v297-update.test.cjs', 'utf8').match(/const upTo = (\[[^\]]*\]);/)[1].replace('...chain',
  '...' + JSON.stringify(eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]))));
const sql = f => readFileSync('supabase/' + f + '.sql', 'utf8');
const op = () => crypto.randomUUID();

async function prepare(t) {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of [...upTo, 'UPDATE_V297', 'UPDATE_V298', 'UPDATE_V299']) await h.db.exec(sql(file));
  const ready = (await h.db.exec(sql('UPDATE_V300'))).at(-1).rows[0];
  return {h, ready};
}

// a request straight in the table (fast, any section, any date)
async function put(h, category, controller, cat, sub, lift, daysAgo = 5, extra = {}) {
  await h.db.query(`insert into public.wlf_requests(id,category,created_by,status,values,form_schema,created_at,updated_at,reference${extra.test ? ',is_test' : ''})
    values($1,$2,$3,'Pending',$4,'{}'::jsonb,now()-make_interval(days=>$5),now(),$6${extra.test ? ',true' : ''})`,
    [crypto.randomUUID(), category, IDS.user, JSON.stringify({controller, problem_category: cat, problem_sub: sub, lift, project: 'P'}), daysAgo, 'T-' + op().slice(0, 8)]);
}

test('v3.0.0 needs v2.9.9, is repeatable, adds the tick and reports its build', async t => {
  const {h, ready} = await prepare(t);
  assert.deepEqual(ready, {v300_ready: true, analysis_tick_ready: true});
  await h.db.exec(sql('UPDATE_V300'));
  assert.equal((await h.rpc('sa', 'getSession', [])).build, '3.0.0');
  const h2 = await makeDB();
  t.after(() => h2.close());
  await assert.rejects(h2.db.exec(sql('UPDATE_V300')), /apply UPDATE_V299.sql first/);
});

test('v3.0.0 Problem Analysis: shares, ranking, team split, repeat lifts, months, filters, access', async t => {
  const {h} = await prepare(t);
  await h.db.query('delete from public.wlf_requests');
  // NICE: Err20 x4 (3 commissioning on lift A twice), Err02 x2; MOT: Er17 x2; one installation and one test request that must not count
  await put(h, 'commissioning', 'NICE3000+', 'NICE3000+ drive error', 'Err20 · Sub 14', 'A1');
  await put(h, 'commissioning', 'NICE3000+', 'NICE3000+ drive error', 'Err20 · Sub 14', 'a1 ');
  await put(h, 'commissioning', 'NICE3000+', 'NICE3000+ drive error', 'Err20 · Sub 1', 'B2');
  await put(h, 'aftersales', 'NICE3000+', 'NICE3000+ drive error', 'Err20 · Sub 14', 'C3');
  await put(h, 'aftersales', 'NICE3000+', 'Encoder problem', 'Encoder cable', 'C3');
  await put(h, 'qc', 'NICE3000+', 'Encoder problem', 'Encoder cable', 'D4', 70);
  await put(h, 'production', 'MOT', 'MOT drive Error', 'Er17', 'E5');
  await put(h, 'maintenance', 'MOT', 'MOT drive Error', 'Er17', 'F6', 100);
  await put(h, 'installation', 'NICE3000+', 'Mechanical', 'Steel Rope', 'G7');
  await put(h, 'commissioning', 'NICE3000+', 'NICE3000+ drive error', 'Err20 · Sub 14', 'H8', 3, {test: true});

  await assert.rejects(h.rpc('rni', 'getProblemAnalysis', [{}]), /Problem Analysis access required/);
  await h.db.query("update public.wlf_profiles set permissions=array_append(permissions,'support:analysis') where id=$1", [IDS.rni]);

  const all = await h.rpc('rni', 'getProblemAnalysis', [{months: 12}]);
  assert.equal(all.total, 8, 'installation and test requests are left out');
  assert.deepEqual(all.controllers.map(c => [c.controller, c.n, c.pct]), [['NICE3000+', 6, 75], ['MOT', 2, 25]]);
  const top = all.categories[0];
  assert.deepEqual([top.category, top.n, top.pct], ['NICE3000+ drive error', 4, 50]);
  assert.deepEqual(top.sections.commissioning, {n: 3, pct: 100}, 'share of the section total');
  assert.deepEqual(top.sections.aftersales, {n: 1, pct: 50});
  assert.equal(top.repeatLifts, 1, 'lift A1 twice (case and spaces ignored)');
  assert.deepEqual(top.subs.map(s => [s.sub, s.n, s.pct]), [['Err20 · Sub 14', 3, 75], ['Err20 · Sub 1', 1, 25]]);
  assert.deepEqual(top.subs[0].lifts, ['A1'], 'shown as typed');
  assert.deepEqual(all.categories.map(c => c.n), [4, 2, 2], 'ranked, highest first');
  assert.equal(all.monthly.length, 12);
  assert.equal(all.monthly.reduce((a, m) => a + m.n, 0), 8);
  assert.equal(all.sectionTotals.commissioning, 3);

  const nice1 = await h.rpc('rni', 'getProblemAnalysis', [{months: 1, controller: 'NICE3000+'}]);
  assert.ok(nice1.total <= 5);
  assert.ok(nice1.categories.every(c => Object.keys(c.controllers).every(k => k === 'NICE3000+')));
  assert.deepEqual(nice1.controllers.map(c => c.controller).sort(), ['MOT', 'NICE3000+'], 'the controller list stays complete for the filter');

  const qc = await h.rpc('sa', 'getProblemAnalysis', [{from: '2025-12-15', section: 'qc'}]);
  assert.equal(qc.total, 1);
  await assert.rejects(h.rpc('sa', 'getProblemAnalysis', [{section: 'sales'}]), /Invalid section/);
  await assert.rejects(h.rpc('sa', 'getProblemAnalysis', [{from: '2026-12-10', to: '2026-12-01'}]), /From date is after To date/);
  const writes = (await h.db.query('select count(*)::int n from public.wlf_requests')).rows[0].n;
  assert.equal(writes, 10, 'read only');
});

test('v3.0.0 front end', async () => {
  const core = readFileSync('shared/access-core.js', 'utf8');
  assert.ok(core.includes("'getProblemAnalysis'"));
  const {transformSync} = require('esbuild');
  transformSync(readFileSync('web/problem-analysis.js', 'utf8'));
  assert.match(readFileSync('web/index.html', 'utf8'), /problem-analysis\.js/);
  assert.match(readFileSync('scripts/build-pwa.mjs', 'utf8'), /'problem-analysis\.js'/);
  assert.match(readFileSync('web/live-workspace.js', 'utf8'), /support:analysis/);
  assert.match(readFileSync('supabase/functions/wlf-maintenance/index.ts', 'utf8'), /EDGE_VERSION='3\.[0-3]\.[01]'/);
});
