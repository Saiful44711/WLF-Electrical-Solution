/* WLF v2.7.2 · System status card and Error log (Storage & Backup, Super Admin) + the error catcher for every page.
   The catcher sends an app error to the server (at most 5 per page load, the same message once); the server keeps
   at most 30 per account per hour and deletes everything after 7 days. */
const WLF_APP_VERSION = '__WLF_VERSION__';
(function () {
  'use strict';
  let sent = 0;
  const seen = new Set();
  function page() {
    const b = document.querySelector('#nav button.active');
    return (b && b.getAttribute('data-tab')) || 'start';
  }
  function report(message, detail) {
    try {
      if (sent >= 5 || typeof rpc !== 'function' || typeof T !== 'function' || !T()) return;
      const msg = String(message || 'Unknown error').slice(0, 500);
      if (seen.has(msg) || /logClientError|Failed to fetch|NetworkError|Load failed|SESSION_EXPIRED/i.test(msg)) return;
      seen.add(msg); sent++;
      Promise.resolve(rpc('logClientError', [T(), {page: page(), message: msg, detail: String(detail || '').slice(0, 2000),
        version: WLF_APP_VERSION, agent: navigator.userAgent.slice(0, 200)}])).catch(() => {});
    } catch (_) { /* the catcher itself never throws */ }
  }
  window.addEventListener('error', e => report(e.message || (e.error && e.error.message), (e.error && e.error.stack) || ((e.filename || '') + ':' + (e.lineno || ''))));
  window.addEventListener('unhandledrejection', e => { const r = e.reason || {}; report(r.message || String(r), r.stack || ''); });
  window.WlfReportError = report;
  /* v2.8.8: slow login / Technical Support opening is written to the Error log (only when it took 4 s or more), so the Super Admin can see real phone timings */
  function slow(label, ms) {
    if (!(ms >= 4000)) return;
    const c = navigator.connection || {};
    report('Slow: ' + label + ' took ' + (ms / 1000).toFixed(1) + ' s', 'network=' + (c.effectiveType || '?') + (c.rtt != null ? ' rtt=' + c.rtt + 'ms' : '') + (c.downlink != null ? ' downlink=' + c.downlink + 'Mbps' : ''));
  }
  let loginAt = 0;
  document.addEventListener('click', ev => { if (ev.target && ev.target.closest && ev.target.closest('#loginBtn')) loginAt = performance.now(); }, true);
  document.addEventListener('keydown', ev => { if (ev.key === 'Enter' && ev.target && ev.target.id === 'loginPassword') loginAt = performance.now(); }, true);
  window.addEventListener('wlf-ready', () => { if (loginAt) { slow('Login', performance.now() - loginAt); loginAt = 0; } });
  window.WlfSlow = slow;
})();

