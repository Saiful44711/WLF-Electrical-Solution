const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');
const C = require('../shared/access-core.js');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const migration = readFileSync('supabase/UPDATE_V280.sql', 'utf8');
const upTo278 = [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274', 'UPDATE_V275', 'UPDATE_V276', 'UPDATE_V277', 'UPDATE_V278'];

async function prepare(t) {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of upTo278) await h.db.exec(readFileSync('supabase/' + file + '.sql', 'utf8'));
  await h.db.query('alter table public.wlf_profiles disable trigger wlf_deletion_guard');
  for (const [who, emp, section] of [['sa', 'SA-1', 'R&I Electrical'], ['rni', 'RN-3', 'R&I Electrical'], ['rni2', 'RN-4', 'R&I Mechanical'], ['user', 'US-5', 'Commissioning'], ['admin', 'AD-2', 'Production']])
    await h.db.query('update public.wlf_profiles set employee_id=$2, section=$3 where id=$1', [IDS[who], emp, section]);
  await h.db.query('alter table public.wlf_profiles enable trigger wlf_deletion_guard');
  return h;
}
const give = (h, who, ...keys) => h.db.query('update public.wlf_profiles set permissions=array_cat(permissions,$2) where id=$1', [IDS[who], keys]);
async function request(h, who = 'user', overrides = {}) {
  const form = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).forms.commissioning;
  const values = Object.fromEntries(form.fields.filter(f => !f.autoFill && !f.dependsOn && f.type !== 'checkbox').map(f => [f.id,
    f.type === 'multi' ? f.options.slice(0, 1) : f.type === 'date' ? '2026-11-17' : f.type === 'number' ? '12' : f.options?.[0] || 'Fixture']));
  return (await h.rpc(who, 'createSupportRequest', [{category: 'commissioning', formRevision: form.revision, values: {...values, controller: 'NICE3000+', controller_model: 'NICE3000+ 11 kW', problem_category: 'MOTCUBE drive error', problem_sub: 'H6', ...overrides}, mutationId: crypto.randomUUID()}])).ticket;
}
const lift = (extra = {}) => ({id: crypto.randomUUID(), liftId: 'L-100', project: 'Eden Tower', address: 'Dhaka', deliveryDate: '2026-11-25',
  motorType: 'Gearless', liftType: 'Passenger', system: 'MOT', controllerModel: 'MOT 7.5 kW',
  serials: {motor: 'M', encoder: 'E', drive: 'D-1', ups: 'U', cartop: 'C', cop: 'P', copDisplay: 'X'},
  selection: {inputs: {capacity: 1000}, categories: [{title: 'Selected Motor Data', items: [{label: 'Motor Model', value: 'MCK'}]}]}, items: [], ...extra});

test('v2.8.0 migration needs v2.7.7, is repeatable, reports the build and fixes the permission list', async t => {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of upTo278.slice(0, -2)) await h.db.exec(readFileSync('supabase/' + file + '.sql', 'utf8'));
  await assert.rejects(() => h.db.exec(migration), /apply UPDATE_V277\.sql/);
  await h.db.exec('rollback');
  for (const file of ['UPDATE_V277', 'UPDATE_V278']) await h.db.exec(readFileSync('supabase/' + file + '.sql', 'utf8'));
  await give(h, 'rni', 'qms:components');
  assert.equal((await h.db.exec(migration)).at(-1).rows[0].v280_ready, true);
  assert.equal((await h.db.exec(migration)).at(-1).rows[0].v280_ready, true);
  assert.equal((await h.rpc('sa', 'getSession')).build, '2.8.0');
  const keys = (await h.rpc('sa', 'listAppUsers')).permissionCatalog ?? (await h.db.query('select wlf_private.catalog() c')).rows[0].c;
  const catalog = Array.isArray(keys) ? keys : keys.options || [];
  assert.ok(catalog.some(x => x.key === 'qms:view'), 'new permission exists');
  assert.ok(!catalog.some(x => x.key === 'dashboard'), 'the legacy Dashboard tick is gone');
  assert.ok(!JSON.stringify(catalog).includes('Hardware Catalogue'), 'renamed to Hardware Database');
  const perms = (await h.db.query('select permissions from public.wlf_profiles where id=$1', [IDS.rni])).rows[0].permissions;
  assert.ok(perms.includes('qms:view') && perms.includes('qms:components'), 'existing QMS users keep both');
  const user = (await h.db.query('select permissions from public.wlf_profiles where id=$1', [IDS.user])).rows[0].permissions;
  assert.ok(!user.includes('dashboard'));
});

