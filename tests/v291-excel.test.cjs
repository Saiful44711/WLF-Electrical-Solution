const test = require('node:test');
const assert = require('node:assert/strict');

test('v2.9.1 support Excel: the request time is in Dhaka time, kept in the lean download, and the other columns stay', async () => {
  const x = await import('../supabase/functions/_shared/wlf-excel.mjs');
  assert.equal(x.requestedWhen('2026-12-02T07:22:00Z'), '02/12/2026, 13:22', 'UTC 07:22 is Dhaka 13:22');
  assert.equal(x.requestedWhen('2026-12-01T18:05:09Z'), '02/12/2026, 00:05', 'the date moves to the Dhaka date');
  assert.equal(x.requestedWhen(''), '');
  assert.equal(x.requestedWhen('not a date'), '');
  const category = {id: 'commissioning', name: 'Commissioning', schema: {title: 'Commissioning', fields: [{id: 'problem', label: 'Problem', type: 'text'}]}};
  const ticket = {category: 'commissioning', reference: 'TCS35-141443-20261202', status: 'Solved', authorName: 'MD. MILON', createdAt: '2026-12-02T07:22:00Z',
    updatedAt: '2026-12-02T08:00:00Z', assigneeName: 'Juwel', solverName: 'Juwel', solvedAt: '2026-12-02T08:00:00Z', solution: 'Fixed', durationMinutes: 25,
    hardwareIssue: false, values: {problem: 'Door'}, formSchema: category.schema};
  const full = x.supportSheets([category], [ticket])[0];
  assert.ok(full.headers.includes('Requested at (Dhaka)'));
  assert.equal(full.rows[0][full.headers.indexOf('Requested at (Dhaka)')], '02/12/2026, 13:22');
  assert.ok(full.headers.includes('Submitted at (UTC)') && full.headers.includes('Solution'), 'the other columns stay');
  const lean = x.supportSheets([category], [ticket], {lean: true})[0];
  assert.ok(lean.headers.includes('Requested at (Dhaka)'), 'the lean download has the request time');
  assert.equal(lean.rows[0][lean.headers.indexOf('Requested at (Dhaka)')], '02/12/2026, 13:22');
  assert.ok(!lean.headers.includes('Submitted at (UTC)'), 'the lean download keeps its own short set');
  assert.ok(lean.headers.includes('Solution') && lean.headers.includes('Workflow status'));
});
