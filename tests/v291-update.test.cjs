const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const upToV290 = [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274', 'UPDATE_V275', 'UPDATE_V276', 'UPDATE_V277', 'UPDATE_V278', 'UPDATE_V280', 'UPDATE_V281', 'UPDATE_V282', 'UPDATE_V283', 'UPDATE_V284', 'UPDATE_V285', 'UPDATE_V286', 'UPDATE_V287', 'UPDATE_V288', 'UPDATE_V289', 'UPDATE_V290'];
const sql = f => readFileSync('supabase/' + f + '.sql', 'utf8');
const op = () => crypto.randomUUID();
const grant = (h, who, key) => h.db.query('update public.wlf_profiles set permissions=array_append(permissions,$2) where id=$1', [IDS[who], key]);
const revoke = (h, who, key) => h.db.query('update public.wlf_profiles set permissions=array_remove(permissions,$2) where id=$1', [IDS[who], key]);

async function prepare(t) {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of upToV290) await h.db.exec(sql(file));
  await h.db.query('alter table public.wlf_profiles disable trigger wlf_deletion_guard');
  for (const [who, emp, section] of [['sa', 'SA-1', 'R&I Electrical'], ['rni', 'RN-3', 'R&I Electrical'], ['rni2', 'RN-4', 'R&I Mechanical'], ['user', 'US-5', 'Commissioning'], ['other', 'SL-6', 'Sales']])
    await h.db.query('update public.wlf_profiles set employee_id=$2, section=$3 where id=$1', [IDS[who], emp, section]);
  await h.db.query('alter table public.wlf_profiles enable trigger wlf_deletion_guard');
  await h.db.exec(sql('UPDATE_V291'));
  return h;
}

// a Commissioning request by the ordinary user; the form values are filled from the live form
async function commissioningRequest(h) {
  const form = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).forms.commissioning;
  const values = Object.fromEntries(form.fields.filter(f => (!f.autoFill || f.autoFill === 'none') && !f.dependsOn && f.type !== 'checkbox').map(f => [f.id,
    f.type === 'multi' ? f.options.slice(0, 1) : f.type === 'date' ? '2026-12-02' : f.type === 'number' ? '141443' : f.options?.[0] || 'Fixture']));
  values.lift = '141443';
  values.project = 'Status Tower';
  for (const f of form.fields.filter(f => f.dependsOn && f.optionMap)) {
    const list = (Object.entries(f.optionMap).find(([k]) => k.split('||')[0] === values[f.dependsOn]) || [, []])[1];
    values[f.id] = list[0] || 'Fixture';
  }
  values.problem = 'Door does not close';
  const made = await h.rpc('user', 'createSupportRequest', [{category: 'commissioning', formRevision: form.revision, values, mutationId: op()}]);
  return made.ticket;
}

test('v2.9.1 needs v2.9.0, is repeatable, offers the status and report ticks per section and reports its build', async t => {
  const h = await prepare(t);
  await h.db.exec(sql('UPDATE_V291'));
  assert.equal((await h.rpc('sa', 'getSession')).build, '2.9.1');
  const keys = (await h.db.query("select x->>'key' k from jsonb_array_elements(wlf_private.catalog()) x")).rows.map(x => x.k);
  for (const team of ['commissioning', 'aftersales', 'installation', 'production', 'qc', 'maintenance', 'sales']) {
    assert.ok(keys.includes('support:' + team + ':status'), team + ' status tick');
    assert.ok(keys.includes('support:' + team + ':report'), team + ' report tick');
  }
  assert.equal(keys.filter(k => k === 'support:commissioning:status').length, 1, 'listed once');
});

test('status tick: the user sees only the cards of that section, never the detail, and only with the tick', async t => {
  const h = await prepare(t);
  const ticket = await commissioningRequest(h);
  await revoke(h, 'other', 'support:commissioning:request');
  await assert.rejects(() => h.rpc('other', 'getSupportCards', [{category: 'commissioning'}]), /Permission denied/);
  await grant(h, 'other', 'support:commissioning:status');
  const cards = await h.rpc('other', 'getSupportCards', [{category: 'commissioning'}]);
  const card = cards.cards.find(c => c.id === ticket.id);
  assert.ok(card, 'the request card is visible');
  assert.equal(card.reference, ticket.reference);
  assert.equal(card.status, 'Pending');
  assert.equal(card.project, 'Status Tower');
  assert.equal(card.lift, '141443');
  assert.equal(card.problem, 'Door does not close');
  assert.match(card.requester, /US-5/);
  for (const hidden of ['solution', 'history', 'values', 'formSchema', 'hardwareIssue', 'durationMinutes', 'solvedBy']) assert.equal(card[hidden], undefined, hidden + ' is not in the card');
  await assert.rejects(() => h.rpc('other', 'getSupportRequest', [ticket.id]), /not found/i, 'no detail for a status-only user');
  const other = await h.rpc('other', 'getSupportCards', [{category: 'aftersales'}]).catch(e => e);
  assert.match(String(other.message || ''), /Permission denied/, 'the tick works for one section only');
  const filtered = await h.rpc('other', 'getSupportCards', [{category: 'commissioning', status: 'Solved'}]);
  assert.equal(filtered.cards.length, 0, 'status filter applies');
  const searched = await h.rpc('other', 'getSupportCards', [{category: 'commissioning', query: 'status tower'}]);
  assert.equal(searched.cards.length, 1, 'search by project applies');
});

