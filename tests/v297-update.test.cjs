const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const upTo = [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274', 'UPDATE_V275', 'UPDATE_V276', 'UPDATE_V277', 'UPDATE_V278', 'UPDATE_V280', 'UPDATE_V281', 'UPDATE_V282', 'UPDATE_V283', 'UPDATE_V284', 'UPDATE_V285', 'UPDATE_V286', 'UPDATE_V287', 'UPDATE_V288', 'UPDATE_V289', 'UPDATE_V290', 'UPDATE_V291', 'UPDATE_V292', 'UPDATE_V293', 'UPDATE_V294', 'UPDATE_V295', 'UPDATE_V296'];
const sql = f => readFileSync('supabase/' + f + '.sql', 'utf8');
const op = () => crypto.randomUUID();

// a stand-in for Supabase Storage (the real one is not in the local test database)
const STORAGE = `create schema if not exists storage;
  create table storage.buckets(id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]);
  create table storage.objects(id uuid primary key default gen_random_uuid(), bucket_id text, name text, owner uuid,
    created_at timestamptz default now(), metadata jsonb default '{"size":300000}');
  alter table storage.objects enable row level security;
  grant usage on schema storage to authenticated; grant select, insert, delete on storage.objects to authenticated;`;

async function prepare(t, {storage = false} = {}) {
  const h = await makeDB();
  t.after(() => h.close());
  if (storage) await h.db.exec(STORAGE);
  for (const file of upTo) await h.db.exec(sql(file));
  await h.db.query('alter table public.wlf_profiles disable trigger wlf_deletion_guard');
  for (const [who, emp, section] of [['sa', 'SA-1', 'R&I Electrical'], ['rni', 'RN-3', 'R&I Electrical'], ['rni2', 'RN-4', 'R&I Mechanical'], ['user', 'US-5', 'Commissioning'], ['other', 'SL-6', 'Sales']])
    await h.db.query('update public.wlf_profiles set employee_id=$2, section=$3 where id=$1', [IDS[who], emp, section]);
  await h.db.query('alter table public.wlf_profiles enable trigger wlf_deletion_guard');
  const ready = (await h.db.exec(sql('UPDATE_V297'))).at(-1).rows[0];
  return {h, ready};
}
const newRequest = async (h, project = 'Flow Tower', category = 'commissioning') => {
  const form = (await h.rpc('sa', 'getSupportWorkspace', [{category}])).forms[category];
  const values = Object.fromEntries(form.fields.filter(f => (!f.autoFill || f.autoFill === 'none') && !f.dependsOn && f.type !== 'checkbox').map(f => [f.id,
    f.type === 'multi' ? f.options.slice(0, 1) : f.type === 'date' ? '2026-12-03' : f.type === 'number' ? '141443' : f.options?.[0] || 'Fixture']));
  for (const f of form.fields.filter(f => f.dependsOn && f.optionMap)) {
    const list = (Object.entries(f.optionMap).find(([k]) => k.split('||')[0] === values[f.dependsOn]) || [, []])[1];
    values[f.id] = list[0] || 'Fixture';
  }
  Object.assign(values, {project, lift: '141443', problem: 'Encoder fault'});
  return (await h.rpc('user', 'createSupportRequest', [{category, formRevision: form.revision, values, mutationId: op()}])).ticket;
};
const move = (h, t, action, who = 'rni') => h.rpc(who, 'transitionSupportRequest', [{id: t.id, revision: t.revision, action, comment: 'x', solution: 'Fixed it.', review: {hardwareIssue: false, durationMinutes: '25'}, mutationId: op()}]).then(r => r.ticket);
const tick = (h, who, keys) => h.db.query('update public.wlf_profiles set permissions=permissions||$2::text[] where id=$1', [IDS[who], keys]);

test('v2.9.7 needs v2.9.6, is repeatable and adds the chat delete tick', async t => {
  const {h, ready} = await prepare(t);
  assert.deepEqual(ready, {v297_ready: true, chat_tick_ready: true, photo_delete_rule_ready: false, monthly_chat_ready: true});
  await h.db.exec(sql('UPDATE_V297'));
  const cat = (await h.db.query("select e from jsonb_array_elements(wlf_private.catalog()) e where e->>'key'='chat:delete'")).rows;
  assert.equal(cat.length, 1, 'one tick after a second run');
  assert.equal(cat[0].e.group, 'Technical Support');
  const s = await h.rpc('sa', 'getSession', []);
  assert.equal(s.build, '2.9.7');
  assert.ok(Date.parse(s.serverNow) > 0, 'the server time goes with the session');
  const h2 = await makeDB();
  t.after(() => h2.close());
  await assert.rejects(h2.db.exec(sql('UPDATE_V297')), /apply UPDATE_V296.sql first/);
});

test('chat:delete tick: backup and delete of one request the holder can open, logged under their name', async t => {
  const {h} = await prepare(t);
  let tk = await newRequest(h);
  tk = await move(h, tk, 'receive');
  await h.rpc('user', 'sendSupportChat', [{id: tk.id, text: 'Here is the site data'}]);
  await h.rpc('rni', 'sendSupportChat', [{id: tk.id, text: 'Thanks'}]);
  // without the tick: no request-wide delete; the chat says so too
  await assert.rejects(h.rpc('rni', 'countChat', [{requestId: tk.id}]), /cannot delete the chat/);
  assert.equal((await h.rpc('rni', 'getSupportChat', [{id: tk.id}])).purge, false);
  assert.equal((await h.rpc('sa', 'getSupportChat', [{id: tk.id}])).purge, true);
  await tick(h, 'rni', ['chat:delete']);
  await tick(h, 'admin', ['chat:delete']);
  await tick(h, 'other', ['chat:delete']);
  assert.equal((await h.rpc('rni', 'getSupportChat', [{id: tk.id}])).purge, true);
  // a holder who cannot open this chat (an Admin, or a User who is not part of the request) gets nothing
  await assert.rejects(h.rpc('admin', 'countChat', [{requestId: tk.id}]), /cannot delete the chat/);
  await assert.rejects(h.rpc('other', 'getChatExport', [{requestId: tk.id}]), /cannot delete the chat/);
  // the period backup / delete stays Super Admin only
  await assert.rejects(h.rpc('rni', 'countChat', [{from: '2026-01-01', to: '2030-12-31'}]), /Super Admin only/);
  await assert.rejects(h.rpc('rni', 'purgeChat', [{from: '2026-01-01', to: '2030-12-31', confirm: 'DELETE'}]), /Super Admin only/);
  // the holder backs up, a new message comes in, then the holder deletes: only the backed-up messages go
  assert.equal((await h.rpc('rni', 'countChat', [{requestId: tk.id}])).messages, 2);
  const ex = await h.rpc('rni', 'getChatExport', [{requestId: tk.id}]);
  assert.equal(ex.rows.length, 2);
  await h.rpc('user', 'sendSupportChat', [{id: tk.id, text: 'One more photo later'}]);
  await assert.rejects(h.rpc('rni', 'purgeChat', [{requestId: tk.id, ids: ex.rows.map(r => r.id)}]), /Type DELETE/);
  assert.deepEqual(await h.rpc('rni', 'purgeChat', [{requestId: tk.id, ids: ex.rows.map(r => r.id), confirm: 'DELETE', backup: true}]), {deleted: 2, photos: 0, kept: 0});
  const left = await h.rpc('user', 'getSupportChat', [{id: tk.id}]);
  assert.deepEqual(left.items.map(x => x.text), ['One more photo later']);
  const log = (await h.rpc('sa', 'getAdminLog', [{}])).rows.find(x => x.action === 'purgeChat');
  assert.match(log.by, /^rni/);
  assert.equal(log.detail.messages, 2);
  assert.equal(log.detail.backup, true);
  assert.equal(log.detail.reference, tk.reference);
  // one message: still only its sender or the Super Admin (the tick is for the whole chat of a request)
  const m = left.items[0];
  await assert.rejects(h.rpc('rni', 'deleteSupportChat', [{msgId: m.id}]), /Only the sender/);
  // a User with the tick deletes the chat of their own request
  await tick(h, 'user', ['chat:delete']);
  assert.deepEqual(await h.rpc('user', 'purgeChat', [{requestId: tk.id, confirm: 'DELETE'}]), {deleted: 1, photos: 0, kept: 0});
  assert.equal((await h.rpc('sa', 'getAdminLog', [{}])).rows.filter(x => x.action === 'purgeChat').length, 2);
});

test('photos: a message is deleted only once its photo is gone from Storage; the holder may remove the photos; unused photos', async t => {
  const {h, ready} = await prepare(t, {storage: true});
  assert.equal(ready.photo_delete_rule_ready, true);
  let tk = await newRequest(h);
  tk = await move(h, tk, 'receive');
  const as = (who, q, params) => h.as(who, () => h.db.query(q, params));
  const put = (who, path) => as(who, "insert into storage.objects(bucket_id,name) values('support-chat',$1)", [path]);
  const p1 = `${tk.id}/${IDS.user}/aaaaaaaa1111.jpg`, p2 = `${tk.id}/${IDS.user}/bbbbbbbb2222.jpg`, p3 = `${tk.id}/${IDS.user}/cccccccc3333.jpg`;
  await put('user', p1); await put('user', p2); await put('user', p3);
  const m1 = await h.rpc('user', 'sendSupportChat', [{id: tk.id, photo: {path: p1, w: 10, h: 10, bytes: 100}}]);
  await h.rpc('user', 'sendSupportChat', [{id: tk.id, photo: {path: p2, w: 10, h: 10, bytes: 100}}]);
  // the photo is still there: nothing is deleted (Storage would not have said that its delete was refused)
  await assert.rejects(h.rpc('user', 'deleteSupportChat', [{msgId: m1.id}]), /could not be deleted from Storage/);
  assert.equal((await as('user', 'delete from storage.objects where name=$1 returning id', [p1])).rows.length, 1, 'the sender removes own photo');
  assert.deepEqual(await h.rpc('user', 'deleteSupportChat', [{msgId: m1.id}]), {deleted: 1, photo: p1});
  // R&I without the tick cannot remove the requester photo; with the tick they can
  assert.equal((await as('rni', 'delete from storage.objects where name=$1 returning id', [p2])).rows.length, 0);
  await tick(h, 'rni', ['chat:delete']);
  await tick(h, 'other', ['chat:delete']);
  assert.equal((await as('other', 'delete from storage.objects where name=$1 returning id', [p2])).rows.length, 0, 'a holder who cannot open the chat cannot');
  // purge keeps the message whose photo is still in Storage
  assert.deepEqual(await h.rpc('rni', 'purgeChat', [{requestId: tk.id, confirm: 'DELETE'}]), {deleted: 0, photos: 0, kept: 1});
  assert.equal((await as('rni', 'delete from storage.objects where name=$1 returning id', [p2])).rows.length, 1);
  assert.deepEqual(await h.rpc('rni', 'purgeChat', [{requestId: tk.id, confirm: 'DELETE'}]), {deleted: 1, photos: 1, kept: 0});
  // p3 was uploaded but its message never came: an unused photo once it is an hour old
  await assert.rejects(h.rpc('rni', 'chatOrphans', [{}]), /Super Admin only/);
  assert.equal((await h.rpc('sa', 'chatOrphans', [{}])).count, 0, 'a fresh upload may still be sending');
  await h.db.query("update storage.objects set created_at=now()-interval '2 hours' where name=$1", [p3]);
  const o = await h.rpc('sa', 'chatOrphans', [{}]);
  assert.deepEqual([o.storage, o.count, Number(o.bytes), o.paths], [true, 1, 300000, [p3]]);
  assert.equal((await as('sa', 'delete from storage.objects where name=$1 returning id', [p3])).rows.length, 1);
  assert.equal((await h.rpc('sa', 'chatOrphans', [{cleaned: 1}])).count, 0);
  assert.equal((await h.rpc('sa', 'getAdminLog', [{}])).rows.find(x => x.action === 'chatOrphans').detail.photos, 1);
});

test('chat is never in the support report or its Excel; the server time goes with the lists', async t => {
  const {h} = await prepare(t);
  let tk = await newRequest(h, 'Report Tower');
  tk = await move(h, tk, 'receive');
  await h.rpc('user', 'sendSupportChat', [{id: tk.id, text: 'CHATSECRET site data'}]);
  await h.rpc('rni', 'sendSupportChat', [{id: tk.id, text: 'CHATSECRET reply'}]);
  const ws = await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}]);
  assert.ok(Date.parse(ws.serverNow) > 0);
  assert.ok(Date.parse((await h.rpc('rni', 'getSupportCards', [{category: 'commissioning'}])).serverNow) > 0);
  const rep = await h.rpc('sa', 'getSupportReport', [{category: 'commissioning'}]);
  assert.ok(Array.isArray(rep.tickets), 'the report itself works');
  assert.ok(rep.tickets.some(x => x.id === tk.id), 'the request is in the report');
  assert.doesNotMatch(JSON.stringify(rep), /CHATSECRET/);
  const x = await import('../supabase/functions/_shared/wlf-excel.mjs');
  const form = ws.forms.commissioning;
  const sheets = x.supportSheets([{id: 'commissioning', name: 'Commissioning', schema: form}], rep.tickets);
  assert.ok(sheets[0].rows.length >= 1, 'the Excel sheet has the request');
  assert.ok(JSON.stringify(sheets[0].rows).includes('Report Tower'));
  assert.doesNotMatch(JSON.stringify(sheets), /CHATSECRET/);
});