test('v2.8.0 R&I returns a request to the requester, who corrects and resubmits it', async t => {
  const h = await prepare(t);
  await h.db.exec(migration);
  const ticket = await request(h, 'user', {project: 'Wrong project'});
  const op = () => crypto.randomUUID();
  await assert.rejects(h.rpc('user', 'returnSupportRequest', [{id: ticket.id, revision: ticket.revision, comment: 'x', mutationId: op()}]), /Only an R&I/);
  await assert.rejects(h.rpc('rni', 'returnSupportRequest', [{id: ticket.id, revision: ticket.revision, comment: '  ', mutationId: op()}]), /Write what/);
  const returned = await h.rpc('rni', 'returnSupportRequest', [{id: ticket.id, revision: ticket.revision, comment: 'Project name is wrong', mutationId: op()}]);
  assert.equal(returned.ticket.status, 'Forwarded');
  assert.equal(returned.ticket.assignedTo, returned.ticket.createdBy);
  assert.equal(returned.ticket.history.at(-1).action, 'return');
  assert.equal(returned.ticket.history.at(-1).comment, 'Project name is wrong');
  await assert.rejects(h.rpc('rni', 'returnSupportRequest', [{id: ticket.id, revision: returned.revision, comment: 'again', mutationId: op()}]), /Only a Pending request/);
  await assert.rejects(h.rpc('other', 'resubmitSupportRequest', [{id: ticket.id, revision: returned.revision, values: ticket.values, mutationId: op()}]), /not found|Only the person/);
  const mutation = op();
  const fixed = await h.rpc('user', 'resubmitSupportRequest', [{id: ticket.id, revision: returned.revision, values: {...ticket.values, project: 'Right project'}, mutationId: mutation}]);
  assert.equal(fixed.ticket.status, 'Pending');
  assert.ok(!fixed.ticket.assignedTo);
  assert.equal(fixed.ticket.values.project, 'Right project');
  assert.equal(fixed.ticket.reference, ticket.reference, 'same request, same reference');
  assert.deepEqual(fixed.ticket.history.map(x => x.action).slice(-2), ['return', 'resubmit']);
  const again = await h.rpc('user', 'resubmitSupportRequest', [{id: ticket.id, revision: returned.revision, values: {...ticket.values, project: 'Right project'}, mutationId: mutation}]);
  assert.equal(again.duplicate, true, 'a retry does not repeat the change');
  await assert.rejects(h.rpc('user', 'resubmitSupportRequest', [{id: ticket.id, revision: fixed.revision, values: ticket.values, mutationId: op()}]), /not been returned/);
  // after Received, R&I can still return it
  const received = (await h.rpc('rni', 'transitionSupportRequest', [{id: ticket.id, revision: fixed.revision, action: 'receive', mutationId: op()}])).ticket;
  const back = await h.rpc('rni', 'returnSupportRequest', [{id: ticket.id, revision: received.revision, comment: 'Need the photo', mutationId: op()}]);
  assert.equal(back.ticket.status, 'Forwarded');
  await assert.rejects(h.rpc('rni2', 'returnSupportRequest', [{id: ticket.id, revision: back.revision, comment: 'x', mutationId: op()}]), /Only a Pending request/);
  assert.equal(C.apiCan({role: 'R&I', status: 'Approved'}, 'returnSupportRequest'), true);
});

