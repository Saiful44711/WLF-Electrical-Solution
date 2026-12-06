/* WLF v2.9.7 · Monthly chat backup (server only, inside the wlf-maintenance Edge Function).
   One step of the run kept in wlf_private.chat_backup_runs: photos → Excel → delete. Each call does as much as fits
   in its time budget; the next call (the schedule every hour 02:00-05:00, or the Super Admin button) goes on.
   Google Drive: "Support Chat Backup" › "Chat" › "Chat <Month YYYY>.xlsx" and "Support Chat Backup" › "Photos" › "<Month YYYY>".
   chatSql(action,payload) = public.wlf_chat_admin; store = the "support-chat" Storage bucket (service key);
   drive(path,init) = Google Drive call; chatFolder(kind) = folder id of 'chatText' / 'chatPhotos';
   makeWorkbook(sheets) = the monthly report workbook writer. */
const CHAT_MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
export const chatMonthName = m => CHAT_MONTHS[Number(String(m).slice(5, 7)) - 1] + ' ' + String(m).slice(0, 4);
export const chatExcelName = m => 'Chat ' + chatMonthName(m) + '.xlsx';
const CHAT_SECTION = {commissioning: 'Commissioning', aftersales: 'After Sales', production: 'Production', qc: 'QC', maintenance: 'Maintenance', installation: 'Installation', sales: 'Sales'};
const chatXlsxMime = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const chatDhaka = iso => {
  if (!iso) return '';
  const d = new Date(new Date(iso).getTime() + 6 * 3600e3), p = n => String(n).padStart(2, '0');
  return p(d.getUTCDate()) + '/' + p(d.getUTCMonth() + 1) + '/' + d.getUTCFullYear() + ' ' + p(d.getUTCHours()) + ':' + p(d.getUTCMinutes());
};
async function chatSha(bytes) { return Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', bytes)), n => n.toString(16).padStart(2, '0')).join(''); }

export function chatSheets(month, rows, generated) {
  return [{
    name: 'Chat', title: 'Support Chat Backup · ' + chatMonthName(month),
    subtitle: 'Chat of closed support requests up to the end of ' + chatMonthName(month) + ' (Bangladesh time) · ' + rows.length + ' message(s) · Generated ' + generated +
      ' · Photos: Google Drive › Support Chat Backup › Photos › ' + chatMonthName(month),
    footer: 'WLF Electrical Solution · Support Chat Backup · ' + chatMonthName(month),
    blocks: [{heading: 'Messages', headers: ['Time (Dhaka)', 'Request', 'Section', 'Project', 'From', 'Message', 'Photo file'],
      types: ['text', 'text', 'text', 'text', 'text', 'text', 'text'], widths: [18, 26, 16, 30, 26, 60, 40],
      rows: rows.map(r => ({cells: [chatDhaka(r.at), r.reference || '', CHAT_SECTION[r.section] || r.section || '', r.project || '', r.by || '', r.text || '', r.photo || '']})),
      empty: 'No chat messages.'}]
  }];
}

async function chatUpload(drive, name, mime, parent, bytes, props) {
  const boundary = 'wlf_' + crypto.randomUUID();
  const body = new Blob(['--' + boundary + '\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n' + JSON.stringify({name, mimeType: mime, parents: [parent], appProperties: props}) + '\r\n',
    '--' + boundary + '\r\nContent-Type: ' + mime + '\r\n\r\n', bytes, '\r\n--' + boundary + '--\r\n']);
  const file = await (await drive('upload/drive/v3/files?uploadType=multipart&fields=id,size', {method: 'POST', headers: {'Content-Type': 'multipart/related; boundary=' + boundary}, body})).json();
  if (!/^[-a-zA-Z0-9_]{5,200}$/.test(file.id || '')) throw Error('Drive did not return a file ID.');
  if (file.size !== undefined && Number(file.size) !== bytes.byteLength) throw Error('The file saved in Google Drive has the wrong size.');
  return file.id;
}

/* the month folder inside "Photos", found by a hidden mark (not by its name) */
async function chatMonthFolder(drive, parent, project, month) {
  const mark = project + ':' + month;
  const q = "mimeType='application/vnd.google-apps.folder' and trashed=false and appProperties has { key='wlfChatMonth' and value='" + mark + "' }";
  const found = (await (await drive('drive/v3/files?q=' + encodeURIComponent(q) + '&fields=files(id)&pageSize=1')).json()).files?.[0];
  if (found?.id) return found.id;
  const made = await (await drive('drive/v3/files?fields=id', {method: 'POST', headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({name: chatMonthName(month), mimeType: 'application/vnd.google-apps.folder', parents: [parent], appProperties: {wlfChatMonth: mark}})})).json();
  if (!/^[-a-zA-Z0-9_]{5,200}$/.test(made.id || '')) throw Error('Drive did not return the photo folder ID.');
  return made.id;
}

export async function chatMonthly({chatSql, store, drive, chatFolder, makeWorkbook, project, budgetMs = 80000, now = () => Date.now(), generated = ''}) {
  const start = now(), timeLeft = () => budgetMs - (now() - start);
  let run = (await chatSql('pending')).run;
  if (!run) return {run: null, done: true};
  try {
    if (run.status === 'photos') {
      const folder = run.photosFolderId || await chatMonthFolder(drive, await chatFolder('chatPhotos'), project, run.month);
      while (run.status === 'photos' && timeLeft() > 8000) {
        const part = await chatSql('photos', {run: run.id, limit: 50});
        run = part.run;
        if (!part.items.length) break;
        for (const it of part.items) {
          if (timeLeft() <= 8000) break;
          const got = await store.download(it.photo);
          if (got.error || !got.data) {
            // a photo that is no longer in Storage is noted in the Excel file and does not hold up the month
            if (/not.?found|404|Object not found/i.test(String((got.error?.message || '') + ' ' + (got.error?.statusCode || got.error?.status || '')))) { run = (await chatSql('photoSaved', {run: run.id, msgId: it.id, missing: true, folderId: folder})).run; continue; }
            throw Error('A chat photo could not be read from Storage: ' + (got.error?.message || 'unknown'));
          }
          const bytes = new Uint8Array(await got.data.arrayBuffer());
          const fileId = await chatUpload(drive, it.name, got.data.type || 'image/jpeg', folder, bytes, {wlfChatPhoto: project + ':' + it.id});
          run = (await chatSql('photoSaved', {run: run.id, msgId: it.id, fileId, folderId: folder})).run;
        }
      }
    }
    if (run.status === 'excel' && timeLeft() > 15000) {
      const {rows} = await chatSql('rows', {run: run.id});
      const bytes = await makeWorkbook(chatSheets(run.month, rows, generated));
      const name = chatExcelName(run.month);
      const fileId = await chatUpload(drive, name, chatXlsxMime, await chatFolder('chatText'), bytes, {wlfChatExcel: project + ':' + run.id});
      const saved = new Uint8Array(await (await drive('drive/v3/files/' + encodeURIComponent(fileId) + '?alt=media')).arrayBuffer());
      const hash = await chatSha(bytes);
      if (await chatSha(saved) !== hash) throw Error('The chat Excel file saved in Google Drive failed verification. Nothing was deleted.');
      run = (await chatSql('excelSaved', {run: run.id, fileId, name, sha256: hash})).run;
    }
    if (run.status === 'delete' && timeLeft() > 5000) {
      const {paths} = await chatSql('photoPaths', {run: run.id});
      for (let i = 0; i < paths.length; i += 100) {
        const r = await store.remove(paths.slice(i, i + 100));
        if (r.error) throw Error('Chat photos could not be deleted from Storage: ' + r.error.message);
      }
      run = (await chatSql('purge', {run: run.id})).run;
    }
    return {run, done: run.status === 'done'};
  } catch (err) {
    try { await chatSql('error', {run: run.id, error: err.message}); } catch (_) { /* nothing more to record */ }
    throw err;
  }
}
