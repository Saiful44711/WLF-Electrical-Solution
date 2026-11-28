const test = require('node:test');
const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const migration = readFileSync('supabase/UPDATE_V275.sql', 'utf8');

test('v2.7.5 migration is repeatable, adds the Traffic Calculation permission and reports the build', async t => {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274']) await h.db.exec(readFileSync('supabase/' + file + '.sql', 'utf8'));
  await h.db.query("update public.wlf_profiles set permissions=array_append(permissions,'calc:travel') where id=$1", [IDS.user]);
  const results = await h.db.exec(migration);
  assert.equal(results.at(-1).rows[0].v275_ready, true);
  assert.equal((await h.db.exec(migration)).at(-1).rows[0].v275_ready, true);
  assert.equal((await h.rpc('sa', 'getSession')).build, '2.7.5');
  const keys = (await h.db.query('select jsonb_path_query_array(wlf_private.catalog(), \'$[*].key\') k')).rows[0].k;
  assert.equal(keys.filter(k => k === 'calc:traffic').length, 1, 'listed once');
  const has = async who => (await h.db.query("select 'calc:traffic'=any(permissions) as p from public.wlf_profiles where id=$1", [IDS[who]])).rows[0].p;
  assert.equal(await has('user'), true, 'a person with Travel Time gets Traffic Calculation');
});

test('the scanned QR text gives the serial number when the label names it', () => {
  const src = readFileSync('web/hardware.js', 'utf8');
  const body = src.slice(src.indexOf('function serialFromScan(raw)'), src.indexOf('function putScanned'));
  const serialFromScan = new Function(body + '; return serialFromScan;')();
  assert.equal(serialFromScan('23210012/016'), '23210012/016');
  assert.equal(serialFromScan('https://example.com/p?sn=23210012%2F016&x=1'), '23210012/016');
  assert.equal(serialFromScan('{"type":"SM500","serial":"23210012/016"}'), '23210012/016');
  assert.equal(serialFromScan('Type: SM500.16AL-B-24\nS/N: 23210012/016\nDate: 30.06.2023'), '23210012/016');
  assert.equal(serialFromScan('Serial No = 777; Type=X'), '777');
  assert.equal(serialFromScan('  plain-123  '), 'plain-123');
});
