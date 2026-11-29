const test = require('node:test');
const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const {makeDB} = require('./pg-harness.cjs');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const migration = readFileSync('supabase/UPDATE_V277.sql', 'utf8');

test('v2.7.7 migration needs v2.7.6, is repeatable and reports the build', async t => {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274', 'UPDATE_V275']) await h.db.exec(readFileSync('supabase/' + file + '.sql', 'utf8'));
  await assert.rejects(() => h.db.exec(migration), /apply UPDATE_V276\.sql/);
  await h.db.exec('rollback');
  await h.db.exec(readFileSync('supabase/UPDATE_V276.sql', 'utf8'));
  assert.equal((await h.db.exec(migration)).at(-1).rows[0].v277_ready, true);
  assert.equal((await h.db.exec(migration)).at(-1).rows[0].v277_ready, true);
  assert.equal((await h.rpc('sa', 'getSession')).build, '2.7.7');
  // a hand-typed demand must name its supplier; a catalogue demand is unchanged
  await assert.rejects(() => h.db.query(`select wlf_private.hw_demand_prepare('{"manual":"true","itemName":"x"}'::jsonb)`), /supplier name/);
  const ok = (await h.db.query(`select wlf_private.hw_demand_prepare('{"manual":"true","supplierName":"  Arkel  "}'::jsonb) r`)).rows[0].r;
  assert.equal(ok.supplierName, 'Arkel');
});
