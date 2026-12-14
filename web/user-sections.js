/* v3.4.0: User Management for the Super Admin: users by section, and a quick access panel.
   Click a section card to list its users; click a user to see every access grouped by menu.
   Remove / Undo and + Add access are staged and saved together with the same server call as the
   full editor ("saveAppUserAccess"), so the server checks every change as before.
   The current user list, search, status filter and full editor stay below unchanged. */
(function () {
  'use strict';
  const h = v => String(v == null ? '' : v).replace(/[&<>"']/g, c => ({'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'}[c]));
  const state = {section: 'All sections', email: '', q: '', addQ: '', removed: new Set(), added: new Set(), busy: false, msg: '', msgError: false};
  let ctx = null;

  const sectionList = () => { const l = (window.LiftCore && window.LiftCore.sections) || window.SECTIONS; return Array.isArray(l) ? l.slice() : []; };
  /* counts: approved users by section; pending users apart */
  function counts(users) {
    const by = {}, approved = users.filter(u => u.status === 'Approved');
    for (const u of approved) { const s = u.section || 'No section'; by[s] = (by[s] || 0) + 1; }
    const cards = [['All sections', approved.length]];
    for (const s of sectionList()) cards.push([s, by[s] || 0]);
    if (by['No section']) cards.push(['No section', by['No section']]);
    for (const s of Object.keys(by)) if (s !== 'No section' && !sectionList().includes(s)) cards.push([s, by[s]]);
    cards.push(['Pending', users.filter(u => u.status === 'Pending').length]);
    return cards;
  }
  function usersOf(users, section) {
    if (section === 'Pending') return users.filter(u => u.status === 'Pending');
    const approved = users.filter(u => u.status === 'Approved');
    if (section === 'All sections') return approved;
    if (section === 'No section') return approved.filter(u => !u.section);
    return approved.filter(u => u.section === section);
  }
  const isSuper = u => u && u.role === 'Super Admin';
  const label = (catalog, key) => { const c = catalog.find(x => x.key === key); return c ? c.label : key; };
  const group = (catalog, key) => { const c = catalog.find(x => x.key === key); return c ? c.group : 'Other'; };
  /* the options the full editor offers this user (same list, so nothing new can be added that the editor would not offer) */
  function offered(root, email) {
    const box = [...root.querySelectorAll('[data-access-user]')].find(x => x.dataset.accessUser === email);
    const holder = box && (box.closest('details.access-user') || box);
    return holder ? [...holder.querySelectorAll('.access-group input[type=checkbox]')].map(x => x.value) : [];
  }
  function grouped(catalog, keys) {
    const out = new Map();
    for (const k of keys) { const g = group(catalog, k); if (!out.has(g)) out.set(g, []); out.get(g).push(k); }
    for (const list of out.values()) list.sort((a, b) => label(catalog, a).localeCompare(label(catalog, b)));
    return [...out.entries()].sort((a, b) => a[0].localeCompare(b[0]));
  }
  function resetEdits() { state.removed = new Set(); state.added = new Set(); state.addQ = ''; }
  const pending = () => state.added.size + state.removed.size > 0;
  /* v3.4.0 fix: ask before unsaved changes are dropped */
  function okToLeave() { return !pending() || window.confirm('Discard the unsaved changes?'); }
  function closePanel() { if (!okToLeave()) return; state.email = ''; resetEdits(); state.msg = ''; state.msgError = false; render(); }
  /* v3.4.0 fix: leaving User Management starts it fresh next time (All sections, no user, top of the page) */
  function resetAll() { state.section = 'All sections'; state.email = ''; state.q = ''; resetEdits(); state.msg = ''; state.msgError = false; state.busy = false; }
  function scrollTop(el) {
    for (let n = el; n && n !== document.body; n = n.parentElement) { const cs = getComputedStyle(n); if (/(auto|scroll)/.test(cs.overflowY) && n.scrollHeight > n.clientHeight) n.scrollTop = 0; }
    if (document.scrollingElement) document.scrollingElement.scrollTop = 0;
  }
  let watched = null;
  function watchTab(root) {
    const tab = root.closest('#tab-users') || document.getElementById('tab-users');
    if (!tab || watched === tab) return;
    watched = tab;
    let wasHidden = tab.classList.contains('hidden');
    new MutationObserver(() => {
      const hidden = tab.classList.contains('hidden');
      if (hidden && !wasHidden) { resetAll(); if (ctx) render(); }
      if (!hidden && wasHidden) scrollTop(tab);
      wasHidden = hidden;
    }).observe(tab, {attributes: true, attributeFilter: ['class']});
  }
  if (typeof document !== 'undefined') document.addEventListener('keydown', e => {
    if (e.key !== 'Escape' || !state.email || !ctx || !ctx.root.isConnected) return;
    const tab = document.getElementById('tab-users');
    if (tab && tab.classList.contains('hidden')) return;
    if (document.querySelector('dialog[open]')) return;
    closePanel();
  });

  function render() {
    if (!ctx || !ctx.root.isConnected) return;
    const {root, d} = ctx, el = root.querySelector('#usBlock');
    if (!el) return;
    const cards = counts(d.users);
    if (!cards.some(c => c[0] === state.section)) state.section = 'All sections';
    const q = state.q.trim().toLowerCase();
    const list = usersOf(d.users, state.section).filter(u => !q || (u.name + ' ' + (u.empId || '') + ' ' + u.email).toLowerCase().includes(q))
      .sort((a, b) => String(a.name).localeCompare(String(b.name)));
    if (state.email && !d.users.some(u => u.email === state.email)) state.email = '';
    const u = d.users.find(x => x.email === state.email);
    el.innerHTML = `<div class="us-head"><h3>Users by section</h3><p class="note">${cards[0][1]} approved · ${cards[cards.length - 1][1]} pending · click a section, then a name</p></div>
      <div class="us-cards" role="list">${cards.map(([s, n]) => `<button type="button" class="us-card${s === state.section ? ' on' : ''}${s === 'Pending' && n ? ' warn' : ''}" data-us-section="${h(s)}" aria-pressed="${s === state.section}"><b>${n}</b><span>${h(s)}</span></button>`).join('')}</div>
      <div class="us-split">
        <section class="us-list" aria-label="Users in ${h(state.section)}">
          <h4>${h(state.section)} · ${list.length} user${list.length === 1 ? '' : 's'}</h4>
          <input id="usSearch" placeholder="Search name, ID or email" autocomplete="off" value="${h(state.q)}">
          <div class="us-rows">${list.map(x => `<button type="button" class="us-row${x.email === state.email ? ' on' : ''}" data-us-user="${h(x.email)}"><span><b>${h(x.name)}${x.empId ? ' (' + h(x.empId) + ')' : ''}</b><small>${h(x.role || '')}${x.section && state.section === 'All sections' ? ' · ' + h(x.section) : ''}${x.status !== 'Approved' ? ' · ' + h(x.status) : ''}</small></span><em>${isSuper(x) ? 'all' : (x.permissions || []).length}</em></button>`).join('') || '<p class="note">No users here.</p>'}</div>
        </section>
        <section class="us-panel" aria-live="polite">${u ? panel(u) : '<p class="note us-empty">Click a name to see that user\'s access.</p>'}</section>
      </div>`;
    bind();
  }

  function panel(u) {
    const {d, root} = ctx, cat = d.catalog || [];
    const head = `<div class="us-ph"><div><h4>${h(u.name)}${u.empId ? ' (' + h(u.empId) + ')' : ''}</h4><p class="note">${h(u.email)} · ${h(u.role || '')} · ${h(u.section || 'No section')} · ${h(u.status)}</p></div>
      <div class="us-ph-actions"><button type="button" class="btn ghost" id="usFull">Open full edit</button><button type="button" class="btn ghost us-close" id="usClose" aria-label="Close this user">× Close</button></div></div>`;
    if (isSuper(u)) return head + '<p class="note">Super Admin has every access. Change the role in the full editor if needed.</p>';
    const have = (u.permissions || []).slice();
    const shown = [...have, ...state.added];
    const rows = grouped(cat, shown).map(([g, keys]) => `<div class="us-group"><h5>${h(g)}</h5>${keys.map(k => {
      const add = state.added.has(k), rem = state.removed.has(k);
      return `<div class="us-acc${add ? ' added' : ''}${rem ? ' removed' : ''}"><span>${add ? '+ ' : ''}${h(label(cat, k))}</span><button type="button" class="btn ghost sm" data-us-${add || rem ? 'undo' : 'remove'}="${h(k)}">${add || rem ? 'Undo' : 'Remove'}</button></div>`;
    }).join('')}</div>`).join('') || '<p class="note">No access yet.</p>';
    const can = offered(root, u.email).filter(k => !have.includes(k) && !state.added.has(k));
    const aq = state.addQ.trim().toLowerCase();
    const options = can.filter(k => !aq || (label(cat, k) + ' ' + group(cat, k)).toLowerCase().includes(aq))
      .sort((a, b) => (group(cat, a) + label(cat, a)).localeCompare(group(cat, b) + label(cat, b)));
    const changes = state.added.size + state.removed.size;
    return head + `<p class="note">${have.length} access${have.length === 1 ? '' : 'es'}</p>${rows}
      <div class="us-add"><div class="us-add-head"><b>+ Add access</b><small>only accesses this user does not have</small></div>
        <input id="usAddSearch" placeholder="Search access, such as NBSL, QMS or Damage" autocomplete="off" value="${h(state.addQ)}">
        <div class="us-options">${options.slice(0, 60).map(k => `<label class="us-opt"><input type="checkbox" data-us-add="${h(k)}"> <span>${h(label(cat, k))}</span><small>${h(group(cat, k))}</small></label>`).join('') || `<p class="note">${can.length ? 'Nothing matches.' : 'This user already has every access offered for this role.'}</p>`}
        ${options.length > 60 ? '<p class="note">Type to narrow the list (' + options.length + ' found).</p>' : ''}</div></div>
      <div class="us-save"><span class="${state.msgError ? 'error-text' : 'note'}" id="usMsg" role="status">${h(state.msg || (changes ? state.added.size + ' added · ' + state.removed.size + ' removed' : 'No changes yet'))}</span>
        <button type="button" class="btn ghost" id="usCancel"${changes ? '' : ' hidden'}>Cancel</button><button type="button" class="btn" id="usSave"${changes && !state.busy ? '' : ' disabled'}>${state.busy ? 'Saving…' : 'Save changes'}</button></div>`;
  }

  function bind() {
    const {root} = ctx, el = root.querySelector('#usBlock');
    el.querySelectorAll('[data-us-section]').forEach(b => { b.onclick = () => { if (state.section === b.dataset.usSection) return; if (!okToLeave()) return; state.section = b.dataset.usSection; state.q = ''; state.email = ''; resetEdits(); state.msg = ''; render(); }; });
    el.querySelectorAll('[data-us-user]').forEach(b => { b.onclick = () => { if (state.email !== b.dataset.usUser) { if (!okToLeave()) return; state.email = b.dataset.usUser; resetEdits(); state.msg = ''; state.msgError = false; } render(); }; });
    const s = el.querySelector('#usSearch');
    if (s) s.oninput = () => { state.q = s.value; const pos = s.selectionStart; render(); const n = root.querySelector('#usSearch'); n.focus(); n.setSelectionRange(pos, pos); };
    const a = el.querySelector('#usAddSearch');
    if (a) a.oninput = () => { state.addQ = a.value; const pos = a.selectionStart; render(); const n = root.querySelector('#usAddSearch'); n.focus(); n.setSelectionRange(pos, pos); };
    el.querySelectorAll('[data-us-remove]').forEach(b => { b.onclick = () => { state.removed.add(b.dataset.usRemove); state.msg = ''; render(); }; });
    el.querySelectorAll('[data-us-undo]').forEach(b => { b.onclick = () => { state.removed.delete(b.dataset.usUndo); state.added.delete(b.dataset.usUndo); state.msg = ''; render(); }; });
    el.querySelectorAll('[data-us-add]').forEach(c => { c.onchange = () => { if (c.checked) state.added.add(c.dataset.usAdd); state.msg = ''; render(); }; });
    const cancel = el.querySelector('#usCancel');
    if (cancel) cancel.onclick = () => { resetEdits(); state.msg = ''; render(); };
    const close = el.querySelector('#usClose');
    if (close) close.onclick = closePanel;
    const full = el.querySelector('#usFull');
    if (full) full.onclick = () => {
      const box = [...root.querySelectorAll('[data-access-user]')].find(x => x.dataset.accessUser === state.email);
      const det = box && box.closest('details.access-user');
      if (!det) return;
      det.hidden = false; det.open = true; det.scrollIntoView({behavior: 'smooth', block: 'start'});
    };
    const save = el.querySelector('#usSave');
    if (save) save.onclick = saveNow;
  }

  async function saveNow() {
    const {d} = ctx, u = d.users.find(x => x.email === state.email);
    if (!u || state.busy) return;
    const permissions = [...new Set([...(u.permissions || []).filter(k => !state.removed.has(k)), ...state.added])];
    state.busy = true; state.msg = 'Saving…'; state.msgError = false; render();
    try {
      const updated = await ctx.save({email: u.email, accessRevision: Number(u.accessRevision || 0), name: u.name, empId: u.empId || '',
        section: u.section || '', superAdmin: false, status: u.status, permissions});
      const added = state.added.size, removed = state.removed.size;
      Object.assign(u, {permissions: updated.permissions || permissions, accessRevision: updated.accessRevision});
      resetEdits(); state.busy = false;
      state.msg = 'Saved: ' + added + ' added, ' + removed + ' removed.';
      render();
      /* the full editor below is rebuilt with the saved ticks */
      if (ctx.reload) ctx.reload();
    } catch (err) {
      state.busy = false; state.msgError = true;
      const m = err && err.message || String(err);
      state.msg = /revision|changed by|out of date/i.test(m) ? 'Someone changed this user meanwhile. The list was refreshed; make the change again.' : m;
      render();
      if (/revision|changed by|out of date/i.test(m) && ctx.reload) { resetEdits(); ctx.reload(); }
    }
  }

  function mount(root, d, api) {
    if (!root || !d || !Array.isArray(d.users)) return;
    ctx = {root, d, save: api.save, reload: api.reload};
    watchTab(root);
    let el = root.querySelector('#usBlock');
    if (!el) { el = document.createElement('section'); el.id = 'usBlock'; el.className = 'card us-block'; root.prepend(el); }
    const keepMsg = state.msg && !state.msgError ? state.msg : '';
    render();
    if (keepMsg) { state.msg = keepMsg; }
  }

  const api = {mount, _counts: counts, _usersOf: usersOf};
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  if (typeof window !== 'undefined') window.WlfUserSections = api;
})();
