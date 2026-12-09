/* WLF v2.9.2/2.9.3: Damage Repair and Damage Waste.
   A damaged item that comes back from site ("Receive at Factory") waits in Damage Repair as Pending.
   Repair Done -> Repaired -> Send to Warranty Store (given for reuse), or Waste -> Damage Waste -> Waste Done.
   Every button has its own tick set by the Super Admin; only the Super Admin can undo a step. */
const WlfDamageFlow = (() => {
  'use strict';
  const el = id => document.getElementById(id);
  const h = value => esc(String(value ?? ''));
  const time = value => value ? new Date(value).toLocaleString('en-GB', {timeZone: 'Asia/Dhaka'}) : '';
  const teams = ['commissioning', 'aftersales', 'installation', 'maintenance', 'production'];
  const teamName = key => (AccessCore.supportTitles[key] || key).replace(/ Team Support Request$/, '');
  const PAGE = {
    'damage-repair': {view: 'repair', title: 'Damage Repair', statuses: [['Repair Pending', 'Pending'], ['Repaired', 'Repaired'], ['In Warranty Store', 'In Warranty Store']],
      basis: 'Dates use the day the item was received at factory.'},
    'damage-waste': {view: 'waste', title: 'Damage Waste', statuses: [['Wasted', 'Waste pending'], ['Waste Done', 'Waste done']], basis: 'Dates use the day the item was marked Waste.'}
  };
  let tab = '', state = null;

  async function call(action, payload) {
    const account = SESSION;
    const result = await rpc(action, [T(), payload]);
    if (account !== SESSION) throw Error('Session changed.');
    return result;
  }
  const visible = () => tab && !el('tab-' + tab)?.classList.contains('hidden');
  const stageText = s => (typeof WlfDamage !== 'undefined' ? WlfDamage.stageText(s) : s);
  const badge = s => (typeof WlfDamage !== 'undefined' ? WlfDamage.stageBadge(s) : h(s));
  const steps = i => (typeof WlfDamage !== 'undefined' ? WlfDamage.itemSteps(i) : []);
  const option = (value, text, current) => `<option value="${h(value)}" ${value === current ? 'selected' : ''}>${h(text)}</option>`;

  function tiles(page, s, warrantyUnits) {
    const list = page.view === 'repair'
      ? [['Sent to site (pcs)', s.sent], ['Received at factory (pcs)', s.received], ['Pending repair (pcs)', s.pending],
         ['Repaired (pcs)', s.repaired], ['Given to warranty store (pcs)', s.store], ['Wasted (pcs)', s.wasted]]
      : [['Wasted (pcs)', s.wasted], ['Waste pending (pcs)', s.wastePending], ['Waste done (pcs)', s.wasteDone], ['Demands with waste', s.wastedDemands]];
    const w = warrantyUnits;
    if (w) list.push(['Warranty period (pcs)', w.warranty], ['Non-warranty (pcs)', w.nonWarranty], ['Warranty not specified (pcs)', w.notSpecified]);
    return `<section class="damage-metrics damage-flow-metrics" aria-label="${h(page.title)} totals">${list.map(([label, value]) =>
      `<div class="damage-metric"><span>${h(label)}</span><b>${h(value ?? 0)}</b></div>`).join('')}</section>`;
  }

  function components(page, rows) {
    if (!rows.length) return '';
    const cols = page.view === 'repair'
      ? [['Component', r => r.component], ['Back at factory', r => r.received], ['Pending', r => r.pending], ['Repaired', r => r.repaired], ['Warranty store', r => r.store], ['Wasted', r => r.wasted]]
      : [['Component', r => r.component], ['Wasted', r => r.wasted], ['Back at factory', r => r.received], ['Repaired', r => r.repaired]];
    return `<section class="card"><h3>By component</h3><p class="note">Pieces (quantity) in the selected period.</p>
      <div class="tbl-wrap" tabindex="0" aria-label="By component"><table class="tbl"><thead><tr>${cols.map(([c]) => `<th scope="col">${h(c)}</th>`).join('')}</tr></thead>
      <tbody>${rows.map(r => `<tr>${cols.map(([, f], i) => `<td>${i ? h(f(r)) : '<b>' + h(f(r)) + '</b>'}</td>`).join('')}</tr>`).join('')}</tbody></table></div></section>`;
  }

  function actionsFor(i, can) {
    const out = [];
    if (i.stage === 'Repair Pending' && can.repair) out.push(`<button type="button" class="btn" data-flow-step="repair" data-item="${h(i.id)}">Repair Done</button>`);
    if (i.stage === 'Repair Pending' && can.waste) out.push(`<button type="button" class="btn ghost-danger" data-flow-step="waste" data-item="${h(i.id)}">Waste</button>`);
    if (i.stage === 'Wasted' && can.wastedone) out.push(`<button type="button" class="btn" data-flow-step="wastedone" data-item="${h(i.id)}">Waste Done</button>`);
    if (i.stage === 'Repaired' && can.store) out.push(`<button type="button" class="btn" data-flow-step="store" data-item="${h(i.id)}">Send to Warranty Store</button>`);
    if (can.undo && i.lastStep) out.push(`<button type="button" class="btn ghost-danger" data-flow-undo="${h(i.id)}" title="${h(i.lastStep.label)} · ${h(i.lastStep.by)} · ${h(time(i.lastStep.at))}">Undo ${h(i.lastStep.label)}</button>`);
    return out.join(' ');
  }
  const pickable = (i, can) => (i.stage === 'Repair Pending' && (can.repair || can.waste)) || (i.stage === 'Repaired' && can.store) || (i.stage === 'Wasted' && can.wastedone);

  function render(message = '') {
    const root = el('tab-' + tab);
    if (!root || !state) return;
    const page = PAGE[tab], f = state.filters, d = state.data;
    const can = d?.can || {};
    const openDemand = AccessCore.damageAccess(SESSION, 'demand');
    const anyPick = d && d.rows.some(i => pickable(i, can));
    root.innerHTML = `<div class="wlf-module damage-workspace damage-flow-page">
      <section class="card damage-controls">
        <div class="damage-toolbar"><h3>${h(page.title)}</h3>
          <div class="engineering-actions"><button type="button" class="btn ghost" id="flowRefresh">Refresh</button>
          <button type="button" class="btn ghost" id="flowExport">Download filtered Excel</button></div></div>
        <form id="flowFilters"><div class="damage-filter-fields">
          ${page.statuses.length ? `<label>Status<select name="status">${option('', 'All statuses', f.status || '')}${page.statuses.map(([v, t]) => option(v, t, f.status || '')).join('')}</select></label>` : ''}
          <label>Support team<select name="category">${option('', 'All teams', f.category || '')}${teams.map(t => option(t, teamName(t), f.category || '')).join('')}</select></label>
          <label>Warranty status<select name="warranty">${option('', 'All', f.warranty || '')}${option('warranty', 'Warranty', f.warranty || '')}${option('non', 'Non-warranty', f.warranty || '')}${option('missing', 'Not specified', f.warranty || '')}</select></label>
          <label>Component<select name="component">${option('', 'All components', f.component || '')}${(d?.componentOptions || []).map(c => option(c, c, f.component || '')).join('')}</select></label>
          <label>Search<input name="query" maxlength="200" value="${h(f.query || '')}" placeholder="Demand ID, project, lift, item"></label>
          <label>From date (Dhaka)<input type="date" name="from" value="${h(f.from || '')}"></label>
          <label>To date (Dhaka)<input type="date" name="to" value="${h(f.to || '')}"></label>
          <div class="engineering-actions"><button type="submit" class="btn">Apply filters</button><button type="button" class="btn ghost" id="flowReset">Reset filters</button></div>
        </div></form>
        <p class="note">${h(page.basis)} The totals count pieces (item quantity).</p>
        <p id="flowStatus" role="status" aria-live="polite">${h(message)}</p>
      </section>
      ${d ? tiles(page, d.stats, d.warrantyUnits) : ''}
      ${d ? `<section class="card damage-results" id="flowResults">
        <div class="review-heading"><h3 tabindex="-1">${h(page.view === 'repair' ? 'Items at factory' : 'Wasted items')}</h3><span class="note">${h(d.total)} item(s) · ${h(d.units)} pcs · showing ${h(d.rows.length)}</span></div>
        <div class="engineering-actions" id="flowBulk"></div>
        ${d.rows.length ? `<div class="tbl-wrap" tabindex="0" aria-label="${h(page.title)} items"><table class="tbl damage-table damage-flow-table"><thead><tr>
          ${anyPick ? '<th scope="col"><span class="sr-only">Select</span></th>' : ''}<th scope="col">Demand</th><th scope="col">Team / Project / Lift</th><th scope="col">Item</th><th scope="col">Qty</th><th scope="col">Status</th><th scope="col"></th></tr></thead>
          <tbody>${d.rows.map(i => `<tr>
            ${anyPick ? `<td>${pickable(i, can) ? `<input type="checkbox" data-flow-pick="${h(i.id)}" data-stage="${h(i.stage)}" aria-label="Select ${h(i.itemName)}">` : ''}</td>` : ''}
            <td data-label="Demand">${openDemand ? `<button type="button" class="btn ghost damage-link" data-flow-open="${h(i.demandId)}">${h(i.reference)}</button>` : `<b>${h(i.reference)}</b>`}<small>${h(i.requestReference)}</small></td>
            <td data-label="Team">${h(teamName(i.category))}<small>${h(i.project || '')} · ${h(i.lift || '')}</small><small>${h(i.warranty || 'Warranty not specified')}</small>${i.test ? '<span class="test-tag">TEST</span>' : ''}</td>
            <td data-label="Item">${h(i.itemName)}<small>${h([i.itemCode, i.itemSpec, i.serial && 'SL ' + i.serial, i.supplier].filter(Boolean).join(' · '))}</small></td>
            <td data-label="Qty">${h(i.quantity)}</td>
            <td data-label="Status">${badge(i.stage)}${steps(i).map(x => `<small>${h(x)}</small>`).join('')}</td>
            <td class="damage-item-actions">${actionsFor(i, can)}</td></tr>`).join('')}</tbody></table></div>`
          : `<p class="note">${page.view === 'repair' ? 'No items at factory match these filters.' : 'No wasted items match these filters.'}</p>`}
        <div class="engineering-actions">
          <button type="button" class="btn ghost" id="flowPrev" ${state.cursors.length ? '' : 'disabled'}>Previous page</button>
          <button type="button" class="btn ghost" id="flowNext" ${d.nextCursor ? '' : 'disabled'}>Next page</button></div>
      </section>` : ''}
      ${d ? components(page, d.components) : ''}
    </div>`;
    bind(root);
  }

  function bind(root) {
    const form = el('flowFilters');
    form.onsubmit = event => {
      event.preventDefault();
      const next = Object.fromEntries(new FormData(form));
      if (next.from && next.to && next.from > next.to) { el('flowStatus').textContent = 'From date must be on or before To date.'; return; }
      state.filters = next; state.cursors = []; load();
    };
    form.oninput = () => { form.dataset.unsaved = '1'; };
    el('flowReset').onclick = () => { state.filters = {}; state.cursors = []; load(); };
    el('flowRefresh').onclick = () => load();
    el('flowExport').onclick = exportReport;
    if (el('flowPrev')) el('flowPrev').onclick = () => { state.cursors.pop(); load(); };
    if (el('flowNext')) el('flowNext').onclick = () => { state.cursors.push(state.data.nextCursor); load(); };
    root.querySelectorAll('[data-flow-open]').forEach(b => b.onclick = () =>
      WlfDamage.openDetail(b.dataset.flowOpen, message => { el('flowStatus').textContent = message; }));
    const done = {repair: n => `${n} item(s) marked Repair Done.`, wastedone: n => `${n} item(s) marked Waste Done.`, store: n => `${n} item(s) given to the Warranty Support Store.`, waste: n => `${n} item(s) moved to Damage Waste.`};
    const step = async (buttons, action, ids) => {
      buttons.forEach(b => b.disabled = true);
      el('flowStatus').textContent = 'Saving…';
      try { await call('damageItemStep', {action, ids}); await load(done[action](ids.length)); }
      catch (err) { el('flowStatus').textContent = cleanError(err); buttons.forEach(b => b.disabled = false); }
    };
    const arm = (b, fn) => b.onclick = () => {
      if (b.dataset.armed !== '1') { b.dataset.armed = '1'; b.textContent = 'Click again to confirm: ' + b.textContent; return; }
      fn();
    };
    root.querySelectorAll('[data-flow-step]').forEach(b => {
      const go = () => step([b], b.dataset.flowStep, [b.dataset.item]);
      if (b.dataset.flowStep === 'waste') arm(b, go); else b.onclick = go;
    });
    root.querySelectorAll('[data-flow-undo]').forEach(b => arm(b, async () => {
      b.disabled = true;
      try { const res = await call('undoDamageItem', {id: b.dataset.flowUndo}); await load(`Undone: ${res.undone}. The item is back to ${stageText(res.stage)}.`); }
      catch (err) { el('flowStatus').textContent = cleanError(err); b.disabled = false; }
    }));
    const bulk = el('flowBulk');
    const can = state.data?.can || {};
    root.querySelectorAll('[data-flow-pick]').forEach(c => c.onchange = () => {
      const chosen = Array.from(root.querySelectorAll('[data-flow-pick]:checked'));
      const stages = new Set(chosen.map(x => x.dataset.stage));
      if (!chosen.length) { bulk.innerHTML = ''; return; }
      if (stages.size > 1) { bulk.innerHTML = '<p class="note">Select items with the same status to move them together.</p>'; return; }
      const ids = chosen.map(x => x.dataset.flowPick);
      const buttons = stages.has('Repair Pending')
        ? [can.repair && ['repair', 'Repair Done'], can.waste && ['waste', 'Waste']].filter(Boolean)
        : stages.has('Wasted') ? [can.wastedone && ['wastedone', 'Waste Done']].filter(Boolean)
        : [can.store && ['store', 'Send to Warranty Store']].filter(Boolean);
      bulk.innerHTML = buttons.map(([a, t]) => `<button type="button" class="btn ${a === 'waste' ? 'ghost-danger' : ''}" data-flow-bulk="${a}">${t} · selected (${ids.length})</button>`).join(' ');
      bulk.querySelectorAll('[data-flow-bulk]').forEach(b => {
        const go = () => step(Array.from(bulk.querySelectorAll('button')), b.dataset.flowBulk, ids);
        if (b.dataset.flowBulk === 'waste') arm(b, go); else b.onclick = go;
      });
    });
  }

  async function load(message = '') {
    const target = state, run = ++target.run;
    if (el('flowStatus')) el('flowStatus').textContent = 'Loading…';
    try {
      const data = await call('getDamageFlow', {...target.filters, view: PAGE[tab].view, cursor: target.cursors.at(-1) || ''});
      if (state !== target || run !== target.run) return;
      target.data = data;
      render(message);
      if (message && typeof WlfAdmin !== 'undefined') WlfAdmin.refreshBadges(true);
    } catch (err) {
      if (state !== target || run !== target.run) return;
      if (!target.data) { const root = el('tab-' + tab); if (root) root.innerHTML = `<section class="card"><p role="alert">${h(cleanError(err))}</p></section>`; }
      else if (el('flowStatus')) el('flowStatus').textContent = cleanError(err);
      target.cursors.pop();
    }
  }

  async function exportReport() {
    const button = el('flowExport'), status = el('flowStatus'), page = PAGE[tab];
    if (el('flowFilters').dataset.unsaved) { status.textContent = 'Apply filters before downloading the report.'; return; }
    button.disabled = true;
    status.textContent = 'Building Excel report…';
    try {
      const r = await call('getDamageFlowReport', {...state.filters, view: page.view});
      const cols = [['Demand ID', i => i.reference], ['Support request ID', i => i.requestReference], ['Support team', i => teamName(i.category)],
        ['Project name', i => i.project], ['Lift ID', i => i.lift], ['Item name', i => i.itemName], ['Item code', i => i.itemCode], ['Item model/spec', i => i.itemSpec],
        ['Warranty status', i => i.warranty || 'Not specified'], ['Supplier', i => i.supplier], ['Item price (BDT)', i => i.itemPrice == null ? '' : i.itemPrice], ['Quantity', i => i.quantity], ['Status', i => stageText(i.stage)],
        ['Sent to Site (Dhaka)', i => time(i.sentAt)], ['Sent by', i => i.sentBy || ''], ['Received at Factory (Dhaka)', i => time(i.factoryAt)], ['Received by', i => i.factoryBy || ''],
        ['Repaired (Dhaka)', i => time(i.repairedAt)], ['Repaired by', i => i.repairedBy || ''], ['Warranty Store (Dhaka)', i => time(i.storeAt)], ['Given by', i => i.storeBy || ''],
        ['Wasted (Dhaka)', i => time(i.wastedAt)], ['Wasted by', i => i.wastedBy || ''], ['Waste Done (Dhaka)', i => time(i.wasteDoneAt)], ['Waste Done by', i => i.wasteDoneBy || '']];
      const wk = x => x === 'Warranty' ? 0 : x === 'Non-warranty' ? 1 : 2, byItem = new Map();
      for (const i of r.rows) { const k = (i.itemName || '').toLowerCase(), e = byItem.get(k) || {name: i.itemName, n: [0, 0, 0]}; e.n[wk(i.warranty)] += Number(i.quantity) || 0; byItem.set(k, e); }
      const s = r.stats;
      await WlfExports.excel([
        {name: page.title, headers: cols.map(([c]) => c), rows: r.rows.map(i => cols.map(([, f]) => f(i)))},
        {name: 'Warranty summary (pcs)', headers: ['Component', 'Warranty', 'Non-warranty', 'Not specified', 'Total'],
          rows: [...byItem.values()].sort((a, b) => (b.n[0] + b.n[1] + b.n[2]) - (a.n[0] + a.n[1] + a.n[2])).map(e => [e.name, ...e.n, e.n[0] + e.n[1] + e.n[2]])},
        {name: 'Totals (pcs)', headers: ['Measure', 'Pieces'], rows: [['Sent to site', s.sent], ['Received at factory', s.received], ['Pending repair', s.pending],
          ['Repaired', s.repaired], ['Given to warranty store', s.store], ['Wasted', s.wasted], ['Waste pending', s.wastePending], ['Waste done', s.wasteDone]]},
        {name: 'By component', headers: ['Component', 'Back at factory', 'Pending', 'Repaired', 'Warranty store', 'Wasted'],
          rows: r.components.map(c => [c.component, c.received, c.pending, c.repaired, c.store, c.wasted])}
      ], 'WLF-' + page.title.replace(/ /g, '-') + '-' + AccessCore.dateKey(new Date()));
      status.textContent = `Excel downloaded for ${r.total} item(s).`;
    } catch (err) { status.textContent = cleanError(err); }
    finally { button.disabled = false; }
  }

  function open(name) {
    /* the two pages use the same element IDs, so only the open page keeps its content */
    for (const other of Object.keys(PAGE)) if (other !== name) el('tab-' + other)?.replaceChildren();
    tab = name;
    state = {filters: {}, cursors: [], data: null, run: 0};
    const root = el('tab-' + tab);
    if (root) root.innerHTML = '<section class="card"><p class="note">Loading…</p></section>';
    load();
  }
  function refresh() { if (visible() && state) load(); }

  document.addEventListener('DOMContentLoaded', () => {
    const anchor = document.querySelector('#nav [data-tab="damage-demand"]');
    if (!anchor) return;
    anchor.insertAdjacentHTML('afterend',
      '<button data-tab="damage-repair" hidden><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M14.7 6.3a4 4 0 0 0-5.4 5.4L3 18v3h3l6.3-6.3a4 4 0 0 0 5.4-5.4l-2.6 2.6-2.4-.6-.6-2.4z"/></svg>Damage Repair</button>' +
      '<button data-tab="damage-waste" hidden><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M3 6h18M8 6V4h8v2M6 6l1 14h10l1-14M10 10v6M14 10v6"/></svg>Damage Waste</button>');
    const content = document.querySelector('.content');
    content.insertAdjacentHTML('beforeend', '<section id="tab-damage-repair" class="tab-content hidden"></section><section id="tab-damage-waste" class="tab-content hidden"></section>');
    PAGES['damage-repair'] = ['Damage Repair', 'Damaged items back from site: repair, warranty store or waste'];
    PAGES['damage-waste'] = ['Damage Waste', 'Damaged items that could not be repaired'];
  });
  const clear = () => { state = null; tab = ''; for (const id of ['tab-damage-repair', 'tab-damage-waste']) el(id)?.replaceChildren(); };
  window.addEventListener('wlf-logout', clear);
  return {open, refresh};
})();