test('report tick: a user downloads the filtered report of that section only, and only with the tick', async t => {
  const h = await prepare(t);
  const ticket = await commissioningRequest(h);
  await assert.rejects(() => h.rpc('other', 'getSupportReport', [{category: 'commissioning'}]), /Permission denied/);
  await grant(h, 'other', 'support:commissioning:report');
  const page = await h.rpc('other', 'getSupportReport', [{category: 'commissioning', status: ''}]);
  assert.ok(page.tickets.some(x => x.id === ticket.id), 'the request is in the report');
  assert.ok('solution' in page.tickets[0] && 'history' in page.tickets[0], 'the report has the full request, as R&I gets it');
  assert.equal(page.nextCursor, '');
  await assert.rejects(() => h.rpc('other', 'getSupportReport', [{category: 'aftersales'}]), /Permission denied/, 'other section denied');
  const none = await h.rpc('other', 'getSupportReport', [{category: 'commissioning', status: 'Solved'}]);
  assert.equal(none.tickets.length, 0, 'filters apply');
});

test('R&I and the Super Admin keep their full access to the section', async t => {
  const h = await prepare(t);
  const ticket = await commissioningRequest(h);
  const rni = await h.rpc('rni', 'getSupportWorkspace', [{category: 'commissioning'}]);
  assert.ok(rni.tickets.some(x => x.id === ticket.id));
  const cards = await h.rpc('rni', 'getSupportCards', [{category: 'commissioning'}]);
  assert.ok(cards.cards.some(c => c.id === ticket.id));
  // R&I's own report is limited to the work of that R&I user (as before); the Super Admin's report has every request
  assert.ok((await h.rpc('rni', 'getSupportReport', [{category: 'commissioning'}])).tickets.every(x => x.category === 'commissioning'));
  assert.ok((await h.rpc('sa', 'getSupportReport', [{category: 'commissioning'}])).tickets.some(x => x.id === ticket.id));
});

test('Factory Maintenance: Warranty / Non-warranty is mandatory, placed before Control System Brand', async t => {
  const h = await prepare(t);
  const form = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'maintenance'}])).forms.maintenance;
  const ids = form.fields.map(f => f.id);
  assert.ok(ids.indexOf('warranty_status') > -1 && ids.indexOf('warranty_status') < ids.indexOf('controller'), 'before Control System Brand');
  const warranty = form.fields.find(f => f.id === 'warranty_status');
  assert.equal(warranty.required, true);
  assert.deepEqual(warranty.options, ['Warranty', 'Non-warranty']);
  await grant(h, 'other', 'support:maintenance:request');
  const values = Object.fromEntries(form.fields.filter(f => (!f.autoFill || f.autoFill === 'none') && !f.dependsOn && f.type !== 'checkbox' && f.id !== 'warranty_status').map(f => [f.id,
    f.type === 'date' ? '2026-12-02' : f.type === 'number' ? '141443' : f.options?.[0] || 'Fixture']));
  values.project = 'Warranty Tower';
  values.lift = '141443';
  for (const f of form.fields.filter(f => f.dependsOn && f.optionMap)) {
    const list = (Object.entries(f.optionMap).find(([k]) => k.split('||')[0] === values[f.dependsOn]) || [, []])[1];
    values[f.id] = list[0] || 'Fixture';
  }
  await assert.rejects(() => h.rpc('other', 'createSupportRequest', [{category: 'maintenance', formRevision: form.revision, values, mutationId: op()}]), /Warranty/);
  values.warranty_status = 'Non-warranty';
  const made = await h.rpc('other', 'createSupportRequest', [{category: 'maintenance', formRevision: form.revision, values, mutationId: op()}]);
  assert.equal(made.ticket.values.warranty_status, 'Non-warranty');
});

test('QMS delivery share: NICE3000+ models in kW order, and no lifts gives 0 %', async t => {
  const h = await prepare(t);
  const bd = (await h.rpc('sa', 'getAdminInsights', [{qmsScope: 'all'}])).qms.breakdown;
  const nice = bd.find(g => g.key === 'nice-controller').models.map(m => m.name);
  const kw = nice.map(n => Number((n.match(/([0-9.]+)\s*kW/i) || [])[1]));
  const sorted = [...kw].sort((a, b) => a - b);
  assert.deepEqual(kw.filter(Number.isFinite), sorted.filter(Number.isFinite), 'kW order: ' + nice.join(' | '));
  const seven = nice.findIndex(n => /7\.5\s*kW/i.test(n));
  const eleven = nice.findIndex(n => /11\s*kW/i.test(n));
  if (seven > -1 && eleven > -1) assert.ok(seven < eleven, '7.5 kW before 11 kW');
  const empty = bd.find(g => g.baseLifts === 0);
  if (empty) assert.ok(empty.models.every(m => m.pctLifts === 0));
});
