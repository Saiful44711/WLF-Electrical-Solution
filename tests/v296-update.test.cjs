const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readFileSync} = require('node:fs');
const {makeDB, IDS} = require('./pg-harness.cjs');

const chain = eval(readFileSync('tests/v272-update.test.cjs', 'utf8').match(/const chain = (\[[^\]]*\])/)[1]);
const upTo = [...chain, 'UPDATE_V272', 'UPDATE_V273', 'UPDATE_V274', 'UPDATE_V275', 'UPDATE_V276', 'UPDATE_V277', 'UPDATE_V278', 'UPDATE_V280', 'UPDATE_V281', 'UPDATE_V282', 'UPDATE_V283', 'UPDATE_V284', 'UPDATE_V285', 'UPDATE_V286', 'UPDATE_V287', 'UPDATE_V288', 'UPDATE_V289', 'UPDATE_V290', 'UPDATE_V291', 'UPDATE_V292', 'UPDATE_V293', 'UPDATE_V294', 'UPDATE_V295'];
const sql = f => readFileSync('supabase/' + f + '.sql', 'utf8');
const op = () => crypto.randomUUID();

async function prepare(t, before) {
  const h = await makeDB();
  t.after(() => h.close());
  for (const file of upTo) await h.db.exec(sql(file));
  await h.db.query('alter table public.wlf_profiles disable trigger wlf_deletion_guard');
  for (const [who, emp, section] of [['sa', 'SA-1', 'R&I Electrical'], ['rni', 'RN-3', 'R&I Electrical'], ['rni2', 'RN-4', 'R&I Mechanical'], ['user', 'US-5', 'Commissioning'], ['other', 'SL-6', 'Sales']])
    await h.db.query('update public.wlf_profiles set employee_id=$2, section=$3 where id=$1', [IDS[who], emp, section]);
  await h.db.query('alter table public.wlf_profiles enable trigger wlf_deletion_guard');
  if (before) await before(h);
  const ready = (await h.db.exec(sql('UPDATE_V296'))).at(-1).rows[0];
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
const pushes = async h => (await h.db.query('select profile, title, body from wlf_private.push_outbox order by id')).rows;
const subscribe = (h, who) => h.db.query("insert into wlf_private.push_subscriptions(profile,endpoint,p256dh,auth) values($1,$2,'kkkkkkkkkkkkkkkkkkkkkkkk','aaaaaaaaaa') on conflict do nothing", [IDS[who], 'https://push.example/' + who]);

test('v2.9.6 needs v2.9.5, is repeatable and changes the form lists', async t => {
  const {h, ready} = await prepare(t, async h => {
    // a Sales form whose Support Category has a "Problem" sub-category list (as the Super Admin made it)
    const fs = (await h.db.query("select schema->'fields' f from public.wlf_forms where category='sales'")).rows[0].f;
    const cat = fs.find(f => f.id === 'sales_category');
    cat.options.push('Problem');
    fs.push({id: 'sales_sub', label: 'Sub-category', type: 'select', required: false, autoFill: '', help: '', options: [], dependsOn: 'sales_category', optionMap: {Problem: ['Door fault', 'Others'], Layout: ['New layout']}});
    await h.db.query("update public.wlf_forms set schema=jsonb_set(schema,'{fields}',$1::jsonb) where category='sales'", [JSON.stringify(fs)]);
  });
  assert.deepEqual(ready, {v296_ready: true, site_wait_ready: true, chat_ready: true, photo_storage_ready: false});
  const rev = (await h.db.query("select category, revision from public.wlf_forms where category in ('sales','installation') order by 1")).rows;
  await h.db.exec(sql('UPDATE_V296'));
  assert.deepEqual((await h.db.query("select category, revision from public.wlf_forms where category in ('sales','installation') order by 1")).rows, rev, 'a second run changes nothing');
  const forms = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'installation'}])).forms;
  const sub = forms.installation.fields.find(f => f.id === 'sub');
  assert.equal(sub.dependsOn, 'problem_category');
  assert.deepEqual(sub.optionMap.Electrical, ['Motor related issue', 'Vibration', 'Bumping', 'Electrical layout', 'Slow speed issue', 'SDB requirement', 'Others']);
  assert.deepEqual(sub.optionMap.Mechanical, ['Aesthetic', 'Steel Rope', 'Motor related issue', 'Door related issue', 'Others']);
  const sales = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'sales'}])).forms.sales.fields.find(f => f.id === 'sales_sub');
  assert.deepEqual(sales.optionMap.Problem, ['Door fault', 'Customer Complaint', 'Others']);
  assert.deepEqual(sales.optionMap.Layout, ['New layout']);
});