test('v2.8.0 QMS: view and input are separate permissions; extra fields; AVR / Paid N/A rules', async t => {
  const h = await prepare(t);
  await h.db.exec(migration);
  await h.db.query('update public.wlf_profiles set permissions=array_remove(permissions,$2) where id=$1', [IDS.rni, 'qms:view']);
  await give(h, 'rni', 'qms:components');
  await give(h, 'user', 'qms:view');
  const rows = (await h.rpc('sa', 'getCatalogue')).rows.filter(r => r.model === 'MOT 7.5 kW' && r.itemCode);
  const items = rows.slice(0, 2).map(r => ({catalogueId: r.id, section: 'control'}));
  // input only: can save, cannot read saved lifts
  await assert.rejects(h.rpc('rni', 'getQmsLifts', [{}]), /view permission/);
  const field = (await h.rpc('sa', 'saveQmsField', [{label: 'Site engineer', kind: 'text', required: false}]));
  assert.equal(field.length, 1);
  await assert.rejects(h.rpc('rni', 'saveQmsField', [{label: 'X', kind: 'text'}]), /Only the Super Admin/);
  const fid = field[0].id;
  assert.equal((await h.rpc('rni', 'getQmsFields')).length, 1);
  // AVR / paid rules apply when the new form sends "extra"
  await assert.rejects(h.rpc('rni', 'saveQmsLift', [lift({items, extra: {fields: {}, avrNa: false, paidNa: true}})]), /Select the AVR model/);
  await assert.rejects(h.rpc('rni', 'saveQmsLift', [lift({items, extra: {fields: {}, avrNa: true, paidNa: false}})]), /at least one paid feature/);
  const saved = await h.rpc('rni', 'saveQmsLift', [lift({items, extra: {fields: {[fid]: 'Rahim', 'not-a-field': 'x'}, avrNa: true, paidNa: true}})]);
  assert.equal(saved.extra.avrNa, true);
  assert.equal(saved.extra.paidNa, true);
  assert.deepEqual(saved.extra.rows.map(x => [x.label, x.value]), [['Site engineer', 'Rahim']]);
  // view only: can read, cannot input
  const list = await h.rpc('user', 'getQmsLifts', [{}]);
  assert.equal(list.rows.length, 1);
  const detail = await h.rpc('user', 'getQmsLift', [{id: saved.id}]);
  assert.equal(detail.extra.avrNa, true);
  assert.deepEqual(detail.extra.rows[0], {id: fid, label: 'Site engineer', value: 'Rahim'});
  assert.ok((await h.rpc('user', 'getCatalogue', [{}])).rows.length > 0, 'the database loads for a viewer');
  await assert.rejects(h.rpc('other', 'getQmsLifts', [{}]), /view permission/);
  await assert.rejects(h.rpc('user', 'saveQmsLift', [lift({id: crypto.randomUUID(), liftId: 'L-2', items, extra: {fields: {}, avrNa: true, paidNa: true}})]), /QMS access required|permission/);
  await assert.rejects(h.rpc('user', 'saveQmsComponent', [{}]), /./);
  // a required extra field must be filled; a deleted field leaves the form but old values keep their label
  await h.rpc('sa', 'saveQmsField', [{label: 'Contract no', kind: 'select', options: ['A', 'B'], required: true}]);
  await assert.rejects(h.rpc('rni', 'saveQmsLift', [lift({id: crypto.randomUUID(), liftId: 'L-3', items, extra: {fields: {}, avrNa: true, paidNa: true}})]), /Contract no/);
  await h.rpc('sa', 'deleteQmsField', [{id: fid}]);
  assert.equal((await h.rpc('rni', 'getQmsFields')).length, 1);
  assert.equal((await h.rpc('user', 'getQmsLift', [{id: saved.id}])).extra.rows.length, 1);
  // old clients (no "extra") still save
  assert.ok(await h.rpc('sa', 'saveQmsLift', [lift({id: crypto.randomUUID(), liftId: 'L-4', items})]));
  assert.equal(C.apiCan({role: 'User', status: 'Approved', permissions: ['qms:view'], workspaceUpdate: true}, 'getQmsLifts'), true);
  assert.equal(C.apiCan({role: 'User', status: 'Approved', permissions: ['qms:view'], workspaceUpdate: true}, 'saveQmsLift'), false);
  assert.equal(C.apiCan({role: 'User', status: 'Approved', permissions: ['qms:components'], workspaceUpdate: true}, 'getQmsLifts'), false);
});

test('v2.8.0 Damage Demand keeps the catalogue price of catalogue items', async t => {
  const h = await prepare(t);
  await h.db.exec(migration);
  const part = (await h.rpc('sa', 'getCatalogue')).rows.find(r => r.model === 'NICE3000+ 11 kW' && r.itemCode === '522404');
  await h.rpc('sa', 'saveCatalogueRow', [{...part, value: 1234.5}]);
  const original = await request(h, 'user', {project: 'Bayside', lift: '777'});
  const received = (await h.rpc('rni', 'transitionSupportRequest', [{id: original.id, revision: original.revision, action: 'receive', mutationId: crypto.randomUUID()}])).ticket;
  await give(h, 'rni', 'damage:demand');
  const base = {id: received.id, revision: received.revision, operation: crypto.randomUUID(), quantity: '2', durationMinutes: '5', solutionStatement: 'Replace the card.'};
  await h.rpc('rni', 'createDamageDemand', [{...base, catalogId: part.id}]);
  const shown = (await h.rpc('rni', 'getDamageDemands', [{}])).rows[0];
  assert.equal(Number(shown.itemPrice), 1234.5);
  const fresh = (await h.rpc('sa', 'getCatalogue')).rows.find(r => r.id === part.id);
  await h.rpc('sa', 'saveCatalogueRow', [{...fresh, value: 999}]);
  assert.equal(Number((await h.rpc('rni', 'getDamageDemands', [{}])).rows[0].itemPrice), 1234.5, 'the price at the time of the demand is kept');
  assert.equal((await h.rpc('rni', 'getDamageDemand', [{id: received.id}])).itemPrice, shown.itemPrice);
});