const WlfSystemStatus = (() => {
  'use strict';
  const h = v => esc(String(v ?? ''));
  const cmp = (a, b) => { const x = String(a).split('.').map(Number), y = String(b).split('.').map(Number); for (let i = 0; i < 3; i++) { if ((x[i] || 0) !== (y[i] || 0)) return (x[i] || 0) - (y[i] || 0); } return 0; };
  const when = iso => iso ? new Date(iso).toLocaleString('en-GB', {timeZone: 'Asia/Dhaka', day: '2-digit', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit', hour12: false}) : '—';
  function mount(root, api) {
    if (!root) return;
    const account = T(), current = () => root.isConnected && T() === account;
    root.innerHTML = '<section class="card wlf-module" id="wlfSystemCard"><h3>System status</h3>' +
      '<p class="note">The app, the database and the Edge Function must run the same version. If one is older, follow the step shown in red.</p>' +
      '<div id="wlfSystemRows" aria-live="polite">Checking…</div></section>' +
      '<section class="card wlf-module" id="wlfErrorCard"><h3>Error log</h3>' +
      '<p class="note">Errors that appeared in the app on anyone\'s phone or computer, newest first. Kept for 7 days, then deleted automatically.</p>' +
      '<div class="wlf-tools-actions"><button type="button" class="btn ghost" id="wlfErrorRefresh">Refresh</button><button type="button" class="btn ghost" id="wlfErrorClear">Delete all</button></div>' +
      '<div id="wlfErrorList" aria-live="polite">Loading…</div></section>' +
      '<section class="card wlf-module" id="wlfSizeCard"><h3>Database size</h3>' +
      '<p class="note">How much of the Supabase space is used. On the Supabase Free plan the database limit is 500 MB and file storage 1 GB; check your own plan in the Supabase Dashboard (Usage).</p>' +
      '<div id="wlfSizeRows" aria-live="polite">Checking…</div></section>' +
      '<section class="card wlf-module" id="wlfAdminLogCard"><h3>Super Admin action log</h3>' +
      '<p class="note">Deletes, restores, Undo, imports, settings and access changes made by a Super Admin in the last 7 days, newest first. Older entries are deleted automatically.</p>' +
      '<form class="wlf-tools-actions" id="wlfUserFind"><label class="sr-only" for="wlfUserFindQ">User ID or name</label><input id="wlfUserFindQ" type="search" maxlength="80" placeholder="Search a user by ID or name"><button type="submit" class="btn">Show access</button></form>' +
      '<div id="wlfUserFindOut" aria-live="polite"></div>' +
      '<div class="wlf-tools-actions">' +
      '<button type="button" class="btn ghost" id="wlfAdminLogRefresh">Refresh</button><button type="button" class="btn ghost" id="wlfAdminLogXlsx">Download Excel</button></div>' +
      '<div id="wlfAdminLogList" aria-live="polite">Loading…</div></section>' +
      '<section class="card wlf-module" id="wlfChatBackupCard"><h3>Chat backup</h3>' +
      '<p class="note">Chat of the support requests (text and photos) between two dates (Dhaka, both days included). The backup is an Excel file plus a ZIP of the photos. Deleting removes only the chat; the requests, solutions and reports stay.</p>' +
      '<div class="chat-backup-form"><label>From<input type="date" id="wlfChatFrom"></label><label>To<input type="date" id="wlfChatTo"></label></div>' +
      '<div class="wlf-tools-actions"><button type="button" class="btn" id="wlfChatBackup">Backup only</button><button type="button" class="btn ghost" id="wlfChatBackupDelete">Backup and delete</button><button type="button" class="btn ghost danger" id="wlfChatDeleteOnly">Delete without backup</button></div>' +
      '<p class="note" id="wlfChatStatus" role="status"></p>' +
      '<h4 style="margin:14px 0 4px">Unused photos</h4><p class="note">A photo whose chat message could not be sent stays in Storage without a message. Find them (older than one hour) and delete them to free space.</p>' +
      '<div class="wlf-tools-actions"><button type="button" class="btn ghost" id="wlfChatOrphanFind">Find unused photos</button><button type="button" class="btn ghost danger" id="wlfChatOrphanClean" hidden>Delete unused photos</button></div>' +
      '<p class="note" id="wlfChatOrphanStatus" role="status"></p></section>';
    const get = s => root.querySelector(s);
    async function status() {
      const rows = [], app = WLF_APP_VERSION;
      let db = '', edge = '', drive = null, edgeErr = '';
      try { db = (await rpc('getSession', [T()]))?.build || ''; } catch (_) { db = ''; }
      try { const v = await api.edge('version'); edge = v.edge || ''; drive = v.driveConfigured; }
      catch (err) { edgeErr = /Unsupported action/i.test(err.message) ? 'older than 2.7.2' : err.message; }
      if (!current()) return;
      const line = (name, value, ok, fix) => '<tr><td>' + h(name) + '</td><td>' + h(value || '—') + '</td><td>' +
        (ok ? '<span class="sys-ok">✓ OK</span>' : '<span class="error-text">✗ ' + h(fix) + '</span>') + '</td></tr>';
      rows.push(line('App (this page)', app, true, ''));
      rows.push(line('Database', db || 'unknown', db === app,
        !db ? 'Could not read the database version.' : cmp(db, app) < 0 ? 'Run UPDATE_V' + app.replace(/\./g, '') + '.sql in the Supabase SQL Editor.' : 'This page is older: press Ctrl+F5 (on a phone close and open the app).'));
      rows.push(line('Edge Function (wlf-maintenance)', edge || edgeErr, edge === app,
        edge && cmp(edge, app) > 0 ? 'This page is older: press Ctrl+F5.' : 'Deploy the v' + app + ' index.ts to the function named exactly wlf-maintenance (Verify JWT off).'));
      rows.push(line('Google Drive', drive === null ? '—' : drive ? 'Connected' : 'Not set up', drive === true, 'Google Drive is not set up. Read GOOGLE_DRIVE_SETUP_BN.html.'));
      get('#wlfSystemRows').innerHTML = '<div class="tbl-wrap"><table class="tbl" id="wlfSystemTable"><thead><tr><th>Part</th><th>Version</th><th>Check</th></tr></thead><tbody>' + rows.join('') + '</tbody></table></div>';
    }
    async function errors() {
      try {
        const out = await rpc('getClientErrors', [T(), {}]);
        if (!current()) return;
        get('#wlfErrorList').innerHTML = out.errors.length
          ? '<p class="note">' + out.total + ' error(s) in the last 7 days.</p><div class="tbl-wrap"><table class="tbl" id="wlfErrorTable"><thead><tr><th>Time (Dhaka)</th><th>Who</th><th>Page</th><th>Error</th><th>Version</th></tr></thead><tbody>' +
            out.errors.map(e => '<tr><td>' + h(when(e.at)) + '</td><td>' + h(e.who) + '</td><td>' + h(e.page) + '</td><td><details><summary>' + h(e.message) + '</summary><pre class="err-detail">' + h(e.detail || '—') + '\n' + h(e.agent) + '</pre></details></td><td>' + h(e.version) + '</td></tr>').join('') +
            '</tbody></table></div>'
          : '<p class="note">No errors in the last 7 days.</p>';
      } catch (err) {
        if (current()) get('#wlfErrorList').innerHTML = '<p class="error-text">' + h(/Unsupported|Unknown action|not allowed/i.test(err.message) ? 'Run UPDATE_V272.sql in Supabase to use the error log.' : err.message) + '</p>';
      }
    }
    get('#wlfErrorRefresh').onclick = () => { get('#wlfErrorList').textContent = 'Loading…'; errors(); status(); };
    get('#wlfErrorClear').onclick = async () => {
      if (!confirm('Delete every entry of the error log?')) return;
      try { await rpc('clearClientErrors', [T(), {}]); } catch (err) { get('#wlfErrorList').innerHTML = '<p class="error-text">' + h(err.message) + '</p>'; return; }
      errors();
    };
    /* v2.9.4: database size */
    const mb = b => b == null ? '—' : (Number(b) / 1048576).toLocaleString('en-GB', {maximumFractionDigits: 1}) + ' MB';
    async function size() {
      try {
        const s = await rpc('getDbSize', [T(), {}]);
        if (!current()) return;
        const bar = (used, limit) => { const pct = Math.min(100, Math.round(Number(used) / limit * 100)); return '<span class="sys-bar" role="img" aria-label="' + pct + '% of ' + mb(limit) + '"><i style="width:' + pct + '%" class="' + (pct >= 80 ? 'hot' : pct >= 60 ? 'warm' : '') + '"></i></span> ' + pct + '% of ' + mb(limit) + ' (Free plan)'; };
        get('#wlfSizeRows').innerHTML = '<div class="tbl-wrap"><table class="tbl" id="wlfSizeTable"><thead><tr><th>Part</th><th>Used</th><th>Free plan limit</th></tr></thead><tbody>' +
          '<tr><td>Database</td><td>' + h(mb(s.database)) + '</td><td>' + bar(s.database, 500 * 1048576) + '</td></tr>' +
          '<tr><td>File storage' + (s.fileCount != null ? ' (' + h(s.fileCount) + ' files)' : '') + '</td><td>' + h(mb(s.files)) + '</td><td>' + (s.files == null ? '—' : bar(s.files, 1024 * 1048576)) + '</td></tr></tbody></table></div>' +
          '<details><summary>Largest tables</summary><div class="tbl-wrap"><table class="tbl"><thead><tr><th>Table</th><th>Size</th><th>Rows (about)</th></tr></thead><tbody>' +
          (s.tables || []).map(t => '<tr><td>' + h(t.name) + '</td><td>' + h(mb(t.bytes)) + '</td><td>' + h(Number(t.rows).toLocaleString('en-GB')) + '</td></tr>').join('') + '</tbody></table></div></details>';
      } catch (err) {
        if (current()) get('#wlfSizeRows').innerHTML = '<p class="error-text">' + h(/Unsupported|Unknown action/i.test(err.message) ? 'Run UPDATE_V294.sql in Supabase to see the database size.' : err.message) + '</p>';
      }
    }
    /* v2.9.4: Super Admin action log */
    const NAMES = {deleteDocumentCategory: 'Deleted a document sub menu', deleteDocument: 'Deleted a document link', deleteDocumentFolder: 'Deleted a folder',
      resetAppUserPassword: 'Reset a password', deleteSupportRequest: 'Deleted a support request', saveSupportSchema: 'Changed a support form',
      deleteRiEntry: 'Deleted an R&I activity', deleteRiProject: 'Deleted an R&I project', deleteDamageDemand: 'Deleted a damage demand',
      undoDamageItem: 'Undo of a damage item step', undoDamageReceive: 'Undo Receive of a damage demand', clearClientErrors: 'Cleared the error log',
      deleteCatalogueRow: 'Deleted a Hardware Database row', renameCatalogueModel: 'Renamed a Hardware Database model', deleteCatalogueModel: 'Deleted a Hardware Database model',
      importCatalogue: 'Imported Hardware Database rows', deleteQmsLift: 'Deleted a QMS lift', deleteQmsField: 'Deleted a QMS field', saveSupportAging: 'Changed old-request colours',
      deleteAnnouncement: 'Deleted an announcement', restoreRecycleItem: 'Restored from the Recycle bin', purgeRecycleItems: 'Deleted permanently (Recycle bin)',
      purgeUsageLog: 'Deleted the old activity log', purgeUsageRange: 'Deleted activity log of a period', undoSupplierReceive: 'Undo Supplier Claim goods received',
      adminImportData: 'Imported data', adminImportComponents: 'Imported components', saveAppUserAccess: 'Changed a user',
      setRequestTest: 'Changed a test mark', deleteSupportChat: 'Deleted a chat message', purgeChat: 'Deleted chat', chatOrphans: 'Cleaned unused chat photos', saveSolarStandard: 'Changed the Walton Standard solar values', deleteQmsDraft: 'Deleted a QMS draft', chatMonthly: 'Monthly chat backup and delete'};
    const detailText = r => {
      const d = r.detail || {};
      if (r.action === 'saveAppUserAccess') {
        const c = d.changes || {}, out = [];
        for (const [k, v] of Object.entries(c)) {
          if (k === 'added' || k === 'removed') out.push((k === 'added' ? 'Ticks added: ' : 'Ticks removed: ') + (v || []).join(', '));
          else if (v && typeof v === 'object') out.push(k + ': ' + (v.from ?? '—') + ' → ' + (v.to ?? '—'));
        }
        return (d.user ? d.user + ' · ' : '') + out.join(' · ');
      }
      return Object.entries(d).map(([k, v]) => k + ': ' + v).join(' · ');
    };
    let logRows = [];
    async function adminLog() {
      try {
        const out = await rpc('getAdminLog', [T(), {}]);
        if (!current()) return;
        logRows = out.rows || [];
        get('#wlfAdminLogList').innerHTML = logRows.length
          ? '<p class="note">' + logRows.length + ' action(s)' + (logRows.length >= 500 ? ' (the newest 500)' : '') + '.</p><div class="tbl-wrap"><table class="tbl" id="wlfAdminLogTable"><thead><tr><th>Time (Dhaka)</th><th>Who</th><th>Action</th><th>Details</th></tr></thead><tbody>' +
            logRows.map(r => '<tr><td>' + h(when(r.at)) + '</td><td>' + h(r.by) + '</td><td>' + h(NAMES[r.action] || r.action) + '</td><td class="sys-detail">' + h(detailText(r)) + '</td></tr>').join('') + '</tbody></table></div>'
          : '<p class="note">No Super Admin action in the last 7 days.</p>';
      } catch (err) {
        if (current()) get('#wlfAdminLogList').innerHTML = '<p class="error-text">' + h(/Unsupported|Unknown action/i.test(err.message) ? 'Run UPDATE_V294.sql in Supabase to use the action log.' : err.message) + '</p>';
      }
    }
    /* v2.9.6: one user's current access and its change history */
    let tickLabels = {};
    const changeText = c => Object.entries(c || {}).map(([k, v]) => (k === 'added' || k === 'removed') ? (k === 'added' ? 'Ticks added: ' : 'Ticks removed: ') + (v || []).map(x => tickLabels[x] || x).join(', ')
      : v && typeof v === 'object' ? k + ': ' + (v.from ?? '—') + ' → ' + (v.to ?? '—') : '').filter(Boolean).join(' · ');
    get('#wlfUserFind').onsubmit = async ev => {
      ev.preventDefault();
      const out = get('#wlfUserFindOut'), q = get('#wlfUserFindQ').value.trim();
      out.textContent = 'Searching…';
      try {
        const r = await rpc('findUserAccess', [T(), {q}]);
        if (!current()) return;
        tickLabels = r.labels || {};
        out.innerHTML = (r.users || []).length ? r.users.map(u => '<div class="user-access-hit"><b>' + h(u.name) + (u.empId ? ' (' + h(u.empId) + ')' : '') + '</b> · ' + h(u.role) + ' · ' + h(u.status) + (u.section ? ' · ' + h(u.section) : '') + '<br><small>' + h(u.email) + '</small>' +
          '<details open><summary>Current access (' + u.permissions.length + ')</summary>' + (u.permissions.length ? '<ul>' + u.permissions.map(x => '<li>' + h(x) + '</li>').join('') + '</ul>' : '<p class="note">No access ticks.</p>') + '</details>' +
          '<details><summary>Access change history (' + u.history.length + ')</summary>' + (u.history.length ? '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>Time (Dhaka)</th><th>Changed by</th><th>Change</th></tr></thead><tbody>' +
            u.history.map(x => '<tr><td>' + h(when(x.at)) + '</td><td>' + h(x.by) + '</td><td class="sys-detail">' + h(changeText(x.changes)) + '</td></tr>').join('') + '</tbody></table></div>' : '<p class="note">No change recorded.</p>') + '</details></div>').join('')
          : '<p class="note">No user matches.</p>';
      } catch (err) { if (current()) out.innerHTML = '<p class="error-text">' + h(/Unsupported|Unknown action/i.test(err.message) ? 'Run UPDATE_V296.sql in Supabase to search users.' : err.message) + '</p>'; }
    };
    /* v2.9.6: chat backup of a period */
    const chatRun = mode => {
      const from = get('#wlfChatFrom').value, to = get('#wlfChatTo').value, st = get('#wlfChatStatus');
      if (!from || !to) { st.textContent = 'Choose both From and To dates.'; return; }
      if (from > to) { st.textContent = 'From date must be on or before To date.'; return; }
      ['#wlfChatBackup', '#wlfChatBackupDelete', '#wlfChatDeleteOnly'].forEach(x => { get(x).disabled = true; });
      WlfSupportX.adminChat({from, to}, mode, st).finally(() => ['#wlfChatBackup', '#wlfChatBackupDelete', '#wlfChatDeleteOnly'].forEach(x => { if (get(x)) get(x).disabled = false; }));
    };
    /* v2.9.7: chat photos that belong to no message */
    let orphanPaths = [];
    const orphanFind = async () => {
      const st = get('#wlfChatOrphanStatus');
      st.textContent = 'Checking Storage…'; get('#wlfChatOrphanClean').hidden = true;
      try {
        const r = await rpc('chatOrphans', [T(), {}]);
        if (!current()) return;
        orphanPaths = r.paths || [];
        if (r.storage === false) { st.textContent = 'Storage is not available.'; return; }
        st.textContent = Number(r.count) ? Number(r.count) + ' unused photo(s), ' + (Number(r.bytes) / 1048576).toFixed(1) + ' MB.' : 'No unused photos.';
        get('#wlfChatOrphanClean').hidden = !orphanPaths.length;
      } catch (err) { if (current()) st.textContent = /Unsupported|Unknown action/i.test(err.message) ? 'Run UPDATE_V297.sql in Supabase first.' : err.message; }
    };
    get('#wlfChatOrphanFind').onclick = orphanFind;
    get('#wlfChatOrphanClean').onclick = async () => {
      const st = get('#wlfChatOrphanStatus'), btn = get('#wlfChatOrphanClean');
      if (!orphanPaths.length || !confirm('Delete ' + orphanPaths.length + ' unused photo(s) from Storage? No chat message uses them.')) return;
      btn.disabled = true; st.textContent = 'Deleting…';
      try {
        const gone = await WlfChatStore.remove(orphanPaths);
        const r = await rpc('chatOrphans', [T(), {cleaned: gone.length}]);
        if (!current()) return;
        orphanPaths = r.paths || [];
        st.textContent = 'Deleted ' + gone.length + ' photo(s).' + (Number(r.count) ? ' ' + Number(r.count) + ' still left.' : '');
        btn.hidden = !orphanPaths.length;
      } catch (err) { if (current()) st.textContent = err.message; } finally { btn.disabled = false; }
    };
    get('#wlfChatBackup').onclick = () => chatRun('backup');
    get('#wlfChatBackupDelete').onclick = () => chatRun('backup-delete');
    get('#wlfChatDeleteOnly').onclick = () => chatRun('delete');
    get('#wlfAdminLogRefresh').onclick = () => { get('#wlfAdminLogList').textContent = 'Loading…'; adminLog(); size(); };
    get('#wlfAdminLogXlsx').onclick = async () => {
      try {
        await WlfExports.excel([{name: 'Super Admin log', headers: ['Time (Dhaka)', 'Who', 'Action', 'Details'],
          rows: logRows.map(r => [when(r.at), r.by, NAMES[r.action] || r.action, detailText(r)])}], 'WLF-Super-Admin-Log');
      } catch (err) { get('#wlfAdminLogList').insertAdjacentHTML('afterbegin', '<p class="error-text">' + h(err.message) + '</p>'); }
    };
    status(); errors(); size(); adminLog();
  }
  return {mount};
})();