test('waiting for site data: push both ways, timers, history and the end on a result', async t => {
  const {h} = await prepare(t);
  await subscribe(h, 'user'); await subscribe(h, 'rni');
  let tk = await newRequest(h);
  await assert.rejects(h.rpc('rni', 'siteData', [{id: tk.id, step: 'wait'}]), /Only the assigned|Receive this request/);
  tk = await move(h, tk, 'receive');
  assert.equal(tk.siteWait.receivedAt != null, true);
  await assert.rejects(h.rpc('user', 'siteData', [{id: tk.id, step: 'wait'}]), /Only the assigned R&I/);
  let r = await h.rpc('rni', 'siteData', [{id: tk.id, step: 'wait', note: 'Send the drive parameter photo'}]);
  assert.equal(r.ticket.status, 'Received');
  assert.ok(r.ticket.siteWait.since);
  assert.equal(r.ticket.siteWait.requester, 'user (US-5)');
  assert.equal(r.ticket.siteWait.note, 'Send the drive parameter photo');
  await assert.rejects(h.rpc('rni', 'siteData', [{id: tk.id, step: 'wait'}]), /Already waiting/);
  await assert.rejects(h.rpc('rni2', 'siteData', [{id: tk.id, step: 'sent'}]), /not found|Only the requester/);
  const act = await h.rpc('sa', 'getSupportActivity', []);
  assert.ok(act.items.find(x => x.id === tk.id).waitSince);
  // make the wait 10 minutes long, then the requester sends the data
  await h.db.query("update wlf_private.site_waits set started_at=now()-interval '10 minutes' where request_id=$1", [tk.id]);
  r = await h.rpc('user', 'siteData', [{id: tk.id, step: 'sent', note: 'Uploaded in chat'}]);
  assert.equal(r.ticket.siteWait.since, undefined);
  assert.ok(Number(r.ticket.siteWait.seconds) >= 599 && Number(r.ticket.siteWait.seconds) <= 601);
  assert.equal(r.ticket.siteWait.count, 1);
  const p = (await pushes(h)).filter(x => /Site data/.test(x.title));
  assert.deepEqual(p.map(x => [x.profile === IDS.user ? 'user' : x.profile === IDS.rni ? 'rni' : '?', x.title]),
    [['user', 'Site data needed for your support request'], ['rni', 'Site data sent']]);
  assert.match(p[0].body, /Flow Tower · by rni · Send the drive parameter photo/);
  // a second wait, ended by R&I, then the request is solved while a third wait runs
  await h.rpc('rni', 'siteData', [{id: tk.id, step: 'wait'}]);
  r = await h.rpc('rni', 'siteData', [{id: tk.id, step: 'received'}]);
  assert.equal(r.ticket.siteWait.count, 2);
  await h.rpc('rni', 'siteData', [{id: tk.id, step: 'wait'}]);
  const cur = await h.rpc('rni', 'getSupportRequest', [tk.id]);
  await move(h, cur, 'solve');
  assert.equal((await h.db.query('select count(*)::int n from wlf_private.site_waits where request_id=$1 and ended_at is null', [tk.id])).rows[0].n, 0);
  const hist = (await h.rpc('sa', 'getSupportRequest', [tk.id])).history.map(x => x.action);
  assert.deepEqual(hist.filter(x => /^site/.test(x)), ['siteWait', 'siteDataSent', 'siteWait', 'siteDataReceived', 'siteWait']);
  const list = (await h.rpc('sa', 'getSupportWorkspace', [{category: 'commissioning'}])).tickets.find(x => x.id === tk.id);
  assert.equal(list.siteWait.count, 3);
  assert.equal(list.siteWait.receivedAt, undefined, 'no working clock once solved');
});

