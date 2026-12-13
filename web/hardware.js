/* v2.5.9: Hardware Database, QMS lift records and the catalogue picker used by Raise Damage Demand. v2.6.0: motor-first QMS form with controller/AVR suggestions, serial table, prices. */
const WlfHardware = (() => {
  'use strict';

  const el = id => document.getElementById(id);
  const h = value => esc(String(value ?? ''));
  const CONTROL_SKIP = ['LOP', 'COP', 'Transom', 'COP Faceplate', 'Other components', 'Paid feature'];
  const QMS_SKIP = ['AVR', 'MOTCUBE'];            /* AVR is picked as an AVR size; MOTCUBE is no longer delivered, so it is not a QMS controller */
  const SYSTEM_ORDER = ['MOT', 'NICE3000+', 'MOTCUBE', 'AVR'];
  const MODEL_TAIL = ['COP', 'LOP', 'Transom', 'COP Faceplate', 'Other components', 'Paid feature'];   /* controller models first (small to big), then these */
  const sizeOf = text => { const m = String(text).match(/(\d+(?:\.\d+)?)\s*(?:kw|kva)\b/i); return m ? parseFloat(m[1]) : null; };
  const modelRank = m => { const i = MODEL_TAIL.indexOf(m); return i < 0 ? 0 : 100 + i; };
  const byModel = (a, b) => modelRank(a) - modelRank(b) || (sizeOf(a) ?? 1e9) - (sizeOf(b) ?? 1e9) || a.localeCompare(b, undefined, {numeric: true});
  const bySystem = (a, b) => { const x = SYSTEM_ORDER.indexOf(a), y = SYSTEM_ORDER.indexOf(b); return (x < 0 ? 99 : x) - (y < 0 ? 99 : y) || a.localeCompare(b); };
  const dateFormat = new Intl.DateTimeFormat('en-GB', {timeZone: 'Asia/Dhaka', day: 'numeric', month: 'short', year: 'numeric'});
  const clockFormat = new Intl.DateTimeFormat('en-GB', {timeZone: 'Asia/Dhaka', day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit'});
  const when = (v, clock) => v ? (clock ? clockFormat : dateFormat).format(new Date(v)) : '—';
  const money = v => v == null || v === '' ? '' : Number(v).toLocaleString('en-GB', {minimumFractionDigits: 2, maximumFractionDigits: 2});
  const label = r => r.itemName || r.hardware || '';
  const usable = r => !!(r.itemName || r.hardware);

  let CAT = {rows: [], map: [], canEdit: false, at: 0};
  let loading = null;
  let session = null;
  let selected = {system: '', model: ''};
  let catalogueRun = 0;
  let qmsRun = 0;

  /* ---------------------------------------------------------------- data */
  async function loadCatalogue(force) {
    if (SESSION !== session) { session = SESSION; CAT = {rows: [], map: [], canEdit: false, at: 0}; }
    if (!force && CAT.at && Date.now() - CAT.at < 60000) return CAT;
    if (loading) return loading;
    loading = rpc('getCatalogue', [T(), {}]).then(data => {
      CAT = {rows: data.rows, map: data.map, canEdit: data.canEdit, at: Date.now()};
      return CAT;
    }).finally(() => { loading = null; });
    return loading;
  }
  const systems = () => [...new Set(CAT.rows.map(r => r.system))].sort(bySystem);
  const modelsOf = system => [...new Set(CAT.rows.filter(r => r.system === system).map(r => r.model))].sort(byModel);
  const rowsOf = (system, model) => CAT.rows.filter(r => r.system === system && r.model === model);
  const byId = id => CAT.rows.find(r => r.id === id);
  const controlSystems = () => systems().filter(s => !QMS_SKIP.includes(s) && modelsOf(s).some(m => !CONTROL_SKIP.includes(m)));
  const controlModels = system => modelsOf(system).filter(m => !CONTROL_SKIP.includes(m));

  function dialog() {
    let node = el('hwDialog');
    if (!node) {
      document.body.insertAdjacentHTML('beforeend', '<dialog id="hwDialog" class="hw-dialog" aria-labelledby="hwDialogTitle"></dialog>');
      node = el('hwDialog');
    }
    return node;
  }
  function openDialog(title, body) {
    const node = dialog();
    node.innerHTML = `<h2 id="hwDialogTitle">${h(title)}</h2>${body}`;
    node.oncancel = () => {};
    if (!node.open) node.showModal();
    return node;
  }
  const closeDialog = () => { const n = el('hwDialog'); if (n && n.open) n.close(); };

  const optionList = (values, current, blank) =>
    (blank != null ? `<option value="">${h(blank)}</option>` : '') +
    values.map(v => `<option value="${h(v)}" ${String(v) === String(current ?? '') ? 'selected' : ''}>${h(v)}</option>`).join('');

  /* ---------------------------------------------------------------- Hardware Database */
  function groupHtml() {
    const sys = systems();
    return sys.map(s => `<div class="hw-sys"><button type="button" class="hw-sys-btn ${selected.system === s ? 'open' : ''}" data-hw-system="${h(s)}">
        <b>${h(s)}</b><span class="hw-count">${modelsOf(s).length}</span></button>
      ${selected.system === s ? `<div class="hw-models">${modelsOf(s).map(m =>
        `<button type="button" class="hw-model ${selected.model === m ? 'on' : ''}" data-hw-model="${h(m)}">${h(m)}<small>${rowsOf(s, m).length}</small></button>`).join('')}</div>` : ''}</div>`).join('');
  }

  function catalogueTable(query) {
    const q = String(query || '').trim().toLowerCase();
    let rows = rowsOf(selected.system, selected.model);
    if (q) rows = rows.filter(r => [r.itemCode, r.itemName, r.hardware, r.spec, r.brand, r.grp].join(' ').toLowerCase().includes(q));
    if (!selected.model) return '<p class="note">Select a control system and a model on the left.</p>';
    if (!rows.length) return '<p class="note">No matching rows.</p>';
    return `<div class="tbl-wrap" tabindex="0"><table class="tbl hw-table"><thead><tr><th>#</th><th>Group</th><th>Hardware</th><th>Spec</th><th>Item code</th><th>Item name</th><th>Brand</th><th>Supplier</th><th>Price (৳)</th>${CAT.canEdit ? '<th></th>' : ''}</tr></thead><tbody>${
      rows.map((r, i) => `<tr class="${usable(r) ? '' : 'hw-blank'}"><td>${i + 1}</td><td>${h(r.grp)}</td><td>${h(r.hardware)}</td><td>${h(r.spec)}</td>
        <td>${r.itemCode ? h(r.itemCode) : (usable(r) ? '<span class="hw-nocode">no code</span>' : '…')}</td><td>${h(r.itemName)}</td><td>${h(r.brand)}</td><td>${h(r.supplier)}</td><td>${h(money(r.value))}</td>
        ${CAT.canEdit ? `<td class="hw-actions"><button type="button" class="btn ghost" data-hw-edit="${h(r.id)}">Edit</button><button type="button" class="btn ghost danger" data-hw-del="${h(r.id)}">Delete</button></td>` : ''}</tr>`).join('')}</tbody></table></div>`;
  }

  function paintCatalogue(message) {
    const root = el('tab-catalogue');
    if (!root) return;
    const q = el('hwSearch')?.value || '';
    const edit = CAT.canEdit;
    root.innerHTML = `<div class="card hw-card">
      <div class="hw-head"><div><div class="overview-eyebrow">ONE DATABASE FOR QMS + DAMAGE DEMAND</div><h3>Hardware Database</h3></div>
        <div class="hw-toolbar">
          <button class="btn ghost" type="button" id="hwExport">Export Excel</button>
          ${edit ? '<button class="btn ghost" type="button" id="hwImport">Import model data</button><button class="btn ghost" type="button" id="hwMap">Problem suggestions</button><button class="btn ghost" type="button" id="hwCheck">Data check</button><button class="btn" type="button" id="hwNewModel">+ New component model</button>' : ''}
        </div></div>
      <div class="hw-layout"><nav class="hw-side" aria-label="Control systems and models">${groupHtml()}</nav>
        <div class="hw-main">
          <div class="hw-bar"><b>${selected.model ? h(selected.system) + ' › ' + h(selected.model) : 'Choose a model'}</b>
            <input id="hwSearch" type="search" placeholder="Search code / name…" value="${h(q)}" aria-label="Search the Hardware Database">
            ${edit && selected.model ? '<button class="btn ghost" type="button" id="hwAddRow">+ Add row</button><button class="btn ghost" type="button" id="hwRename">Rename model</button><button class="btn ghost danger" type="button" id="hwDelModel">Delete model</button>' : ''}</div>
          <div id="hwTable">${catalogueTable(q)}</div>
          <p class="note">Rows with a missing item code show an amber “no code”. Delete is not permanent for saved QMS records: they keep their own copy.${edit ? '' : ' You can view the catalogue; the Super Admin edits it.'}</p>
        </div></div>
      <p class="note overview-status" id="hwStatus" role="status">${h(message || '')}</p></div><div id="hwLogCard"></div>`;
    bindCatalogue();
    paintCatalogueLog();
  }

  async function catalogueCall(action, payload, message) {
    const status = el('hwStatus');
    if (status) status.textContent = 'Saving…';
    try {
      const result = await rpc(action, [T(), payload]);
      await loadCatalogue(true);
      closeDialog();
      paintCatalogue(message || 'Saved.');
      return result;
    } catch (err) {
      const text = cleanError(err);
      const node = el('hwDialogStatus') || el('hwStatus');
      if (node) node.textContent = text;
      return null;
    }
  }

  function rowForm(row) {
    const systemsList = systems();
    return openDialog(row ? 'Edit row' : 'Add row', `<form id="hwRowForm" class="hw-form">
      <label>Control system *<input name="system" list="hwSystems" required maxlength="60" value="${h(row?.system ?? selected.system)}"></label>
      <label>Model *<input name="model" required maxlength="80" value="${h(row?.model ?? selected.model)}"></label>
      <label>Hardware group<input name="grp" maxlength="80" value="${h(row?.grp)}" placeholder="Drive, Contactor…"></label>
      <label>Hardware name<input name="hardware" maxlength="160" value="${h(row?.hardware)}"></label>
      <label>Spec<input name="spec" maxlength="240" value="${h(row?.spec)}"></label>
      <label>Item code<input name="itemCode" maxlength="60" value="${h(row?.itemCode)}"></label>
      <label class="hw-wide">Item name<input name="itemName" maxlength="240" value="${h(row?.itemName)}"></label>
      <label>Brand<input name="brand" maxlength="80" value="${h(row?.brand)}"></label>
      <label>Supplier<input name="supplier" maxlength="80" value="${h(row?.supplier)}"></label>
      <label>Price (৳)<input name="value" inputmode="decimal" maxlength="16" value="${h(row?.value ?? '')}"></label>
      <datalist id="hwSystems">${systemsList.map(s => `<option value="${h(s)}">`).join('')}</datalist>
      <p class="note overview-status hw-wide" id="hwDialogStatus" role="status"></p>
      <div class="overview-actions hw-wide"><button class="btn" type="submit">Save row</button><button class="btn ghost" type="button" id="hwCancel">Cancel</button></div></form>`);
  }

  function bindCatalogue() {
    const root = el('tab-catalogue');
    root.querySelectorAll('[data-hw-system]').forEach(b => b.onclick = () => {
      selected = {system: b.dataset.hwSystem, model: ''};
      paintCatalogue();
    });
    root.querySelectorAll('[data-hw-model]').forEach(b => b.onclick = () => {
      selected.model = b.dataset.hwModel;
      paintCatalogue();
    });
    el('hwSearch').oninput = event => { el('hwTable').innerHTML = catalogueTable(event.target.value); bindRows(); };
    bindRows();
    el('hwExport').onclick = exportCatalogue;
    if (el('hwCheck')) el('hwCheck').onclick = dataCheck;
    if (!CAT.canEdit) return;
    el('hwNewModel').onclick = newModel;
    el('hwImport').onclick = importCsv;
    el('hwMap').onclick = editMap;
    if (el('hwAddRow')) el('hwAddRow').onclick = () => {
      rowForm(null);
      el('hwCancel').onclick = closeDialog;
      el('hwRowForm').onsubmit = async event => {
        event.preventDefault();
        await catalogueCall('saveCatalogueRow', Object.fromEntries(new FormData(event.currentTarget)), 'Row added.');
      };
    };
    if (el('hwRename')) el('hwRename').onclick = () => {
      openDialog('Rename model', `<form id="hwRenameForm" class="hw-form"><label class="hw-wide">New name for ${h(selected.model)}<input name="to" required maxlength="80" value="${h(selected.model)}"></label>
        <p class="note overview-status hw-wide" id="hwDialogStatus" role="status"></p>
        <div class="overview-actions hw-wide"><button class="btn" type="submit">Rename</button><button class="btn ghost" type="button" id="hwCancel">Cancel</button></div></form>`);
      el('hwCancel').onclick = closeDialog;
      el('hwRenameForm').onsubmit = async event => {
        event.preventDefault();
        const to = new FormData(event.currentTarget).get('to');
        if (await catalogueCall('renameCatalogueModel', {system: selected.system, from: selected.model, to}, 'Model renamed.')) { selected.model = to; paintCatalogue('Model renamed.'); }
      };
    };
    if (el('hwDelModel')) el('hwDelModel').onclick = () => {
      openDialog('Delete model', `<p>Delete <b>${h(selected.system)} › ${h(selected.model)}</b> and its ${rowsOf(selected.system, selected.model).length} rows from the Hardware Database? Saved QMS records keep their own copy.</p>
        <p class="note overview-status" id="hwDialogStatus" role="status"></p>
        <div class="overview-actions"><button class="btn danger" type="button" id="hwConfirm">Delete model</button><button class="btn ghost" type="button" id="hwCancel">Cancel</button></div>`);
      el('hwCancel').onclick = closeDialog;
      el('hwConfirm').onclick = async () => {
        if (await catalogueCall('deleteCatalogueModel', {system: selected.system, model: selected.model}, 'Model deleted.')) { selected.model = ''; paintCatalogue('Model deleted.'); }
      };
    };
  }

  function bindRows() {
    const root = el('hwTable');
    if (!root || !CAT.canEdit) return;
    root.querySelectorAll('[data-hw-edit]').forEach(b => b.onclick = () => {
      const row = byId(b.dataset.hwEdit);
      rowForm(row);
      el('hwCancel').onclick = closeDialog;
      el('hwRowForm').onsubmit = async event => {
        event.preventDefault();
        await catalogueCall('saveCatalogueRow', {...Object.fromEntries(new FormData(event.currentTarget)), id: row.id, revision: row.revision}, 'Row saved.');
      };
    });
    root.querySelectorAll('[data-hw-del]').forEach(b => b.onclick = async () => {
      const row = byId(b.dataset.hwDel);
      openDialog('Delete row', `<p>Delete this row (${h(row.itemCode || row.hardware || 'empty row')})?</p>
        <p class="note overview-status" id="hwDialogStatus" role="status"></p>
        <div class="overview-actions"><button class="btn danger" type="button" id="hwConfirm">Delete</button><button class="btn ghost" type="button" id="hwCancel">Cancel</button></div>`);
      el('hwCancel').onclick = closeDialog;
      el('hwConfirm').onclick = () => catalogueCall('deleteCatalogueRow', {id: row.id}, 'Row deleted.');
    });
  }

  function newModel() {
    openDialog('New component model', `<form id="hwModelForm" class="hw-form">
      <label>Control system *<input name="system" list="hwSystems" required maxlength="60" value="${h(selected.system)}" placeholder="MOT, NICE3000+, AVR…"></label>
      <label>New model name *<input name="model" required maxlength="80" placeholder="e.g. MOT 45 kW or AVR 150 KVA"></label>
      <label class="hw-wide">Copy all rows from (optional)<select name="copyFrom"><option value="">Start with 6 blank rows</option>${
        CAT.rows.length ? [...new Set(CAT.rows.map(r => r.system + '\u0001' + r.model))].map(k => { const [s, m] = k.split('\u0001'); return `<option value="${h(s)}\u0001${h(m)}">${h(s)} › ${h(m)}</option>`; }).join('') : ''}</select></label>
      <datalist id="hwSystems">${systems().map(s => `<option value="${h(s)}">`).join('')}</datalist>
      <p class="note overview-status hw-wide" id="hwDialogStatus" role="status"></p>
      <div class="overview-actions hw-wide"><button class="btn" type="submit">Create model</button><button class="btn ghost" type="button" id="hwCancel">Cancel</button></div></form>`);
    el('hwCancel').onclick = closeDialog;
    el('hwModelForm').onsubmit = async event => {
      event.preventDefault();
      const f = Object.fromEntries(new FormData(event.currentTarget));
      let copyFrom = '';
      if (f.copyFrom) {
        const [fromSystem, fromModel] = f.copyFrom.split('\u0001');
        copyFrom = fromModel;
        if (fromSystem !== f.system.trim()) {
          el('hwDialogStatus').textContent = 'Copy only from a model of the same control system.';
          return;
        }
      }
      if (await catalogueCall('newCatalogueModel', {system: f.system, model: f.model, copyFrom}, 'Model created.')) {
        selected = {system: f.system.trim(), model: f.model.trim()};
        paintCatalogue('Model created. Fill in the rows.');
      }
    };
  }

  function csvParse(text) {
    const rows = [];
    let row = [], cell = '', quoted = false;
    const delim = text.split('\n', 1)[0].includes('\t') ? '\t' : ',';
    for (let i = 0; i < text.length; i++) {
      const c = text[i];
      if (quoted) {
        if (c === '"' && text[i + 1] === '"') { cell += '"'; i++; } else if (c === '"') quoted = false; else cell += c;
      } else if (c === '"') quoted = true;
      else if (c === delim) { row.push(cell); cell = ''; }
      else if (c === '\n' || c === '\r') { if (c === '\r' && text[i + 1] === '\n') i++; row.push(cell); rows.push(row); row = []; cell = ''; }
      else cell += c;
    }
    if (cell || row.length) { row.push(cell); rows.push(row); }
    return rows.filter(r => r.some(x => String(x).trim()));
  }

  const CSV_HEAD = ['Control system', 'Model', 'Group', 'Hardware', 'Spec', 'Item code', 'Item name', 'Brand', 'Supplier', 'Price'];
  function importCsv() {
    openDialog('Import model data', `<form id="hwImportForm" class="hw-form">
      <p class="note hw-wide">Choose an Excel (.xlsx) or CSV file. The first row must be the headers: ${h(CSV_HEAD.join(', '))}. Every <b>Control system + Model</b> found in the file is <b>replaced completely</b>: its old rows are removed and the rows of the file are put in. Models that are not in the file are not touched. You see a summary before anything changes.</p>
      <label class="hw-wide">Excel or CSV file<input type="file" name="file" accept=".xlsx,.csv,.tsv,.txt" required></label>
      <div class="hw-wide" id="hwImportPreview"></div>
      <p class="note overview-status hw-wide" id="hwDialogStatus" role="status"></p>
      <div class="overview-actions hw-wide"><button class="btn" type="submit" id="hwImportCheck">Check file</button><button class="btn danger" type="button" id="hwImportGo" hidden>Replace these models</button><button class="btn ghost" type="button" id="hwCancel">Cancel</button></div></form>`);
    el('hwCancel').onclick = closeDialog;
    let payload = null;
    el('hwImportForm').elements.file.onchange = () => { payload = null; el('hwImportGo').hidden = true; el('hwImportPreview').innerHTML = ''; };
    async function readRows(file) {
      if (/\.xlsx$/i.test(file.name)) return WlfExports.readXlsx(await file.arrayBuffer());
      return csvParse((await file.text()).replace(/^\uFEFF/, ''));
    }
    el('hwImportForm').onsubmit = async event => {
      event.preventDefault();
      const file = event.currentTarget.file.files[0];
      const status = el('hwDialogStatus');
      payload = null; el('hwImportGo').hidden = true;
      try {
        status.textContent = 'Reading the file…';
        const rows = await readRows(file);
        if (!rows.length) throw new Error('The file is empty.');
        const head = rows.shift().map(x => String(x).trim().toLowerCase());
        const idx = name => head.indexOf(name.toLowerCase());
        if (idx('Control system') < 0 || idx('Model') < 0) throw new Error('The first row must contain “Control system” and “Model” columns.');
        const get = (r, name) => idx(name) < 0 ? '' : String(r[idx(name)] ?? '').trim();
        payload = rows.map(r => ({system: get(r, 'Control system'), model: get(r, 'Model'), grp: get(r, 'Group'), hardware: get(r, 'Hardware'),
          spec: get(r, 'Spec'), itemCode: get(r, 'Item code'), itemName: get(r, 'Item name'), brand: get(r, 'Brand'), supplier: get(r, 'Supplier'), value: get(r, 'Price') || get(r, 'Value')}));
        if (!payload.length) throw new Error('The file has no data rows.');
        const check = await rpc('replaceCatalogueTables', [T(), {rows: payload, dryRun: true}]);
        el('hwImportPreview').innerHTML = tbl(['Control system', 'Model', 'Rows now', 'Rows from file', 'What happens'],
          check.tables.map(t => [h(t.system), h(t.model), String(t.oldRows), String(t.newRows), t.isNew ? 'New model is added' : 'Old rows replaced']));
        status.textContent = check.rows + ' row(s) in ' + check.tables.length + ' model table(s). Nothing has changed yet. Press “Replace these models” to apply.';
        el('hwImportGo').hidden = false;
      } catch (err) { payload = null; status.textContent = cleanError(err); }
    };
    el('hwImportGo').onclick = async () => {
      if (!payload) return;
      el('hwImportGo').disabled = true;
      const result = await catalogueCall('replaceCatalogueTables', {rows: payload}, 'Replaced ' + payload.length + ' row(s) of the models in the file.');
      if (!result && el('hwImportGo')) el('hwImportGo').disabled = false;
    };
  }

  /* v2.9.4: rows that make a Damage Demand or QMS choice hard: duplicates, empty supplier / code / price,
     and model names that differ only in spaces or case (for example "MOT 5.5 kW" and "MOT 5.5kW") */
  function checkCatalogue() {
    const rows = CAT.rows.filter(usable), key = v => String(v || '').toLowerCase().replace(/\s+/g, ' ').trim();
    const groups = new Map();
    for (const r of rows) {
      const k = r.system + '\u0001' + r.model + '\u0001' + (r.itemCode ? 'c:' + key(r.itemCode) : 'n:' + key(r.itemName || r.hardware) + '|' + key(r.spec));
      if (!groups.has(k)) groups.set(k, []);
      groups.get(k).push(r);
    }
    const dup = [...groups.values()].filter(g => g.length > 1);
    const names = new Map();
    for (const r of CAT.rows) { const k = r.system + '\u0001' + squash(r.model); if (!names.has(k)) names.set(k, new Set()); names.get(k).add(r.model); }
    const spelling = [...names.entries()].filter(([, v]) => v.size > 1).map(([k, v]) => ({system: k.split('\u0001')[0], models: [...v]}));
    return {dup, spelling, supplier: rows.filter(r => !String(r.supplier || '').trim()), code: rows.filter(r => !String(r.itemCode || '').trim()),
      price: rows.filter(r => r.value == null || r.value === ''), total: rows.length};
  }
  function dataCheck() {
    const c = checkCatalogue();
    const where = r => h(r.system) + ' › ' + h(r.model);
    const list = (title, help, items, render, open = true) => `<details class="hw-check-block" ${items.length && open ? 'open' : ''}><summary><b>${h(title)}</b> <span class="hw-check-count ${items.length ? 'warn' : ''}">${items.length}</span></summary>
      <p class="note">${h(help)}</p>${items.length ? `<div class="tbl-wrap" tabindex="0"><table class="tbl hw-table"><tbody>${items.slice(0, 300).map(render).join('')}</tbody></table></div>${items.length > 300 ? `<p class="note">Showing the first 300 of ${items.length}. Download Excel for all.</p>` : ''}` : '<p class="note">Nothing found.</p>'}</details>`;
    const row = r => `<tr><td>${where(r)}</td><td>${h(r.itemCode || '—')}</td><td>${h(r.itemName || r.hardware)}</td><td>${h(r.spec)}</td><td>${h(r.supplier || '—')}</td><td>${h(money(r.value))}</td></tr>`;
    openDialog('Hardware Database data check', `<p class="note">${c.total} rows checked. Fix these rows with Edit on the model page so the Raise Damage Demand and QMS forms find the right part.</p>
      ${list('Model names that look the same', 'The same model written in two ways. A support request with one spelling may not find the parts saved under the other. Rename one model so both match.', c.spelling, s => `<tr><td>${h(s.system)}</td><td>${s.models.map(m => '<code>' + h(m) + '</code>').join(' and ')}</td></tr>`)}
      ${list('Repeated rows', 'The same item code (or the same name and spec without a code) twice in one model.', c.dup, g => `<tr><td>${where(g[0])}</td><td>${h(g[0].itemCode || '—')}</td><td>${h(g[0].itemName || g[0].hardware)}</td><td>${g.length} rows</td></tr>`)}
      ${list('Supplier is empty', 'These parts show "Supplier: not set" in Raise Damage Demand and cannot be found by supplier name.', c.supplier, row)}
      ${list('Item code is empty', 'Parts without an item code (shown as "no code").', c.code, row, false)}
      ${list('Price is empty', 'Damage Demand shows no price for these parts.', c.price, row, false)}
      <div class="engineering-actions"><button type="button" class="btn ghost" id="hwCheckXlsx">Download Excel</button><button type="button" class="btn" id="hwCheckClose">Close</button></div>`);
    el('hwCheckClose').onclick = closeDialog;
    el('hwCheckXlsx').onclick = async () => {
      const head = ['Control system', 'Model', 'Item code', 'Item name', 'Spec', 'Supplier', 'Price (৳)'];
      const cells = r => [r.system, r.model, r.itemCode || '', r.itemName || r.hardware || '', r.spec || '', r.supplier || '', r.value == null ? '' : r.value];
      await WlfExports.excel([
        {name: 'Model names', headers: ['Control system', 'Spellings'], rows: c.spelling.map(s => [s.system, s.models.join(' | ')])},
        {name: 'Repeated rows', headers: [...head, 'Times'], rows: c.dup.map(g => [...cells(g[0]), g.length])},
        {name: 'Supplier empty', headers: head, rows: c.supplier.map(cells)},
        {name: 'Item code empty', headers: head, rows: c.code.map(cells)},
        {name: 'Price empty', headers: head, rows: c.price.map(cells)}], 'WLF-Hardware-Data-Check');
    };
  }

  async function exportCatalogue() {
    const status = el('hwStatus');
    try {
      status.textContent = 'Preparing Excel…';
      await WlfExports.excel([{name: 'Hardware Database', headers: CSV_HEAD,
        rows: CAT.rows.map(r => [r.system, r.model, r.grp, r.hardware, r.spec, r.itemCode, r.itemName, r.brand, r.supplier, r.value ?? ''])}], 'Hardware-Database');
      status.textContent = 'Excel downloaded.';
    } catch (err) { status.textContent = cleanError(err); }
  }

  function editMap() {
    const rows = CAT.map.map(m => `<tr><td><input data-map-key value="${h(m.keyword)}" maxlength="60"></td><td><input data-map-groups value="${h(m.groups.join(', '))}"></td></tr>`).join('');
    openDialog('Problem suggestions', `<p class="note">When a Problem Category contains the word on the left, Raise Damage Demand suggests the hardware groups on the right (comma separated, e.g. Drive, Contactor). Leave the word empty to remove a line.</p>
      <form id="hwMapForm"><div class="tbl-wrap"><table class="tbl hw-table"><thead><tr><th>Word in the problem</th><th>Suggest hardware groups</th></tr></thead><tbody id="hwMapRows">${rows}</tbody></table></div>
      <button class="btn ghost" type="button" id="hwMapAdd">+ Add line</button>
      <p class="note overview-status" id="hwDialogStatus" role="status"></p>
      <div class="overview-actions"><button class="btn" type="submit">Save suggestions</button><button class="btn ghost" type="button" id="hwCancel">Cancel</button></div></form>`);
    el('hwCancel').onclick = closeDialog;
    el('hwMapAdd').onclick = () => el('hwMapRows').insertAdjacentHTML('beforeend', '<tr><td><input data-map-key maxlength="60"></td><td><input data-map-groups></td></tr>');
    el('hwMapForm').onsubmit = async event => {
      event.preventDefault();
      const payload = [...el('hwMapRows').querySelectorAll('tr')].map(tr => ({
        keyword: tr.querySelector('[data-map-key]').value.trim(),
        groups: tr.querySelector('[data-map-groups]').value.split(',').map(x => x.trim()).filter(Boolean)})).filter(x => x.keyword);
      await catalogueCall('saveCatalogueMap', {rows: payload}, 'Suggestions saved.');
    };
  }

  /* ---------------------------------------------------------------- v2.7.4: Hardware Database change log (the Super Admin chooses who may see it) */
  let hlog = {from: '', to: '', q: '', rows: [], total: 0, error: ''};
  const logAllowed = () => { const u = SESSION || {}; return u.role === 'Super Admin' || (u.permissions || []).includes('catalogue:log'); };
  function paintCatalogueLog() {
    const card = el('hwLogCard');
    if (!card) return;
    if (!logAllowed()) { card.innerHTML = ''; return; }
    const changes = r => (r.changes || []).map(c => r.action === 'Edited'
      ? `<li><b>${h(c.field)}</b>: <s>${h(c.old || '—')}</s> → ${h(c.new || '—')}</li>`
      : `<li><b>${h(c.field)}</b>: ${h(r.action === 'Deleted' ? c.old : c.new)}</li>`).join('');
    card.innerHTML = `<form class="card" id="hwLogForm"><div class="hw-head"><div><div class="overview-eyebrow">WHO CHANGED THE CATALOGUE</div><h3>Hardware Database change log</h3></div></div>
      <div class="overview-filters"><label>From<input type="date" name="from" value="${h(hlog.from)}"></label><label>To<input type="date" name="to" value="${h(hlog.to)}"></label>
        <label>Search<input type="search" name="q" value="${h(hlog.q)}" placeholder="Model, user, item…" autocomplete="off"></label>
        <button type="submit" class="btn ghost">Show</button><button type="button" class="btn ghost" id="hwLogExcel" ${hlog.rows.length ? '' : 'disabled'}>Excel</button></div>
      ${hlog.error ? `<div class="msg error">${h(hlog.error)}</div>` : hlog.rows.length ? `<div class="tbl-wrap" tabindex="0"><table class="tbl" id="hwLogTable"><thead><tr><th>When (Dhaka)</th><th>User</th><th>Change</th><th>Item</th><th>Fields</th></tr></thead><tbody>${hlog.rows.map(r =>
        `<tr><td>${h(when(r.at, true))}</td><td>${h(r.who)}</td><td><span class="clog-${h(String(r.action).toLowerCase())}">${h(r.action)}</span></td><td>${h(r.label)}</td><td><ul class="clog-changes">${changes(r)}</ul></td></tr>`).join('')}</tbody></table></div>`
        : '<p class="note">No Hardware Database changes in this period.</p>'}
      <p class="note">${Number(hlog.total) || 0} ${Number(hlog.total) === 1 ? 'change' : 'changes'}${Number(hlog.total) > hlog.rows.length ? ' · showing the newest ' + hlog.rows.length : ''}</p></form>`;
    el('hwLogForm').onsubmit = e => { e.preventDefault(); loadCatalogueLog(Object.fromEntries(new FormData(e.currentTarget))); };
    el('hwLogExcel').onclick = async () => {
      await WlfExports.excel([{name: 'Database change log', headers: ['When (Dhaka)', 'User', 'Change', 'Item', 'Field', 'Old value', 'New value'],
        rows: hlog.rows.flatMap(r => ((r.changes || []).length ? r.changes : [{field: '', old: '', new: ''}]).map(c => [when(r.at, true), r.who, r.action, r.label, c.field, c.old, c.new]))}],
        'WLF-Hardware-Database-Change-Log-' + hlog.from + '-to-' + hlog.to);
    };
  }
  async function loadCatalogueLog(state) {
    if (!logAllowed()) return;
    const run = catalogueRun;
    hlog = {...hlog, ...(state || {}), error: ''};
    try {
      const x = await rpc('getCatalogueLog', [T(), {from: hlog.from, to: hlog.to, q: hlog.q}]);
      if (run !== catalogueRun) return;
      hlog.from = x.from; hlog.to = x.to; hlog.rows = x.rows; hlog.total = x.total;
    } catch (err) { if (run !== catalogueRun) return; hlog.rows = []; hlog.error = cleanError(err); }
    paintCatalogueLog();
  }

  async function openCatalogue() {
    const root = el('tab-catalogue');
    const run = ++catalogueRun;
    if (SESSION && SESSION.role !== 'Super Admin') {   /* a person who may only see the change log gets only the log */
      root.innerHTML = '<div id="hwLogCard"></div>';
      await loadCatalogueLog();
      return;
    }
    root.innerHTML = '<div class="card"><p class="note">Loading the catalogue…</p></div>';
    try {
      await loadCatalogue(true);
      if (run !== catalogueRun) return;
      if (!selected.system || !systems().includes(selected.system)) selected = {system: systems()[0] || '', model: ''};
      paintCatalogue();
      loadCatalogueLog();
    } catch (err) {
      if (run === catalogueRun) root.innerHTML = `<div class="card"><p class="note">${h(cleanError(err))}</p></div>`;
    }
  }

  /* ---------------------------------------------------------------- QMS */
  const SECTION_NAMES = {control: 'Control system', lop: 'LOP', cop: 'COP', faceplate: 'COP faceplate', transom: 'Transom', cable: 'Travelling cable', other: 'Other components', avr: 'AVR', paid: 'Paid feature'};
  const BRAKE_V = ['110 V DC', '207 V DC', '104 V DC'];
  /* v3.1.0: for a user who may not see serial numbers, say which fields are saved (names only, never the numbers) */
  const hiddenHint = (d, k) => (d.serialsSet || []).includes(k) ? 'Saved ✓ (hidden)' : 'Not entered yet';
  const SERIALS = [['motor', 'Motor SL'], ['encoder', 'Encoder SL'], ['drive', 'Drive SL'], ['ups', 'UPS SL'], ['cartop', 'Cartop PCB SL'], ['cop', 'COP PCB SL'], ['copDisplay', 'COP Display SL'], ['avr', 'AVR SL'], ['battery', 'Battery SL']];
  /* NICE controllers use an ARD, not a UPS: the same stored number (key "ups", so old records keep working) is shown as ARD */
  const isNice = system => /NICE/i.test(String(system || ''));
  const serialsOf = system => SERIALS.map(([k, t]) => [k, k === 'ups' && isNice(system) ? 'ARD SL' : t]);
  const serialRequired = k => k === 'avr' ? !!(draft && draft.pick.avrModel && draft.pick.avrModel !== 'N/A') : k !== 'battery';   /* AVR SL only when an AVR model is chosen; Battery SL is optional (up to 5 batteries) */
  let draft = null;

  function pieces(system) {
    const of = (model, grp) => rowsOf(system, model).filter(r => usable(r) && (!grp || r.grp === grp));
    const others = of('Other components');
    return {
      lop: of('LOP'), cop: [...of('COP', 'COP Display'), ...of('COP', 'COP Button')], faceplate: of('COP Faceplate'),
      transom: of('Transom'), cable: others.filter(r => /travel/i.test(r.hardware)), other: others.filter(r => !/travel/i.test(r.hardware)),
    };
  }
  const optionLabel = r => [label(r), r.itemCode ? '· ' + r.itemCode : '· no code', r.spec ? '· ' + r.spec : ''].join(' ');

  /* ---- paid features: one chip per group; a group whose rows have different non-empty Spec (e.g. Regenerative drive kW) asks for one choice, otherwise every row is output */
  const paidRows = system => system ? rowsOf(system, 'Paid feature').filter(usable) : [];
  function paidGroups(system) {
    const groups = [];
    paidRows(system).forEach(r => { const name = r.grp || r.hardware; let g = groups.find(x => x.name === name); if (!g) groups.push(g = {name, rows: []}); g.rows.push(r); });
    groups.forEach(g => { const specs = [...new Set(g.rows.map(r => r.spec).filter(Boolean))]; g.choose = specs.length > 1; });
    return groups;
  }
  const savedPaidGroups = parts => [...new Set(parts.filter(p => p.section === 'paid').map(p => p.grp || p.hardware))];

  function newDraft() { return {id: crypto.randomUUID(), revision: 0, liftId: '', project: '', address: '', deliveryDate: '', motorType: '', liftType: '',
    system: '', controllerModel: '', serials: {}, selection: null, parts: [], pick: {}, specialNote: '', extra: {}, panelBy: '', isTest: false, brakeVoltage: '', tune1: '', tune2: '', customTick: false}; }

  function draftFromRecord(rec) {
    const d = {...newDraft(), id: rec.id, revision: rec.revision, liftId: rec.liftId, project: rec.project, address: rec.address || '', deliveryDate: rec.deliveryDate || '',
      motorType: rec.motorType || '', liftType: rec.liftType || '', system: rec.system, controllerModel: rec.controllerModel,
      serials: rec.serials || {}, serialsHidden: !!rec.serialsHidden, serialsSet: rec.serialsSet || [], selection: rec.selection || null, parts: rec.parts || [], pick: rec.extra?.avrNa ? {avrModel: 'N/A'} : {}, specialNote: rec.specialNote || '', extra: {...(rec.extra?.fields || {})}, panelBy: rec.panelBy || '', isTest: !!rec.isTest, brakeVoltage: rec.brakeVoltage || '', tune1: rec.tune1 || '', tune2: rec.tune2 || '', customTick: !!rec.selection?.custom, rear: {...(rec.rear || rec.extra?.rear || {})}};
    if (rec.extra?.paidNa) d.pickPaid = ['N/A'];
    return d;
  }

  const savedPart = (section, hardware) => draft.parts.find(p => p.section === section && (hardware == null || p.hardware === hardware));

  function selectHtml(name, rows, chosenId, required) {
    const seen = new Set(rows.map(r => r.id));
    const extra = chosenId && !seen.has(chosenId) ? draft.parts.find(p => p.catalogueId === chosenId) : null;
    return `<select name="${h(name)}" ${required ? 'required' : ''}><option value="">${required ? 'Select…' : '— none —'}</option>${
      extra ? `<option value="${h(extra.catalogueId)}" selected>${h((extra.name || extra.hardware) + ' · ' + (extra.code || 'no code'))} (saved)</option>` : ''}${
      rows.map(r => `<option value="${h(r.id)}" ${r.id === chosenId ? 'selected' : ''}>${h(optionLabel(r))}</option>`).join('')}</select>`;
  }

  function controlBlock() {
    if (!draft.system || !draft.controllerModel) return '<p class="note">Pick a suggested controller above, or choose the control system and controller model.</p>';
    const rows = rowsOf(draft.system, draft.controllerModel).filter(usable);
    const groups = [];
    rows.forEach(r => { let g = groups.find(x => x.hardware === r.hardware); if (!g) groups.push(g = {hardware: r.hardware, rows: []}); g.rows.push(r); });
    const auto = groups.filter(g => g.rows.length === 1).length;
    const choices = groups.filter(g => g.rows.length > 1);
    return `<p class="note hw-auto"><b>${h(draft.controllerModel)}</b>: ${auto} items are added automatically (see them in QMS Data).</p>${choices.length ? `<div class="hw-grid">${choices.map(g => {
      const saved = savedPart('control', g.hardware);
      const chosen = draft.pick['control:' + g.hardware] || saved?.catalogueId || '';
      return `<label>${h(g.hardware)} *${selectHtml('control:' + g.hardware, g.rows, chosen, true).replace('<select ', '<select data-control-pick ')}</label>`;
    }).join('')}</div>` : ''}`;
  }

  /* Controller and AVR suggestions come from the motor chosen above (Component Selection data). */
  function suggestions() {
    const cats = draft.selection?.categories || [];
    const value = (title, start) => { const it = (cats.find(c => title.test(c.title))?.items || []).find(x => x.label.startsWith(start)); const v = String(it?.value ?? '').trim(); return v && v !== '-' ? v : ''; };
    const size = v => { const n = parseFloat(v); return Number.isFinite(n) ? String(n) : ''; };
    const sdb = value(/Power Supply/i, 'SDB');
    return {mot: size(value(/MOT Control/i, 'Controller Power')), nice: size(value(/NICE3000/i, 'Controller Power')), avr: size(value(/Power Supply/i, 'Recommended AVR')),
      sdb: sdb && /^[\d.]+$/.test(sdb) ? sdb + ' A' : sdb};
  }
  const sdbOf = sel => { const it = (sel?.categories || []).flatMap(c => c.items || []).find(x => /^SDB/i.test(x.label)); const v = String(it?.value ?? '').trim(); return v && v !== '-' ? (/^[\d.]+$/.test(v) ? v + ' A' : v) : ''; };
  function suggestHtml() {
    if (!draft.selection) return '<p class="note">Select a motor to get the controller and AVR suggestions.</p>';
    const s = suggestions();
    const ctrl = (system, size) => {
      if (!size) return `<span class="note">No ${h(system)} controller is listed for this motor.</span>`;
      const model = system + ' ' + size + ' kW';
      return modelsOf(system).includes(model)
        ? `<button type="button" class="chip hw-chip ${draft.system === system && draft.controllerModel === model ? 'on' : ''}" data-suggest-ctrl="${h(system)}" data-model="${h(model)}">${h(model)}</button>`
        : `<span class="note">${h(model)} is not in the Hardware Database yet.</span>`;
    };
    const avrModel = s.avr ? 'AVR ' + s.avr + ' KVA' : '';
    const avr = !avrModel ? '<span class="note">No AVR is listed for this motor.</span>'
      : modelsOf('AVR').includes(avrModel) ? `<button type="button" class="chip hw-chip ${draft.pick.avrModel === avrModel ? 'on' : ''}" data-suggest-avr="${h(avrModel)}">${h(avrModel)}</button>`
      : `<span class="note">${h(avrModel)} is not in the Hardware Database yet.</span>`;
    return `<div class="hw-suggest-box"><div class="overview-eyebrow">SUGGESTED CONTROLLERS (CHOOSE ONE TO FILL THE CONTROL SYSTEM)</div><div class="hw-chips">${ctrl('MOT', s.mot)}${ctrl('NICE3000+', s.nice)}</div>
      <div class="overview-eyebrow">SUGGESTED AVR</div><div class="hw-chips">${avr}</div>
      ${s.sdb ? `<p class="note">SDB main breaker <b>${h(s.sdb)}</b> is recorded with the lift from Component Selection.</p>` : ''}</div>`;
  }

  function motorBlock() {
    const motor = draft.selection?.categories?.[0];
    const index = typeof INDEX !== 'undefined' ? INDEX : [];
    const have = index.length > 0;
    const uniqSorted = (key, numeric) => [...new Set(index.map(r => r[key]))].sort(numeric ? (a, b) => a - b : undefined);
    const i = draft.selection?.inputs || {};
    const capList = uniqSorted('c', true);
    const capCustom = draft.capCustom ?? (!!draft.selection?.custom && i.capacity !== undefined && !capList.includes(Number(i.capacity)));
    const ccVal = draft.customCap ?? (capCustom ? String(i.capacity ?? '') : '');
    const tick = draft.customTick ?? !!draft.selection?.custom;
    return `<label class="hw-check hw-custom"><input type="checkbox" name="m-custom" ${tick ? 'checked' : ''}> <b>Custom selection</b> <small>(use a motor of the database for a different capacity or speed, for example when a stronger motor is fitted in a lighter lift: every model is listed, the capacity can be typed)</small></label>
      <div class="hw-grid hw-motor">
      <label>Capacity (kg) *<select name="m-c">${optionList(capList, capCustom ? null : i.capacity, 'Select…')}<option value="__custom" ${capCustom ? 'selected' : ''}>Custom</option></select></label>
      <label class="hw-cc" ${capCustom ? '' : 'hidden'}>Custom capacity (kg) *<input name="m-cc" type="number" inputmode="numeric" min="1" max="20000" step="1" value="${h(ccVal)}" placeholder="Lift capacity in kg"></label>
      <label>Speed (m/s) *<select name="m-s">${optionList(uniqSorted('s', true), i.speed, 'Select…')}</select></label>
      <label>Usage type *<select name="m-u">${optionList(uniqSorted('u'), i.usageType, 'Select…')}</select></label>
      <label>Roping *<select name="m-p">${optionList(uniqSorted('p'), i.roping, 'Select…')}</select></label>
      <label>Motor brand *<select name="m-b"><option value="">Select…</option></select></label>
      <label>Motor model *<select name="m-m"><option value="">Select…</option></select></label></div>
      <div class="hw-motor-actions"><button type="button" class="btn ghost" id="hwMotorSearch" ${have ? '' : 'disabled'}>Search motors</button>
        <button type="button" class="btn ghost" id="hwMotorClear" ${draft.selection ? '' : 'hidden'}>Clear motor</button>
        <span class="note" id="hwMotorNote">${have ? '' : 'The motor list needs Component Selection access. Open Component Selection once, then come back.'}</span></div>
      <div id="hwMotorMatches" class="chips"></div>
      <div id="hwMotorResult">${motor ? motorTables(draft.selection) : '<p class="note">No motor selected yet. Choose all the boxes above, press Search motors and pick the motor (required).</p>'}</div>`;
  }
  const motorTables = sel => (sel.categories || []).map(c => `<div class="hw-sub"><div class="overview-eyebrow">${h(c.title)}</div><table class="tbl hw-table"><tbody>${
    c.items.map(it => `<tr><td class="hw-k">${h(it.label)}</td><td>${h(it.value)}</td></tr>`).join('')}</tbody></table></div>`).join('');

  /* v2.6.7: the AVR model sits in the control system section. v2.7.0: the item table is no longer shown on the input page;
     every item of the chosen model is still saved with the lift and shown in the output tables. */
  const avrModelNow = () => draft.pick.avrModel ?? savedPart('avr')?.model ?? '';
  const NA = 'N/A';
  function avrBlock() {
    const model = avrModelNow();
    const rows = model && model !== NA ? rowsOf('AVR', model).filter(usable) : [];
    return `<div class="hw-grid"><label>AVR model *<select name="avrModel"><option value="" ${model ? '' : 'selected'}>Select…</option><option value="N/A" ${model === NA ? 'selected' : ''}>N/A (this project has no AVR)</option>${modelsOf('AVR').map(m => `<option value="${h(m)}" ${m === model ? 'selected' : ''}>${h(m)}</option>`).join('')}</select></label></div>
      <p class="note">${draft.selection ? 'The AVR model follows the selected motor; you can change it by hand.' : 'Select a motor to get the suggested AVR model, or choose the AVR model by hand.'}</p>
      ${!model ? '' : model === NA ? '<p class="note">N/A: no AVR is recorded for this lift.</p>' : rows.length ? `<p class="note hw-avr-count">${h(model)}: ${rows.length} item${rows.length === 1 ? '' : 's'} from the Hardware Database are saved with this lift and shown in the output.</p>`
        : `<p class="note">${h(model)} has no items in the Hardware Database yet. The model name is recorded; the Super Admin fills in the items later.</p>`}`;
  }
  /* the AVR model follows the motor: suggested size from Component Selection, if that size is in the catalogue */
  function autoAvr() {
    const size = suggestions().avr;
    const model = size ? 'AVR ' + size + ' KVA' : '';
    if (model && modelsOf('AVR').includes(model)) draft.pick.avrModel = model;
  }
  function paintAvr(f) {
    el('hwAvr').innerHTML = avrBlock();
    f.elements.avrModel.onchange = () => { readDraft(); paintAvr(f); syncAvrSerial(f); };
    syncAvrSerial(f);
  }
  function syncAvrSerial(f) {
    const input = f.elements['sl-avr'];
    if (!input) return;
    const need = !!f.elements.avrModel.value && f.elements.avrModel.value !== 'N/A' && !draft.serialsHidden;
    input.required = need;
    const label = input.closest('label');
    if (label) label.firstChild.textContent = 'AVR SL' + (need ? ' *' : '');
  }

  const sec4Defs = p => [['lop', 'LOP model', p.lop], ['cop0', 'COP display', p.cop.filter(r => r.grp === 'COP Display')], ['cop1', 'COP button', p.cop.filter(r => r.grp === 'COP Button')],
    ['faceplate', 'COP faceplate', p.faceplate], ['transom', 'Transom display', p.transom], ['cable', 'Travelling cable', p.cable]];

  function qmsForm(record) {
    const d = draft;
    const sys = controlSystems();
    const p = pieces(d.system);
    const sec = (title, body) => `<fieldset class="hw-sec"><legend>${title}</legend>${body}</fieldset>`;
    const pickOf = (section, nth) => (d.parts.filter(x => x.section === section)[nth || 0] || {}).catalogueId || '';
    const field = (name, text, rows, section, nth) => { const need = rows.length > 0 || !!(d.pick[name] ?? pickOf(section, nth)); return `<label>${text}${need ? ' *' : ''}${selectHtml(name, rows, d.pick[name] ?? pickOf(section, nth), need)}</label>`; };
    const copRows = p.cop;
    /* v3.3.0: optional rear-side acknowledgement for LOP, COP and Transom (same model as the front) */
    const rear = d.rear || {};
    const rearWrap = (html, key, text) => `<div class="hw-rear-wrap">${html}<label class="hw-rear"><input type="checkbox" name="rear-${key}" ${rear[key] ? 'checked' : ''}> ${text} on rear side too <small>(optional)</small></label></div>`;
    const copDisplays = copRows.filter(r => r.grp === 'COP Display'), copButtons = copRows.filter(r => r.grp === 'COP Button');
    const otherChecked = new Set(d.pickOther ?? d.parts.filter(x => x.section === 'other').map(x => x.catalogueId));
    const di = !record && d.draftInfo;
    return `<form id="qmsLiftForm" class="hw-qms" novalidate>
      ${di ? `<p class="note hw-draft-open" id="qmsDraftBanner"><b>Draft · Lift ${h(di.liftId)}</b> · started by ${h(di.createdName || '—')} on ${h(when(di.createdAt, true))} · last saved by ${h(di.updatedName || '—')} on ${h(when(di.updatedAt, true))}</p>` : ''}
      <label class="hw-check hw-test"><input type="checkbox" name="isTest" ${d.isTest ? 'checked' : ''} ${record && record.qmsSerial ? 'disabled' : ''} ${isSuper() ? '' : 'disabled'}> <b>This is a test entry</b> <small>${record && record.qmsSerial ? '(this lift already has a serial number)' : isSuper() ? '(no serial number is given and no number is used up; test entries are left out of the dashboard)' : '(only the Super Admin can mark a test entry)'}</small></label>
      ${sec('1 · Project information', (record ? '' : `<div class="hw-laypdf"><label class="btn ghost hw-file">Upload layout PDF<input type="file" id="hwLayoutFile" accept="application/pdf,.pdf" hidden></label>
        <span class="note">Reads the project details from a Walton layout PDF inside your browser. The file is not uploaded.</span></div><div id="hwLayoutReview" role="status"></div>`) + `<div class="hw-grid">
        <label>Lift ID *<input name="liftId" required maxlength="80" value="${h(d.liftId)}" ${record && !record.canEdit ? 'readonly' : ''}></label>
        <label>Project name *<input name="project" required maxlength="180" value="${h(d.project)}"></label>
        <label>Address *<input name="address" required maxlength="240" value="${h(d.address)}"></label>
        <label>Production date *<input type="date" name="deliveryDate" required value="${h(d.deliveryDate)}"></label>
        <label>Control panel created by *<input name="panelBy" maxlength="120" required value="${h(d.panelBy)}" placeholder="Name of the person who made the panel"></label>
        <label>Motor type *<select name="motorType" required>${optionList(['Gearless', 'Gear'], d.motorType, 'Select…')}</select></label>
        <label>Lift type *<select name="liftType" required>${optionList(['Passenger', 'Cargo'], d.liftType, 'Select…')}</select></label>
        <label>Brake voltage *<select name="brakeVoltage" required>${optionList(BRAKE_V, d.brakeVoltage, 'Select…')}</select></label>
        <label>First time auto tune value<input name="tune1" maxlength="80" value="${h(d.tune1)}" placeholder="Optional"></label>
        <label>Second time auto tune value<input name="tune2" maxlength="80" value="${h(d.tune2)}" placeholder="Optional"></label></div>`)}
      ${sec('2 · Motor selection (same inputs as Component Selection)', motorBlock() + '<div id="hwSuggest">' + suggestHtml() + '</div>')}
      ${sec('3 · Control system and serial numbers', `<div class="hw-grid">
        <label>Control system *<select name="system" required>${optionList(sys, d.system, 'Select…')}</select></label>
        <label>Controller model *<select name="controllerModel" required>${optionList(d.system ? controlModels(d.system) : [], d.controllerModel, 'Select…')}</select></label></div>
        ${controlBlock()}
        <div id="hwAvr">${avrBlock()}</div>
        ${d.serialsHidden ? '<p class="note">Serial numbers are not shown to your account. <b>Saved ✓ (hidden)</b> means a number is saved; <b>Not entered yet</b> means the field is still empty. Leave a field blank to keep the saved value, or type a new one to replace it.</p>' : ''}
        <div class="hw-grid hw-serials">${serialsOf(d.system).map(([k, t]) => k === 'battery'
          ? `<label class="hw-battery">${t} <small>(up to 5 batteries, separate them with commas)</small><textarea name="sl-${k}" rows="3" maxlength="200" placeholder="${d.serialsHidden ? hiddenHint(d, k) : 'Battery serial numbers'}">${h(d.serials[k])}</textarea></label>`
          : `<label>${t}${serialRequired(k) && !d.serialsHidden ? ' *' : ''}<input name="sl-${k}" ${serialRequired(k) && !d.serialsHidden ? 'required' : ''} maxlength="80" value="${h(d.serials[k])}" ${d.serialsHidden ? 'placeholder="' + hiddenHint(d, k) + '"' : ''}></label>`).join('')}</div><p class="note overview-status" id="hwSerialWarn" role="status"></p>`)}
      ${sec('4 · LOP · COP · Transom · Travelling cable', `<div class="hw-grid">
        ${rearWrap(field('lop', 'LOP model', p.lop, 'lop'), 'lop', 'LOP')}${rearWrap(field('cop0', 'COP display', copDisplays, 'cop', 0), 'cop', 'COP')}${field('cop1', 'COP button', copButtons, 'cop', 1)}
        ${field('faceplate', 'COP faceplate', p.faceplate, 'faceplate')}${rearWrap(field('transom', 'Transom display', p.transom, 'transom'), 'transom', 'Transom')}${field('cable', 'Travelling cable', p.cable, 'cable')}</div>
        <p class="note">Rear side: tick only when this project also has one on the rear side. The model is the same as the front; it is recorded as an acknowledgement.</p>`)}
      ${sec('5 · Other components', `
        ${p.other.length ? '<div class="hw-toolbar hw-selectall"><button class="btn ghost" type="button" data-other-all>Select all</button><button class="btn ghost" type="button" data-other-none>Clear all</button></div>' : ''}
        <div class="hw-checks">${p.other.map(r => `<label class="hw-check"><input type="checkbox" name="other" value="${h(r.id)}" ${otherChecked.has(r.id) ? 'checked' : ''}> ${h(optionLabel(r))}${r.supplier ? ' <small>' + h(r.supplier) + '</small>' : ''}</label>`).join('') || '<p class="note">No other components for this control system.</p>'}</div>`)}
      ${sec('6 · Paid feature information', paidBlock(d))}
      ${sec('7 · Special note', `<p class="note">Optional. Anything else to record about this lift. It is saved with the lift and shown as its own table in the output.</p>
        <label>Special note (optional)<textarea name="specialNote" maxlength="500" rows="3" placeholder="Special note about this lift">${h(d.specialNote)}</textarea></label>`)}
      ${QF.length || isSuper() ? sec('8 · Additional information', customHtml(d)) : ''}
      <p class="note overview-status" id="qmsLiftStatus" role="status"></p>
      <div class="overview-actions"><button class="btn" type="submit">${record ? 'Save changes' : 'Save lift record'}</button>
        ${record ? '' : '<button class="btn ghost" type="button" id="qmsDraftSave">Save draft</button>'}
        ${record ? '<button class="btn ghost" type="button" id="qmsLiftCancel">Cancel</button>' : '<button class="btn ghost" type="reset" id="qmsLiftReset">Clear form</button>'}</div>
      ${record ? '' : '<p class="note">Save draft keeps what is entered so far (no serial number yet). Anyone with QMS Input can open the draft from the list above and continue. Save lift record gives the serial number and removes the draft.</p>'}</form>`;
  }

  /* v2.8.0: extra input fields added by the Super Admin (the built-in fields never change) */
  let QF = [];
  const isSuper = () => (SESSION || {}).role === 'Super Admin';
  async function loadQmsFields() { try { QF = (await rpc('getQmsFields', [T()])) || []; } catch (err) { QF = []; } }
  function customHtml(d) {
    const one = x => {
      const v = d.extra?.[x.id] ?? '';
      const req = x.required ? 'required' : '';
      const input = x.kind === 'select'
        ? `<select name="qx-${h(x.id)}" ${req}><option value="">${x.required ? 'Select…' : '— none —'}</option>${(x.options || []).map(o => `<option ${o === v ? 'selected' : ''}>${h(o)}</option>`).join('')}</select>`
        : `<input name="qx-${h(x.id)}" type="${x.kind === 'date' ? 'date' : 'text'}" maxlength="200" value="${h(v)}" ${req}>`;
      return `<label>${h(x.label)}${x.required ? ' *' : ''}${input}</label>`;
    };
    return `${QF.length ? `<div class="hw-grid">${QF.map(one).join('')}</div>` : '<p class="note">No extra field yet.</p>'}
      ${isSuper() ? '<div class="hw-toolbar"><button class="btn ghost" type="button" id="qmsFieldsManage">Add, edit or delete extra fields</button></div>' : ''}`;
  }
  function customValues(f) {
    const out = {};
    for (const x of QF) { const v = (f.elements['qx-' + x.id]?.value ?? '').trim(); if (v) out[x.id] = v; }
    return out;
  }
  function bindCustomFields(f, repaint) {
    const b = el('qmsFieldsManage');
    if (!b) return;
    b.onclick = () => manageFields(async () => { readDraft(); repaint(true); });
  }
  function manageFields(after) {
    const view = () => `<p class="note">These extra input fields appear at the end of the QMS Input form. The built-in fields cannot be changed here. A deleted field disappears from the form; lifts that already hold a value keep it.</p>
      <div class="hw-fields-list">${QF.map(x => `<div class="hw-field-row"><b>${h(x.label)}</b> <small>${h(x.kind)}${x.required ? ' · required' : ''}${x.options?.length ? ' · ' + h(x.options.join(', ')) : ''}</small>
        <button type="button" class="btn ghost" data-qf-edit="${h(x.id)}">Edit</button><button type="button" class="btn danger" data-qf-del="${h(x.id)}">Delete</button></div>`).join('') || '<p class="note">No extra field yet.</p>'}</div>
      <form id="qmsFieldForm" class="hw-grid"><input type="hidden" name="id">
        <label>Field name<input name="label" maxlength="80" required></label>
        <label>Type<select name="kind"><option value="text">Text</option><option value="select">Choose from a list</option><option value="date">Date</option></select></label>
        <label>List items (one per line, for “Choose from a list”)<textarea name="options" rows="3" maxlength="1500"></textarea></label>
        <label class="hw-check"><input type="checkbox" name="required"> Mandatory</label>
        <div class="overview-actions"><button class="btn" type="submit" id="qmsFieldSave">Add field</button><button class="btn ghost" type="button" id="qmsFieldClose">Close</button></div></form>
      <p class="note overview-status" id="hwDialogStatus" role="status"></p>`;
    const node = openDialog('Extra input fields', view());
    const paint = () => { node.innerHTML = `<h2 id="hwDialogTitle">Extra input fields</h2>${view()}`; wire(); };
    const wire = () => {
      const form = el('qmsFieldForm'), st = el('hwDialogStatus');
      el('qmsFieldClose').onclick = async () => { closeDialog(); await after(); };
      node.querySelectorAll('[data-qf-edit]').forEach(b => b.onclick = () => {
        const x = QF.find(y => y.id === b.dataset.qfEdit);
        form.elements.id.value = x.id; form.elements.label.value = x.label; form.elements.kind.value = x.kind;
        form.elements.options.value = (x.options || []).join('\n'); form.elements.required.checked = !!x.required;
        el('qmsFieldSave').textContent = 'Save field'; form.elements.label.focus();
      });
      node.querySelectorAll('[data-qf-del]').forEach(b => b.onclick = async () => {
        try { await rpc('deleteQmsField', [T(), {id: b.dataset.qfDel}]); await loadQmsFields(); paint(); }
        catch (err) { st.textContent = cleanError(err); }
      });
      form.onsubmit = async ev => {
        ev.preventDefault();
        try {
          await rpc('saveQmsField', [T(), {id: form.elements.id.value || undefined, label: form.elements.label.value, kind: form.elements.kind.value,
            options: form.elements.options.value.split(/\r?\n/).map(x => x.trim()).filter(Boolean), required: form.elements.required.checked}]);
          await loadQmsFields(); paint();
        } catch (err) { st.textContent = cleanError(err); }
      };
    };
    wire();
  }

  function paidBlock(d) {
    const groups = paidGroups(d.system);
    if (!d.system) return '<p class="note">Select the control system first. The paid features follow it.</p>';
    const on = new Set(d.pickPaid ?? savedPaidGroups(d.parts));
    const naChip = `<button type="button" class="chip hw-chip ${on.has(NA) ? 'on' : ''}" aria-pressed="${on.has(NA)}" data-paid-chip="${NA}">N/A</button>`;
    if (!groups.length) return `<p class="note">No paid feature is set up for ${h(d.system)} yet (the Super Admin adds them in the Hardware Database under the model “Paid feature”). Select N/A to continue.</p><div class="hw-chips" role="group" aria-label="Paid features">${naChip}</div>`;
    const chosen = g => d.pickPaidKw?.[g.name] ?? d.parts.find(p => p.section === 'paid' && (p.grp || p.hardware) === g.name)?.catalogueId ?? '';
    return `<p class="note">Select at least one paid feature of this lift, or N/A if it has none. Every selected feature is listed in the output table with all its items.</p>
      <div class="hw-chips" role="group" aria-label="Paid features">${groups.map(g => `<button type="button" class="chip hw-chip ${on.has(g.name) ? 'on' : ''}" aria-pressed="${on.has(g.name)}" data-paid-chip="${h(g.name)}">${h(g.name)}</button>`).join('')}${naChip}</div>
      ${groups.filter(g => on.has(g.name) && g.choose).map(g => `<label class="hw-paid-pick">${h(g.name)} · choose one<select name="paidkw:${h(g.name)}" required>
        <option value="">Select…</option>${g.rows.map(r => `<option value="${h(r.id)}" ${r.id === chosen(g) ? 'selected' : ''}>${h([r.spec, r.itemCode ? '· ' + r.itemCode : '· no code'].join(' '))}</option>`).join('')}</select></label>`).join('')}`;
  }

  function readDraft() {
    const f = el('qmsLiftForm');
    if (!f) return;
    const v = name => (f.elements[name]?.value ?? '').trim();
    Object.assign(draft, {liftId: v('liftId'), project: v('project'), address: v('address'), deliveryDate: v('deliveryDate'), panelBy: v('panelBy'), isTest: !!f.elements.isTest?.checked, brakeVoltage: v('brakeVoltage'), tune1: v('tune1'), tune2: v('tune2'),
      motorType: v('motorType'), liftType: v('liftType'), system: v('system'), controllerModel: v('controllerModel')});
    draft.serials = Object.fromEntries(SERIALS.map(([k]) => [k, v('sl-' + k)]).filter(x => x[1]));
    if (f.elements['m-custom']) {   /* v2.8.3: custom selection (a database motor used for another capacity or speed) */
      draft.customTick = f.elements['m-custom'].checked;
      draft.capCustom = f.elements['m-c'].value === '__custom';
      draft.customCap = f.elements['m-cc'] ? f.elements['m-cc'].value.trim() : '';
      if (draft.selection?.custom) {
        const inp = {...draft.selection.inputs}, cc = draft.capCustom ? Number(draft.customCap) : Number(f.elements['m-c'].value);
        if (cc > 0) inp.capacity = cc;
        if (f.elements['m-s'].value) inp.speed = Number(f.elements['m-s'].value);
        if (f.elements['m-u'].value) inp.usageType = f.elements['m-u'].value;
        if (f.elements['m-p'].value) inp.roping = f.elements['m-p'].value;
        draft.selection = {...draft.selection, inputs: inp};
      }
    }
    f.querySelectorAll('select[name^="control:"]').forEach(s => { draft.pick[s.name] = s.value; });
    for (const k of ['lop', 'cop0', 'cop1', 'faceplate', 'transom', 'cable']) if (f.elements[k]) draft.pick[k] = f.elements[k].value;
    if (f.elements['rear-lop']) draft.rear = {lop: f.elements['rear-lop'].checked, cop: f.elements['rear-cop'].checked, transom: f.elements['rear-transom'].checked};
    draft.pick.avrModel = f.elements.avrModel ? f.elements.avrModel.value : draft.pick.avrModel;
    draft.pickOther = [...f.querySelectorAll('input[name=other]:checked')].map(x => x.value);
    if (f.elements.specialNote) draft.specialNote = f.elements.specialNote.value.trim();
    if (QF.length) draft.extra = customValues(f);
    if (f.querySelector('[data-paid-chip]')) draft.pickPaid ??= savedPaidGroups(draft.parts);
    f.querySelectorAll('select[name^="paidkw:"]').forEach(s => { (draft.pickPaidKw ??= {})[s.name.slice(7)] = s.value; });
  }

  function buildItems() {
    const items = [];
    const rows = rowsOf(draft.system, draft.controllerModel).filter(usable);
    const seen = new Set();
    for (const r of rows) {
      if (seen.has(r.hardware)) continue;
      seen.add(r.hardware);
      const group = rows.filter(x => x.hardware === r.hardware);
      const id = group.length === 1 ? group[0].id : draft.pick['control:' + r.hardware];
      if (!id) { jumpTo(document.querySelector('#qmsLiftForm [name="control:' + CSS.escape(r.hardware) + '"]')); throw new Error('Select the item for “' + r.hardware + '”.'); }
      items.push({catalogueId: id, section: 'control'});
    }
    const add = (key, section) => { if (draft.pick[key]) items.push({catalogueId: draft.pick[key], section}); };
    add('lop', 'lop'); add('cop0', 'cop'); add('cop1', 'cop'); add('faceplate', 'faceplate'); add('transom', 'transom'); add('cable', 'cable');
    draft.pick.avrModel ??= savedPart('avr')?.model || '';
    if (draft.pick.avrModel && draft.pick.avrModel !== NA) {
      const all = rowsOf('AVR', draft.pick.avrModel), use = all.filter(usable);
      if (use.length) use.forEach(r => items.push({catalogueId: r.id, section: 'avr'}));   /* every item of the model */
      else if (all[0]) items.push({catalogueId: all[0].id, section: 'avr'});   /* model not filled in the catalogue yet: the model is recorded */
    }
    for (const id of draft.pickOther || []) items.push({catalogueId: id, section: 'other'});
    const wanted = new Set(draft.pickPaid ?? savedPaidGroups(draft.parts));
    for (const g of paidGroups(draft.system).filter(x => wanted.has(x.name))) {
      if (g.choose) {
        const id = draft.pickPaidKw?.[g.name] || draft.parts.find(p => p.section === 'paid' && (p.grp || p.hardware) === g.name)?.catalogueId;
        if (!id || !g.rows.some(r => r.id === id)) { jumpTo(document.querySelector('#qmsLiftForm [name="paidkw:' + CSS.escape(g.name) + '"]')); } if (!id || !g.rows.some(r => r.id === id)) throw new Error('Choose the option (kW) for “' + g.name + '”, or switch that paid feature off.');
        items.push({catalogueId: id, section: 'paid'});
      } else g.rows.forEach(r => items.push({catalogueId: r.id, section: 'paid'}));
    }
    return items;
  }

  /* the same confirmation pop-up as Technical Support and R&I Activity: it stays until OK is pressed */
  function savedPopup(title, rec) {
    if (typeof WlfFields === 'undefined' || !WlfFields.savedPopup) return;
    const at = new Date().toLocaleString('en-GB', {timeZone: 'Asia/Dhaka', day: '2-digit', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit', hour12: false});
    WlfFields.savedPopup(title, [['QMS serial no.', rec.qmsSerial || (rec.isTest ? 'TEST ENTRY (no serial)' : '—')], ['Lift ID', rec.liftId], ['Project', rec.project], ['Control system', [rec.system, rec.controllerModel].filter(Boolean).join(' · ')], ['Saved at (Dhaka)', at]]);
  }

  /* v2.7.7: take the person to the first missing mandatory field */
  function jumpTo(node) { if (typeof WlfFields !== 'undefined' && WlfFields.jump) WlfFields.jump(node); }

  function bindQmsForm(record, back) {
    const f = el('qmsLiftForm');
    const repaint = keep => { if (!keep) readDraft(); (!record && el('qmsInputForm') || el('qmsPanel')).innerHTML = qmsForm(record); bindQmsForm(record, back); };
    f.elements.system.onchange = () => { readDraft(); draft.controllerModel = ''; draft.pick = {avrModel: draft.pick.avrModel}; draft.pickOther = []; draft.pickPaid = []; draft.pickPaidKw = {}; draft.parts = []; repaint(); };
    f.elements.controllerModel.onchange = () => { readDraft(); for (const k of Object.keys(draft.pick)) if (k.startsWith('control:')) delete draft.pick[k]; draft.parts = draft.parts.filter(x => x.section !== 'control'); repaint(); };
    f.elements.avrModel.onchange = () => { readDraft(); paintAvr(f); };
    bindSuggest(f, repaint);
    if (el('hwLayoutFile')) bindLayout(f, repaint);
    bindSerialTools(f);
    bindCustomFields(f, repaint);
    f.querySelectorAll('[data-other-all]').forEach(b => b.onclick = () => f.querySelectorAll('input[name=other]').forEach(c => { c.checked = true; }));
    f.querySelectorAll('[data-other-none]').forEach(b => b.onclick = () => f.querySelectorAll('input[name=other]').forEach(c => { c.checked = false; }));
    f.querySelectorAll('[data-paid-chip]').forEach(b => b.onclick = () => {
      readDraft();
      const set = new Set(draft.pickPaid); const g = b.dataset.paidChip;
      if (set.has(g)) set.delete(g); else if (g === 'N/A') { set.clear(); set.add(g); } else { set.delete('N/A'); set.add(g); }
      draft.pickPaid = [...set];
      repaint(true);
    });
    f.querySelectorAll('[data-control-pick]').forEach(s => s.onchange = () => { readDraft(); repaint(); });
    bindMotor(f, () => { readDraft(); autoAvr(); el('hwSuggest').innerHTML = suggestHtml(); bindSuggest(f, repaint); paintAvr(f); });
    if (el('qmsLiftCancel')) el('qmsLiftCancel').onclick = back;
    f.onsubmit = async event => {
      event.preventDefault();
      readDraft();
      const status = el('qmsLiftStatus');
      const button = f.querySelector('[type=submit]');
      try {
        for (const [k, t] of [['liftId', 'Lift ID'], ['project', 'Project name'], ['address', 'Address'], ['motorType', 'Motor type'], ['liftType', 'Lift type'], ['deliveryDate', 'Production date'], ['panelBy', 'Control panel created by'], ['brakeVoltage', 'Brake voltage']])
          if (!draft[k]) { jumpTo(f.elements[k]); throw new Error('Enter or select: ' + t + '.'); }
        if (!draft.selection?.categories?.[0]) {
          for (const [n, t] of [['m-c', 'Capacity'], ['m-s', 'Speed'], ['m-u', 'Usage type'], ['m-p', 'Roping'], ['m-b', 'Motor brand'], ['m-m', 'Motor model']])
            if (f.elements[n] && (!f.elements[n].value || (n === 'm-c' && f.elements[n].value === '__custom' && !(Number(f.elements['m-cc'].value) > 0)))) {
              jumpTo(n === 'm-c' && f.elements[n].value === '__custom' ? f.elements['m-cc'] : f.elements[n]);
              throw new Error((n === 'm-c' && f.elements[n].value === '__custom' ? 'Enter: Custom capacity (kg)' : 'Select: ' + t) + ' (2 · Motor selection).');
            }
          jumpTo(el('hwMotorSearch') || f.elements['m-c']);
          throw new Error('Press Search motors and pick the motor (2 · Motor selection).');
        }
        for (const [k, t] of [['system', 'Control system'], ['controllerModel', 'Controller model']])
          if (!draft[k]) { jumpTo(f.elements[k]); throw new Error('Enter or select: ' + t + '.'); }
        if (!draft.serialsHidden) for (const [k, t] of serialsOf(draft.system)) if (serialRequired(k) && !draft.serials[k]) { jumpTo(f.elements['sl-' + k]); throw new Error('Enter the ' + t + '.'); }
        if (!draft.pick.avrModel) { jumpTo(f.elements.avrModel); throw new Error('Select the AVR model, or N/A if this project has no AVR.'); }
        for (const [n, t, rows] of sec4Defs(pieces(draft.system)))
          if (f.elements[n] && (rows.length || f.elements[n].value) && !f.elements[n].value) { jumpTo(f.elements[n]); throw new Error('Select: ' + t + ' (4 · LOP · COP · Transom · Travelling cable).'); }
        if (pieces(draft.system).other.length && !(draft.pickOther || []).length) { jumpTo(f.querySelector('input[name=other]')); throw new Error('Select at least one item in 5 · Other components.'); }
        if (draft.system && !(draft.pickPaid ?? savedPaidGroups(draft.parts)).length) { jumpTo(f.querySelector('[data-paid-chip]')); throw new Error('Select at least one paid feature, or N/A.'); }
        for (const x of QF) if (x.required && !(f.elements['qx-' + x.id]?.value || '').trim()) { jumpTo(f.elements['qx-' + x.id]); throw new Error('Enter or select: ' + x.label + '.'); }
        const items = buildItems();
        button.disabled = true;
        status.textContent = 'Saving…';
        const saved = await rpc('saveQmsLift', [T(), {id: draft.id, revision: draft.revision, draftId: record ? undefined : draft.draftId, allowDuplicateSerial: !!draft.allowDup, liftId: draft.liftId, project: draft.project, address: draft.address,
          deliveryDate: draft.deliveryDate, motorType: draft.motorType, liftType: draft.liftType, system: draft.system, controllerModel: draft.controllerModel,
          serials: draft.serials, selection: draft.selection, specialNote: draft.specialNote, items,
          extra: {fields: customValues(f), panelBy: draft.panelBy, isTest: !!draft.isTest, brakeVoltage: draft.brakeVoltage, tune1: draft.tune1, tune2: draft.tune2, avrNa: draft.pick.avrModel === 'N/A', paidNa: (draft.pickPaid ?? savedPaidGroups(draft.parts)).includes('N/A'), rear: draft.rear || {}}}]);
        savedPopup(record ? 'Lift record updated' : 'Lift record saved', saved);
        if (record) { showLift(saved, 'Changes saved.'); return; }
        openInput('Lift ' + saved.liftId + ' saved' + (draft.draftId ? ' and its draft removed' : '') + '.' + (el('qmsTabData') ? ' Find it under QMS Data.' : ''));
        window.scrollTo(0, 0);
      } catch (err) {
        button.disabled = false;
        const dup = /SERIAL_DUPLICATE:(\[[\s\S]*\])/.exec(String(err && err.message || err));
        if (!dup) { status.textContent = cleanError(err); return; }
        /* v2.9.9: a serial number already saved in another lift */
        let hits = [];
        try { hits = JSON.parse(dup[1]); } catch (e) { hits = []; }
        status.innerHTML = `<div class="qms-dup" id="qmsDup"><b class="t">Serial number already used</b>
          ${hits.map(x => `<p>${h(x.label)} serial <b>${h(x.serial)}</b> is already saved in <b>Lift ${h(x.liftId)}</b>${x.project ? ' · ' + h(x.project) : ''}${x.savedAt ? ' (' + h(when(x.savedAt, true)) + ')' : ''}.</p>`).join('')}
          <p class="note">Check the scan. If the part really moved from that lift, you can still save.</p>
          <div class="overview-actions"><button type="button" class="btn ghost" id="qmsDupFix">Fix the serial</button><button type="button" class="btn" id="qmsDupSave">Save anyway</button></div></div>`;
        el('qmsDupFix').onclick = () => { status.textContent = ''; const k = (SERIALS.find(([, t]) => hits[0] && t.toLowerCase().startsWith(String(hits[0].label).toLowerCase())) || [])[0]; jumpTo(k && f.elements['sl-' + k] || f.querySelector('[name^=sl-]')); };
        el('qmsDupSave').onclick = () => { draft.allowDup = true; status.textContent = ''; f.requestSubmit(); };
        el('qmsDup').scrollIntoView({block: 'center'});
      } finally { if (draft) draft.allowDup = false; }
    };
    f.onreset = () => setTimeout(() => { openInput(); }, 0);
    if (el('qmsDraftSave')) el('qmsDraftSave').onclick = () => saveDraft(f);
  }

  /* ---------------------------------------------------------------- v2.9.8: QMS Input drafts (one per Lift ID, no serial number until the final save) */
  async function saveDraft(f) {
    readDraft();
    const status = el('qmsLiftStatus'), button = el('qmsDraftSave');
    if (!draft.liftId) { jumpTo(f.elements.liftId); status.textContent = 'Enter the Lift ID first. A draft is kept per Lift ID.'; return; }
    button.disabled = true;
    status.textContent = 'Saving draft…';
    try {
      const {draftId, draftRevision, draftInfo, serialsHidden, serialsSet, ...data} = draft;
      const r = await rpc('saveQmsDraft', [T(), {id: draftId, revision: draftRevision, liftId: draft.liftId, project: draft.project, data}]);
      draft.draftId = r.id; draft.draftRevision = r.revision; draft.draftInfo = r;
      el('qmsDraftBanner')?.remove();
      f.insertAdjacentHTML('afterbegin', `<p class="note hw-draft-open" id="qmsDraftBanner"><b>Draft · Lift ${h(r.liftId)}</b> · started by ${h(r.createdName || '—')} on ${h(when(r.createdAt, true))} · last saved by ${h(r.updatedName || '—')} on ${h(when(r.updatedAt, true))}</p>`);
      let saidSerials = '';
      if (draft.serialsHidden) {
        /* the numbers are kept in the draft on the server; show which fields hold one, then empty the boxes */
        draft.serialsSet = r.serialsSet || [];
        draft.serials = {};
        for (const [k] of SERIALS) {
          const input = f.elements['sl-' + k];
          if (!input) continue;
          input.value = '';
          input.placeholder = hiddenHint(draft, k);
        }
        const names = SERIALS.filter(([k]) => draft.serialsSet.includes(k)).map(([, t]) => t.replace(/ SL$/, ''));
        saidSerials = names.length ? ' Serial numbers saved: ' + names.join(', ') + ' (hidden from your account).' : ' No serial number is saved yet.';
      }
      status.textContent = 'Draft saved for Lift ' + r.liftId + '. Open it from Drafts to continue later.' + saidSerials;
      loadDrafts();
    } catch (err) {
      const m = /DRAFT_EXISTS:([0-9a-f-]{36}):\s*(.*)/i.exec(String(err && err.message || err));
      if (m) {
        status.innerHTML = h(m[2]) + ' <button class="btn ghost" type="button" id="qmsDraftOther">Open that draft</button>';
        el('qmsDraftOther').onclick = () => openDraft(m[1]);
      } else status.textContent = cleanError(err);
    } finally { button.disabled = false; }
  }

  async function openDraft(id) {
    const status = el('qmsLiftStatus') || el('qmsDraftsStatus');
    try {
      const r = await rpc('getQmsDraft', [T(), {id}]);
      draft = {...newDraft(), ...(r.data || {}), serials: r.serials || {}, serialsHidden: !!r.serialsHidden, serialsSet: r.serialsSet || [], draftId: r.id, draftRevision: r.revision, draftInfo: r};
      if (!draft.id) draft.id = crypto.randomUUID();
      el('qmsInputForm').innerHTML = qmsForm(null);
      bindQmsForm(null);
      el('qmsLiftStatus').textContent = 'Draft of Lift ' + r.liftId + ' opened. Add the remaining check points, then Save draft again or Save lift record.';
      el('qmsInputForm').scrollIntoView({block: 'start'});
    } catch (err) { if (status) status.textContent = cleanError(err); }
  }

  async function loadDrafts() {
    const box = el('qmsDrafts');
    if (!box) return;
    const run = qmsRun;
    try {
      const data = await rpc('getQmsDrafts', [T(), {}]);
      if (run !== qmsRun || !el('qmsDrafts')) return;
      const rows = data.rows || [];
      const old = rows.filter(r => r.old).length;
      box.innerHTML = `<details class="card hw-out hw-drafts" ${rows.length ? 'open' : ''}><summary><b>Drafts (${rows.length})</b>${old ? ` <span class="hw-draft-old">${old} older than 30 days</span>` : ''}</summary>
        ${rows.length ? `<div class="tbl-wrap" tabindex="0"><table class="tbl hw-table"><thead><tr><th>Lift ID</th><th></th><th>Project</th><th>Started by</th><th>Last saved</th><th>Age</th></tr></thead><tbody>
        ${rows.map(r => `<tr class="${r.old ? 'hw-draft-row-old' : ''}"><td><b>${h(r.liftId)}</b></td><td class="hw-draft-act"><button class="btn ghost" type="button" data-draft-open="${h(r.id)}">Open</button>${data.canDelete ? ` <button class="btn danger" type="button" data-draft-del="${h(r.id)}" data-lift="${h(r.liftId)}">Delete</button>` : ''}</td><td>${h(r.project || '—')}</td><td>${h(r.createdName || '—')}<br><small>${h(when(r.createdAt, true))}</small></td>
          <td>${h(r.updatedName || '—')}<br><small>${h(when(r.updatedAt, true))}</small></td><td>${r.old ? '<b class="hw-draft-old">' + r.ageDays + ' days</b>' : r.ageDays + ' day' + (r.ageDays === 1 ? '' : 's')}</td></tr>`).join('')}
        </tbody></table></div>` : '<p class="note">No draft. Use Save draft below to keep a lift that is not finished yet.</p>'}
        <p class="note overview-status" id="qmsDraftsStatus" role="status"></p></details>`;
      box.querySelectorAll('[data-draft-open]').forEach(b => b.onclick = () => openDraft(b.dataset.draftOpen));
      box.querySelectorAll('[data-draft-del]').forEach(b => b.onclick = async () => {
        if (!confirm('Delete the draft of Lift ' + b.dataset.lift + '? What was entered in it is lost.')) return;
        try {
          await rpc('deleteQmsDraft', [T(), {id: b.dataset.draftDel}]);
          if (draft && draft.draftId === b.dataset.draftDel) { draft.draftId = undefined; draft.draftRevision = undefined; draft.draftInfo = undefined; el('qmsDraftBanner')?.remove(); }
          await loadDrafts();
          if (el('qmsDraftsStatus')) el('qmsDraftsStatus').textContent = 'Draft of Lift ' + b.dataset.lift + ' deleted.';
        } catch (err) { el('qmsDraftsStatus').textContent = cleanError(err); }
      });
    } catch (err) { if (run === qmsRun && el('qmsDrafts')) box.innerHTML = `<div class="card"><p class="note">Drafts: ${h(cleanError(err))}</p></div>`; }
  }

  function bindSuggest(f, repaint) {
    f.querySelectorAll('[data-suggest-ctrl]').forEach(b => b.onclick = () => {
      readDraft();
      draft.system = b.dataset.suggestCtrl; draft.controllerModel = b.dataset.model;
      for (const k of Object.keys(draft.pick)) if (k.startsWith('control:')) delete draft.pick[k];
      draft.parts = draft.parts.filter(x => x.section !== 'control');
      repaint(true);      /* the form still shows the old values, so the new choice must not be read back from it */
    });
    f.querySelectorAll('[data-suggest-avr]').forEach(b => b.onclick = () => { readDraft(); draft.pick.avrModel = b.dataset.suggestAvr; repaint(true); });
  }

  /* ---- v2.6.9: layout PDF → QMS Input. The values are shown first; nothing changes until Apply is pressed. */
  const lnorm = x => String(x ?? '').toLowerCase().replace(/[^a-z0-9.:]/g, '');
  const sameModel = (list, pdf) => { const a = String(list ?? '').toLowerCase().replace(/[^a-z0-9]/g, ''), b = String(pdf ?? '').toLowerCase().replace(/[^a-z0-9]/g, ''); return !!b && (a === b || a.startsWith(b)); };
  function layoutPlan(v) {
    const idx = typeof INDEX !== 'undefined' ? INDEX : [];
    const need = idx.length ? '' : 'Needs Component Selection access';
    const inList = (list, ok) => idx.length ? (list.some(ok) ? '' : 'Not in the motor list') : need;
    const liftType = ['Passenger', 'Cargo'].find(x => lnorm(v.usage).includes(lnorm(x)));
    const avrModel = v.avrKva ? 'AVR ' + v.avrKva + ' KVA' : '';
    const plain = x => ({ok: !!v[x], note: v[x] ? '' : 'Not found in the PDF'});
    return [
      {key: 'liftId', label: 'Lift ID', pdf: v.liftId, ...plain('liftId')},
      {key: 'project', label: 'Project name', pdf: v.project, ...plain('project')},
      {key: 'address', label: 'Address', pdf: v.address, ...plain('address')},
      {key: 'liftType', label: 'Lift type', pdf: v.usage, ok: !!liftType, note: v.usage ? (liftType ? '' : 'Not Passenger or Cargo') : 'Not found in the PDF', value: liftType},
      {key: 'capacity', label: 'Capacity (kg)', pdf: v.capacity, ...(v.capacity ? (m => ({ok: !m, note: m}))(inList(idx, r => r.c === Number(v.capacity))) : {ok: false, note: 'Not found in the PDF'})},
      {key: 'speed', label: 'Speed (m/s)', pdf: v.speed, ...(v.speed ? (m => ({ok: !m, note: m}))(inList(idx, r => r.s === Number(v.speed))) : {ok: false, note: 'Not found in the PDF'})},
      {key: 'usage', label: 'Usage type (motor)', pdf: v.room, ...(v.room ? (m => ({ok: !m, note: m}))(inList(idx, r => lnorm(r.u) === lnorm(v.room))) : {ok: false, note: 'Not found in the PDF'})},
      {key: 'roping', label: 'Roping', pdf: v.roping, ...(v.roping ? (m => ({ok: !m, note: m}))(inList(idx, r => lnorm(r.p) === lnorm(v.roping))) : {ok: false, note: 'Not found in the PDF'})},
      {key: 'motorBrand', label: 'Motor brand', pdf: v.motorBrand, ...(v.motorBrand ? (m => ({ok: !m, note: m}))(inList(idx, r => lnorm(r.b) === lnorm(v.motorBrand))) : {ok: false, note: 'Not found in the PDF'})},
      {key: 'motorModel', label: 'Motor model', pdf: v.motorModel, ...(v.motorModel ? (m => ({ok: !m, note: m}))(inList(idx, r => sameModel(r.m, v.motorModel))) : {ok: false, note: 'Not found in the PDF'})},
      {key: 'avr', label: 'AVR model', pdf: v.avrKva ? v.avrKva + ' KVA' : '', ok: !!avrModel && modelsOf('AVR').includes(avrModel), note: !avrModel ? 'Not found in the PDF' : (modelsOf('AVR').includes(avrModel) ? '' : 'Not in the Hardware Database'), value: avrModel}];
  }
  function bindLayout(f, repaint) {
    const box = el('hwLayoutReview');
    el('hwLayoutFile').onchange = async event => {
      const file = event.target.files[0];
      event.target.value = '';
      if (!file) return;
      box.innerHTML = '<p class="note">Reading ' + h(file.name) + '…</p>';
      try {
        const {values} = await WlfLayout.readFile(file);
        const plan = layoutPlan(values);
        box.innerHTML = `<div class="card hw-out hw-review"><div class="overview-eyebrow">FROM THE LAYOUT PDF · CHECK, THEN APPLY</div>${
          tbl(['Field', 'In the PDF', 'What happens'], plan.map(x => [h(x.label), h(x.pdf || '—'), x.ok ? 'Will be filled' : '<span class="hw-nocode">' + h(x.note) + '</span>']))}
          <p class="note">Nothing is saved yet. After Apply you can still change any field, then press Save lift record.</p>
          <div class="overview-actions"><button class="btn" type="button" id="hwLayoutApply" ${plan.some(x => x.ok) ? '' : 'disabled'}>Apply</button><button class="btn ghost" type="button" id="hwLayoutCancel">Cancel</button></div></div>`;
        el('hwLayoutCancel').onclick = () => { box.innerHTML = ''; };
        el('hwLayoutApply').onclick = () => applyLayout(plan, values, repaint);
      } catch (err) { box.innerHTML = '<p class="note overview-status">' + h(cleanError(err)) + '</p>'; }
    };
  }
  async function applyLayout(plan, v, repaint) {
    const ok = k => plan.find(x => x.key === k)?.ok;
    readDraft();
    for (const k of ['liftId', 'project', 'address']) if (ok(k)) draft[k] = v[k];
    if (ok('liftType')) draft.liftType = plan.find(x => x.key === 'liftType').value;
    repaint(true);
    const g = el('qmsLiftForm'), notes = [];
    const pick = (name, want, same) => {
      const sel = g.elements[name]; if (!sel) return false;
      const hits = [...sel.options].filter(o => o.value !== '' && same(o.value));
      const opt = hits.find(o => lnorm(o.value) === lnorm(want)) || (hits.length === 1 ? hits[0] : null);   /* never guess between two close models */
      if (!opt) return false;
      sel.value = opt.value; return true;
    };
    const motorWanted = ['capacity', 'speed', 'usage', 'roping', 'motorBrand', 'motorModel'].some(ok);
    if (motorWanted && g.elements['m-c']) {
      if (ok('capacity') && !pick('m-c', v.capacity, x => Number(x) === Number(v.capacity))) notes.push('Capacity');
      if (ok('speed') && !pick('m-s', v.speed, x => Number(x) === Number(v.speed))) notes.push('Speed');
      if (ok('usage') && !pick('m-u', v.room, x => lnorm(x) === lnorm(v.room))) notes.push('Usage type');
      if (ok('roping') && !pick('m-p', v.roping, x => lnorm(x) === lnorm(v.roping))) notes.push('Roping');
      g.elements['m-p'].dispatchEvent(new Event('change'));
      if (ok('motorBrand') && !pick('m-b', v.motorBrand, x => lnorm(x) === lnorm(v.motorBrand))) notes.push('Motor brand');
      g.elements['m-b'].dispatchEvent(new Event('change'));
      if (ok('motorModel') && !pick('m-m', v.motorModel, x => sameModel(x, v.motorModel))) notes.push('Motor model (no single match with these filters)');
      el('hwMotorSearch').click();
      const chips = [...g.querySelectorAll('[data-motor-row]')];
      if (chips.length === 1) {
        chips[0].click();
        for (let i = 0; i < 80 && !draft.selection; i++) await new Promise(r => setTimeout(r, 100));
        if (!draft.selection) notes.push('Motor (could not be loaded)');
      } else if (chips.length > 1) notes.push(chips.length + ' motors match: choose one');
      else notes.push('No motor matches these values');
    }
    if (ok('avr')) { draft.pick.avrModel = plan.find(x => x.key === 'avr').value; paintAvr(g); }
    const done = plan.filter(x => x.ok).map(x => x.label), skipped = plan.filter(x => !x.ok).map(x => x.label + ' (' + x.note + ')');
    el('hwLayoutReview').innerHTML = `<p class="note overview-status" id="hwLayoutDone">Filled from the layout: ${h(done.join(', ') || 'nothing')}.${notes.length ? ' Check: ' + h(notes.join('; ')) + '.' : ''}${skipped.length ? ' Not filled: ' + h(skipped.join('; ')) + '.' : ''} Nothing is saved until you press Save lift record.</p>`;
  }

  /* ---- v2.6.9: camera scan for serial numbers (barcode / QR) and a warning when one number is typed twice */
  const canScan = () => typeof BarcodeDetector !== 'undefined';   /* v2.8.0: the gallery picture works even when the camera cannot start */
  function serialWarning(f) {
    const seen = new Map();
    for (const [k, t] of serialsOf(f.elements.system && f.elements.system.value)) {
      const input = f.elements['sl-' + k];
      if (!input) continue;
      for (const part of String(input.value).split(',').map(x => x.trim()).filter(Boolean)) {
        const key = part.toLowerCase();
        seen.set(key, [...(seen.get(key) || []), {part, t}]);
      }
    }
    const twice = [...seen.values()].filter(list => list.length > 1);
    el('hwSerialWarn').textContent = twice.length ? 'Check: the same number is entered more than once: ' + twice.map(list => list[0].part + ' (' + list.map(x => x.t).join(', ') + ')').join('; ') + '.' : '';
  }
  function bindSerialTools(f) {
    f.querySelectorAll('.hw-serials [name^="sl-"]').forEach(input => {
      input.addEventListener('input', () => serialWarning(f));
      if (input.parentNode.querySelector('.hw-scan')) return;
      const button = document.createElement('button');
      button.type = 'button'; button.className = 'btn ghost hw-scan'; button.textContent = 'Scan';
      button.setAttribute('aria-label', 'Scan ' + (input.closest('label')?.firstChild?.textContent || 'serial number').trim());
      button.onclick = () => scanInto(f, input);
      input.after(button);
    });
  }
  /* v2.7.5: some labels (for example gearless machine nameplates) carry a dense QR code with several fields. Pick the serial number out of it when it is labelled. */
  function serialFromScan(raw) {
    const text = String(raw || '').trim();
    const key = /^(?:s\/?n|sn|serial(?:\s*(?:no|number|nr))?|serialnumber|sno|ser\.?\s*no)$/i;
    try {
      const url = new URL(text);
      for (const [k, v] of url.searchParams) if (key.test(k.trim()) && v.trim()) return v.trim();
    } catch (e) { /* not a web address */ }
    try {
      const data = JSON.parse(text);
      if (data && typeof data === 'object') for (const k of Object.keys(data)) if (key.test(k.trim()) && String(data[k]).trim()) return String(data[k]).trim();
    } catch (e) { /* not JSON */ }
    for (const line of text.split(/[\r\n;|]+/)) {
      const m = line.match(/^\s*([A-Za-z][A-Za-z .\/]{0,20}?)\s*[:=]\s*(.+?)\s*$/);
      if (m && key.test(m[1].trim())) return m[2].trim();
    }
    return text;
  }
  function putScanned(input, raw, warn) {
    const value = serialFromScan(raw);
    if (input.tagName === 'TEXTAREA' && input.value.trim()) input.value = (input.value.trim().replace(/,\s*$/, '') + ', ' + value).slice(0, input.maxLength > 0 ? input.maxLength : 200);
    else input.value = value.slice(0, input.maxLength > 0 ? input.maxLength : 80);
    input.dispatchEvent(new Event('input', {bubbles: true}));
    input.focus();
    if (warn && String(raw).trim() !== value) warn.textContent = 'Scanned text: ' + String(raw).trim().slice(0, 300) + '. The serial number was taken from it: ' + value + '. Check it.';
    else if (warn && value.length > 40) warn.textContent = 'Scanned text is long: ' + value + '. If it is not just the serial number, edit the field.';
  }
  async function scanInto(f, input) {
    const warn = el('hwSerialWarn');
    if (!canScan()) { warn.textContent = 'This browser cannot read barcodes or QR codes (Chrome on Android can; iPhone Safari and Firefox cannot). Type or paste the number.'; return; }
    let stream = null, stopped = false;
    const stop = () => { stopped = true; if (stream) stream.getTracks().forEach(t => t.stop()); stream = null; };
    const node = openDialog('Scan serial number', `<video id="hwScanVideo" class="hw-scan-video" playsinline muted autoplay></video>
      <label class="hw-scan-zoom" id="hwScanZoomBox" hidden>Zoom <input type="range" id="hwScanZoom" min="1" max="1" step="0.1" value="1"></label>
      <p class="note overview-status" id="hwScanNote" role="status">Starting the camera…</p>
      <div class="overview-actions"><label class="btn ghost hw-scan-photo">Take a photo<input type="file" id="hwScanPhoto" accept="image/*" capture="environment" hidden></label><label class="btn ghost hw-scan-photo">Choose from gallery<input type="file" id="hwScanGallery" accept="image/*" hidden></label><button class="btn ghost" type="button" id="hwScanStop">Cancel</button></div>`);
    node.addEventListener('close', stop, {once: true});
    el('hwScanStop').onclick = () => { stop(); closeDialog(); };
    const detector = new BarcodeDetector();
    /* a full-size photo has far more detail than a camera preview frame: it reads a dense QR code that the live view cannot */
    const readPicture = async e => {
      const file = e.target.files && e.target.files[0];
      if (!file) return;
      const note = el('hwScanNote');
      note.textContent = 'Reading the photo…';
      try {
        const bitmap = await createImageBitmap(file);
        let found = await detector.detect(bitmap);
        if (!found.length) {   // try again on a larger copy of the centre, then on a smaller copy of the whole picture
          for (const [crop, scale] of [[0.7, 1.5], [1, 0.5]]) {
            const w = Math.round(bitmap.width * crop), hgt = Math.round(bitmap.height * crop), c = document.createElement('canvas');
            c.width = Math.min(4096, Math.round(w * scale)); c.height = Math.min(4096, Math.round(hgt * scale));
            c.getContext('2d').drawImage(bitmap, Math.round((bitmap.width - w) / 2), Math.round((bitmap.height - hgt) / 2), w, hgt, 0, 0, c.width, c.height);
            found = await detector.detect(c);
            if (found.length) break;
          }
        }
        const value = found.map(x => String(x.rawValue || '').trim()).find(Boolean);
        if (!value) { note.textContent = 'No QR code or barcode was found in the photo. Take it closer and in good light, with the code filling a third of the picture, or type the number.'; return; }
        stop(); closeDialog(); putScanned(input, value, warn);
      } catch (err) { note.textContent = 'Could not read the photo: ' + (err && err.message ? err.message : err); }
    };
    el('hwScanPhoto').onchange = readPicture;
    el('hwScanGallery').onchange = readPicture;
    try {
      /* ask for a sharp picture: the default preview is often 640 x 480, too small for a dense QR code */
      stream = await navigator.mediaDevices.getUserMedia({video: {facingMode: {ideal: 'environment'}, width: {ideal: 1920}, height: {ideal: 1080}}, audio: false});
      if (stopped) { stop(); return; }
      const video = el('hwScanVideo');
      video.srcObject = stream;
      await video.play().catch(() => {});
      const track = stream.getVideoTracks()[0];
      try {
        const caps = track.getCapabilities ? track.getCapabilities() : {};
        if (caps.focusMode && caps.focusMode.includes('continuous')) await track.applyConstraints({advanced: [{focusMode: 'continuous'}]});
        if (caps.zoom && caps.zoom.max > caps.zoom.min) {
          const range = el('hwScanZoom');
          range.min = caps.zoom.min; range.max = caps.zoom.max; range.step = caps.zoom.step || 0.1; range.value = caps.zoom.min;
          el('hwScanZoomBox').hidden = false;
          range.oninput = () => track.applyConstraints({advanced: [{zoom: Number(range.value)}]}).catch(() => {});
        }
      } catch (err) { /* focus and zoom are optional */ }
      el('hwScanNote').textContent = 'Point the camera at the barcode or QR code on the label. Hold still 15 to 25 cm away. If it does not read, use "Take a photo" or "Choose from gallery".';
      while (!stopped) {
        let found = [];
        try { found = await detector.detect(video); } catch (err) { /* frame not ready yet */ }
        const value = found.map(x => String(x.rawValue || '').trim()).find(Boolean);
        if (value) { stop(); closeDialog(); putScanned(input, value, warn); return; }
        await new Promise(r => setTimeout(r, 200));
      }
    } catch (err) {
      stop();
      const note = el('hwScanNote');
      if (note) note.textContent = /denied|permission|NotAllowed/i.test(String(err && (err.name + err.message))) ? 'Camera permission was refused. Allow the camera for this site, or type the number.' : 'Could not use the camera: ' + (err && err.message ? err.message : err) + '. You can still use "Choose from gallery".';
    }
  }

  function bindMotor(f, afterChange) {
    if (typeof INDEX === 'undefined' || !INDEX.length) return;
    const val = n => f.elements[n].value;
    const custom = () => f.elements['m-custom'].checked, capCustom = () => val('m-c') === '__custom';
    const rowsNow = () => INDEX.filter(r => custom() || ((!val('m-c') || capCustom() || r.c === Number(val('m-c'))) && (!val('m-s') || r.s === Number(val('m-s'))) &&
      (!val('m-u') || r.u === val('m-u')) && (!val('m-p') || r.p === val('m-p'))));
    const fillBrands = () => {
      const rows = rowsNow();
      const keepB = val('m-b');
      f.elements['m-b'].innerHTML = optionList([...new Set(rows.map(r => r.b))], keepB, 'Select…');
      const rowsB = rows.filter(r => !val('m-b') || r.b === val('m-b'));
      const keepM = val('m-m');
      f.elements['m-m'].innerHTML = optionList([...new Set(rowsB.map(r => r.m))], keepM, 'Select…');
    };
    fillBrands();
    for (const n of ['m-c', 'm-s', 'm-u', 'm-p', 'm-b', 'm-custom']) f.elements[n].onchange = () => { f.querySelector('.hw-cc').hidden = !capCustom(); fillBrands(); };
    el('hwMotorSearch').onclick = () => {
      let rows = rowsNow().filter(r => (!val('m-b') || r.b === val('m-b')) && (!val('m-m') || r.m === val('m-m')));
      const box = el('hwMotorMatches');
      if (!rows.length) { box.innerHTML = '<p class="note">No matching motor.</p>'; return; }
      box.innerHTML = rows.map(r => `<button type="button" class="chip hw-motor-chip" data-motor-row="${r.r}"><b>${h(r.b)}</b><span>${h(r.m)} · ${h(r.t)}${custom() ? " · " + h(r.c) + " kg · " + h(r.s) + " m/s · " + h(r.u) + " · " + h(r.p) : ""}</span></button>`).join('');
      box.querySelectorAll('[data-motor-row]').forEach(b => b.onclick = async () => {
        b.disabled = true;
        try {
          if (capCustom() && !(Number(val('m-cc')) > 0)) { el('hwMotorNote').textContent = 'Enter the custom capacity (kg) first.'; b.disabled = false; return; }
          const sel = await loadComponentDetails(Number(b.dataset.motorRow)), db = sel.inputs || {};
          const lift = {capacity: capCustom() ? Number(val('m-cc')) : (val('m-c') ? Number(val('m-c')) : db.capacity), speed: val('m-s') ? Number(val('m-s')) : db.speed,
            usageType: val('m-u') || db.usageType, roping: val('m-p') || db.roping};
          const differs = Number(lift.capacity) !== Number(db.capacity) || Number(lift.speed) !== Number(db.speed) || lift.usageType !== db.usageType || lift.roping !== db.roping;
          draft.selection = differs ? {...sel, inputs: {...db, ...lift}, custom: true, dbRating: {capacity: db.capacity, speed: db.speed, usageType: db.usageType, roping: db.roping}} : sel;
          el('hwMotorResult').innerHTML = motorTables(draft.selection);
          box.innerHTML = '';
          el('hwMotorClear').hidden = false;
          el('hwMotorNote').textContent = 'Motor selected.';
          if (afterChange) afterChange();
        } catch (err) { el('hwMotorNote').textContent = cleanError(err); b.disabled = false; }
      });
    };
    el('hwMotorClear').onclick = () => { draft.selection = null; draft.capCustom = false; el('hwMotorResult').innerHTML = '<p class="note">No motor selected yet. Choose all the boxes above, press Search motors and pick the motor (required).</p>'; el('hwMotorClear').hidden = true; if (afterChange) afterChange(); };
  }

  /* ---- QMS data: search by Lift ID, five tables, Excel */
  const tbl = (head, rows, empty) => rows.length ? `<div class="tbl-wrap" tabindex="0"><table class="tbl hw-table"><thead><tr>${head.map(x => `<th>${h(x)}</th>`).join('')}</tr></thead><tbody>${
    rows.map(r => `<tr>${r.map(c => `<td>${c}</td>`).join('')}</tr>`).join('')}</tbody></table></div>` : `<p class="note">${h(empty || 'Nothing recorded.')}</p>`;
  const codeCell = p => p.code ? h(p.code) : '<span class="hw-nocode">no code</span>';

  function liftTables(rec) {
    const parts = s => rec.parts.filter(p => s.includes(p.section));
    const motor = rec.selection?.categories?.[0];
    const rest = (rec.selection?.categories || []).slice(1);
    return `<section class="card hw-out"><div class="overview-eyebrow">1 · PROJECT INFORMATION</div>${tbl(['QMS serial no.', 'Project', 'Lift ID', 'Address', 'Production date', 'Control panel created by', 'Motor type', 'Lift type', 'Brake voltage', ...(rec.tune1 ? ['First time auto tune value'] : []), ...(rec.tune2 ? ['Second time auto tune value'] : [])],
        [[`<b>${h(rec.qmsSerial) || (rec.isTest ? 'TEST ENTRY' : '—')}</b>`, h(rec.project), h(rec.liftId), h(rec.address), h(when(rec.deliveryDate)), h(rec.panelBy) || '—', h(rec.motorType), h(rec.liftType), h(rec.brakeVoltage) || '—', ...(rec.tune1 ? [h(rec.tune1)] : []), ...(rec.tune2 ? [h(rec.tune2)] : [])]])}</section>
      <section class="card hw-out"><div class="overview-eyebrow">2 · SELECTED MOTOR${rec.selection?.custom ? ' — CUSTOM SELECTION' : ''}</div>${motor ? `<div class="hw-sub"><table class="tbl hw-table"><tbody>
        ${Object.entries({Capacity: rec.selection.inputs?.capacity, Speed: rec.selection.inputs?.speed, 'Usage type': rec.selection.inputs?.usageType, Roping: rec.selection.inputs?.roping})
          .map(([k, v]) => `<tr><td class="hw-k">${k}</td><td>${h(v)}</td></tr>`).join('')}${rec.selection.custom ? `<tr><td class="hw-k">Selection type</td><td>Custom selection (motor database rating: ${h([rec.selection.dbRating?.capacity && rec.selection.dbRating.capacity + ' kg', rec.selection.dbRating?.speed && rec.selection.dbRating.speed + ' m/s'].filter(Boolean).join(' · '))})</td></tr>` : ''}</tbody></table></div>${motorTables({categories: [motor]})}` : '<p class="note">No motor was recorded.</p>'}
        ${rest.length ? `<details><summary>Recommended controller / power supply (from Component Selection)</summary>${motorTables({categories: rest})}</details>` : ''}</section>
      <section class="card hw-out"><div class="overview-eyebrow">3 · CONTROL SYSTEM — ${h(rec.system)} · ${h(rec.controllerModel)}</div>${
        tbl(['Group', 'Hardware', 'Spec', 'Item code', 'Item name', 'Brand', 'Price (৳)'], parts(['control']).map(p => [h(p.grp), h(p.hardware), h(p.spec), codeCell(p), h(p.name), h(p.brand), h(money(p.value))]))}</section>
      <section class="card hw-out"><div class="overview-eyebrow">4 · SERIAL NUMBERS</div>${rec.serialsHidden
        ? '<p class="note">Serial numbers are not shown to your account. The Super Admin gives access in User Management (QMS / See and download the Serial numbers table).</p>' + (rec.serialsSet ? tbl(['Part', 'Serial number'], serialsOf(rec.system).map(([k, t]) => [h(t.replace(/ SL$/, '')), rec.serialsSet.includes(k) ? 'Saved ✓ (hidden)' : '—']), '') : '')
        : tbl(['Part', 'Serial number'], serialsOf(rec.system).map(([k, t]) => [h(t.replace(/ SL$/, '')), k === 'battery' ? '<span class="hw-battery-out">' + (h(rec.serials?.[k]) || '—') + '</span>' : h(rec.serials?.[k]) || '—']), 'No serial numbers were recorded.')}</section>
      <section class="card hw-out"><div class="overview-eyebrow">5 · COP · LOP · TRANSOM · TRAVELLING CABLE</div>${
        tbl(['Part', 'Model', 'Item code', 'Item name', 'Brand', 'Price (৳)'], parts(['lop', 'cop', 'faceplate', 'transom', 'cable']).map(p => [h(SECTION_NAMES[p.section] + (p.grp && p.section === 'cop' ? ' · ' + p.grp.replace('COP ', '') : '')) + (rearOf(rec, p) ? ' <span class="hw-rear-badge">Rear side also</span>' : ''), h(p.hardware), codeCell(p), h(p.name), h(p.brand), h(money(p.value))]))}${rearLine(rec)}</section>
      <section class="card hw-out" id="hwOutAvr"><div class="overview-eyebrow">6 · AVR${parts(['avr'])[0] ? ' — ' + h(parts(['avr'])[0].model) : rec.extra?.avrNa ? ' — N/A' : ''}</div>${
        tbl(['Category', 'Hardware', 'Spec', 'Item code', 'Brand', 'Supplier', 'Price (৳)'], parts(['avr']).map(p => [h(p.grp), h([p.hardware, p.name].filter(Boolean).join(' · ') || p.model), h(p.spec), codeCell(p), h(p.brand), h(p.supplier), h(money(p.value))]), 'No AVR was selected.')}</section>
      <section class="card hw-out"><div class="overview-eyebrow">7 · OTHER COMPONENTS</div>${
        tbl(['Category', 'Item code', 'Item name', 'Spec', 'Supplier', 'Brand', 'Price (৳)'], [
          ...parts(['other']).map(p => [h(p.hardware), codeCell(p), h(p.name), h(p.spec), h(p.supplier), h(p.brand), h(money(p.value))]),
          ...(sdbOf(rec.selection) ? [['SDB main breaker rating', '—', '—', h(sdbOf(rec.selection)), '', '', '']] : [])])}</section>
      <section class="card hw-out"><div class="overview-eyebrow">8 · PAID FEATURE INFORMATION${rec.extra?.paidNa && !parts(['paid']).length ? ' — N/A' : ''}</div>${
        tbl(['Category', 'Item code', 'Item name', 'Spec', 'Brand', 'Supplier', 'Price (৳)'], parts(['paid']).map(p => [h(p.grp || p.hardware), codeCell(p), h(p.name), h(p.spec), h(p.brand), h(p.supplier), h(money(p.value))]), 'No paid feature was selected.')}</section>
      <section class="card hw-out"><div class="overview-eyebrow">9 · SPECIAL NOTE</div>${
        rec.specialNote ? `<p class="hw-paid-note">${h(rec.specialNote)}</p>` : '<p class="note">No special note.</p>'}</section>${
        (rec.extra?.rows || []).length ? `<section class="card hw-out"><div class="overview-eyebrow">10 · ADDITIONAL INFORMATION</div>${tbl(['Field', 'Value'], rec.extra.rows.map(x => [h(x.label), h(x.value) || '—']))}</section>` : ''}`;
  }

  /* v3.3.0: rear-side acknowledgement on the lift record and its PDF (not in the QR code) */
  const rearOf = (rec, p) => { const r = rec.rear || rec.extra?.rear || {}; return p.section === 'lop' ? !!r.lop : p.section === 'transom' ? !!r.transom : p.section === 'cop' && /display/i.test(p.grp || '') ? !!r.cop : false; };
  function rearLine(rec) {
    const r = rec.rear || rec.extra?.rear || {}, list = [r.cop && 'COP', r.lop && 'LOP', r.transom && 'Transom display'].filter(Boolean);
    return list.length ? `<p class="hw-rear-ack">Rear side: this project also has ${h(list.join(', '))} on the rear side (same model as the front).</p>` : '';
  }
  /* ---- QR label (v2.6.8; v2.6.9: no link). The code holds plain text that any scanner can read without sign-in. Serial numbers are never put in it. */
  const dash = v => (v === undefined || v === null || String(v).trim() === '' ? '—' : String(v).trim());
  function qrFacts(rec) {
    const sectionParts = (section, test) => rec.parts.filter(p => p.section === section && (!test || test(p)));
    const names = list => list.map(p => p.hardware || p.name || p.model).filter(Boolean).join(', ');
    const motorItems = rec.selection?.categories?.[0]?.items || [];
    const motor = motorItems.find(it => /^motor model$/i.test(String(it.label).trim())) || motorItems.find(it => /model/i.test(String(it.label)));
    const avr = sectionParts('avr')[0];
    return [
      ['Serial no', rec.qmsSerial || (rec.isTest ? 'TEST ENTRY' : '')], ['Lift ID', rec.liftId], ['Project', rec.project],
      ['Production date', /^\d{4}-\d{2}-\d{2}/.test(String(rec.deliveryDate || '')) ? new Date(String(rec.deliveryDate).slice(0, 10) + 'T00:00:00Z').toLocaleDateString('en-GB', {day: '2-digit', month: 'short', year: 'numeric', timeZone: 'UTC'}) : rec.deliveryDate],
      ['Address', rec.address], ['Capacity', rec.selection?.inputs?.capacity ? rec.selection.inputs.capacity + ' kg' : ''], ['Speed', rec.selection?.inputs?.speed ? rec.selection.inputs.speed + ' m/s' : ''], ['Brake voltage', rec.brakeVoltage],
      ['Control panel created by', rec.panelBy], ['Controller', rec.controllerModel], ['Motor', motor?.value],
      ['COP display', names(sectionParts('cop', p => /display/i.test(p.grp || '')))],
      ['LOP display', names(sectionParts('lop'))], ['Transom display', names(sectionParts('transom'))],
      ['AVR', avr ? String(avr.model || '').replace(/^AVR\s*/i, '') : ''],
      ['Paid features', [...new Set(sectionParts('paid').map(p => p.grp || p.hardware).filter(Boolean))].join(', ')]].filter(([k, v]) => k !== 'Paid features' || v);
  }
  function qrText(rec) {
    return 'WLF QMS\n' + qrFacts(rec).map(([k, v]) => k + ': ' + dash(v)).join('\n');
  }
  function qrPanel(rec) {
    let svg = '';
    try { svg = WlfQr.svg(qrText(rec), {label: 'QR code of lift ' + rec.liftId}); } catch (err) { return `<section class="card hw-out" id="hwQr"><div class="overview-eyebrow">QR CODE</div><p class="note">${h(cleanError(err))}</p></section>`; }
    return `<section class="card hw-out" id="hwQr"><div class="overview-eyebrow">QR CODE · CONTROL PANEL LABEL</div>
      <div class="hw-qr"><div class="hw-qr-img" id="hwQrImg">${svg}<div class="hw-qr-brand"><img src="company-logo.png" alt="" width="28"><b>Walton Lift</b></div></div>
        <div><table class="tbl hw-table"><tbody>${qrFacts(rec).map(([k, v]) => `<tr><td class="hw-k">${h(k)}</td><td>${h(dash(v))}</td></tr>`).join('')}</tbody></table>
          <p class="note">Scan with any phone camera, Google Lens or a QR scanner app to read these details (plain text, no sign-in needed). Component serial numbers (Motor SL, Drive SL and others) are not in the QR code.</p>
          <div class="hw-toolbar"><button class="btn" type="button" id="qrSave">Save QR (PNG)</button><label class="hw-qr-size">Label size<select id="qrSize"><option value="60">60 mm</option><option value="45">45 mm</option><option value="35">35 mm (scan close)</option></select></label><button class="btn ghost" type="button" id="qrPrint">Print label</button></div>
          <p class="note overview-status" id="qrStatus" role="status"></p></div></div></section>`;
  }
  const loadLogo = () => new Promise(resolve => { const img = new Image(); img.onload = () => resolve(img); img.onerror = () => resolve(null); img.src = 'company-logo.png'; });
  function bindQr(rec) {
    const status = el('qrStatus');
    const file = 'QR-' + String(rec.liftId).replace(/[^\w.-]+/g, '_') + '.png';
    el('qrSave').onclick = async () => {
      try {
        const blob = await WlfQr.png(qrText(rec), {caption: 'Walton Lift', logo: await loadLogo()});
        const url = URL.createObjectURL(blob), a = document.createElement('a');
        a.href = url; a.download = file; document.body.appendChild(a); a.click(); a.remove();
        setTimeout(() => URL.revokeObjectURL(url), 5000);
        status.textContent = 'QR saved as ' + file + '.';
      } catch (err) { status.textContent = cleanError(err); }
    };
    /* v3.3.0: printed QR size; 45 mm by default (scans from 15 to 20 cm), remembered on this device */
    const size = el('qrSize');
    let mm = 45;
    try { mm = Number(localStorage.getItem('wlf-qr-mm')) || 45; } catch (e) {}
    if (![60, 45, 35].includes(mm)) mm = 45;
    size.value = String(mm);
    size.onchange = () => { mm = Number(size.value); try { localStorage.setItem('wlf-qr-mm', String(mm)); } catch (e) {} };
    el('qrPrint').onclick = () => {
      const win = window.open('', '_blank');
      if (!win) { status.textContent = 'Allow pop-ups to print the label, or use Save QR (PNG) and print the picture.'; return; }
      win.document.write('<!doctype html><html><head><meta charset="utf-8"><title>QR ' + h(rec.liftId) + '</title><style>@page{size:auto;margin:0}body{font:14px system-ui,Arial;text-align:center;margin:0;padding:8mm}.l{display:inline-block;padding:' + (mm < 45 ? 3 : mm < 60 ? 4 : 6) + 'mm;border:1px solid #000;margin:4mm}.l svg{width:' + mm + 'mm;height:' + mm + 'mm;display:block}.b{display:flex;align-items:center;justify-content:center;gap:2mm;margin-top:2mm}.b img{height:' + (mm < 45 ? 5 : 7) + 'mm}.b b{font-size:' + (mm < 45 ? 10 : 12) + 'px}</style></head><body><div class="l">'
        + WlfQr.svg(qrText(rec)) + '<div class="b"><img src="' + h(new URL('company-logo.png', location.href).href) + '" alt=""><b>Walton Lift</b></div></div><script>onload=function(){setTimeout(function(){print()},400)}<\/script></body></html>');
      win.document.close();
    };
  }

  async function downloadLifts(records, name, status) {
    try {
      status.textContent = 'Preparing Excel…';
      if (records.length === 1) await WlfExports.qmsExcel(records[0], name);   /* one print-ready sheet with all six tables */
      else await WlfExports.qmsFlatExcel(records, name);   /* one flat sheet, filter by lift or table */
      status.textContent = 'Excel downloaded.';
    } catch (err) { status.textContent = cleanError(err); }
  }

  /* v2.8.7: A4 PDF of one lift record. Same look as the Component Selection PDF (logo + title on top). The footer names the QC person who first
     entered the lift and then everyone who updated it, each with name, ID, date and time (Dhaka). The person who prints is not named. */
  function qcStamp(iso) {
    const d = new Date(iso), tz = {timeZone: 'Asia/Dhaka'};
    if (isNaN(d)) return '';
    return d.toLocaleDateString('en-GB', {day: '2-digit', month: 'short', year: 'numeric', ...tz}) + ' · ' +
      d.toLocaleTimeString('en-GB', {hour: '2-digit', minute: '2-digit', second: '2-digit', hour12: false, ...tz});
  }
  function qcWho(name, emp) { return String(name || '-') + (emp ? ' (' + emp + ')' : ''); }
  function qcFootHTML(rec) {
    const events = rec.history || [];
    const first = events.find(x => x.action === 'created');
    const qc = qcWho(first?.by || rec.createdName, first?.emp || rec.createdEmp), at = qcStamp(first?.at || rec.createdAt);
    const edits = events.filter(x => x.action === 'edited');
    return `<div class="report-foot pdf-foot"><div class="pdf-approval">QC Checked by: ${h(qc)}${at ? ' · ' + h(at) : ''}</div>` +
      (edits.length ? `<div class="pdf-updates">${edits.map(x => `<div>Updated by: ${h(qcWho(x.by, x.emp))} · ${h(qcStamp(x.at))}</div>`).join('')}</div>` : '') + '</div>';
  }
  async function printLift(rec) {
    const area = el('apkPrintArea');
    if (!area) return;
    area.innerHTML = pdfHeadHTML('QMS Lift Record · ' + rec.liftId + ' · ' + rec.project) + `<div class="qms-print">${liftTables(rec)}</div>` + qcFootHTML(rec);
    document.body.classList.add('printing');
    if (window.WlfPrintLight) WlfPrintLight(true);
    try {
      if (window.WlfPrintReady) await WlfPrintReady(area);
      if (window.LiftNative && LiftNative.isNative && LiftNative.print) await LiftNative.print.print();
      else window.print();
    } finally { document.body.classList.remove('printing'); if (window.WlfPrintLight) WlfPrintLight(false); area.innerHTML = ''; }
  }

  function showLift(rec, message) {
    qmsRun++;
    const panel = el('qmsPanel');
    const edit = rec.canEdit, del = rec.canDelete;
    const hist = (rec.history || []).map(x => `<li>${h(when(x.at, true))} · ${h(x.by)} · ${h(x.action)}${x.changes?.length ? '<ul class="hw-chg">' + x.changes.map(c => `<li><b>${h(c.f)}</b>: <span class="hw-old">${h(c.o) || '—'}</span> → <span class="hw-new">${h(c.n) || '—'}</span></li>`).join('') + '</ul>' : x.changed?.length ? ' (' + h(x.changed.join(', ')) + ')' : ''}</li>`).join('');
    panel.innerHTML = `<div class="card hw-out"><div class="hw-head"><div><div class="overview-eyebrow">QMS DATA</div><h3>${h(rec.liftId)} · ${h(rec.project)}</h3>
        <p class="note">Recorded by ${h(rec.createdName)} · Updated ${h(when(rec.updatedAt, true))} by ${h(rec.updatedName)}</p></div>
      <div class="hw-toolbar"><button class="btn ghost" type="button" id="qmsBack">Back to search</button><button class="btn ghost" type="button" id="qmsExcel">Download Excel</button><button class="btn ghost" type="button" id="qmsPdf">Print / Save PDF</button>
        ${edit ? '<button class="btn" type="button" id="qmsEdit">Edit</button>' : ''}${del ? '<button class="btn danger" type="button" id="qmsDelete">Delete</button>' : ''}</div></div>
      <p class="note overview-status" id="qmsLiftStatus" role="status">${h(message || '')}</p></div>
      ${liftTables(rec)}
      ${qrPanel(rec)}
      <details class="card hw-out"><summary>Change history</summary><ul class="hw-history">${hist}</ul></details>`;
    el('qmsBack').onclick = openData;
    if (el('qrSave')) bindQr(rec);
    el('qmsExcel').onclick = () => downloadLifts([rec], 'QMS-' + rec.liftId, el('qmsLiftStatus'));
    el('qmsPdf').onclick = () => printLift(rec);
    if (edit) el('qmsEdit').onclick = async () => {
      await loadCatalogue();
      await loadQmsFields();
      if (typeof maybeRefreshIndex === 'function') maybeRefreshIndex();
      draft = draftFromRecord(rec);
      panel.innerHTML = qmsForm(rec);
      bindQmsForm(rec, () => showLift(rec));
    };
    if (del) el('qmsDelete').onclick = () => {
      openDialog('Delete lift record', `<p>Delete the record of lift <b>${h(rec.liftId)}</b>? It moves to the Recycle bin, where the Super Admin can restore it or delete it permanently. The Lift ID becomes free for a new record.</p>
        <p class="note overview-status" id="hwDialogStatus" role="status"></p>
        <div class="overview-actions"><button class="btn danger" type="button" id="hwConfirm">Delete</button><button class="btn ghost" type="button" id="hwCancel">Cancel</button></div>`);
      el('hwCancel').onclick = closeDialog;
      el('hwConfirm').onclick = async () => {
        try { await rpc('deleteQmsLift', [T(), {id: rec.id}]); closeDialog(); openData('Lift record moved to the Recycle bin.'); }
        catch (err) { el('hwDialogStatus').textContent = cleanError(err); }
      };
    };
  }

  async function searchLifts(filters, message) {
    const run = ++qmsRun;
    const status = el('qmsDataStatus');
    status.textContent = 'Searching…';
    try {
      const data = await rpc('getQmsLifts', [T(), filters]);
      if (run !== qmsRun) return;
      el('qmsResults').innerHTML = tbl(['Lift ID', 'QMS serial no.', 'Project', 'Production date', 'Controller', 'Updated', ''],
        data.rows.map(r => [`<b>${h(r.liftId)}</b>`, h(r.qmsSerial || (r.isTest ? 'TEST' : '')), h(r.project), h(when(r.deliveryDate)), h(r.controllerModel), h(when(r.updatedAt)), `<button class="btn ghost" type="button" data-qms-open="${h(r.id)}">Open</button>`]),
        'No lift record matches.');
      status.textContent = message || data.rows.length + ' record(s)' + (data.rows.length >= 60 ? ' (first 60 shown, narrow the search)' : '');
      el('qmsResults').querySelectorAll('[data-qms-open]').forEach(b => b.onclick = async () => {
        try { showLift(await rpc('getQmsLift', [T(), {id: b.dataset.qmsOpen}])); } catch (err) { status.textContent = cleanError(err); }
      });
      if (data.rows.length === 1 && filters.liftId && data.rows[0].liftId.toLowerCase() === filters.liftId.trim().toLowerCase())
        showLift(await rpc('getQmsLift', [T(), {id: data.rows[0].id}]));
    } catch (err) { if (run === qmsRun) status.textContent = cleanError(err); }
  }

  function openData(message) {
    qmsRun++;
    setTab('data');
    el('qmsPanel').innerHTML = `<form id="qmsSearch" class="card hw-out"><div class="hw-head"><div><div class="overview-eyebrow">QMS DATA</div><h3>Search by Lift ID</h3></div>
        <div class="hw-toolbar"><button class="btn ghost" type="button" id="qmsAllExcel">Download Excel (these results)</button></div></div>
      <div class="hw-grid"><label>Lift ID<input name="liftId" maxlength="80" autocomplete="off"></label><label>Project<input name="project" maxlength="180" autocomplete="off"></label>
        <label>Component item code or name<input name="itemCode" maxlength="120" autocomplete="off"></label>
        <label>Recorded from<input type="date" name="from"></label><label>Recorded to<input type="date" name="to"></label><label>&nbsp;<button class="btn" type="submit">Search</button></label></div>
      <p class="note">Download Excel (these results) gives the same workbook as the Excel backup: QMS Lifts, QMS Components, QMS Serial numbers (if your account may see them) and QMS Output Tables. “Recorded” is the day the lift record was created.</p>
      <p class="note overview-status" id="qmsDataStatus" role="status">${h(typeof message === 'string' ? message : '')}</p></form><div id="qmsResults"></div>`;
    const form = el('qmsSearch');
    const filters = () => Object.fromEntries([...new FormData(form)].map(([k, v]) => [k, String(v).trim()]));
    form.onsubmit = event => { event.preventDefault(); searchLifts(filters()); };
    el('qmsAllExcel').onclick = async () => {
      try {
        const status = el('qmsDataStatus');
        const all = [];
        for (let offset = 0, more = true; more && all.length < 2000;) {       /* pages of 50 lifts so the answer stays small */
          status.textContent = 'Collecting lifts… ' + all.length;
          const data = await rpc('getQmsLifts', [T(), {...filters(), full: true, offset}]);
          all.push(...data.rows); offset = data.next ?? all.length; more = !!data.more && data.rows.length > 0;
        }
        if (!all.length) { status.textContent = 'No lift record matches.'; return; }
        status.textContent = 'Preparing Excel…';
        await WlfExports.qmsBackupExcel(all, 'QMS-data-' + new Date().toISOString().slice(0, 10));
        status.textContent = 'Excel downloaded (' + all.length + ' lift record' + (all.length === 1 ? '' : 's') + (all.length >= 2000 ? ', first 2000 — narrow the dates' : '') + ').';
      } catch (err) { el('qmsDataStatus').textContent = cleanError(err); }
    };
    searchLifts(filters(), typeof message === 'string' ? message : '');
  }

  function setTab(name) {
    const a = el('qmsTabInput'), b = el('qmsTabData');
    if (!a) return;
    a.classList.toggle('active', name === 'input');
    b.classList.toggle('active', name === 'data');
  }

  async function openQms() {
    const root = el('tab-qms');
    const run = ++qmsRun;
    const has = k => isSuper() || ((SESSION || {}).permissions || []).includes(k);
    const canIn = has('qms:components'), canView = has('qms:view');   /* v2.8.0: entering a lift and seeing saved lifts are separate permissions */
    root.innerHTML = `<div class="hw-stack"><div class="hw-tabs" role="tablist">${canIn ? '<button type="button" class="btn" id="qmsTabInput">QMS Input</button>' : ''}${canView ? `<button type="button" class="btn ${canIn ? 'ghost' : ''}" id="qmsTabData">QMS Data</button>` : ''}</div>
      <div id="qmsPanel"><div class="card"><p class="note">Loading the catalogue…</p></div></div></div>`;
    if (canIn) el('qmsTabInput').onclick = () => openInput();
    if (canView) el('qmsTabData').onclick = () => openData();
    try {
      await loadCatalogue(true);
      await loadQmsFields();
      if (run !== qmsRun) return;
      if (typeof maybeRefreshIndex === 'function') maybeRefreshIndex();
      if (canIn) openInput(); else openData();
    } catch (err) {
      if (run === qmsRun) el('qmsPanel').innerHTML = `<div class="card"><p class="note">${h(cleanError(err))}</p></div>`;
    }
  }

  function openInput(message) {
    qmsRun++;
    setTab('input');
    draft = newDraft();
    el('qmsPanel').innerHTML = `<div class="card hw-out"><div class="overview-eyebrow">QMS · PRE-DELIVERY QC INPUT</div><h3>New lift record</h3>
      <p class="note">Every list comes from the Hardware Database. The item code, name, spec and brand are copied into the record when you save, so later catalogue changes never rewrite an old lift.</p></div>
      <div id="qmsDrafts"><div class="card"><p class="note">Loading drafts…</p></div></div><div id="qmsInputForm">${qmsForm(null)}</div>`;
    bindQmsForm(null);
    if (message) el('qmsLiftStatus').textContent = message;
    loadDrafts();
  }

  /* ---------------------------------------------------------------- Raise Damage Demand picker */
  function suggestedGroups(ticket) {
    const text = [ticket?.values?.problem_category, ...(ticket?.sub || []), ticket?.values?.problem_sub].filter(Boolean).join(' ').toLowerCase();
    const groups = new Set();
    for (const m of CAT.map) if (text.includes(m.keyword)) m.groups.forEach(g => groups.add(g));
    return groups;
  }

  /* v2.9.3: words of the problem that can match a part (item name, hardware group, spec); fillers are ignored */
  const FILLER = new Set(['issue', 'problem', 'fault', 'error', 'not', 'working', 'the', 'and', 'for', 'inch', 'with', 'new', 'old']);
  const words = text => String(text || '').toLowerCase().replace(/(\d)\s*(?:"|''|in\b)/g, '$1 ').split(/[^a-z0-9]+/)
    .map(w => /^0+\d/.test(w) ? w.replace(/^0+/, '') : w).filter(w => w && !FILLER.has(w) && (w.length >= 3 || /^\d+$/.test(w)));
  /* a model name compares without spaces or case: "MOT 5.5 kW" = "MOT 5.5kW" */
  const squash = v => String(v || '').toLowerCase().replace(/[\s_-]+/g, '');

  /* Returns {html, bind(form), read()}; read() throws a readable error when the choice is incomplete. */
  async function demandPicker(ticket) {
    await loadCatalogue(true);
    const controllers = (ticket?.controller || []).map(String);
    const sys = systems();
    const start = sys.find(s => controllers.some(c => c.toLowerCase() === s.toLowerCase()) && controlModels(s).length) || controlSystems()[0] || '';
    const wantModel = String(ticket?.values?.controller_model || '').trim();      /* v2.6.0: the support request records the controller model */
    let wantSystem = '', wantName = '';
    if (wantModel) for (const s of sys) { const m = modelsOf(s).find(x => x === wantModel) || modelsOf(s).find(x => squash(x) === squash(wantModel)); if (m) { wantSystem = s; wantName = m; break; } }
    const state = {model: '', supplier: '', picked: '', showAll: false, manual: false, all: false, find: '', serial: '', fit: -1};
    let fitted = [];
    const groups = suggestedGroups(ticket);
    const problemWords = new Set(words([ticket?.values?.problem_category, ...(ticket?.sub || []), ticket?.values?.problem_sub].filter(Boolean).join(' ')));
    /* a part is suggested when its hardware group is mapped to the problem, or when its name shares two words with the problem */
    const suggested = r => groups.has(r.grp) || groups.has(r.hardware)
      || (problemWords.size > 0 && words([r.itemName, r.hardware, r.grp, r.spec].join(' ')).filter(w => problemWords.has(w)).length >= 2);
    const modelOptions = () => sys.map(s => `<optgroup label="${h(s)}">${modelsOf(s).map(m => `<option value="${h(s + '\u0001' + m)}">${h(m)}</option>`).join('')}</optgroup>`).join('');
    const html = `<div class="hw-demand">
      <div id="hwDemFitted" class="hw-fitted"></div>
      <p class="note">Control system: <b>${h(controllers.join(', ') || '—')}</b>${wantModel ? ' · Model: <b>' + h(wantModel) + '</b>' : ''} · Problem: <b>${h([ticket?.values?.problem_category, ...(ticket?.sub || [])].filter(Boolean).join(' / ') || '—')}</b></p>
      ${wantModel && !wantSystem ? `<p class="note" role="status">The controller model <b>${h(wantModel)}</b> is not in the Hardware Database. Choose a model below, or search all models.</p>` : ''}
      <div class="review-fields"><label>Component model *<select id="hwDemModel" name="hwModel"><option value="">Select…</option>${modelOptions()}</select></label>
      <label>Supplier name <small>(choose from the list or type to search)</small><input id="hwDemSupplier" name="hwSupplier" list="hwDemSupplierOpts" maxlength="120" autocomplete="off" placeholder="All suppliers of this model"></label>
      <datalist id="hwDemSupplierOpts"></datalist></div>
      <div class="review-fields"><label>Search item<input id="hwDemFind" name="hwFind" maxlength="120" autocomplete="off" placeholder="Item name, code, spec, brand or supplier"></label>
      <label class="hw-check"><input type="checkbox" id="hwDemAllModels" name="hwAllModels"> Search all models</label></div>
      <div id="hwDemSuggest"></div><div id="hwDemList"></div>
      <label class="hw-check"><input type="checkbox" id="hwDemManual" name="hwDemManual"> Not in the Hardware Database (type it)</label>
      <div id="hwDemManualBox" hidden><label>Supplier name * <small>(choose from the list or type a new one)</small><input name="supplierName" list="hwDemSupplierList" maxlength="120" autocomplete="off"></label>
        <datalist id="hwDemSupplierList">${[...new Set(CAT.rows.map(r => r.supplier).filter(Boolean))].sort().map(x => `<option value="${h(x)}"></option>`).join('')}</datalist>
        <label>Item name *<input name="itemName" maxlength="180"></label>
        <div class="review-fields"><label>Item code<input name="itemCode" maxlength="120"></label><label>Item Model/Spec<input name="itemSpec" maxlength="240"></label>
        <label>Price (৳) <small>(optional)</small><input name="itemPrice" inputmode="decimal" maxlength="14" autocomplete="off" placeholder="e.g. 1250.50"></label></div></div></div>`;
    const lower = v => String(v || '').toLowerCase();
    /* the parts to list: the chosen model (or every model when "Search all models" is on or no model is chosen),
       narrowed by the supplier text and the search text */
    const pool = () => {
      if (state.model && !state.all) { const [s, m] = state.model.split('\u0001'); return rowsOf(s, m).filter(usable); }
      return state.all || state.find.trim() || state.supplier.trim() ? CAT.rows.filter(usable) : [];
    };
    const rowsNow = () => {
      const sup = lower(state.supplier).trim(), q = lower(state.find).trim();
      return pool().filter(r => (!sup || lower(r.supplier).includes(sup))
        && (!q || lower([r.itemName, r.hardware, r.itemCode, r.spec, r.brand, r.supplier, r.grp, r.model].join(' ')).includes(q)));
    };
    const supplierList = () => [...new Set((state.model ? rowsOf(...state.model.split('\u0001')).filter(usable) : CAT.rows.filter(usable)).map(r => r.supplier).filter(Boolean))].sort();
    const LIMIT = 100;
    function paint() {
      const rows = rowsNow();
      const sug = state.model || state.all ? rows.filter(suggested) : [];
      const searching = !!(state.find.trim() || state.supplier.trim());
      const shown = (state.showAll || searching || !sug.length ? rows : sug).slice(0, LIMIT);
      const more = (state.showAll || searching || !sug.length ? rows : sug).length - shown.length;
      el('hwDemSuggest').innerHTML = (state.model || state.all) && sug.length && !searching ? `<div class="hw-suggest"><div class="overview-eyebrow">SUGGESTED FOR THIS PROBLEM</div>
        <div class="hw-chips">${sug.slice(0, 12).map(r => `<button type="button" class="chip hw-pick ${state.picked === r.id ? 'on' : ''}" data-dem-pick="${h(r.id)}">${h(label(r))}${r.spec ? ' ' + h(r.spec) : ''}</button>`).join('')}
        <button type="button" class="chip" id="hwDemAll">${state.showAll ? 'Show suggestions only' : 'Show all ' + rows.length + ' parts'}</button></div></div>` : '';
      const hint = !state.model && !state.all && !searching ? '<p class="note">Choose the component model, or type in Search item or Supplier name to look in every model.</p>' : '';
      el('hwDemList').innerHTML = hint || (state.model || state.all || searching ? tbl(['', 'Item code', 'Item name', 'Spec', 'Brand', 'Supplier', 'Model', 'Price (৳)'], shown.map(r => [
        `<input type="radio" name="hwDemPick" value="${h(r.id)}" ${state.picked === r.id ? 'checked' : ''} aria-label="Select ${h(label(r))}">`,
        r.itemCode ? h(r.itemCode) : '<span class="hw-nocode">no code</span>', h(r.itemName || r.hardware), h(r.spec), h(r.brand),
        r.supplier ? h(r.supplier) : '<span class="hw-nocode">not set</span>', h(r.model), h(money(r.value))]), 'No parts match. Try another word, or tick "Search all models".')
        + (more > 0 ? `<p class="note">Showing the first ${LIMIT} of ${LIMIT + more} parts. Type more of the name, code or supplier to narrow the list.</p>` : '') : '');
      const byHand = id => { if (state.fit >= 0 && fitted[state.fit]?.catalogId !== id) { state.fit = -1; state.serial = ''; paintFitted(); } state.picked = id; paint(); };
      document.querySelectorAll('[data-dem-pick]').forEach(b => b.onclick = () => byHand(b.dataset.demPick));
      document.querySelectorAll('input[name=hwDemPick]').forEach(r => r.onchange = () => byHand(r.value));
      if (el('hwDemAll')) el('hwDemAll').onclick = () => { state.showAll = !state.showAll; paint(); };
    }
    /* v2.9.9: the items fitted in this lift (from its QMS record): tap one to choose it, its serial goes with the demand */
    function paintFitted() {
      const box = el('hwDemFitted');
      if (!box) return;
      if (!fitted.length) { box.innerHTML = ''; return; }
      box.innerHTML = `<div class="overview-eyebrow">FITTED IN LIFT ${h(ticket?.values?.lift || '')} (QMS RECORD)</div>
        <p class="note">Tap the damaged item: its model and serial number are filled in. If it is not in this list, choose below as before.</p>
        <div class="tbl-wrap"><table class="tbl hw-table"><thead><tr><th>Item</th><th>Model / spec</th><th>Serial</th><th>Supplier</th></tr></thead><tbody>
        ${fitted.map((x, i) => `<tr data-fit="${i}" class="${state.fit === i ? 'on' : ''}" tabindex="0"><td><b>${h(x.itemName || x.section)}</b><br><small>${h(x.section || '')}</small></td>
          <td>${h([x.model, x.itemCode, x.itemSpec].filter(Boolean).join(' · ') || '—')}</td><td>${h(x.serial || '—')}</td><td>${h(x.supplier || x.brand || '—')}</td></tr>`).join('')}</tbody></table></div>
        ${state.fit >= 0 ? `<p class="note" role="status">Selected: <b>${h(fitted[state.fit].itemName)}</b>${fitted[state.fit].serial ? ' · serial ' + h(fitted[state.fit].serial) : ''}</p>` : ''}`;
      box.querySelectorAll('[data-fit]').forEach(tr => {
        const pick = () => {
          const x = fitted[Number(tr.dataset.fit)];
          state.fit = Number(tr.dataset.fit); state.serial = x.serial || '';
          const manualBox = el('hwDemManual');
          if (x.catalogId && CAT.rows.some(r => r.id === x.catalogId)) {
            if (manualBox.checked) { manualBox.checked = false; manualBox.onchange({target: manualBox}); }
            state.picked = x.catalogId;
          } else {
            if (!manualBox.checked) { manualBox.checked = true; manualBox.onchange({target: manualBox}); }
            const f = manualBox.form;
            f.elements.supplierName.value = x.supplier || x.brand || '';
            f.elements.itemName.value = x.itemName || '';
            f.elements.itemCode.value = x.itemCode || '';
            f.elements.itemSpec.value = [x.model, x.itemSpec].filter(Boolean).join(' · ');
          }
          paintFitted(); paint();
        };
        tr.onclick = pick;
        tr.onkeydown = ev => { if (ev.key === 'Enter' || ev.key === ' ') { ev.preventDefault(); pick(); } };
      });
    }
    function bind() {
      if (ticket?.id) rpc('getLiftFittedItems', [T(), {id: ticket.id}]).then(r => { fitted = r && r.found ? (r.items || []) : []; paintFitted(); }).catch(() => {});
      const model = el('hwDemModel'), supplier = el('hwDemSupplier'), find = el('hwDemFind'), allModels = el('hwDemAllModels');
      const fillSuppliers = () => {
        const list = supplierList();
        el('hwDemSupplierOpts').innerHTML = list.map(x => `<option value="${h(x)}"></option>`).join('');
        return list;
      };
      model.onchange = () => {
        state.model = model.value; state.picked = ''; state.supplier = ''; supplier.value = '';
        const list = fillSuppliers();
        if (list.length === 1 && !state.all) { supplier.value = list[0]; state.supplier = list[0]; }
        paint();
      };
      supplier.oninput = () => { state.supplier = supplier.value; paint(); };
      find.oninput = () => { state.find = find.value; paint(); };
      allModels.onchange = () => { state.all = allModels.checked; fillSuppliers(); paint(); };
      el('hwDemManual').onchange = event => {
        state.manual = event.target.checked;
        el('hwDemManualBox').hidden = !state.manual;
        for (const n of ['hwDemModel', 'hwDemSupplier', 'hwDemFind', 'hwDemAllModels']) el(n).disabled = state.manual;
        el('hwDemModel').closest('.review-fields').style.display = state.manual ? 'none' : '';   /* v2.7.7: one Supplier name box at a time */
        find.closest('.review-fields').style.display = state.manual ? 'none' : '';
        el('hwDemList').hidden = el('hwDemSuggest').hidden = state.manual;
      };
      const first = start ? (controlModels(start)[0] || modelsOf(start)[0]) : '';
      if (wantSystem) { model.value = wantSystem + '\u0001' + wantName; model.onchange(); }
      else if (!wantModel && first) { model.value = start + '\u0001' + first; model.onchange(); }
      else { fillSuppliers(); paint(); }
    }
    function read(form) {
      if (state.manual) {
        const f = Object.fromEntries(new FormData(form));
        if (!String(f.supplierName || '').trim()) { jumpTo(form.elements.supplierName); throw new Error('Select or type the supplier name.'); }
        if (!String(f.itemName || '').trim()) { jumpTo(form.elements.itemName); throw new Error('Enter the item name.'); }
        const price = String(f.itemPrice || '').trim().replace(/,/g, '');
        if (price && !/^[0-9]{1,10}(\.[0-9]{1,2})?$/.test(price)) { jumpTo(form.elements.itemPrice); throw new Error('Enter the price as a number in BDT, for example 1250.50.'); }
        return {manual: 'true', supplierName: String(f.supplierName).trim(), itemName: f.itemName, itemCode: f.itemCode || '', itemSpec: f.itemSpec || '', ...(price ? {itemPrice: price} : {}), ...(state.serial ? {serial: state.serial} : {})};
      }
      if (!state.picked) throw new Error('Select the component to demand.');
      return {catalogId: state.picked, ...(state.serial ? {serial: state.serial} : {})};
    }
    /* v2.9.2: a demand can hold several items; the form lists the items already added */
    function describe(form) {
      if (state.manual) {
        const f = Object.fromEntries(new FormData(form));
        return [String(f.itemName || '').trim(), [f.itemCode, f.itemSpec].filter(Boolean).join(' · '), String(f.supplierName || '').trim(), String(f.itemPrice || '').trim() && '৳ ' + String(f.itemPrice).trim(), state.serial && 'SL ' + state.serial].filter(Boolean).join(' · ');
      }
      const r = CAT.rows.find(x => x.id === state.picked);
      return r ? [label(r), r.spec, r.supplier, state.serial && 'SL ' + state.serial].filter(Boolean).join(' · ') : '';
    }
    function clear(form) {
      state.picked = ''; state.serial = ''; state.fit = -1; paintFitted();
      if (state.manual) for (const n of ['itemName', 'itemCode', 'itemSpec', 'itemPrice']) if (form.elements[n]) form.elements[n].value = '';
      paint();
    }
    const chosen = form => state.manual ? !!String(form.elements.itemName?.value || '').trim() : !!state.picked;
    return {html, bind, read, describe, clear, chosen};
  }

  /* ---------------------------------------------------------------- page wiring */
  document.addEventListener('DOMContentLoaded', () => {
    const anchor = document.querySelector('#nav [data-tab="qms"]');
    if (anchor) anchor.insertAdjacentHTML('afterend',
      '<button data-tab="catalogue" hidden><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><ellipse cx="12" cy="6" rx="7" ry="3"/><path d="M5 6v6c0 1.7 3.1 3 7 3s7-1.3 7-3V6M5 12v6c0 1.7 3.1 3 7 3s7-1.3 7-3v-6"/></svg>Hardware Database</button>');
    document.querySelector('.content').insertAdjacentHTML('beforeend', '<section id="tab-catalogue" class="tab-content hidden"></section>');
    if (typeof PAGES !== 'undefined') {
      PAGES.catalogue = ['Hardware Database', 'One hardware database for QMS and Damage Demand'];
      PAGES.qms = ['QMS', 'Lift-wise component record for QC'];
    }
  });
  window.addEventListener('wlf-logout', () => {
    catalogueRun++; qmsRun++; session = null; CAT = {rows: [], map: [], canEdit: false, at: 0}; hlog = {from: '', to: '', q: '', rows: [], total: 0, error: ''}; draft = null; selected = {system: '', model: ''};
    for (const id of ['tab-catalogue', 'tab-qms', 'hwDialog']) el(id)?.replaceChildren();
    if (el('hwDialog')?.open) el('hwDialog').close();
  });

  return {openCatalogue, openQms, demandPicker};
})();
