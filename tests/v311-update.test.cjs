const test = require('node:test');
const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const upTo = eval(readFileSync('tests/v297-update.test.cjs', 'utf8').match(/const upTo = (\[[^\]]*\]);/)[1].replace('...chain',
  '...' + JSON.stringify(eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]))));
const sql = f => readFileSync('supabase/' + f + '.sql', 'utf8');

test('v3.1.1 needs v3.1.0, adds the backup defaults, keeps saved values, reports its build', async t => {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of [...upTo, 'UPDATE_V297', 'UPDATE_V298', 'UPDATE_V299', 'UPDATE_V300', 'UPDATE_V310']) await h.db.exec(sql(file));
  // a value the Super Admin saved before this update must stay
  const before = (await h.rpc('sa', 'getSolarStandard', [])).standard;
  await h.rpc('sa', 'saveSolarStandard', [{standard: {...before, efficiency: 0.8}}]);
  const ready = (await h.db.exec(sql('UPDATE_V311'))).at(-1).rows[0];
  assert.deepEqual(ready, {v311_ready: true, backup_defaults_ready: true});
  await h.db.exec(sql('UPDATE_V311'));
  assert.equal((await h.rpc('sa', 'getSession', [])).build, '3.1.1');
  const std = (await h.rpc('sa', 'getSolarStandard', [])).standard;
  assert.equal(std.efficiency, 0.8, 'saved values kept');
  assert.deepEqual([std.backupHours, std.backupDuty, std.auxW, std.dod, std.inverterEff, std.motorEff, std.driveEff], [4, 15, 500, 80, 92, 90, 95]);
  const saved = await h.rpc('sa', 'saveSolarStandard', [{standard: {...std, backupHours: '8', backupDuty: 20}}]);
  assert.equal(saved.standard.backupHours, 8);
  await assert.rejects(h.rpc('sa', 'saveSolarStandard', [{standard: {...std, dod: 5}}]), /dod must be between/);
  await assert.rejects(h.rpc('sa', 'saveSolarStandard', [{standard: {...std, backupHours: undefined}}]), /Enter a number for backupHours/);
  const h2 = await makeDB();
  t.after(() => h2.close());
  await assert.rejects(h2.db.exec(sql('UPDATE_V311')), /apply UPDATE_V310.sql first/);
});

test('v3.1.1 battery for a backup time', () => {
  const S = require('../web/solar-standard.js');
  const r = S.compute(16);                        // 1 x 15 kW, 4 batteries by the standard
  const four = S.backup(r, 5.8, {hours: 4});
  assert.equal(four.avgKW, 1.52);                  // 5.8 / (0.9 x 0.95) x 15% + 0.5 kW
  assert.equal(four.batteries, 4, 'never fewer than the standard');
  assert.equal(four.extra, 0);
  assert.equal(four.standardHours, 9.9);
  const sixteen = S.backup(r, 5.8, {hours: 16});
  assert.deepEqual([sixteen.ahNeeded, sixteen.byEnergy, sixteen.batteries, sixteen.extra, sixteen.panels], [644, 7, 7, 3, 20]);
  const two = S.backup(S.compute(36), 14.3, {hours: 24, duty: 30});   // 3 x 15 kW: equal per inverter
  assert.equal(two.batteries % 3, 0);
  assert.ok(two.batteries >= 9);
  assert.throws(() => S.backup(r, '', {hours: 4}), /no power \(kW\)/);
  assert.throws(() => S.backup(r, 5.8, {hours: 0}), /backup time/);
  assert.throws(() => S.backup(S.compute(110), 38, {}), /No standard result/);
  const css = readFileSync('web/solar-standard.css', 'utf8');
  assert.match(css, /ss-bk-say/);
  assert.match(readFileSync('supabase/functions/wlf-maintenance/index.ts', 'utf8'), /EDGE_VERSION='3\.(1\.1|2\.0|3\.0|4\.0)'/);
});
