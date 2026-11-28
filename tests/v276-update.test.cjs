const test = require('node:test');
const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const migration = readFileSync('supabase/UPDATE_V276.sql', 'utf8');

test('v2.7.6 migration needs v2.7.5, is repeatable and reports the build', async t => {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274']) await h.db.exec(readFileSync('supabase/' + file + '.sql', 'utf8'));
  await assert.rejects(() => h.db.exec(migration), /apply UPDATE_V275\.sql/);
  await h.db.exec('rollback');   // PGlite keeps the failed BEGIN open; close it before the next script
  await h.db.exec(readFileSync('supabase/UPDATE_V275.sql', 'utf8'));
  assert.equal((await h.db.exec(migration)).at(-1).rows[0].v276_ready, true);
  assert.equal((await h.db.exec(migration)).at(-1).rows[0].v276_ready, true);
  assert.equal((await h.rpc('sa', 'getSession')).build, '2.7.6');
  const keys = (await h.db.query('select jsonb_path_query_array(wlf_private.catalog(), \'$[*].key\') k')).rows[0].k;
  assert.equal(keys.filter(k => k === 'calc:traffic').length, 1, 'the Traffic Calculation permission is still listed once');
});

test('v2.7.6 faster support queries return exactly what they returned before', async t => {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274', 'UPDATE_V275']) await h.db.exec(readFileSync('supabase/' + file + '.sql', 'utf8'));
  const perms = {user: ['support:aftersales:request'], other: ['support:commissioning:request', 'support:installation:request'], admin: ['support:aftersales:request', 'support:production:request'], rni: ['support:aftersales:request', 'support:commissioning:request', 'support:production:request'], rni2: ['support:aftersales:request']};
  for (const [k, p] of Object.entries(perms)) await h.db.query('update public.wlf_profiles set permissions=$2 where id=$1', [IDS[k], p]);
  await h.db.query(`insert into public.wlf_requests(id,category,status,created_by,assigned_to,solved_by,values,form_schema,reference,search_text,created_at,updated_at,deleted_at)
    select gen_random_uuid(),(array['aftersales','commissioning','installation','production','qc'])[1+(g%5)],(array['Solved','Pending','Received','Forwarded','Not Solved'])[1+(g%5+g/7)%5],
    (array[$1,$2,$3,$4]::uuid[])[1+(g%4)], case when g%3=0 then $5::uuid when g%3=1 then $6::uuid end, case when g%5=0 then $5::uuid end,
    jsonb_build_object('lift',(g%90)::text),'{"fields":[]}'::jsonb,'B-'||g,'lift '||(g%90),
    timestamp '2026-06-01'+(g||' hours')::interval, timestamp '2026-06-01'+((g*7)%500||' hours')::interval, case when g%41=0 then now() end from generate_series(1,400) g`,
    [IDS.user, IDS.other, IDS.admin, IDS.sa, IDS.rni, IDS.rni2]);
  await h.db.query(`insert into public.wlf_history(request_id,actor,action,comment) select id,$1,'receive','x' from public.wlf_requests where reference ~ '[13579]$'`, [IDS.rni]);
  const strip = x => JSON.parse(JSON.stringify(x, (k, v) => k === 'version' ? undefined : v));
  const calls = [];
  for (const who of ['sa', 'admin', 'rni', 'user', 'other']) {
    calls.push([who, 'getSupportSummary', []]);
    for (const c of ['aftersales', 'commissioning']) for (const f of [{}, {cursor: '25'}, {status: 'Pending'}, {query: 'lift 12'}, {engineer: 'rni@example.test'}]) calls.push([who, 'getSupportWorkspace', [{category: c, pageSize: 25, ...f}]]);
    if (who === 'sa' || who === 'rni') calls.push([who, 'getDashboardSupport', [{summaryOnly: true}]], [who, 'getSupportReport', [{}]]);
  }
  const run = async () => { const out = []; for (const [w, a, args] of calls) { try { out.push(strip(await h.rpc(w, a, args))); } catch (e) { out.push('ERR ' + e.message.split('\n')[0]); } } return out; };
  const before = await run();
  await h.db.exec(migration);
  const after = await run();
  calls.forEach((c, i) => assert.deepEqual(after[i], before[i], c.join(' ')));
  assert.ok(before.filter(x => typeof x !== 'string').length >= calls.length - 1, 'the calls really ran');
});
