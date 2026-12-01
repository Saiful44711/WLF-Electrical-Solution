const test = require('node:test');
const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
test('v2.8.4 car speed is cut to exactly two decimals, never rounded up', () => {
  const src = readFileSync('web/app.js', 'utf8');
  const fn = new Function(src.match(/function cut2\(n\) \{[^}]*\}/)[0] + '; return cut2;')();
  for (const [n, want] of [[1, '1.00'], [1.15, '1.15'], [1.75, '1.75'], [1.756, '1.75'], [1.999, '1.99'], [0.5, '0.50'], [2.1, '2.10'], [1.6, '1.60']])
    assert.equal(fn(n), want, String(n));
});