test('monthly chat backup (SQL): closed requests up to last month, photos then Excel then delete, schedule token, switch', async t => {
  const {h} = await prepare(t, {storage: true});
  const admin = (action, actor, payload = {}) => h.db.query('select public.wlf_chat_admin($1,$2,$3) r', [action, actor, payload]).then(r => r.rows[0].r);
  const report = (action, actor, payload = {}) => h.db.query('select public.wlf_report_admin($1,$2,$3) r', [action, actor, payload]).then(r => r.rows[0].r);
  let a = await newRequest(h, 'Closed Tower'); a = await move(h, a, 'receive');
  let b = await newRequest(h, 'Open Tower'); b = await move(h, b, 'receive');
  const pa = `${a.id}/${IDS.user}/aaaaaaaa1111.jpg`;
  await h.as('user', () => h.db.query("insert into storage.objects(bucket_id,name) values('support-chat',$1)", [pa]));
  await h.rpc('user', 'sendSupportChat', [{id: a.id, text: 'old closed'}]);
  await h.rpc('user', 'sendSupportChat', [{id: a.id, photo: {path: pa, w: 1, h: 1, bytes: 1}}]);
  await h.rpc('user', 'sendSupportChat', [{id: b.id, text: 'old open'}]);
  await h.db.query("update wlf_private.support_chat set at=(date_trunc('month', now() at time zone 'Asia/Dhaka') - interval '10 days') at time zone 'Asia/Dhaka'");
  await h.rpc('rni', 'sendSupportChat', [{id: a.id, text: 'this month'}]);
  a = await h.rpc('rni', 'getSupportRequest', [a.id]); await move(h, a, 'solve');
  // the switch: off by default; the schedule token is needed; a User is refused
  await assert.rejects(admin('pending', IDS.rni), /Super Admin only/);
  await h.db.query("update wlf_private.report_settings set token=repeat('a',48), updated_by=$1 where id=1", [IDS.sa]);
  assert.deepEqual(await admin('pending', null, {token: 'a'.repeat(48)}), {run: null, off: true});
  await assert.rejects(admin('pending', null, {token: 'b'.repeat(48)}), /not allowed/);
  await h.db.query('update wlf_private.report_settings set chat_enabled=true where id=1');
  assert.equal((await report('status', IDS.sa)).chatEnabled, true);
  assert.deepEqual((await report('pending', null, {token: 'a'.repeat(48)})).kinds, [], 'reports and Excel backups off: nothing else to make');
  await assert.rejects(admin('history', null, {token: 'a'.repeat(48)}), /Not allowed for the schedule/);
  let run = (await admin('pending', null, {token: 'a'.repeat(48)})).run;
  assert.equal(run.status, 'photos');
  assert.deepEqual([run.messages, run.photos, run.source], [2, 1, 'schedule'], 'only the closed request, only up to last month');
  assert.equal((await admin('pending', null, {token: 'a'.repeat(48)})).run.id, run.id, 'the same run goes on');
  const ph = await admin('photos', IDS.sa, {run: run.id});
  assert.equal(ph.items.length, 1);
  assert.match(ph.items[0].name, /_\d+\.jpg$/);
  await assert.rejects(admin('excelSaved', IDS.sa, {run: run.id, fileId: 'file_x_1', sha256: 'a'.repeat(64)}), /not saving the Excel/);
  await assert.rejects(admin('photoSaved', IDS.sa, {run: run.id, msgId: ph.items[0].id, fileId: 'bad id'}), /receipt rejected/);
  run = (await admin('photoSaved', IDS.sa, {run: run.id, msgId: ph.items[0].id, fileId: 'photo_file_1', folderId: 'folder_1'})).run;
  assert.equal(run.status, 'excel');
  const rows = (await admin('rows', IDS.sa, {run: run.id})).rows;
  assert.deepEqual(rows.map(r => r.text), ['old closed', '']);
  assert.match(rows[1].photo, /_\d+\.jpg$/);
  await assert.rejects(admin('purge', IDS.sa, {run: run.id}), /not deleting yet/);
  run = (await admin('excelSaved', IDS.sa, {run: run.id, fileId: 'excel_file_1', name: 'Chat x.xlsx', sha256: 'a'.repeat(64)})).run;
  assert.deepEqual((await admin('photoPaths', IDS.sa, {run: run.id})).paths, [pa]);
  // the photo is still in Storage: that message is kept
  run = (await admin('purge', IDS.sa, {run: run.id})).run;
  assert.deepEqual([run.status, run.deleted, run.kept], ['done', 1, 1]);
  const left = (await h.db.query('select body from wlf_private.support_chat order by id')).rows.map(r => r.body);
  assert.deepEqual(left, ['', 'old open', 'this month']);
  assert.deepEqual(await admin('pending', null, {token: 'a'.repeat(48)}), {run: null}, 'the schedule makes one run a month');
  const again = (await admin('pending', IDS.sa)).run;
  assert.deepEqual([again.messages, again.source], [1, 'manual'], 'a Super Admin may run it again: the kept message comes back');
  assert.ok((await h.rpc('sa', 'getAdminLog', [{}])).rows.some(x => x.action === 'chatMonthly' && x.detail.messages === 1));
  assert.equal((await admin('history', IDS.sa)).length, 2);
  // the switch keeps the schedule while any part is on; off turns all off
  const cron = (await h.db.query("select to_regnamespace('cron') is not null c")).rows[0].c;
  if (!cron) await assert.rejects(report('schedule', IDS.sa, {chat: true, url: 'https://abcxyz.supabase.co/functions/v1/wlf-maintenance'}), /pg_cron and pg_net/);
  assert.deepEqual(await report('schedule', IDS.sa, {enable: false, backup: false, chat: false}), {enabled: false, backupEnabled: false, chatEnabled: false});
});

