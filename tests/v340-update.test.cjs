const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const upTo = eval(readFileSync('tests/v297-update.test.cjs', 'utf8').match(/const upTo = (\[[^\]]*\]);/)[1].replace('...chain',
  '...' + JSON.stringify(eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]))));
const sql = f => readFileSync('supabase/' + f + '.sql', 'utf8');
const op = () => crypto.randomUUID();

async function prepare(t, apply = true) {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of [...upTo, 'UPDATE_V297', 'UPDATE_V298', 'UPDATE_V299', 'UPDATE_V300', 'UPDATE_V310', 'UPDATE_V311']) await h.db.exec(sql(file));
  await h.db.query('alter table public.wlf_profiles disable trigger wlf_deletion_guard');
  for (const [who, emp, section] of [['sa', 'SA-1', 'R&I Electrical'], ['rni', 'RN-3', 'R&I Electrical'], ['user', 'US-5', 'Commissioning']])
    await h.db.query('update public.wlf_profiles set employee_id=$2, section=$3 where id=$1', [IDS[who], emp, section]);
  await h.db.query('alter table public.wlf_profiles enable trigger wlf_deletion_guard');
  await h.db.exec(sql('UPDATE_V320'));
  await h.db.exec(sql('UPDATE_V330'));
  const ready = apply ? (await h.db.exec(sql('UPDATE_V340'))).at(-1).rows[0] : null;
  return {h, ready};
}

test('v3.4.0 SQL needs v3.3.0, is repeatable and reports its build', async t => {
  const {h, ready} = await prepare(t);
  assert.deepEqual(ready, {v340_ready: true});
  await h.db.exec(sql('UPDATE_V340'));
  assert.equal((await h.rpc('sa', 'getSession', [])).build, '3.4.0');
  assert.equal((await h.db.query("select public.wlf_report_admin('status',$1,'{}') s", [IDS.sa])).rows[0].s.build, '3.4.0');
  const {h: h2} = await prepare(t, false);
  await h2.db.query("alter function wlf_private.rpc_before_v330(text,jsonb) rename to rpc_hidden");
  await assert.rejects(() => h2.db.exec(sql('UPDATE_V340')), /apply UPDATE_V330\.sql first/);
});

test('v3.4.0 quick access panel payload: remove and add are saved and logged; a stale revision is refused', async t => {
  const {h} = await prepare(t);
  const list = (await h.rpc('sa', 'listAppUsers')).users;
  const u = list.find(x => x.email === 'rni@example.test');
  const before = u.permissions.slice();
  assert.ok(before.length > 0);
  const removed = before[0], catalog = (await h.rpc('sa', 'listAppUsers')).catalog;
  const added = catalog.map(c => c.key).find(k => !before.includes(k) && /^tb:NICE900/.test(k)) || catalog.map(c => c.key).find(k => !before.includes(k));
  const payload = {email: u.email, accessRevision: Number(u.accessRevision || 0), name: u.name, empId: u.empId || '', section: u.section || '',
    superAdmin: false, status: u.status, permissions: [...before.filter(k => k !== removed), added]};
  const saved = await h.rpc('sa', 'saveAppUserAccess', [payload]);
  assert.ok(saved.permissions.includes(added));
  assert.ok(!saved.permissions.includes(removed));
  assert.equal(saved.section, u.section);
  assert.equal(saved.status, 'Approved');
  const log = await h.rpc('sa', 'getUserAccessLog', [{email: u.email}]);
  assert.deepEqual(log[0].changes.added, [added]);
  assert.deepEqual(log[0].changes.removed, [removed]);
  assert.ok(!log[0].changes.name && !log[0].changes.section, 'nothing else changes');
  const stale = await h.rpc('sa', 'saveAppUserAccess', [payload]).then(() => null, e => e);
  assert.ok(stale, 'old revision refused');
  assert.match(stale.message, /revision|changed|refresh|again/i);
  await assert.rejects(h.rpc('admin', 'saveAppUserAccess', [payload]));
});

test('v3.4.0 users by section counts', () => {
  global.window = {LiftCore: {sections: ['Sales', 'R&I Electrical', 'Production']}};
  const U = require('../web/user-sections.js');
  const users = [{status: 'Approved', section: 'R&I Electrical'}, {status: 'Approved', section: 'R&I Electrical'}, {status: 'Approved', section: 'Production'},
    {status: 'Pending', section: 'Sales'}, {status: 'Rejected', section: 'Sales'}, {status: 'Approved', section: ''}];
  assert.deepEqual(U._counts(users), [['All sections', 4], ['Sales', 0], ['R&I Electrical', 2], ['Production', 1], ['No section', 1], ['Pending', 1]]);
  assert.equal(U._usersOf(users, 'R&I Electrical').length, 2);
  assert.equal(U._usersOf(users, 'Pending').length, 1);
  assert.equal(U._usersOf(users, 'No section').length, 1);
  assert.equal(U._usersOf(users, 'Sales').length, 0, 'pending and rejected are not counted in a section');
});

test('v3.4.0 login page lists every module and the new features; files wired', () => {
  const html = readFileSync('web/index.html', 'utf8');
  for (const m of ['Lift History', 'Problem Analysis', 'Documents Links', 'Repair and Waste', 'Supplier Claim', 'Admin Panel', 'Announcements'])
    assert.equal((html.match(new RegExp('<span>' + m + '</span>', 'g')) || []).length, 2, m);
  assert.match(html, /NICE900 and NBSL G220 door inverters/);
  assert.match(html, /Walton Standard solar/);
  assert.ok(!/>new</i.test(html.slice(html.indexOf('class="feat"'), html.indexOf('class="credit"'))), 'no new tags');
  assert.match(html, /user-sections\.js/);
  assert.match(html, /user-sections\.css/);
  assert.match(readFileSync('scripts/build-pwa.mjs', 'utf8'), /'user-sections\.js','user-sections\.css'/);
  assert.match(readFileSync('web/live-workspace.js', 'utf8'), /WlfUserSections\.mount\(root,d,/);
  const js = readFileSync('web/user-sections.js', 'utf8');
  assert.match(js, /saveAppUserAccess/);
  assert.ok(!/innerHTML\s*=\s*[^;]*\$\{(u|x)\.(name|email)\}/.test(js), 'user text is escaped');
});
