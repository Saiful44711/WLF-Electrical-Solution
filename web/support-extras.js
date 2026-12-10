/* WLF v2.9.6 · Technical Support extras
   v2.9.7: "Backup and delete chat" / "Delete chat" of one request for the Super Admin and for users with the
   "chat:delete" tick (requests whose chat they can open); timers count from the server clock; a photo whose
   message could not be sent is removed again; a delete is confirmed by the server.
   - Waiting for site data: the strip on the card, the timers and the buttons in the request
   - Chat inside a request (requester, R&I, Super Admin) with photos; the unread count on the card
   - Chat backup / delete (one request here, a period in Storage & Backup)
   Chat is never part of a report. All rules are checked again by the server (UPDATE_V296.sql). */
const WlfSupportX = (() => {
  'use strict';
  const host = () => window.WlfSupportHost;
  const h = v => esc(String(v ?? ''));
  let chatNote = {id: '', text: ''};
  const el = id => document.getElementById(id);
  const me = () => host().me() || {};
  const ms = s => Math.max(0, Number(s) || 0) * 1000;
  const elapsed = x => host().elapsed(x);
  const clock = iso => host().clock(iso);
  const when = iso => iso ? new Date(iso).toLocaleString('en-GB', {timeZone: 'Asia/Dhaka', day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit', hour12: false}) : '';
  const now = () => (window.WlfClock ? WlfClock.now() : Date.now());
  const errText = e => String((e && e.message) || e || 'Failed').replace(/^.*?(SESSION_EXPIRED)/, '$1');

  /* ------------------------------------------------------------ timers */
  function waitMs(w) { return ms(w.seconds) + (w.since ? now() - Date.parse(w.since) : 0); }
  function workMs(w) {
    if (!w.receivedAt) return null;
    const since = Date.parse(w.receivedAt), runWait = w.since ? now() - Math.max(since, Date.parse(w.since)) : 0;
    return Math.max(0, now() - since - ms(w.secondsSinceReceive) - runWait);
  }
  function tick() {
    document.querySelectorAll('[data-sx-wait]').forEach(n => {
      const w = JSON.parse(n.dataset.sxWait || '{}');
      const kind = n.dataset.sxKind;
      if (kind === 'running') n.textContent = 'waiting ' + elapsed(now() - Date.parse(w.since));
      else if (kind === 'wait') n.textContent = elapsed(waitMs(w));
      else if (kind === 'work') { const x = workMs(w); if (x != null) n.textContent = elapsed(x); }
      else if (kind === 'card') { const x = workMs(w); if (x != null) n.textContent = 'Working for ' + elapsed(x); }
    });
  }
  setInterval(() => { if (document.visibilityState !== 'hidden') tick(); }, 30000);
  const live = (w, kind, text) => '<span data-sx-kind="' + kind + '" data-sx-wait="' + h(JSON.stringify({since: w.since, seconds: w.seconds, secondsSinceReceive: w.secondsSinceReceive, receivedAt: w.receivedAt})) + '">' + h(text) + '</span>';

  /* the In process strip on a card while waiting (or the working time without the waits) */
  function strip(t, busy) {
    const w = t.siteWait;
    if (!w || t.status !== 'Received') return '';
    if (w.since) {
      return '<span class="req-strip req-site"><span class="req-pulse sx-pause" aria-hidden="true"></span><span>Waiting for site data from <b>' + h(w.requester) + '</b> · since ' + h(clock(w.since)) + '</span>' +
        '<span class="req-who">' + live(w, 'running', 'waiting ' + elapsed(now() - Date.parse(w.since))) + '</span></span>';
    }
    if (!Number(w.count)) return '';
    const who = busy ? busy.engineer : (t.assignedToLabel || host().name(t.assignedTo));
    return '<span class="req-strip req-work"><span class="req-pulse" aria-hidden="true"></span><span>In process · received by R&amp;I <b>' + h(who) + '</b>' + (w.receivedAt ? ' · ' + h(clock(w.receivedAt)) : '') + '</span>' +
      '<span class="req-who">' + live(w, 'card', 'Working for ' + elapsed(workMs(w) || 0)) + ' · waited ' + h(elapsed(waitMs(w))) + '</span></span>';
  }

  /* the corner of a card: unread chat, total waiting time */
  function badge(t) {
    let out = '';
    if (Number(t.chatUnread) > 0) out += '<span class="sx-chat-dot" title="' + h(t.chatUnread) + ' new chat message(s)" aria-label="' + h(t.chatUnread) + ' new chat message(s)">💬 ' + h(t.chatUnread) + '</span>';
    const w = t.siteWait;
    if (w && Number(w.count) && !w.since && t.status !== 'Received') out += '<span class="sx-waited" title="Waiting for site data, total">⏸ ' + h(elapsed(waitMs(w))) + '</span>';
    return out;
  }

  /* ------------------------------------------------------------ the panel inside a request */
  function panel(t, ctx) {
    const u = me(), w = t.siteWait, owner = ctx.owned && u.role === 'R&I' && t.status === 'Received';
    const requester = t.createdBy === u.email, sa = u.role === 'Super Admin';
    const purge = sa || (u.permissions || []).includes('chat:delete');
    let html = '';
    if (w && (w.since || Number(w.count) || w.receivedAt)) {
      html += '<div class="sx-times">';
      if (w.receivedAt) html += '<div><span>Total working time</span><b>' + live(w, 'work', elapsed(workMs(w) || 0)) + '</b><small>since received, waiting left out</small></div>';
      if (Number(w.count)) html += '<div><span>Waiting for site data</span><b>' + live(w, 'wait', elapsed(waitMs(w))) + '</b><small>' + h(w.count) + ' time' + (Number(w.count) === 1 ? '' : 's') + ', total</small></div>';
      html += '</div>';
    }
    if (w && w.since) {
      html += '<div class="sx-waitbox" role="status"><b>⏸ Waiting for site data from ' + h(w.requester) + '</b><span>since ' + h(clock(w.since)) + ' · ' + live(w, 'running', 'waiting ' + elapsed(now() - Date.parse(w.since))) + '</span>' +
        (w.note ? '<p>' + h(w.note) + '</p>' : '') + '<div class="engineering-actions">' +
        (requester || sa ? '<button type="button" class="btn" id="sxSent">Site data sent</button>' : '') +
        (owner || sa ? '<button type="button" class="btn ghost" id="sxReceived">Site data received</button>' : '') + '</div></div>';
    } else if (owner) {
      html += '<div class="support-action-form sx-askform"><label for="sxNote">Need data from the site? The requester gets a notification and the waiting time is kept apart</label>' +
        '<input id="sxNote" maxlength="1000" placeholder="What is needed (optional), e.g. drive parameter photo">' +
        '<div class="engineering-actions"><button type="button" class="btn ghost" id="sxWait">Waiting for site data</button></div></div>';
    }
    const ac = t.autoCheck;
    if (ac && ac.state === 'run' && ac.canAnswer && chatOpen !== t.id && autoOpened !== t.id) { chatOpen = t.id; autoOpened = t.id; }
    if (ac) html += autoLine(ac);
    if (t.chatUnread !== undefined) {
      const n = Number(t.chatUnread) || 0, all = Number(t.chatCount) || 0;
      html += '<details class="sx-chat" id="sxChat"' + (chatOpen === t.id ? ' open' : '') + '><summary>💬 Chat' + (all ? ' <small>(' + all + ')</small>' : '') + (n ? ' <span class="sx-chat-dot">' + n + ' new</span>' : '') + '</summary>' +
        '<p class="note">Between the requester, R&amp;I and the Super Admin. Not part of any report.</p>' +
        '<div class="sx-chat-list" id="sxChatList" aria-live="polite">' + (chatOpen === t.id && chatFor === t.id ? chatHTML(chatItems, chatSuper) : 'Loading…') + '</div>' +
        '<div id="sxAutoBox">' + (chatOpen === t.id && chatFor === t.id ? autoBox(chatAuto) : '') + '</div>' +
        '<form class="sx-chat-form" id="sxChatForm"><textarea id="sxChatText" rows="2" maxlength="2000" placeholder="Write a message">' + h(chatDraft.id === t.id ? chatDraft.text : '') + '</textarea>' +
        '<div class="sx-chat-row"><label class="btn ghost sx-photo-btn">📷 Photo<input type="file" id="sxChatPhoto" accept="image/*" hidden></label><span id="sxChatPhotoName" class="note"></span>' +
        '<button type="submit" class="btn" id="sxChatSend">Send</button></div><p class="note" id="sxChatStatus" role="status">' + h(chatNote.id === t.id ? chatNote.text : '') + '</p></form>' +
        (purge ? '<div class="engineering-actions sx-chat-admin"><button type="button" class="btn ghost" id="sxChatBackupDelete">Backup and delete chat</button><button type="button" class="btn ghost danger" id="sxChatDelete">Delete chat (no backup)</button></div>' : '') +
        '</details>';
    }
    return html ? '<section class="sx-panel">' + html + '</section>' : '';
  }

  async function step(t, kind, button) {
    const status = el('supportActionStatus');
    button.disabled = true;
    if (status) status.textContent = 'Saving…';
    try {
      const r = await rpc('siteData', [T(), {id: t.id, step: kind, note: kind === 'wait' && el('sxNote') ? el('sxNote').value : ''}]);
      host().apply(Object.assign({}, t, r.ticket), t.status);
      const s = el('supportActionStatus');
      if (s) s.textContent = kind === 'wait' ? 'The requester was notified. Waiting time is counted separately.' : kind === 'sent' ? 'The R&I engineer was notified.' : 'Waiting ended.';
    } catch (err) { button.disabled = false; if (status) status.textContent = errText(err); }
  }

  /* ------------------------------------------------------------ chat */
  let chatOpen = null, chatTimer = null, chatItems = [], chatFor = null, chatSuper = false, chatDraft = {id: null, text: ''}, chatAuto = null, autoOpened = null;

  /* ------------------------------------------------------------ v2.9.9: auto check from Troubleshooting */
  function autoLine(ac) {
    const total = Number(ac.total) || 0, at = Math.min(Number(ac.step) + 1, total);
    const text = ac.state === 'run' ? 'Auto check: step ' + at + ' of ' + total + (ac.canAnswer ? ' · your answer is needed in the chat' : ' · waiting for the requester')
      : ac.state === 'fixed' ? 'Auto check: fixed at step ' + (Number(ac.fixedStep) + 1) + ' (R&I confirms and closes the request)'
      : ac.state === 'done' ? 'Auto check: all ' + total + ' steps checked, not fixed. R&I takes over.'
      : 'Auto check stopped: R&I took over in the chat.';
    return '<div class="sx-autoline sx-auto-' + h(ac.state) + '" role="status">🤖 ' + h(text) + '</div>';
  }
  function autoBox(ac) {
    if (!ac || ac.state !== 'run' || !ac.canAnswer) return '';
    return '<div class="sx-autobox"><span>Step ' + h(Math.min(Number(ac.step) + 1, ac.total)) + ' of ' + h(ac.total) + ': check it, then answer</span>' +
      '<div class="engineering-actions"><button type="button" class="btn sx-auto-next" data-auto="next">OK, next step</button>' +
      '<button type="button" class="btn ghost" data-auto="fixed">This fixed it</button></div><p class="note" id="sxAutoStatus" role="status"></p></div>';
  }
  async function autoAnswer(t, kind, button) {
    const box = el('sxAutoBox');
    box.querySelectorAll('button').forEach(b => { b.disabled = true; });
    try {
      const r = await rpc('autoCheckAnswer', [T(), {id: t.id, step: chatAuto ? chatAuto.step : 0, answer: kind}]);
      t.autoCheck = r.autoCheck;
      const line = document.querySelector('.sx-autoline');
      if (line) line.outerHTML = autoLine(r.autoCheck);
    } catch (err) { const s = el('sxAutoStatus'); if (s) s.textContent = errText(err); }
    await loadChat(t);
  }
  function bindAuto(t) {
    const box = el('sxAutoBox');
    if (!box) return;
    box.innerHTML = autoBox(chatAuto);
    box.querySelectorAll('[data-auto]').forEach(b => { b.onclick = () => autoAnswer(t, b.dataset.auto, b); });
  }
  const photoUrls = new Map();
  async function photoUrl(path) {
    if (photoUrls.has(path)) return photoUrls.get(path);
    const p = WlfChatStore.download(path).then(b => URL.createObjectURL(b));
    photoUrls.set(path, p);
    p.catch(() => photoUrls.delete(path));
    return p;
  }
  function chatHTML(items, sa) {
    if (!items.length) return '<p class="note">No messages yet.</p>';
    return items.map(m => '<div class="sx-msg' + (m.mine ? ' mine' : '') + (m.auto ? ' auto' : '') + '" data-msg="' + h(m.id) + '"' + (m.auto ? ' lang="bn"' : '') + '><div class="sx-msg-head"><b>' + h(m.by) + '</b><small>' + h(when(m.at)) + '</small>' +
      (m.mine || sa ? '<button type="button" class="sx-del" data-del="' + h(m.id) + '" aria-label="Delete this message">Delete</button>' : '') + '</div>' +
      (m.text ? '<p>' + h(m.text) + '</p>' : '') +
      (m.photo ? '<button type="button" class="sx-photo" data-photo="' + h(m.photo.path) + '" aria-label="Photo, tap to enlarge"><img alt="Chat photo" data-src="' + h(m.photo.path) + '"' + (m.photo.w && m.photo.h ? ' width="' + h(m.photo.w) + '" height="' + h(m.photo.h) + '"' : '') + '></button>' : '') +
      '</div>').join('');
  }
  async function loadChat(t, quiet) {
    const list = el('sxChatList');
    if (!list) return;
    try {
      const r = await rpc('getSupportChat', [T(), {id: t.id}]);
      if (!el('sxChatList') || chatOpen !== t.id) return;
      const same = chatFor === t.id && JSON.stringify(r.items) === JSON.stringify(chatItems);
      const autoSame = JSON.stringify(r.autoCheck || null) === JSON.stringify(chatAuto);
      chatItems = r.items; chatFor = t.id; chatSuper = !!r.super; chatAuto = r.autoCheck || null;
      if (r.autoCheck) { t.autoCheck = r.autoCheck; if (!autoSame) { bindAuto(t); const line = document.querySelector('.sx-autoline'); if (line) line.outerHTML = autoLine(r.autoCheck); } }
      if (!same || !quiet || !list.dataset.bound) {
        const atEnd = list.scrollHeight - list.scrollTop - list.clientHeight < 40;
        list.innerHTML = chatHTML(r.items, r.super);
        list.dataset.bound = '1';
        list.querySelectorAll('img[data-src]').forEach(img => photoUrl(img.dataset.src).then(u => { img.src = u; }).catch(() => { img.alt = 'Photo could not load'; }));
        list.querySelectorAll('[data-photo]').forEach(b => { b.onclick = () => b.classList.toggle('big'); });
        list.querySelectorAll('[data-del]').forEach(b => { b.onclick = () => deleteMsg(t, Number(b.dataset.del), b); });
        if (atEnd || !quiet) list.scrollTop = list.scrollHeight;
        bindAuto(t);
      }
      // the unread count on the card goes away once read
      t.chatUnread = 0; t.chatCount = r.items.length;
      const card = document.querySelector('#supportRequests [data-ticket="' + CSS.escape(t.id) + '"] .sx-chat-dot');
      if (card) card.remove();
      const sum = document.querySelector('#sxChat summary .sx-chat-dot');
      if (sum) sum.remove();
    } catch (err) { if (!quiet && el('sxChatList')) el('sxChatList').innerHTML = '<p class="error-text">' + h(/Unsupported|Unknown action/i.test(errText(err)) ? 'Run UPDATE_V296.sql in Supabase to use the chat.' : errText(err)) + '</p>'; }
  }
  async function deleteMsg(t, id, button) {
    const m = chatItems.find(x => x.id === id);
    if (!m || !confirm('Delete this message' + (m.photo ? ' and its photo' : '') + '?')) return;
    button.disabled = true;
    try {
      if (m.photo) await WlfChatStore.remove([m.photo.path]);   // the server deletes the message only when the photo is gone
      await rpc('deleteSupportChat', [T(), {msgId: id}]);
      await loadChat(t);
    } catch (err) { button.disabled = false; const s = el('sxChatStatus'); if (s) s.textContent = errText(err); }
  }
  /* photo: shrink on the phone to about 1600 px and 200–400 KB (JPEG) before upload */
  async function compress(file) {
    if (!/^image\//.test(file.type)) throw Error('Choose a photo.');
    if (file.size > 25 * 1048576) throw Error('This photo is too large.');
    const url = URL.createObjectURL(file);
    try {
      const img = await new Promise((ok, bad) => { const i = new Image(); i.onload = () => ok(i); i.onerror = () => bad(Error('This photo could not be read.')); i.src = url; });
      const scale = Math.min(1, 1600 / Math.max(img.naturalWidth, img.naturalHeight));
      const w = Math.max(1, Math.round(img.naturalWidth * scale)), hh = Math.max(1, Math.round(img.naturalHeight * scale));
      const c = document.createElement('canvas'); c.width = w; c.height = hh;
      const g = c.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, w, hh); g.drawImage(img, 0, 0, w, hh);
      let q = 0.82, blob;
      do { blob = await new Promise(ok => c.toBlob(ok, 'image/jpeg', q)); q -= 0.1; } while (blob && blob.size > 400 * 1024 && q > 0.35);
      if (!blob) throw Error('This photo could not be prepared.');
      return {blob, w, h: hh};
    } finally { URL.revokeObjectURL(url); }
  }
  const rand = () => Array.from(crypto.getRandomValues(new Uint8Array(12)), b => b.toString(16).padStart(2, '0')).join('');
  async function send(t) {
    const text = el('sxChatText').value.trim(), file = el('sxChatPhoto').files[0], status = el('sxChatStatus'), btn = el('sxChatSend');
    chatNote = {id: '', text: ''};
    if (!text && !file) { status.textContent = 'Write a message or add a photo.'; return; }
    btn.disabled = true;
    let uploaded = null;
    try {
      let photo = null;
      if (file) {
        status.textContent = 'Preparing the photo…';
        const x = await compress(file);
        const path = t.id + '/' + me().token + '/' + rand() + '.jpg';
        status.textContent = 'Uploading the photo (' + Math.round(x.blob.size / 1024) + ' KB)…';
        await WlfChatStore.upload(path, x.blob);
        uploaded = path;
        photo = {path, w: x.w, h: x.h, bytes: x.blob.size};
      }
      status.textContent = 'Sending…';
      await rpc('sendSupportChat', [T(), {id: t.id, text, photo}]);
      uploaded = null;
      el('sxChatText').value = ''; el('sxChatPhoto').value = ''; chatDraft = {id: null, text: ''}; el('sxChatPhotoName').textContent = '';
      status.textContent = '';
      await loadChat(t);
    } catch (err) {
      status.textContent = errText(err);
      // the photo went up but its message did not: take the photo away again so it does not stay unused in Storage
      if (uploaded) WlfChatStore.remove([uploaded]).catch(() => {});
    }
    finally { if (el('sxChatSend')) el('sxChatSend').disabled = false; }
  }
  function bind(t, ctx) {
    const ac = t.autoCheck, sol = el('supportComment');
    if (ac && ac.state === 'fixed' && ac.fixedText && sol && !sol.value.trim()) {
      sol.value = 'Auto check step ' + (Number(ac.fixedStep) + 1) + ' fixed it: ' + ac.fixedText;
      sol.dispatchEvent(new Event('input', {bubbles: true}));
    }
    if (el('sxWait')) el('sxWait').onclick = function () { step(t, 'wait', this); };
    if (el('sxSent')) el('sxSent').onclick = function () { step(t, 'sent', this); };
    if (el('sxReceived')) el('sxReceived').onclick = function () { step(t, 'received', this); };
    const box = el('sxChat');
    clearInterval(chatTimer);
    if (!box) { chatOpen = null; return; }
    if (chatOpen && chatOpen !== t.id) { chatOpen = null; chatItems = []; }
    const open = () => {
      chatOpen = t.id;
      loadChat(t);
      clearInterval(chatTimer);
      chatTimer = setInterval(() => { if (!el('sxChat') || !el('sxChat').open || chatOpen !== t.id) { clearInterval(chatTimer); return; } if (document.visibilityState !== 'hidden') loadChat(t, true); }, 20000);
    };
    box.ontoggle = () => { if (box.open) open(); else { chatOpen = null; clearInterval(chatTimer); } };
    if (box.open) open();
    el('sxChatForm').onsubmit = ev => { ev.preventDefault(); send(t); };
    el('sxChatText').oninput = () => { chatDraft = {id: t.id, text: el('sxChatText').value}; };
    el('sxChatPhoto').onchange = () => { const f = el('sxChatPhoto').files[0]; el('sxChatPhotoName').textContent = f ? f.name : ''; };
    if (el('sxChatBackupDelete')) el('sxChatBackupDelete').onclick = () => adminChat({requestId: t.id, reference: t.reference}, 'backup-delete', el('sxChatStatus')).then(() => loadChat(t));
    if (el('sxChatDelete')) el('sxChatDelete').onclick = () => adminChat({requestId: t.id, reference: t.reference}, 'delete', el('sxChatStatus')).then(() => loadChat(t));
  }

  /* ------------------------------------------------------------ Super Admin: backup (Excel + photo ZIP) and delete */
  const SECTION = {commissioning: 'Commissioning', aftersales: 'After Sales', production: 'Production', qc: 'QC', maintenance: 'Maintenance', installation: 'Installation', sales: 'Sales'};
  async function adminChat(scope, mode, status) {
    /* the request page can re-render while this runs: write to the status line on the page now, and keep the text so a re-render shows it again */
    const sid = status && status.id;
    const say = t => {
      if (sid === 'sxChatStatus' && scope.requestId) chatNote = {id: scope.requestId, text: t};
      const node = sid ? document.getElementById(sid) : status;
      if (node) node.textContent = t;
    };
    const range = scope.requestId ? {requestId: scope.requestId} : {from: scope.from, to: scope.to};
    try {
      const count = await rpc('countChat', [T(), range]);
      if (!Number(count.messages)) { say('No chat in this ' + (scope.requestId ? 'request' : 'period') + '.'); return {deleted: 0}; }
      const what = Number(count.messages) + ' message(s), ' + Number(count.photos) + ' photo(s)' + (scope.requestId ? '' : ' in ' + Number(count.requests) + ' request(s)');
      const label = mode === 'backup' ? 'Download the backup of ' + what + '? The chat stays in the database.'
        : mode === 'backup-delete' ? 'Download the backup of ' + what + ' and then delete them? Only chat text and photos are deleted.'
          : 'Delete ' + what + ' WITHOUT a backup? Only chat text and photos are deleted. This cannot be undone.';
      if (!confirm(label)) { say(''); return {deleted: 0}; }
      let rows = [], after = 0;
      for (;;) {
        say('Reading chat… ' + rows.length);
        const part = await rpc('getChatExport', [T(), Object.assign({afterId: after}, range)]);
        rows = rows.concat(part.rows || []);
        if (!part.rows || part.rows.length < 2000) break;
        after = part.rows[part.rows.length - 1].id;
      }
      const tag = scope.requestId ? (scope.reference || 'request').replace(/[^A-Za-z0-9_-]+/g, '-') : count.from + '_to_' + count.to;
      if (mode !== 'delete') {
        const photoName = r => (r.reference || 'request').replace(/[^A-Za-z0-9_-]+/g, '-') + '/' + r.id + '.jpg';
        await WlfExports.excel([{name: 'Chat', headers: ['Time (Dhaka)', 'Request', 'Section', 'Project', 'From', 'Message', 'Photo file'],
          rows: rows.map(r => [when(r.at), r.reference, SECTION[r.section] || r.section, r.project, r.by, r.text, r.photo ? photoName(r) : ''])}], 'WLF-Chat-' + tag);
        const photos = rows.filter(r => r.photo);
        if (photos.length) {
          const files = [];
          for (let i = 0; i < photos.length; i++) {
            say('Downloading photos ' + (i + 1) + ' / ' + photos.length + '…');
            try { files.push({name: photoName(photos[i]), data: await WlfChatStore.download(photos[i].photo)}); } catch (_) { /* a missing photo is left out */ }
          }
          if (files.length) await WlfExports.zipFiles(files, 'WLF-Chat-Photos-' + tag);
        }
        if (mode === 'backup') { say('Backup downloaded: ' + what + '. The chat stays in the database.'); return {deleted: 0}; }
        if (!confirm('Is the backup saved (Excel' + (photos.length ? ' and photo ZIP' : '') + ')? Press OK to delete the chat now.')) { say('Backup downloaded. Nothing deleted.'); return {deleted: 0}; }
      }
      // only the messages read above are deleted (a message sent meanwhile stays), in parts
      const total = {deleted: 0, photos: 0, kept: 0};
      for (let i = 0; i < rows.length; i += 500) {
        const part = rows.slice(i, i + 500), paths = part.filter(r => r.photo).map(r => r.photo);
        if (paths.length) { say('Deleting photos… ' + Math.min(i + 500, rows.length) + ' / ' + rows.length); await WlfChatStore.remove(paths); }
        say('Deleting chat… ' + Math.min(i + 500, rows.length) + ' / ' + rows.length);
        const r = await rpc('purgeChat', [T(), Object.assign({confirm: 'DELETE', backup: mode !== 'delete', ids: part.map(x => x.id)}, range)]);
        total.deleted += Number(r.deleted) || 0; total.photos += Number(r.photos) || 0; total.kept += Number(r.kept) || 0;
      }
      say('Deleted ' + total.deleted + ' message(s) and ' + total.photos + ' photo(s).' +
        (total.kept ? ' ' + total.kept + ' message(s) were kept because their photo could not be deleted from Storage; try again.' : ''));
      return total;
    } catch (err) {
      say(/Unsupported|Unknown action/i.test(errText(err)) ? 'Run UPDATE_V297.sql in Supabase to use the chat backup.' : errText(err));
      return {deleted: 0};
    }
  }

  return {strip, badge, panel, bind, adminChat, compress};
})();
window.WlfSupportX = WlfSupportX;