test('chat: who may read and write, unread count, delete, period backup and purge', async t => {
  const {h} = await prepare(t);
  let tk = await newRequest(h);
  tk = await move(h, tk, 'receive');
  const m1 = await h.rpc('user', 'sendSupportChat', [{id: tk.id, text: 'Here is the site data'}]);
  assert.equal(m1.mine, true);
  await h.rpc('user', 'sendSupportChat', [{id: tk.id, photo: {path: `${tk.id}/${IDS.user}/abcdefgh1234.jpg`, w: 1600, h: 1200, bytes: 310000}}]);
  await assert.rejects(h.rpc('user', 'sendSupportChat', [{id: tk.id, photo: {path: `${tk.id}/${IDS.rni}/abcdefgh1234.jpg`}}]), /Invalid photo/);
  await assert.rejects(h.rpc('user', 'sendSupportChat', [{id: tk.id, text: '  '}]), /Write a message/);
  await assert.rejects(h.rpc('other', 'getSupportChat', [{id: tk.id}]), /not available/);
  // unread for R&I on the list and the card; reading clears it
  let row = (await h.rpc('rni', 'getSupportWorkspace', [{category: 'commissioning'}])).tickets.find(x => x.id === tk.id);
  assert.equal(row.chatUnread, 2);
  assert.equal((await h.rpc('user', 'getSupportWorkspace', [{category: 'commissioning'}])).tickets.find(x => x.id === tk.id).chatUnread, 0, 'own messages are read');
  const chat = await h.rpc('rni', 'getSupportChat', [{id: tk.id}]);
  assert.equal(chat.items.length, 2);
  assert.equal(chat.items[1].photo.w, 1600);
  row = (await h.rpc('rni', 'getSupportWorkspace', [{category: 'commissioning'}])).tickets.find(x => x.id === tk.id);
  assert.equal(row.chatUnread, 0);
  assert.equal(row.chatCount, 2);
  // only the sender or the Super Admin deletes
  await assert.rejects(h.rpc('rni', 'deleteSupportChat', [{msgId: m1.id}]), /Only the sender/);
  assert.deepEqual(await h.rpc('user', 'deleteSupportChat', [{msgId: m1.id}]), {deleted: 1, photo: null});
  await h.rpc('rni', 'sendSupportChat', [{id: tk.id, text: 'Thanks'}]);
  // Super Admin: count, export (backup) and purge of a period
  await assert.rejects(h.rpc('rni', 'countChat', [{from: '2026-01-01', to: '2030-12-31'}]), /Super Admin only/);
  const today = (await h.db.query("select (now() at time zone 'Asia/Dhaka')::date::text d")).rows[0].d;
  assert.deepEqual(await h.rpc('sa', 'countChat', [{from: today, to: today}]), {from: today, to: today, messages: 2, photos: 1, requests: 1});
  const ex = await h.rpc('sa', 'getChatExport', [{from: today, to: today}]);
  assert.equal(ex.rows.length, 2);
  assert.equal(ex.rows[0].photo, `${tk.id}/${IDS.user}/abcdefgh1234.jpg`);
  assert.equal(ex.rows[1].text, 'Thanks');
  await assert.rejects(h.rpc('sa', 'purgeChat', [{from: today, to: today}]), /Type DELETE/);
  assert.deepEqual(await h.rpc('sa', 'purgeChat', [{from: today, to: today, confirm: 'DELETE', backup: true}]), {deleted: 2, photos: 1});
  const log = (await h.rpc('sa', 'getAdminLog', [{}])).rows.find(x => x.action === 'purgeChat');
  assert.equal(log.detail.messages, 2);
  // the chat of one request
  await h.rpc('rni', 'sendSupportChat', [{id: tk.id, text: 'Again'}]);
  assert.equal((await h.rpc('sa', 'countChat', [{requestId: tk.id}])).messages, 1);
  assert.deepEqual(await h.rpc('sa', 'purgeChat', [{requestId: tk.id, confirm: 'DELETE'}]), {deleted: 1, photos: 0});
  // chat is never in the report data
  const repData = await h.rpc('sa', 'getSupportReport', [{category: 'commissioning'}]);
  assert.ok(repData.tickets.some(x => x.id === tk.id), 'the request is in the report');
  const rep = JSON.stringify(repData);
  assert.doesNotMatch(rep, /Here is the site data|Thanks|Again/);
});

