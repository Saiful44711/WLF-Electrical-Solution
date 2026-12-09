const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const upTo = eval(readFileSync('tests/v297-update.test.cjs', 'utf8').match(/const upTo = (\[[^\]]*\]);/)[1]);
const sql = f => readFileSync('supabase/' + f + '.sql', 'utf8');

async function prepare(t) {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of [...upTo, 'UPDATE_V297']) await h.db.exec(sql(file));
  const ready = (await h.db.exec(sql('UPDATE_V298'))).at(-1).rows[0];
  return {h, ready};
}
const tick = (h, who, keys) => h.db.query('update public.wlf_profiles set permissions=permissions||$2::text[] where id=$1', [IDS[who], keys]);
const lift = (liftId, extra = {}) => ({id: crypto.randomUUID(), revision: 0, liftId, brakeVoltage: '110 V DC', project: 'Draft Tower', address: 'Dhaka',
  deliveryDate: '2026-12-01', motorType: 'Gearless', liftType: 'Passenger', system: 'MOT', controllerModel: 'MOT 11 kW',
  serials: {motor: 'M', encoder: 'E', drive: 'D-1', ups: 'U', cartop: 'C', cop: 'P', copDisplay: 'X'}, selection: null, items: [],
  extra: {fields: {}, avrNa: true, paidNa: true, panelBy: 'Rahim', brakeVoltage: '110 V DC'}, ...extra});

test('v2.9.8 needs v2.9.7, is repeatable and reports its build', async t => {
  const {h, ready} = await prepare(t);
  assert.deepEqual(ready, {v298_ready: true, qms_drafts_ready: true});
  await h.db.exec(sql('UPDATE_V298'));
  assert.equal((await h.rpc('sa', 'getSession', [])).build, '2.9.8');
  const h2 = await makeDB();
  t.after(() => h2.close());
  await assert.rejects(h2.db.exec(sql('UPDATE_V298')), /apply UPDATE_V297.sql first/);
});

test('v2.9.8 QMS drafts: one per Lift ID, shared by QMS Input users, removed on the final save, no serial number', async t => {
  const {h} = await prepare(t);
  await tick(h, 'rni', ['qms:components', 'qms:view', 'qms:serials']);
  await tick(h, 'rni2', ['qms:components']);          // QMS Input, but may not see serial numbers

  await assert.rejects(h.rpc('user', 'saveQmsDraft', [{liftId: 'D-1', data: {}}]), /QMS access required/);
  await assert.rejects(h.rpc('rni', 'saveQmsDraft', [{liftId: '  ', data: {}}]), /Enter the Lift ID first/);

  const first = await h.rpc('rni', 'saveQmsDraft', [{liftId: 'D-1', project: 'Draft Tower', data: {liftId: 'D-1', project: 'Draft Tower', motorType: 'Gearless', serials: {motor: 'MOT-77'}}}]);
  assert.equal(first.revision, 1);
  assert.equal(first.liftId, 'D-1');
  assert.equal(first.old, false);

  // the same Lift ID cannot get a second draft; the message names the existing one
  await assert.rejects(h.rpc('rni2', 'saveQmsDraft', [{liftId: 'd-1 ', data: {}}]), new RegExp('DRAFT_EXISTS:' + first.id));

  // another QMS Input user opens and continues it; serial numbers stay hidden from them but are kept
  const opened = await h.rpc('rni2', 'getQmsDraft', [{id: first.id}]);
  assert.equal(opened.serialsHidden, true);
  assert.deepEqual(opened.serials, {});
  assert.equal(opened.data.motorType, 'Gearless');
  const second = await h.rpc('rni2', 'saveQmsDraft', [{id: first.id, revision: opened.revision, liftId: 'D-1', project: 'Draft Tower',
    data: {...opened.data, liftType: 'Passenger', serials: {encoder: 'ENC-5'}}}]);
  assert.equal(second.revision, 2);
  assert.equal(second.updatedName.length > 0, true);
  const full = await h.rpc('rni', 'getQmsDraft', [{id: first.id}]);
  assert.deepEqual(full.serials, {motor: 'MOT-77', encoder: 'ENC-5'}, 'hidden serials kept, new ones added');
  assert.equal(full.data.liftType, 'Passenger');
  assert.equal(full.data.serials, undefined, 'serials are kept apart from the form data');

  // an old copy cannot overwrite a newer save
  await assert.rejects(h.rpc('rni', 'saveQmsDraft', [{id: first.id, revision: 1, liftId: 'D-1', data: {}}]), /CONFLICT/);

  const list = await h.rpc('rni', 'getQmsDrafts', [{}]);
  assert.equal(list.rows.length, 1);
  assert.equal(list.canDelete, false);
  assert.equal(list.rows[0].data, undefined, 'the list does not carry the form data');

  // drafts are not lift records: not in QMS Data
  assert.equal((await h.rpc('rni', 'getQmsLifts', [{liftId: 'D-1'}])).rows.length, 0);

  // final save by the user who cannot see serials: the draft's serial numbers go into the record, then the draft is gone
  const saved = await h.rpc('rni2', 'saveQmsLift', [lift('D-1', {draftId: first.id, serials: {drive: 'D-1', ups: 'U', cartop: 'C', cop: 'P', copDisplay: 'X'}})]);
  assert.ok(saved.qmsSerial, 'one serial number on the final save');
  assert.equal((await h.rpc('rni', 'getQmsDrafts', [{}])).rows.length, 0, 'draft removed');
  const rec = await h.rpc('rni', 'getQmsLift', [{id: saved.id}]);
  assert.equal(rec.serials.motor, 'MOT-77');
  assert.equal(rec.serials.encoder, 'ENC-5');
  assert.equal(rec.history.length, 1, 'draft saves leave no history; the record starts with "created"');

  // a saved Lift ID cannot get a draft
  await assert.rejects(h.rpc('rni', 'saveQmsDraft', [{liftId: 'D-1', data: {}}]), /already saved as a lift record/);
});

