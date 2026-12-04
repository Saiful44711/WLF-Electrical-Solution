/* WLF v2.9.5: Lift History (menu under Technical Support, tick "lift:history").
   One page shows everything about one lift: Technical Support requests, Damage Demands with every item and the
   Supplier Claim, and the QMS record. Each part follows the viewer's own access. "Repeat problems" lists lifts with
   several support requests in the last 30 / 90 / 180 / 365 days. A Lift ID shown in Technical Support opens this page. */
const WlfLiftHistory = (() => {
  'use strict';
  const el = id => document.getElementById(id);
  const h = v => esc(String(v ?? ''));
  const FMT = new Intl.DateTimeFormat('en-GB', {timeZone: 'Asia/Dhaka', day: '2-digit', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit', hour12: false});
  const DAY = new Intl.DateTimeFormat('en-GB', {timeZone: 'Asia/Dhaka', day: '2-digit', month: '2-digit', year: 'numeric'});
  const when = v => { if (!v) return '—'; const d = new Date(v); return isNaN(d) ? '—' : FMT.format(d); };
  const day = v => { if (!v) return '—'; const d = new Date(String(v).length === 10 ? v + 'T00:00:00+06:00' : v); return isNaN(d) ? '—' : DAY.format(d); };
  const TEAMS = {commissioning: 'Commissioning', aftersales: 'After Sales', installation: 'Installation', maintenance: 'Factory Maintenance', production: 'Production', sales: 'Sales', qc: 'QC'};
  const team = c => TEAMS[c] || String(c || '').replace(/[-_]/g, ' ').replace(/\b\w/g, x => x.toUpperCase());
  const STAGE = {Demand: 'Pending', 'In Process': 'In Process', 'Sent to Site': 'Sent to Site', 'Repair Pending': 'At factory · Repair pending', Repaired: 'Repair Done',
    'In Warranty Store': 'In Warranty Store', Wasted: 'Waste pending', 'Waste Done': 'Waste Done'};
  const link = v => `<span class="lift-link" role="link" tabindex="0" data-lift-history="${h(v)}">${h(v)}</span>`;
  const testTag = x => x && x.test ? '<span class="test-tag">TEST</span>' : '';
  let pending = '', last = null, repeat = null, run = 0;

  function root() { return el('tab-lift-history'); }
  function frame() {
    const r = root();
    if (!r || r.dataset.ready) return;
    r.dataset.ready = '1';
    r.innerHTML = `<section class="card lh-card"><h3>Find a lift</h3>
        <p class="note">Type a Lift ID (or part of a project name). You see the parts you have access to: Technical Support, Damage Demand, Supplier Claim and QMS.</p>
        <form id="lhForm" class="lh-form" autocomplete="off"><label>Lift ID or project<input id="lhQuery" maxlength="80" placeholder="e.g. 305643 or Crystal Grains"></label>
          <button class="btn" type="submit">Show history</button></form>
        <div id="lhResult" aria-live="polite"></div></section>
      <section class="card lh-card"><h3>Repeat problems</h3>
        <p class="note">Lifts with several Technical Support requests in the chosen period (test requests are left out).</p>
        <div class="lh-form"><label>Period<select id="lhDays"><option value="30">Last 30 days</option><option value="90">Last 90 days</option><option value="180">Last 180 days</option><option value="365">Last 12 months</option></select></label>
          <label>At least<select id="lhMin"><option value="2">2 requests</option><option value="3">3 requests</option><option value="4">4 requests</option><option value="5">5 requests</option></select></label>
          <button class="btn ghost" type="button" id="lhRepeatXlsx">Download Excel</button></div>
        <div id="lhRepeat" aria-live="polite">Loading…</div></section>`;
    el('lhForm').onsubmit = ev => { ev.preventDefault(); const q = el('lhQuery').value.trim(); if (q) show(q); };
    el('lhDays').onchange = el('lhMin').onchange = loadRepeat;
    el('lhRepeatXlsx').onclick = repeatExcel;
  }
  const tbl = (head, rows, empty) => rows.length ? `<div class="tbl-wrap" tabindex="0"><table class="tbl lh-table"><thead><tr>${head.map(x => `<th>${h(x)}</th>`).join('')}</tr></thead><tbody>${rows.join('')}</tbody></table></div>` : `<p class="note">${h(empty)}</p>`;

  function render(d) {
    const out = el('lhResult');
    if (!out) return;
    const s = d.summary || {};
    const nothing = !d.requests.length && !(d.damage || []).length && !(d.qms || []).length;
    let html = '';
    if (nothing && d.candidates.length) {
      html = `<p class="note">No record has exactly this Lift ID. Lifts that match:</p>` + tbl(['Lift ID', 'Project', 'Records'], d.candidates.map(c => `<tr><td>${link(c.lift)}</td><td>${h(c.project)}</td><td>${h(c.requests)}</td></tr>`), '');
      out.innerHTML = html; return;
    }
    if (nothing) { out.innerHTML = '<p class="note">Nothing found for this Lift ID.</p>'; return; }
    html += `<div class="lh-head"><h4>Lift ${h(d.lift)}</h4><button class="btn ghost" type="button" id="lhXlsx">Download Excel</button></div>
      <section class="damage-metrics lh-metrics" aria-label="Lift summary">${[['Support requests', s.requests], ['Still open', s.open], ['Damage demands', d.can.damage ? s.damage : '—'], ['Damaged pieces', d.can.damage ? s.pieces : '—'], ['Last request', s.lastAt ? when(s.lastAt) : '—']]
        .map(([k, v]) => `<div class="damage-metric"><span>${h(k)}</span><b>${h(v ?? 0)}</b></div>`).join('')}</section>`;
    if ((d.qms || []).length) html += '<h4>QMS record</h4>' + tbl(['Project', 'Address', 'Controller', 'Motor', 'Delivery date'], d.qms.map(q => `<tr><td>${h(q.project)}</td><td>${h(q.address)}</td><td>${h([q.system, q.controllerModel].filter(Boolean).join(' · '))}</td><td>${h(q.motorType)}</td><td>${h(day(q.deliveryDate))}</td></tr>`), '');
    html += `<h4>Technical Support (${d.requests.length})</h4>` + tbl(['Date (Dhaka)', 'Request', 'Team', 'Status', 'Problem', 'Solved by / solution'],
      d.requests.map(r => `<tr><td>${h(when(r.createdAt))}</td><td>${h(r.reference)}${testTag(r)}</td><td>${h(team(r.category))}</td><td>${h(r.status)}</td><td>${h(r.problem)}</td><td>${h([r.solvedBy, r.solution].filter(Boolean).join(' · ') || (r.assignedTo ? 'With ' + r.assignedTo : ''))}</td></tr>`), 'No support request for this lift.');
    if (d.can.damage) html += `<h4>Damage Demand (${d.damage.length})</h4>` + tbl(['Date (Dhaka)', 'Demand', 'Status', 'Warranty', 'Items', 'Supplier claim'],
      d.damage.map(x => `<tr><td>${h(when(x.createdAt))}</td><td>${h(x.reference)}${testTag(x)}<small>${h(x.requestReference)}</small></td><td>${h(x.flow)}</td><td>${h(x.warranty || 'Not specified')}</td>
        <td><ul class="lh-items">${(x.items || []).map(i => `<li>${h(i.item)} × ${h(i.quantity)} <small>${h(STAGE[i.stage] || i.stage)}</small></li>`).join('')}</ul></td>
        <td>${x.claim ? h(x.claim.received ? 'Goods received' : x.claim.confirmed ? 'Supplier accepted' : x.claim.claimed ? 'Claimed · ' + x.claim.supplier : 'No') : '—'}</td></tr>`), 'No damage demand for this lift.');
    out.innerHTML = html;
    el('lhXlsx').onclick = () => historyExcel(d);
  }

  async function show(lift) {
    pending = '';
    frame();
    const q = String(lift || '').trim();
    if (!q) return;
    if (el('lhQuery')) el('lhQuery').value = q;
    const out = el('lhResult');
    out.textContent = 'Loading…';
    const mine = ++run;
    try {
      const d = await rpc('getLiftHistory', [T(), /^[\w\-\/.]{1,40}$/.test(q) ? {lift: q, query: q} : {query: q}]);
      if (mine !== run) return;
      last = d; render(d);
      out.scrollIntoView({block: 'nearest'});
    } catch (err) { if (mine === run) out.innerHTML = '<p class="error-text">' + h(cleanError(err)) + '</p>'; }
  }

  async function loadRepeat() {
    const box = el('lhRepeat');
    if (!box) return;
    box.textContent = 'Loading…';
    try {
      repeat = await rpc('getRepeatLifts', [T(), {days: el('lhDays').value, min: el('lhMin').value}]);
      box.innerHTML = tbl(['Lift ID', 'Project', 'Requests', 'Still open', 'Damage demands', 'Teams', 'Problems', 'Last request'],
        repeat.rows.map(r => `<tr><td>${link(r.lift)}</td><td>${h(r.project)}</td><td><b>${h(r.requests)}</b></td><td>${h(r.open)}</td><td>${r.damage == null ? '—' : h(r.damage)}</td><td>${h((r.teams || []).map(team).join(', '))}</td><td>${h((r.problems || []).join(', '))}</td><td>${h(when(r.lastAt))}</td></tr>`),
        'No lift has that many requests in this period.');
    } catch (err) { box.innerHTML = '<p class="error-text">' + h(cleanError(err)) + '</p>'; }
  }

  async function repeatExcel() {
    if (!repeat) return;
    await WlfExports.excel([{name: 'Repeat problems', headers: ['Lift ID', 'Project', 'Requests', 'Still open', 'Damage demands', 'Teams', 'Problems', 'Last request (Dhaka)'],
      rows: repeat.rows.map(r => [r.lift, r.project, r.requests, r.open, r.damage == null ? '' : r.damage, (r.teams || []).map(team).join(', '), (r.problems || []).join(', '), when(r.lastAt)])}], 'WLF-Repeat-Problems-' + repeat.days + '-days');
  }
  async function historyExcel(d) {
    const sheets = [{name: 'Technical Support', headers: ['Date (Dhaka)', 'Request', 'Team', 'Status', 'Problem', 'Requester', 'With', 'Solved by', 'Solved at (Dhaka)', 'Solution', 'Test'],
      rows: d.requests.map(r => [when(r.createdAt), r.reference, team(r.category), r.status, r.problem, r.requester, r.assignedTo, r.solvedBy, r.solvedAt ? when(r.solvedAt) : '', r.solution, r.test ? 'Yes' : ''])}];
    if (d.can.damage) sheets.push({name: 'Damage items', headers: ['Date (Dhaka)', 'Demand', 'Request', 'Demand status', 'Warranty', 'Item', 'Item code', 'Supplier', 'Price (BDT)', 'Quantity', 'Item status', 'Supplier claim', 'Test'],
      rows: d.damage.flatMap(x => (x.items || []).map(i => [when(x.createdAt), x.reference, x.requestReference, x.flow, x.warranty || 'Not specified', i.item, i.code || '', i.supplier || '', i.price == null ? '' : Number(i.price), i.quantity, STAGE[i.stage] || i.stage,
        x.claim ? (x.claim.received ? 'Goods received' : x.claim.confirmed ? 'Supplier accepted' : x.claim.claimed ? 'Claimed · ' + x.claim.supplier : 'No') : '', x.test ? 'Yes' : '']))});
    if ((d.qms || []).length) sheets.push({name: 'QMS', headers: ['Lift ID', 'Project', 'Address', 'Control system', 'Controller', 'Motor', 'Delivery date'],
      rows: d.qms.map(q => [q.liftId, q.project, q.address, q.system, q.controllerModel, q.motorType, day(q.deliveryDate)])});
    await WlfExports.excel(sheets, 'WLF-Lift-History-' + String(d.lift).replace(/[^\w-]+/g, '_'));
  }

  function open() {
    frame();
    loadRepeat();
    if (pending) show(pending);
  }
  /* a Lift ID anywhere opens its history (the card behind it does not open) */
  function go(lift) {
    pending = lift;
    if (typeof openTab === 'function' && document.querySelector('#nav [data-tab="lift-history"]')) openTab('lift-history'); else show(lift);
  }
  const hit = ev => {
    const s = ev.target && ev.target.closest && ev.target.closest('[data-lift-history]');
    if (!s) return;
    if (ev.type === 'keydown' && ev.key !== 'Enter' && ev.key !== ' ') return;
    ev.preventDefault(); ev.stopPropagation();
    go(s.getAttribute('data-lift-history'));
  };
  document.addEventListener('click', hit, true);
  document.addEventListener('keydown', hit, true);

  function placeNav() {
    const tech = document.querySelector('#nav [data-tab="technical"]');
    if (!tech) return;
    let b = document.querySelector('#nav [data-tab="lift-history"]');
    if (!b) {
      tech.insertAdjacentHTML('afterend', '<button data-tab="lift-history" hidden><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M3 12a9 9 0 1 0 3-6.7L3 8"/><path d="M3 3v5h5M12 7v5l3 2"/></svg>Lift History</button>');
      b = document.querySelector('#nav [data-tab="lift-history"]');
    } else if (tech.nextElementSibling !== b) tech.after(b);   /* always right under Technical Support */
  }
  document.addEventListener('DOMContentLoaded', () => {
    const content = document.querySelector('.content');
    if (content && !el('tab-lift-history')) content.insertAdjacentHTML('beforeend', '<section id="tab-lift-history" class="tab-content hidden"></section>');
    PAGES['lift-history'] = ['Lift History', 'Everything about one lift, and lifts with repeat problems'];
    placeNav();
    const nav = document.getElementById('nav');
    if (nav) new MutationObserver(placeNav).observe(nav, {childList: true});
  });
  window.addEventListener('wlf-logout', () => { const r = root(); if (r) { r.replaceChildren(); delete r.dataset.ready; } last = null; repeat = null; pending = ''; });
  return {open, show: go};
})();
