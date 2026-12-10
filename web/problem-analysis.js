/* WLF v3.0.0: Problem Analysis (menu under Technical Support, tick "support:analysis"; the Super Admin always).
   Which problems come most, per control system and per section, as a share of the complaints, ranked, with the
   quantity, the teams they come from, the lifts where the same problem repeats, and the monthly trend.
   Purpose: R&I finds the repeat and most frequent problems, studies them and trains the teams. Read only. */
const WlfProblems = (() => {
  'use strict';
  const el = id => document.getElementById(id);
  const h = v => esc(String(v ?? ''));
  const TEAMS = {commissioning: 'Commissioning', aftersales: 'After Sales', maintenance: 'Factory Maintenance', production: 'Production', qc: 'QC'};
  const SHORT = {commissioning: 'COM', aftersales: 'AS', maintenance: 'FM', production: 'PRD', qc: 'QC'};
  const ORDER = Object.keys(TEAMS);
  const DAY = new Intl.DateTimeFormat('en-GB', {day: '2-digit', month: '2-digit', year: 'numeric'});
  const day = v => { const d = new Date(String(v) + 'T00:00:00+06:00'); return isNaN(d) ? '—' : DAY.format(d); };
  const MON = new Intl.DateTimeFormat('en-GB', {month: 'short', year: '2-digit'});
  const mon = v => { const d = new Date(String(v) + '-01T00:00:00+06:00'); return isNaN(d) ? v : MON.format(d); };
  const pct = v => (v == null ? 0 : Number(v)).toFixed(1).replace(/\.0$/, '') + '%';
  const state = {months: 3, from: '', to: '', controller: '', section: '', open: new Set()};
  let data = null, run = 0;

  function root() { return el('tab-problem-analysis'); }
  function frame() {
    const r = root();
    if (!r || r.dataset.ready) return;
    r.dataset.ready = '1';
    r.innerHTML = `<section class="card pa-card">
        <div class="overview-eyebrow">TECHNICAL SUPPORT · PROBLEM ANALYSIS</div>
        <h3>Which problems come most</h3>
        <p class="note">Commissioning, After Sales, Factory Maintenance, Production and QC (the sections with a control system). Shares are of the complaints in the period; test requests are left out. Use it to find repeat problems, study them in R&amp;I and train the teams.</p>
        <div class="pa-period" role="group" aria-label="Period">${[1, 2, 3, 4, 6, 12].map(m => `<button type="button" class="chip" data-pa-months="${m}">${m === 12 ? '12 months' : m + (m === 1 ? ' month' : ' months')}</button>`).join('')}
          <button type="button" class="chip" data-pa-months="custom">From – To</button></div>
        <div class="pa-filters">
          <label class="pa-custom" hidden>From<input type="date" id="paFrom"></label>
          <label class="pa-custom" hidden>To<input type="date" id="paTo"></label>
          <label>Control system<select id="paController"><option value="">All control systems</option></select></label>
          <label>Section<select id="paSection"><option value="">All sections</option>${ORDER.map(k => `<option value="${k}">${h(TEAMS[k])}</option>`).join('')}</select></label>
          <div class="pa-actions"><button type="button" class="btn ghost" id="paRefresh">Refresh</button><button type="button" class="btn" id="paExcel" disabled>Download Excel report</button></div>
        </div>
        <p class="note pa-range" id="paRange" role="status"></p>
      </section>
      <div id="paOut" aria-live="polite"><div class="card"><p class="note">Loading…</p></div></div>`;
    r.querySelectorAll('[data-pa-months]').forEach(b => b.onclick = () => {
      const m = b.dataset.paMonths;
      r.querySelectorAll('.pa-custom').forEach(x => { x.hidden = m !== 'custom'; });
      if (m === 'custom') { state.months = 'custom'; paintChips(); return; }
      state.months = Number(m); state.from = state.to = ''; paintChips(); load();
    });
    el('paFrom').onchange = el('paTo').onchange = () => { state.from = el('paFrom').value; state.to = el('paTo').value; if (state.from && state.to) load(); };
    el('paController').onchange = () => { state.controller = el('paController').value; load(); };
    el('paSection').onchange = () => { state.section = el('paSection').value; load(); };
    el('paRefresh').onclick = load;
    el('paExcel').onclick = excel;
    paintChips();
  }
  function paintChips() {
    root().querySelectorAll('[data-pa-months]').forEach(b => { const on = String(state.months) === b.dataset.paMonths; b.classList.toggle('on', on); b.setAttribute('aria-pressed', on); });
  }

  async function load() {
    const out = el('paOut');
    if (!out) return;
    const mine = ++run;
    const q = {controller: state.controller, section: state.section};
    if (state.months === 'custom') Object.assign(q, {from: state.from, to: state.to}); else q.months = state.months;
    el('paExcel').disabled = true;
    try {
      const d = await rpc('getProblemAnalysis', [T(), q]);
      if (mine !== run || !el('paOut')) return;
      data = d;
      const sel = el('paController'), keep = state.controller;
      sel.innerHTML = '<option value="">All control systems</option>' + (d.controllers || []).map(c => `<option value="${h(c.controller)}">${h(c.controller)} (${h(c.n)})</option>`).join('')
        + (keep && !(d.controllers || []).some(c => c.controller === keep) ? `<option value="${h(keep)}">${h(keep)} (0)</option>` : '');
      sel.value = keep;
      el('paRange').textContent = 'Period: ' + day(d.from) + ' to ' + day(d.to) + ' · ' + (d.controller || 'all control systems') + ' · ' + (d.section ? TEAMS[d.section] : 'all sections');
      render(d);
      el('paExcel').disabled = !d.total;
    } catch (err) { if (mine === run && el('paOut')) el('paOut').innerHTML = '<div class="card"><p class="error-text">' + h(cleanError(err)) + '</p></div>'; }
  }

  /* colour by rank: the biggest share is the strongest */
  const heat = (v, max) => { const t = max ? Math.max(0, Math.min(1, v / max)) : 0; return `hsl(${Math.round(45 - 45 * t)} 85% ${Math.round(94 - 30 * t)}%)`; };
  const teamChips = sections => ORDER.filter(k => sections && sections[k]).map(k => {
    const s = sections[k], n = typeof s === 'object' ? s.n : s;
    return `<span class="pa-team" title="${h(TEAMS[k])}">${h(SHORT[k])} <b>${h(n)}</b></span>`;
  }).join('');

  function render(d) {
    const out = el('paOut');
    if (!d.total) { out.innerHTML = '<div class="card"><p class="note">No complaint in this period for this choice.</p></div>'; return; }
    const cats = d.categories || [], max = cats.length ? cats[0].pct : 0, top = cats[0];
    const topSub = cats.flatMap(c => (c.subs || []).filter(s => s.sub !== '—').map(s => ({...s, category: c.category}))).sort((a, b) => b.n - a.n)[0];
    const ctlTop = (d.controllers || [])[0];
    let html = `<section class="damage-metrics pa-metrics" aria-label="Summary">
      <div class="damage-metric"><span>Complaints</span><b>${h(d.total)}</b></div>
      <div class="damage-metric"><span>Top problem category</span><b>${h(top.category)}</b><small>${pct(top.pct)} · ${h(top.n)}</small></div>
      <div class="damage-metric"><span>Top problem</span><b>${h(topSub ? topSub.sub : '—')}</b><small>${topSub ? h(topSub.category) + ' · ' + pct(topSub.pctAll) + ' · ' + h(topSub.n) : 'no sub-category given'}</small></div>
      <div class="damage-metric"><span>Lifts with a repeat problem</span><b>${h(d.repeatLifts)}</b><small>same problem category 2+ times</small></div>
      ${!d.controller && ctlTop ? `<div class="damage-metric"><span>Most complaints</span><b>${h(ctlTop.controller)}</b><small>${pct(ctlTop.pct)} of all</small></div>` : ''}
    </section>`;

    if (!d.controller && (d.controllers || []).length > 1) {
      const cmax = d.controllers[0].pct;
      html += `<section class="card pa-card"><h3>Share by control system</h3><div class="pa-bars">${d.controllers.map(c => `<button type="button" class="pa-bar-row" data-pa-ctl="${h(c.controller)}" title="Show only ${h(c.controller)}">
        <span class="pa-bar-label">${h(c.controller)}</span><span class="pa-bar"><i style="width:${Math.max(2, 100 * c.pct / (cmax || 1))}%;background:${heat(c.pct, cmax)}"></i></span><b>${pct(c.pct)}</b><small>${h(c.n)}</small></button>`).join('')}</div></section>`;
    }

    html += `<section class="card pa-card"><h3>Top problem categories</h3>
      <p class="note">Ranked by share of the ${h(d.total)} complaints. Tap a category to see its problems (sub-categories). Teams: ${ORDER.map(k => h(SHORT[k]) + ' = ' + h(TEAMS[k])).join(', ')}.</p>
      <div class="pa-rank">${cats.map((c, i) => {
        const open = state.open.has(c.category);
        return `<div class="pa-item${open ? ' open' : ''}"><button type="button" class="pa-row" data-pa-cat="${h(c.category)}" aria-expanded="${open}">
          <span class="pa-no">${i + 1}</span><span class="pa-name">${h(c.category)}</span>
          <span class="pa-bar"><i style="width:${Math.max(2, 100 * c.pct / (max || 1))}%;background:${heat(c.pct, max)}"></i></span>
          <b class="pa-pct">${pct(c.pct)}</b><span class="pa-qty">${h(c.n)}</span>
          <span class="pa-teams">${teamChips(c.sections)}</span>
          ${c.repeatLifts ? `<span class="pa-repeat" title="Lifts with this problem category 2+ times">↻ ${h(c.repeatLifts)} lift${c.repeatLifts === 1 ? '' : 's'}</span>` : '<span></span>'}</button>
          ${open ? subTable(c) : ''}</div>`;
      }).join('')}</div></section>`;

    html += matrix(d, cats);
    html += trend(d);
    out.innerHTML = html;
    out.querySelectorAll('[data-pa-cat]').forEach(b => b.onclick = () => {
      const k = b.dataset.paCat;
      if (state.open.has(k)) state.open.delete(k); else state.open.add(k);
      render(data);
    });
    out.querySelectorAll('[data-pa-ctl]').forEach(b => b.onclick = () => { state.controller = b.dataset.paCtl; el('paController').value = state.controller; load(); });
  }
  function subTable(c) {
    const smax = (c.subs || [])[0]?.pct || 0;
    return `<div class="tbl-wrap pa-subs" tabindex="0"><table class="tbl"><thead><tr><th>#</th><th>Problem (sub-category)</th><th>Share of this category</th><th>Share of all</th><th>Qty</th><th>Teams</th><th>Repeat lifts</th></tr></thead><tbody>
      ${(c.subs || []).map((s, i) => `<tr><td>${i + 1}</td><td><b>${h(s.sub)}</b></td>
        <td><span class="pa-bar small"><i style="width:${Math.max(2, 100 * s.pct / (smax || 1))}%;background:${heat(s.pct, smax)}"></i></span> ${pct(s.pct)}</td>
        <td>${pct(s.pctAll)}</td><td>${h(s.n)}</td><td>${teamChips(s.sections)}</td>
        <td>${s.repeatLifts ? h(s.repeatLifts) + ': ' + (s.lifts || []).map(l => `<span class="lift-link" role="link" tabindex="0" data-lift-history="${h(l)}">${h(l)}</span>`).join(', ') : '—'}</td></tr>`).join('')}
      </tbody></table></div>`;
  }
  function matrix(d, cats) {
    const secs = ORDER.filter(k => d.sectionTotals && d.sectionTotals[k]);
    if (secs.length < 1) return '';
    const rows = cats.slice(0, 15);
    return `<section class="card pa-card"><h3>Problem share in each section</h3>
      <p class="note">Each cell: share of that section's complaints (quantity). Darker means a bigger share inside the section.</p>
      <div class="tbl-wrap" tabindex="0"><table class="tbl pa-matrix"><thead><tr><th>Problem category</th>${secs.map(k => `<th>${h(TEAMS[k])}<br><small>${h(d.sectionTotals[k])} complaints</small></th>`).join('')}</tr></thead><tbody>
      ${rows.map(c => `<tr><td><b>${h(c.category)}</b></td>${secs.map(k => { const s = (c.sections || {})[k]; return s ? `<td style="background:${heat(s.pct, 100)}"><b>${pct(s.pct)}</b> <small>(${h(s.n)})</small></td>` : '<td class="pa-empty">—</td>'; }).join('')}</tr>`).join('')}
      </tbody></table></div>${cats.length > 15 ? `<p class="note">The 15 biggest categories are shown; the Excel report has all ${cats.length}.</p>` : ''}</section>`;
  }
  function trend(d) {
    const m = d.monthly || [];
    if (m.length < 2) return '';
    const top = Math.max(1, ...m.map(x => x.n));
    return `<section class="card pa-card"><h3>Complaints per month</h3><div class="pa-trend" role="img" aria-label="Complaints per month">
      ${m.map(x => `<div class="pa-col"><span class="pa-colv">${h(x.n)}</span><i style="height:${Math.round(100 * x.n / top)}%"></i><small>${h(mon(x.month))}</small></div>`).join('')}</div></section>`;
  }

  async function excel() {
    const d = data;
    if (!d || !d.total) return;
    const secs = ORDER;
    const cats = d.categories || [];
    const period = [['Period', day(d.from) + ' to ' + day(d.to)], ['Control system', d.controller || 'All'], ['Section', d.section ? TEAMS[d.section] : 'All'], ['Complaints', d.total],
      ['Lifts with a repeat problem', d.repeatLifts], ['Note', 'Test requests are left out. Shares are of the complaints in the period.']];
    await WlfExports.excel([
      {name: 'Summary', headers: ['Item', 'Value'], rows: period},
      {name: 'Control systems', headers: ['Control system', 'Complaints', 'Share (%)'], rows: (d.controllers || []).map(c => [c.controller, c.n, c.pct])},
      {name: 'Problem categories', headers: ['Rank', 'Problem category', 'Complaints', 'Share (%)', ...secs.map(k => TEAMS[k] + ' (qty)'), 'Repeat lifts'],
        rows: cats.map((c, i) => [i + 1, c.category, c.n, c.pct, ...secs.map(k => ((c.sections || {})[k] || {}).n || 0), c.repeatLifts])},
      {name: 'Problems', headers: ['Problem category', 'Rank in category', 'Problem (sub-category)', 'Complaints', 'Share of category (%)', 'Share of all (%)', ...secs.map(k => TEAMS[k] + ' (qty)'), 'Repeat lifts', 'Lift IDs repeating'],
        rows: cats.flatMap(c => (c.subs || []).map((s, i) => [c.category, i + 1, s.sub, s.n, s.pct, s.pctAll, ...secs.map(k => (s.sections || {})[k] || 0), s.repeatLifts, (s.lifts || []).join(', ')]))},
      {name: 'Section share', headers: ['Problem category', ...secs.map(k => TEAMS[k] + ' (% of section)')],
        rows: cats.map(c => [c.category, ...secs.map(k => ((c.sections || {})[k] || {}).pct || 0)])},
      {name: 'Monthly', headers: ['Month', 'Complaints'], rows: (d.monthly || []).map(x => [mon(x.month), x.n])}
    ], 'WLF-Problem-Analysis-' + d.from + '-to-' + d.to);
  }

  function open() { frame(); load(); }

  function placeNav() {
    const after = document.querySelector('#nav [data-tab="lift-history"]') || document.querySelector('#nav [data-tab="technical"]');
    if (!after) return;
    let b = document.querySelector('#nav [data-tab="problem-analysis"]');
    if (!b) {
      after.insertAdjacentHTML('afterend', '<button data-tab="problem-analysis" hidden><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M4 20V10M10 20V4M16 20v-7M22 20H2"/></svg>Problem Analysis</button>');
    } else if (after.nextElementSibling !== b) after.after(b);
  }
  document.addEventListener('DOMContentLoaded', () => {
    const content = document.querySelector('.content');
    if (content && !el('tab-problem-analysis')) content.insertAdjacentHTML('beforeend', '<section id="tab-problem-analysis" class="tab-content hidden"></section>');
    if (typeof PAGES !== 'undefined') PAGES['problem-analysis'] = ['Problem Analysis', 'Which problems come most, by control system, section and month'];
    placeNav();
    const nav = el('nav');
    if (nav) new MutationObserver(placeNav).observe(nav, {childList: true});
  });
  window.addEventListener('wlf-logout', () => { const r = root(); if (r) { r.replaceChildren(); delete r.dataset.ready; } data = null; state.open.clear(); state.controller = state.section = ''; state.months = 3; });
  return {open};
})();
