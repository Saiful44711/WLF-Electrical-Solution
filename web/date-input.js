/* WLF v2.9.5 · Dates are shown day / month / year everywhere (e.g. 03/12/2026), on every phone and computer.
   A browser's own date box follows the device language (often month first), so every <input type="date"> gets a
   text box in front of it that shows and accepts DD/MM/YYYY. The original date input stays in the page, keeps its
   name, id and YYYY-MM-DD value (so saving, filters and Excel work as before) and keeps its calendar button.
   A safety net also rewrites any YYYY-MM-DD text shown on screen to DD/MM/YYYY. */
const WlfDate = (() => {
  'use strict';
  const pad = n => String(n).padStart(2, '0');
  const ISO_DAY = /^(\d{4})-(\d{2})-(\d{2})$/;
  const valid = (y, m, d) => { const t = new Date(Date.UTC(y, m - 1, d)); return t.getUTCFullYear() === y && t.getUTCMonth() === m - 1 && t.getUTCDate() === d; };
  /* 2026-12-03 -> 03/12/2026 */
  function text(iso) {
    const m = ISO_DAY.exec(String(iso || '').trim());
    return m ? m[3] + '/' + m[2] + '/' + m[1] : String(iso || '');
  }
  /* 03/12/2026, 3-12-2026, 03.12.26 or 2026-12-03 -> 2026-12-03; '' when it is not a real date */
  function parse(value) {
    const s = String(value || '').trim();
    let m = ISO_DAY.exec(s);
    if (m) return valid(+m[1], +m[2], +m[3]) ? s : '';
    m = /^(\d{1,2})[\/.\-\s](\d{1,2})[\/.\-\s](\d{2}|\d{4})$/.exec(s);
    if (!m) return '';
    let y = +m[3]; if (m[3].length === 2) y += 2000;
    const mo = +m[2], d = +m[1];
    return valid(y, mo, d) ? y + '-' + pad(mo) + '-' + pad(d) : '';
  }
  const proto = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value');

  function enhance(input) {
    if (input.dataset.wlfDate || input.type !== 'date') return;
    input.dataset.wlfDate = '1';
    const wrap = document.createElement('span');
    wrap.className = 'wlf-date';
    const box = document.createElement('input');
    box.type = 'text';
    box.className = 'wlf-date-text';
    box.inputMode = 'numeric';
    box.autocomplete = 'off';
    box.placeholder = 'DD/MM/YYYY';
    box.maxLength = 10;
    box.size = 10;
    const label = input.getAttribute('aria-label') || (input.labels && input.labels[0] ? input.labels[0].textContent.trim() : '');
    box.setAttribute('aria-label', (label ? label + ' ' : '') + '(day/month/year)');
    input.parentNode.insertBefore(wrap, input);
    wrap.append(box, input);
    input.classList.add('wlf-date-native');
    input.setAttribute('aria-label', (label ? label + ': ' : '') + 'open calendar');
    input.tabIndex = -1;
    const show = () => { box.value = text(proto.get.call(input)); box.classList.remove('wlf-date-bad'); };
    const mirror = () => {
      box.disabled = input.disabled; box.readOnly = input.readOnly; box.required = input.required;
      wrap.classList.toggle('is-disabled', input.disabled);
    };
    /* code that sets input.value = '2026-12-03' also updates the text box */
    Object.defineProperty(input, 'value', {configurable: true, get() { return proto.get.call(this); }, set(v) { proto.set.call(this, v); show(); }});
    const send = () => {
      const iso = parse(box.value);
      const bad = box.value.trim() !== '' && !iso;
      box.classList.toggle('wlf-date-bad', bad);
      box.setCustomValidity(bad ? 'Enter the date as DD/MM/YYYY, for example 03/12/2026.' : '');
      if (bad || proto.get.call(input) === iso) return;
      proto.set.call(input, iso);
      input.dispatchEvent(new Event('input', {bubbles: true}));
      input.dispatchEvent(new Event('change', {bubbles: true}));
    };
    box.addEventListener('change', () => { send(); if (!box.classList.contains('wlf-date-bad')) show(); });
    box.addEventListener('input', () => { const v = box.value; if (/^\d{2}\/\d{2}\/\d{4}$/.test(v) || v === '') send(); });
    input.addEventListener('input', show);
    input.addEventListener('change', show);
    new MutationObserver(mirror).observe(input, {attributes: true, attributeFilter: ['disabled', 'readonly', 'required']});
    const form = input.form;
    if (form && !form.dataset.wlfDateReset) { form.dataset.wlfDateReset = '1'; form.addEventListener('reset', () => setTimeout(() => form.querySelectorAll('input.wlf-date-native').forEach(i => i.dispatchEvent(new Event('change'))), 0)); }
    mirror(); show();
  }

  /* safety net: a YYYY-MM-DD shown as plain text on screen becomes DD/MM/YYYY */
  const SKIP = new Set(['INPUT', 'TEXTAREA', 'SELECT', 'OPTION', 'SCRIPT', 'STYLE', 'CODE', 'PRE']);
  const IN_TEXT = /(^|[^\d\-\/])(\d{4})-(\d{2})-(\d{2})(?![\d\-:T])/g;
  function fixText(node) {
    const v = node.nodeValue;
    if (!v || v.length > 2000 || !/\d{4}-\d{2}-\d{2}/.test(v)) return;
    const p = node.parentNode;
    if (!p || SKIP.has(p.nodeName) || (p.closest && p.closest('[data-iso-keep],code,pre,textarea'))) return;
    const out = v.replace(IN_TEXT, (all, pre, y, m, d) => valid(+y, +m, +d) ? pre + d + '/' + m + '/' + y : all);
    if (out !== v) node.nodeValue = out;
  }
  function scan(root) {
    if (!root) return;
    if (root.nodeType === 3) { fixText(root); return; }
    if (root.nodeType !== 1 && root.nodeType !== 11) return;
    if (root.nodeType === 1 && root.matches('input[type=date]')) enhance(root);
    if (root.querySelectorAll) root.querySelectorAll('input[type=date]').forEach(enhance);
    const walk = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    for (let n = walk.nextNode(); n; n = walk.nextNode()) fixText(n);
  }
  function start() {
    scan(document.body);
    new MutationObserver(list => {
      for (const m of list) {
        if (m.type === 'characterData') fixText(m.target);
        else m.addedNodes.forEach(scan);
      }
    }).observe(document.body, {childList: true, subtree: true, characterData: true});
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start); else start();
  return {text, parse, enhance};
})();
