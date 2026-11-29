const test = require('node:test');
const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const migration = readFileSync('supabase/UPDATE_V278.sql', 'utf8');
const upTo277 = [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274', 'UPDATE_V275', 'UPDATE_V276', 'UPDATE_V277'];

test('v2.7.8 migration needs v2.7.7 and is repeatable', async t => {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of upTo277.slice(0, -1)) await h.db.exec(readFileSync('supabase/' + file + '.sql', 'utf8'));
  await assert.rejects(() => h.db.exec(migration), /apply UPDATE_V277\.sql/);
  await h.db.exec('rollback');
  await h.db.exec(readFileSync('supabase/UPDATE_V277.sql', 'utf8'));
  assert.equal((await h.db.exec(migration)).at(-1).rows[0].v278_ready, true);
  assert.equal((await h.db.exec(migration)).at(-1).rows[0].v278_ready, true);
  assert.equal((await h.rpc('sa', 'getSession')).build, '2.7.7', 'database-only update: the build number stays 2.7.7');
});

test('v2.7.8 QMS insights are identical to the old query, including the 300-site cap', async t => {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of upTo277) await h.db.exec(readFileSync('supabase/' + file + '.sql', 'utf8'));
  await h.db.query(`insert into wlf_private.qms_lifts(id,lift_id,project,address,delivery_date,motor_type,lift_type,system,controller_model,serials,parts,created_by,created_name,created_at,updated_at)
    select gen_random_uuid(),'L-'||g,'Project '||(g%40),'a',current_date,'Gearless','Passenger',(array['NICE3000+','MOT'])[1+(g%2)],'NICE-L-C','{}',
      (select jsonb_agg(jsonb_build_object('section','hw','grp','Group '||(k%3),'hardware','Item '||k,'spec','Spec '||((k+g)%4),'model','M'||k,'code','C'||k,'brand','B')) from generate_series(1,6) k),
      '${IDS.sa}','sa',date_trunc('month',now())+(g||' minutes')::interval,now()
    from generate_series(1,420) g`);   // 420 lifts share the same controller model: more than 300 sites
  const filters = [{}, {qmsScope: 'all'}];
  const before = [];
  for (const f of filters) before.push(await h.rpc('sa', 'getAdminInsights', [f]));
  assert.ok(before[1].qms.categories.some(c => c.models.some(m => m.sites.length === 300)), 'the 300 cap is exercised');
  await h.db.exec(migration);
  for (const [i, f] of filters.entries()) assert.deepEqual(await h.rpc('sa', 'getAdminInsights', [f]), before[i]);
});
