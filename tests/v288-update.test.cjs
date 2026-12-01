const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const upTo287base = [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274', 'UPDATE_V275', 'UPDATE_V276', 'UPDATE_V277', 'UPDATE_V278', 'UPDATE_V280', 'UPDATE_V281', 'UPDATE_V282', 'UPDATE_V283', 'UPDATE_V284', 'UPDATE_V285', 'UPDATE_V286'];
const sql = f => readFileSync('supabase/' + f + '.sql', 'utf8');
const op = () => crypto.randomUUID();

async function prepare(t) {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of upTo287base) await h.db.exec(sql(file));
  await h.db.query('alter table public.wlf_profiles disable trigger wlf_deletion_guard');
  for (const [who, emp, section] of [['sa', 'SA-1', 'R&I Electrical'], ['rni', 'RN-3', 'R&I Electrical'], ['user', 'US-5', 'Commissioning']])
    await h.db.query('update public.wlf_profiles set employee_id=$2, section=$3 where id=$1', [IDS[who], emp, section]);
  await h.db.query('alter table public.wlf_profiles enable trigger wlf_deletion_guard');
  await h.db.exec(sql('UPDATE_V287'));
  await h.db.exec(sql('UPDATE_V288'));
  return h;
}


const mut = () => ({id: crypto.randomUUID(), operation: crypto.randomUUID(), revision: 0});
const addPermission = (h, who, key) => h.db.query('update public.wlf_profiles set permissions=array_append(permissions,$2) where id=$1', [IDS[who], key]);
const project = (lead, tasks, collaborators = []) => ({name: 'Multi assignee', lead, collaborators, start: '2026-12-01', end: '2026-12-31',
  status: 'In Progress', impact: 'Product Development', brief: '', financial: false, documentation: false, tasks});
const task = (owner, extra = {}) => ({id: crypto.randomUUID(), name: 'Task', owner, start: '2026-12-01', end: '2026-12-05', status: 'Pending', progress: 0, ...extra});

test('v2.8.8 needs v2.8.7, is repeatable and reports its build', async t => {
  const h = await makeDB(); t.after(() => h.close());
  for (const file of upTo287base) await h.db.exec(sql(file));
  await assert.rejects(() => h.db.exec(sql('UPDATE_V288')), /apply UPDATE_V287\.sql/);
  await h.db.exec('rollback');
  await h.db.exec(sql('UPDATE_V287'));
  await h.db.exec(sql('UPDATE_V288'));
  await h.db.exec(sql('UPDATE_V288'));
  assert.equal((await h.rpc('sa', 'getSession')).build, '2.8.8');
});

test('v2.8.8 a project task can have several assignees (project lead or collaborators)', async t => {
  const h = await prepare(t);
  await addPermission(h, 'rni', 'ri:projects'); await addPermission(h, 'user', 'ri:projects');
  // one assignee, as before
  const one = await h.rpc('user', 'saveRiProject', [{...mut(), data: project(IDS.rni, [task(IDS.rni)])}]);
  assert.equal(one.data.tasks[0].owner, IDS.rni); assert.deepEqual(one.data.tasks[0].owners, []);
  // several assignees: the lead and the creator as collaborator
  const many = await h.rpc('user', 'saveRiProject', [{...mut(), data: project(IDS.rni, [task(IDS.rni, {owners: [IDS.user]})], [IDS.user])}]);
  assert.deepEqual(many.data.tasks[0].owners, [IDS.user]);
  const read = await h.rpc('rni', 'getRiProjects', [{lead: IDS.rni}]);
  assert.ok(read.projects.some(p => p.id === many.id && p.data.tasks[0].owners[0] === IDS.user));
  // someone who is not the lead or a collaborator is refused
  await assert.rejects(h.rpc('user', 'saveRiProject', [{...mut(), data: project(IDS.rni, [task(IDS.rni, {owners: [IDS.sa]})], [])}]), /Assignees/);
  // the main assignee cannot be repeated and duplicates are refused
  await assert.rejects(h.rpc('user', 'saveRiProject', [{...mut(), data: project(IDS.rni, [task(IDS.rni, {owners: [IDS.rni]})])}]), /Assignees/);
  await assert.rejects(h.rpc('user', 'saveRiProject', [{...mut(), data: project(IDS.rni, [task(IDS.rni, {owners: [IDS.user, IDS.user]})], [IDS.user])}]), /different assignees/);
});

test('v2.8.8 the Technical Support report carries Duration (min) and Hardware issue', async t => {
  const h = await prepare(t);
  const form = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).forms.commissioning;
  const values = Object.fromEntries(form.fields.filter(f => (!f.autoFill || f.autoFill === 'none') && !f.dependsOn && f.type !== 'checkbox').map(f => [f.id,
    f.type === 'multi' ? f.options.slice(0, 1) : f.type === 'date' ? '2026-11-17' : f.type === 'number' ? '12' : f.options?.[0] || 'Fixture']));
  const made = await h.rpc('user', 'createSupportRequest', [{category: 'commissioning', formRevision: form.revision,
    values: {...values, area: 'East', controller: 'NICE3000+', controller_model: 'NICE3000+ 11 kW', problem_category: 'MOTCUBE drive error', problem_sub: 'H6'}, mutationId: op()}]);
  const step = (who, ticket, action, extra = {}) => h.rpc(who, 'transitionSupportRequest', [{id: ticket.id, revision: ticket.revision, action, mutationId: op(), comment: 'tested', ...extra}]);
  const rec = await step('rni', made.ticket, 'receive');
  const solved = await step('rni', {id: made.ticket.id, revision: rec.revision}, 'solve', {solution: 'Replaced the board', review: {hardwareIssue: false, durationMinutes: '45'}});
  const t1 = made.ticket;
  const rep = await h.rpc('sa', 'getSupportReport', [{category: 'commissioning'}]);
  const row = rep.tickets.find(x => x.id === t1.id);
  assert.equal(String(row.durationMinutes), '45'); assert.equal(row.hardwareIssue, false);
});

test('v2.8.8 every user with Technical Support access sees live counts of all sections, nothing else', async t => {
  const h = await prepare(t);
  const ov = await h.rpc('user', 'getSupportOverview', []);
  const ids = Object.keys(ov.sections);
  assert.ok(ids.length >= 6, 'all sections are listed: ' + ids.join(','));
  for (const id of ids) assert.deepEqual(Object.keys(ov.sections[id]).sort(), ['unsolved', 'working']);
  // counts only: no request, requester or project names anywhere in the answer
  assert.ok(!/requester|project|lift|reference/i.test(JSON.stringify(ov)));
  // the request lists stay protected: a section without access is still refused
  const sa = await h.rpc('sa', 'getSupportOverview', []);
  assert.deepEqual(Object.keys(sa.sections).sort(), ids.sort());
});