test('action log keeps 7 days; user access search; usage search', async t => {
  const {h} = await prepare(t);
  await h.db.query("insert into wlf_private.admin_log(actor,actor_name,action,at) values($1,'sa','deleteDocument',now()-interval '8 days'),($1,'sa','deleteQmsLift',now()-interval '2 days')", [IDS.sa]);
  const log = await h.rpc('sa', 'getAdminLog', [{days: 366}]);
  assert.equal(log.days, 7);
  assert.deepEqual(log.rows.map(r => r.action).filter(a => a.startsWith('delete')), ['deleteQmsLift']);
  assert.equal((await h.db.query("select count(*)::int n from wlf_private.admin_log where action='deleteDocument'")).rows[0].n, 0);
  await assert.rejects(h.rpc('rni', 'findUserAccess', [{q: 'us'}]), /Super Admin only/);
  await assert.rejects(h.rpc('sa', 'findUserAccess', [{q: 'u'}]), /at least 2/);
  await h.rpc('sa', 'saveAppUserAccess', [{email: 'user@example.test', permissions: ['lift:history']}]).catch(() => {});
  const found = await h.rpc('sa', 'findUserAccess', [{q: 'US-5'}]);
  assert.equal(found.users.length, 1);
  assert.equal(found.users[0].email, 'user@example.test');
  assert.ok(Array.isArray(found.users[0].permissions));
  assert.ok(Array.isArray(found.users[0].history));
  await h.db.query("insert into public.wlf_usage(actor,action,details) values($1,'Login',''),($2,'Login','')", [IDS.user, IDS.rni]);
  const all = await h.rpc('sa', 'getUsageLog', [{}]);
  const one = await h.rpc('sa', 'getUsageLog', [{q: 'us-5'}]);
  assert.ok(all.total >= 2);
  assert.equal(one.total, 1);
  assert.equal(one.rows[0].who, 'user (US-5)');
  assert.ok(Array.isArray(one.people));
});

test('photo bucket and its Storage rules (a stand-in storage schema)', async t => {
  const {h, ready} = await prepare(t, async h => {
    await h.db.exec(`create schema if not exists storage;
      create table storage.buckets(id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]);
      create table storage.objects(id uuid primary key default gen_random_uuid(), bucket_id text, name text, owner uuid);
      alter table storage.objects enable row level security;
      grant usage on schema storage to authenticated; grant select, insert, delete on storage.objects to authenticated;`);
  });
  assert.equal(ready.photo_storage_ready, true);
  assert.deepEqual((await h.db.query("select public, file_size_limit from storage.buckets where id='support-chat'")).rows, [{public: false, file_size_limit: 1048576}]);
  let tk = await newRequest(h);
  const path = `${tk.id}/${IDS.user}/abcdefgh1234.jpg`;
  const as = (who, q, params) => h.as(who, () => h.db.query(q, params));
  await as('user', "insert into storage.objects(bucket_id,name) values('support-chat',$1)", [path]);
  await assert.rejects(as('rni', "insert into storage.objects(bucket_id,name) values('support-chat',$1)", [path]), /row-level security/);
  assert.equal((await as('other', "select count(*)::int n from storage.objects where bucket_id='support-chat'")).rows[0].n, 0, 'others do not see the photo');
  assert.equal((await as('sa', "select count(*)::int n from storage.objects where bucket_id='support-chat'")).rows[0].n, 1);
  assert.equal((await as('rni', "delete from storage.objects where name=$1 returning id", [path])).rows.length, 0, 'R&I cannot delete the requester photo');
  assert.equal((await as('sa', "delete from storage.objects where name=$1 returning id", [path])).rows.length, 1);
});