test('monthly chat backup (Edge, the one pasted file): Drive gets the photos and the Excel, then the chat is deleted', async t => {
  const {transformSync} = require('esbuild');
  const vm = require('node:vm');
  const Zip = require('jszip');
  const {h} = await prepare(t, {storage: true});
  let a = await newRequest(h, 'Closed Tower'); a = await move(h, a, 'receive');
  const pa = `${a.id}/${IDS.user}/aaaaaaaa1111.jpg`, pb = `${a.id}/${IDS.user}/bbbbbbbb2222.jpg`;
  await h.as('user', () => h.db.query("insert into storage.objects(bucket_id,name) values('support-chat',$1),('support-chat',$2)", [pa, pb]));
  await h.rpc('user', 'sendSupportChat', [{id: a.id, text: 'Drive photo here', photo: {path: pa, w: 1, h: 1, bytes: 1}}]);
  await h.rpc('rni', 'sendSupportChat', [{id: a.id, text: 'Lost photo', photo: {path: `${a.id}/${IDS.rni}/cccccccc3333.jpg`}}]);   // never uploaded
  await h.rpc('user', 'sendSupportChat', [{id: a.id, photo: {path: pb, w: 1, h: 1, bytes: 1}}]);
  await h.db.query("delete from storage.objects where name=$1", [pb]);   // a photo already gone from Storage
  await h.db.query("update wlf_private.support_chat set at=(date_trunc('month', now() at time zone 'Asia/Dhaka') - interval '10 days') at time zone 'Asia/Dhaka'");
  a = await h.rpc('rni', 'getSupportRequest', [a.id]); await move(h, a, 'solve');
  const uploads = [];
  const drive = async (path, init = {}) => {
    if (path.includes('alt=media')) return new Response(uploads.find(u => path.includes(u.id)).bytes);
    if (path.includes('q=')) return Response.json({files: [{id: 'test-folder'}]});
    if (init.method === 'PATCH') return Response.json({id: 'test-folder'});
    const boundary = init.headers['Content-Type'].split('boundary=')[1];
    const raw = Buffer.from(await new Response(init.body).arrayBuffer());
    const s0 = raw.indexOf('\r\n\r\n') + 4, mid = raw.indexOf('\r\n--' + boundary, s0);
    const metadata = JSON.parse(raw.subarray(s0, mid).toString());
    const d0 = raw.indexOf('\r\n\r\n', mid) + 4, d1 = raw.lastIndexOf('\r\n--' + boundary + '--');
    const id = 'drive_file_' + uploads.length;
    uploads.push({id, metadata, bytes: raw.subarray(d0, d1)});
    return Response.json({id});
  };
  const {bundle} = await import('../scripts/bundle-maintenance.mjs');
  const env = {SUPABASE_URL: 'https://test.supabase.co', SUPABASE_SECRET_KEYS: '{"default":"test-only"}', WLF_GOOGLE_CLIENT_ID: 'id', WLF_GOOGLE_CLIENT_SECRET: 'secret', WLF_GOOGLE_REFRESH_TOKEN: 'refresh'};
  let handler;
  const q1 = (sql, p) => h.db.query(sql, p);
  const createClient = () => ({
    auth: {getUser: async () => ({data: {user: {id: IDS.sa}}})},
    from: () => ({select: () => ({eq: (_, id) => ({single: async () => ({data: {id, role: 'Super Admin', status: 'Approved'}})})})}),
    rpc: async (name, p) => { try { return {data: (await q1(`select public.${name}($1,$2,$3) r`, [p.action, p.actor, p.payload])).rows[0].r}; } catch (error) { return {error}; } },
    storage: {from: bucket => ({
      download: async path => { assert.equal(bucket, 'support-chat'); const r = await q1('select 1 from storage.objects where name=$1', [path]); return r.rows.length ? {data: new Blob([Buffer.from('JPEG:' + path)], {type: 'image/jpeg'})} : {data: null, error: {message: 'Object not found', statusCode: '404'}}; },
      remove: async paths => ({data: (await q1('delete from storage.objects where name=any($1) returning name', [paths])).rows})
    })}
  });
  vm.runInNewContext(transformSync(bundle().replace(/^import [^;]+;/gm, ''), {loader: 'ts', target: 'es2022'}).code, {
    Response, Request, crypto: globalThis.crypto, TextEncoder, TextDecoder, URL, URLSearchParams, Blob, btoa, atob, Uint8Array, console, createClient, JSZip: Zip,
    Deno: {serve: fn => { handler = fn; }, env: {get: key => env[key]}},
    fetch: async (url, init) => url.includes('oauth2.googleapis.com') ? Response.json({access_token: 'test'}) : drive(new URL(url).pathname + new URL(url).search, init)
  });
  const call = async (action, payload = {}) => (await handler(new Request('https://test.example', {method: 'POST', headers: {Authorization: 'Bearer sa', 'Content-Type': 'application/json'}, body: JSON.stringify({action, payload})}))).json();
  // the nightly schedule (its own token, only the chat backup switched on)
  const tok = 'a'.repeat(48);
  await q1('update wlf_private.report_settings set chat_enabled=true, token=$1, updated_by=$2 where id=1', [tok, IDS.sa]);
  const cronRes = await (await handler(new Request('https://test.example', {method: 'POST', headers: {'x-wlf-cron': tok, 'Content-Type': 'application/json'}, body: JSON.stringify({action: 'monthlyReports', payload: {token: tok}})}))).json();
  assert.equal(cronRes.error, undefined, cronRes.error);
  assert.equal(cronRes.chatError, undefined, cronRes.chatError);
  const out = cronRes.chat;
  assert.equal(out.done, true);
  assert.equal(out.run.source, 'schedule');
  assert.deepEqual([out.run.messages, out.run.photos, out.run.photosSaved, out.run.photosMissing, out.run.deleted, out.run.kept], [3, 3, 1, 2, 3, 0]);
  const photo = uploads.find(u => /\.jpg$/.test(u.metadata.name));
  assert.match(photo.metadata.name, /^TCS.*_\d+\.jpg$|_\d+\.jpg$/);
  assert.equal(photo.bytes.toString(), 'JPEG:' + pa, 'the photo itself is saved');
  const excel = uploads.find(u => /\.xlsx$/.test(u.metadata.name));
  assert.match(excel.metadata.name, /^Chat [A-Z][a-z]+ \d{4}\.xlsx$/);
  const zip = await Zip.loadAsync(excel.bytes);
  const strings = await zip.file('xl/sharedStrings.xml').async('string');
  assert.match(strings, /Drive photo here/);
  assert.match(strings, /photo was missing/);
  assert.equal((await q1('select count(*)::int n from wlf_private.support_chat')).rows[0].n, 0, 'the chat is deleted');
  assert.equal((await q1("select count(*)::int n from storage.objects where bucket_id='support-chat'")).rows[0].n, 0, 'its photo too');
  const hist = await call('chatHistory');
  assert.equal(hist[0].excelFileId, excel.id);
  const manual = await call('chatMonthly');
  assert.deepEqual([manual.done, manual.run.messages, manual.run.source], [true, 0, 'manual'], 'nothing more to save');
  assert.ok((await q1("select 1 from wlf_private.admin_log where action='chatMonthly'")).rows.length >= 1);
});
