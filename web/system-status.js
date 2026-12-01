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
      '<div id="wlfErrorList" aria-live="polite">Loading…</div></section>';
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
    status(); errors();
  }
  return {mount};
})();