test('v2.9.8 QMS drafts: a direct save removes the draft of that Lift ID; only the Super Admin deletes; 30 days marks red', async t => {
  const {h} = await prepare(t);
  await tick(h, 'rni', ['qms:components', 'qms:view', 'qms:serials']);
  const d = await h.rpc('rni', 'saveQmsDraft', [{liftId: 'D-2', data: {liftId: 'D-2'}}]);
  await h.rpc('rni', 'saveQmsLift', [lift('D-2', {serials: {motor: 'M', encoder: 'E', drive: 'D-1', ups: 'U', cartop: 'C', cop: 'P', copDisplay: 'X'}})]);
  assert.equal((await h.rpc('rni', 'getQmsDrafts', [{}])).rows.length, 0, 'saving the lift without the draft also clears it');

  const old = await h.rpc('rni', 'saveQmsDraft', [{liftId: 'D-3', data: {}}]);
  await h.db.query("update wlf_private.qms_drafts set created_at=now()-interval '31 days' where id=$1", [old.id]);
  const row = (await h.rpc('sa', 'getQmsDrafts', [{}])).rows[0];
  assert.equal(row.old, true);
  assert.equal(row.ageDays, 31);
  await assert.rejects(h.rpc('rni', 'deleteQmsDraft', [{id: old.id}]), /Only the Super Admin/);
  assert.equal((await h.rpc('sa', 'getQmsDrafts', [{}])).canDelete, true);
  await h.rpc('sa', 'deleteQmsDraft', [{id: old.id}]);
  assert.equal((await h.rpc('sa', 'getQmsDrafts', [{}])).rows.length, 0);
  const log = (await h.rpc('sa', 'getAdminLog', [{}])).rows.find(x => x.action === 'deleteQmsDraft');
  assert.ok(log, 'the delete is in the Super Admin action log');
  assert.equal(d.liftId, 'D-2');
});

test('v2.9.8 access list and front end', async () => {
  const core = readFileSync('shared/access-core.js', 'utf8');
  for (const a of ['getQmsDrafts', 'getQmsDraft', 'saveQmsDraft', 'deleteQmsDraft']) assert.ok(core.includes("'" + a + "'"), a);
  const js = readFileSync('web/hardware.js', 'utf8');
  for (const s of ['qmsDraftSave', 'getQmsDrafts', 'saveQmsDraft', 'deleteQmsDraft', 'draftId: record ? undefined : draft.draftId']) assert.ok(js.includes(s), s);
  const {transformSync} = require('esbuild');
  transformSync(js);
  assert.match(readFileSync('supabase/functions/wlf-maintenance/index.ts', 'utf8'), /EDGE_VERSION='2\.9\.8'/);
  assert.match(readFileSync('package.json', 'utf8'), /"version": "2\.9\.8"/);
});
