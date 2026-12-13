/* Damage Demand workflow and reporting for the authenticated WLF workspace. */
const WlfDamage = (() => {
  'use strict';

  const el = id => document.getElementById(id);
  const h = value => esc(String(value ?? ''));
  const priceText = v => Number(v).toLocaleString('en-GB', {minimumFractionDigits: 2, maximumFractionDigits: 2});
  const teams = ['commissioning', 'aftersales', 'installation', 'maintenance', 'production'];
  const teamName = key => (AccessCore.supportTitles[key] || key).replace(/ Team Support Request$/, '');
  const teamChoices = teams.map(key => [key, teamName(key)]);
  const allowed = option => AccessCore.damageAccess(SESSION, option);
  const capable = () => SESSION?.damageDemand === true;
  const time = value => value ? new Date(value).toLocaleString('en-GB', {timeZone: 'Asia/Dhaka'}) : '';
  const visible = () => !el('tab-damage-demand')?.classList.contains('hidden');
  let state;
  let detailRun = 0;

  const reportColumns = [
    ['Demand ID', d => d.reference],
    ['Support request ID', d => d.requestReference],
    ['Support team', d => teamName(d.category)],
    ['Project name', d => d.project],
    ['Lift ID', d => d.lift],
    ['Controller', d => d.controllers.join(', ')],
    ['Problem category', d => d.problemCategories.join(', ')],
    ['Item name', d => d.itemName],
    ['Item code', d => d.itemCode],
    ['Item model/spec', d => d.itemSpec],
    ['Item price (BDT)', d => d.itemPrice == null ? '' : d.itemPrice],
    ['Item quantity', d => d.quantity],
    ['Duration (Min)', d => d.durationMinutes],
    ['Request submitted by', d => d.requesterName],
    ['Confirmation by', d => d.confirmedBy],
    ['Demand status', d => d.status],
    ['Warranty status', d => d.warranty || 'Not specified'],
    ['Flow status', d => d.flow || d.status],
    ['All items (item × quantity · status)', d => (d.items || []).map(i => `${i.itemName} × ${i.quantity} · ${stageText(i.stage)}`).join('; ')],
    ['Demand submitted (Dhaka)', d => time(d.createdAt)],
    ['Received by', d => d.receivedBy],
    ['Received at (Dhaka)', d => time(d.receivedAt)],
    ['Supplier Claimed', d => d.supplierClaim ? 'Yes' : 'No'],
    ['Supplier Confirmed', d => d.supplierConfirmed ? 'Yes' : 'No'],
    ['Supplier Claim Ref', d => d.supplier?.reference || '']
  ];

  async function call(action, payload) {
    const account = SESSION;
    const result = await rpc(action, [T(), payload]);
    if (account !== SESSION) throw Error('Session changed.');
    return result;
  }

  /* v2.9.2: item stages and the demand flow status */
  const stageNames = {'Demand': 'Pending', 'In Process': 'In Process', 'Sent to Site': 'Sent to Site', 'Repair Pending': 'At factory · Damage Repair (Pending)',
    'Repaired': 'Repaired', 'In Warranty Store': 'In Warranty Store', 'Wasted': 'Wasted', 'Waste Done': 'Waste Done'};
  const stageText = stage => stageNames[stage] || stage || '';
  const flowTone = {'Pending': 'pending', 'In Process': 'process', 'Partly sent': 'process', 'Sent to Site': 'sent', 'Returned to Factory': 'returned'};
  function flowBadge(flow) {
    return `<span class="support-status damage-flow flow-${flowTone[flow] || 'pending'}">${h(flow)}</span>`;
  }
  function stageBadge(stage) {
    const tone = {'Demand': 'pending', 'In Process': 'process', 'Sent to Site': 'sent', 'Repair Pending': 'returned', 'Repaired': 'sent', 'In Warranty Store': 'sent', 'Wasted': 'wasted', 'Waste Done': 'wasted'}[stage] || 'pending';
    return `<span class="support-status damage-flow flow-${tone}">${h(stageText(stage))}</span>`;
  }
  const itemSteps = i => [i.sentAt && `Sent to Site ${time(i.sentAt)} · ${i.sentBy}`, i.factoryAt && `Received at Factory ${time(i.factoryAt)} · ${i.factoryBy}`,
    i.repairedAt && `Repaired ${time(i.repairedAt)} · ${i.repairedBy}`, i.storeAt && `Warranty Store ${time(i.storeAt)} · ${i.storeBy}`,
    i.wastedAt && `Wasted ${time(i.wastedAt)} · ${i.wastedBy}`, i.wasteDoneAt && `Waste Done ${time(i.wasteDoneAt)} · ${i.wasteDoneBy}`].filter(Boolean);

  function statusBadge(status) {
    const style = status === 'Received' ? 'received' : 'pending';
    return `<span class="support-status status-${style}">${h(status)}</span>`;
  }

  function supportSummary(ticket, readOnly) {
    if (!capable()) return '';
    const demand = ticket.damageDemand;
    const details = readOnly ? [
      ticket.durationMinutes != null ? `Duration (Min) ${h(ticket.durationMinutes)}` : '',
      ticket.hardwareIssue != null && ticket.category !== 'sales' ? `Hardware Issue ${ticket.hardwareIssue ? 'Yes' : 'No'}${ticket.hardwareIssue && !demand && warrantyOf(ticket) === 'Non-warranty' ? ' · Non-warranty, no demand' : ''}` : ''
    ].filter(Boolean) : [];
    if (!demand && !details.length) return '';
    return `<div class="damage-ticket-summary">${details.map(detail => `<span>${detail}</span>`).join('')}
      ${demand ? `<span id="supportDamageStatus"><b>Damage Demand ${h(demand.reference)}</b> ${statusBadge(demand.status)}</span>` : ''}</div>`;
  }

  function supportInputs(ticket, draft) {
    if (!capable()) return '';
    const duration = draft ? draft.durationMinutes : ticket.durationMinutes;
    const issue = ticket.damageDemand ? true : draft ? draft.hardwareIssue : ticket.hardwareIssue;
    /* v2.9.0: Sales records Duration only; it has no Hardware Issue and no Damage Demand */
    if (ticket.category === 'sales') return `<div class="damage-review-inputs">
      <label for="supportDuration">Duration (Min)</label>
      <input id="supportDuration" type="number" inputmode="decimal" min="0" max="999999.99" step="0.01" required value="${h(duration)}">
    </div>`;
    return `<div class="damage-review-inputs">
      <label for="supportDuration">Duration (Min)</label>
      <input id="supportDuration" type="number" inputmode="decimal" min="0" max="999999.99" step="0.01" required value="${h(duration)}">
      <fieldset id="supportHardware" ${ticket.damageDemand ? 'disabled' : ''}>
        <legend>Hardware Issue?</legend>
        <label><input type="radio" name="support-hardware" value="false" ${issue === false ? 'checked' : ''}> No</label>
        <label><input type="radio" name="support-hardware" value="true" ${issue === true ? 'checked' : ''}> Yes</label>
      </fieldset>
      ${issue === true && !ticket.damageDemand && teams.includes(ticket.category) && warrantyOf(ticket) === 'Non-warranty' ? '<p class="note damage-nodemand" id="supportNoDemand">Non-warranty: Hardware Issue is Yes without a Damage Demand.</p>' : ''}
      ${!teams.includes(ticket.category) ? '<p class="note">Hardware issues are recorded with the support response for this team.</p>' : ''}
    </div>`;
  }

  function noDemandNote(show) {
    const box = el('supportHardware');
    if (!box) return;
    let n = el('supportNoDemand');
    if (!show) { if (n) n.remove(); return; }
    if (!n) { n = document.createElement('p'); n.id = 'supportNoDemand'; n.className = 'note damage-nodemand'; box.after(n); }
    n.textContent = 'Non-warranty: Hardware Issue is Yes without a Damage Demand.';
  }

  function readReview() {
    const duration = el('supportDuration');
    if (!duration) return null;
    const choice = el('supportHardware')?.querySelector('input:checked')?.value;
    return {durationMinutes: duration.value, hardwareIssue: choice == null ? null : choice === 'true'};
  }

  function dialog(title, body) {
    const node = el('wlfDamageDialog');
    node.innerHTML = `<h2 id="damageDialogTitle">${h(title)}</h2>${body}`;
    node.oncancel = event => { if (node.querySelector('[data-damage-busy]')) event.preventDefault(); };
    if (!node.open) node.showModal();
    else node.querySelector('[data-damage-close]')?.focus();
    return node;
  }

  /* v3.3.0: Warranty / Non-warranty read from the request form (same rule as the server's damage_warranty) */
  function warrantyOf(ticket) {
    const v = ticket && ticket.values;
    if (!v || typeof v !== 'object') return '';
    const keys = Object.keys(v).sort((a, b) => (a === 'warranty_status' ? 0 : a === 'project_status' ? 1 : 2) - (b === 'warranty_status' ? 0 : b === 'project_status' ? 1 : 2) || (a < b ? -1 : a > b ? 1 : 0));
    for (const k of keys) {
      const x = v[k], t = (Array.isArray(x) ? x.join(' ') : typeof x === 'string' ? x : '').trim().toLowerCase();
      if (!t) continue;
      if (k === 'warranty_status' || k === 'project_status') {
        if (/non[ _-]?warrant|out of warrant|expired/.test(t)) return 'Non-warranty';
        if (/warrant/.test(t)) return 'Warranty';
      } else {
        if (['non-warranty', 'non warranty', 'nonwarranty', 'out of warranty'].includes(t)) return 'Non-warranty';
        if (['warranty', 'in warranty', 'under warranty'].includes(t)) return 'Warranty';
      }
    }
    return '';
  }

  /* v3.3.0: Non-warranty + Hardware Issue Yes asks first; resolves 'yes', 'no' or 'cancel' */
  function askNonWarranty() {
    return new Promise(resolve => {
      let done = false;
      const node = dialog('Raise a Damage Demand?', `
        <p>This request is <b>Non-warranty</b>. Do you want to raise a Damage Demand for it?</p>
        <ul class="note damage-nw-list"><li><b>Yes</b> — the Damage Demand form opens and must be submitted.</li>
        <li><b>No</b> — Hardware Issue stays <b>Yes</b> and no demand is raised.</li></ul>
        <div class="engineering-actions"><button type="button" class="btn" data-nw="yes">Yes, raise demand</button>
        <button type="button" class="btn ghost" data-nw="no">No demand</button>
        <button type="button" class="btn ghost" data-damage-close data-nw="cancel">Cancel</button></div>`);
      const finish = answer => { if (done) return; done = true; node.removeEventListener('close', onClose); resolve(answer); };
      const onClose = () => finish('cancel');
      node.addEventListener('close', onClose);
      node.querySelectorAll('[data-nw]').forEach(b => { b.onclick = () => { const a = b.dataset.nw; finish(a); if (a !== 'yes') node.close(); }; });
    });
  }

  function bindSupport(ticket, isCurrent, onSaved) {
    const hardware = el('supportHardware');
    if (!hardware || hardware.disabled || !teams.includes(ticket.category)) return;
    let previous = readReview().hardwareIssue;
    hardware.onchange = async event => {
      if (event.target.value === 'false') {
        previous = false;
        noDemandNote(false);
        return;
      }
      if (warrantyOf(ticket) === 'Non-warranty') {
        const answer = await askNonWarranty();
        if (answer === 'no') { previous = true; noDemandNote(true); return; }
        if (answer !== 'yes') {
          for (const choice of hardware.querySelectorAll('input')) choice.checked = previous != null && choice.value === String(previous);
          return;
        }
      }
      let picker;
      try {
        picker = await WlfHardware.demandPicker(ticket);
      } catch (err) {
        for (const choice of hardware.querySelectorAll('input')) choice.checked = previous != null && choice.value === String(previous);
        const failed = dialog('Raise Damage Demand', `<p role="status">${h(cleanError(err))}</p>
          <div class="engineering-actions"><button type="button" class="btn ghost" data-damage-close>Close</button></div>`);
        failed.querySelector('[data-damage-close]').onclick = () => failed.close();
        return;
      }
      const node = dialog('Raise Damage Demand', `
        <p class="note">The request details and solution statement will be copied when you submit. The item comes from the Hardware Database.</p>
        <form id="damageCreateForm">
          <label>Confirmation by<input name="confirmedBy" value="${h(SESSION.name)}" readonly></label>
          ${picker.html}
          <label>Item Quantity *<input name="quantity" type="number" inputmode="numeric" min="1" max="999999" step="1"></label>
          <div class="engineering-actions"><button type="button" class="btn ghost" id="damageAddItem">+ Add this item and choose another</button></div>
          <div id="damageItemList" aria-live="polite"></div>
          <p role="status" aria-live="polite"></p>
          <div class="engineering-actions">
            <button type="submit" class="btn">Submit demand</button>
            <button type="button" class="btn ghost" data-damage-close>Cancel</button>
          </div>
        </form>`);
      const form = el('damageCreateForm');
      picker.bind();
      const submit = form.querySelector('[type=submit]');
      const cancel = form.querySelector('[data-damage-close]');
      const message = form.querySelector('[role=status]');
      let operation;
      let lastPayload;
      const items = [];
      const takeCurrent = () => {
        const q = form.elements.quantity;
        if (!/^[0-9]{1,6}$/.test(q.value.trim()) || Number(q.value) < 1) { q.focus(); throw new Error('Enter the item quantity (a whole number from 1).'); }
        const chosen = picker.read(form);
        return {payload: chosen, label: picker.describe(form), quantity: q.value.trim()};
      };
      const paintItems = () => {
        const box = el('damageItemList');
        box.innerHTML = items.length ? `<p class="note"><b>Items in this demand: ${items.length}</b>. Choose another item above and press Add, or press Submit demand. An item still chosen above is added when you submit.</p>
          <div class="tbl-wrap"><table class="tbl damage-new-items"><thead><tr><th scope="col">#</th><th scope="col">Item</th><th scope="col">Qty</th><th scope="col"></th></tr></thead>
          <tbody>${items.map((it, i) => `<tr><td>${i + 1}</td><td>${h(it.label)}</td><td>${h(it.quantity)}</td>
            <td><button type="button" class="btn ghost" data-remove-item="${i}" aria-label="Remove item ${i + 1}">Remove</button></td></tr>`).join('')}</tbody></table></div>` : '';
        box.querySelectorAll('[data-remove-item]').forEach(b => b.onclick = () => { items.splice(Number(b.dataset.removeItem), 1); paintItems(); });
      };
      el('damageAddItem').onclick = () => {
        try {
          if (items.length >= 30) throw new Error('A demand can have up to 30 items.');
          items.push(takeCurrent());
          picker.clear(form);
          form.elements.quantity.value = '';
          message.textContent = `Item ${items.length} added. Choose the next item, or press Submit demand.`;
          paintItems();
        } catch (err) { message.textContent = err.message; }
      };

      function cancelDemand() {
        const currentHardware = el('supportHardware');
        if (isCurrent() && currentHardware && !currentHardware.disabled) {
          for (const choice of currentHardware.querySelectorAll('input')) {
            choice.checked = previous != null && choice.value === String(previous);
          }
        }
        node.close();
      }
      cancel.onclick = cancelDemand;
      node.oncancel = event => {
        event.preventDefault();
        if (!cancel.disabled) cancelDemand();
      };
      form.onsubmit = async event => {
        event.preventDefault();
        const solution = el('supportComment')?.value.trim();
        const duration = el('supportDuration');
        if (!isCurrent() || !duration) {
          message.textContent = 'This request changed. Reopen it before submitting.';
          return;
        }
        if (!solution) {
          message.textContent = 'Enter a solution statement on the support request first.';
          return;
        }
        if (!duration.validity.valid) {
          message.textContent = 'Enter a valid Duration (Min) on the support request.';
          return;
        }
        const list = [...items];
        if (!list.length || picker.chosen(form) || form.elements.quantity.value.trim()) {
          try { list.push(takeCurrent()); } catch (err) { message.textContent = err.message; return; }
        }
        if (list.length > 30) { message.textContent = 'A demand can have up to 30 items.'; return; }
        const [first, ...rest] = list;
        const payload = {id: ticket.id, revision: ticket.revision, ...first.payload, quantity: first.quantity,
          extraItems: rest.map(x => ({...x.payload, quantity: x.quantity})),
          durationMinutes: duration.value, solutionStatement: solution};
        const signature = JSON.stringify(payload);
        if (signature !== lastPayload) {
          operation = crypto.randomUUID();
          lastPayload = signature;
        }
        submit.disabled = cancel.disabled = true;
        form.dataset.damageBusy = '';
        message.textContent = 'Submitting demand…';
        try {
          const result = await call('createDamageDemand', {...payload, operation});
          if (node.contains(form) && node.open) node.close();
          if (isCurrent()) onSaved(result);
        } catch (err) {
          if (node.contains(form)) message.textContent = cleanError(err);
        } finally {
          delete form.dataset.damageBusy;
          submit.disabled = cancel.disabled = false;
        }
      };
    };
  }

  const filterInput = (label, name, type, value) => `<label>${h(label)}<input name="${name}"
    type="${type}" value="${h(value)}" ${type === 'text' ? 'maxlength="200"' : ''}></label>`;

  function filterSelect(label, name, options, current = '', all = 'All') {
    const option = WlfFields.option;
    const available = options.some(([value]) => value === current);
    return `<label>${h(label)}<select name="${name}">${option('', all, current)}
      ${current && !available ? option(current, current.replace(/^v:/, ''), current) : ''}
      ${options.map(([value, text]) => option(value, text, current)).join('')}</select></label>`;
  }

  function table(rows, queue) {
    const headers = ['Demand / Support request', 'Team', 'Project / Lift ID',
      ...(queue ? [] : ['Controller', 'Problem category']), 'Item', 'Quantity', 'Status', 'Submitted (Dhaka)'];
    return `<div class="tbl-wrap" tabindex="0" aria-label="Damage demand records"><table class="tbl damage-table">
      <thead><tr>${headers.map(label => `<th scope="col">${h(label)}</th>`).join('')}</tr></thead>
      <tbody>${rows.map(d => `<tr>
        <td>${allowed('demand') ? `<button type="button" class="btn ghost damage-link" data-damage-view="${h(d.id)}">${h(d.reference)}</button>` : h(d.reference)}${d.test ? '<span class="test-tag">TEST</span>' : ''}
          <small>${h(d.requestReference)}</small></td>
        <td>${h(teamName(d.category))}</td><td>${h(d.project || 'Not recorded')}<small>${h(d.lift)}</small></td>
        ${queue ? '' : `<td>${h(d.controllers.join(', ') || 'Not recorded')}</td><td>${h(d.problemCategories.join(', ') || 'Not recorded')}</td>`}
        <td>${h(d.itemName)}<small>${h([d.itemCode, d.itemSpec, d.itemPrice == null ? '' : '৳ ' + priceText(d.itemPrice)].filter(Boolean).join(' · '))}</small>${(d.items || []).length > 1 ? `<small class="damage-more-items">+ ${d.items.length - 1} more item(s): ${h(d.items.slice(1).map(i => i.itemName).join(', '))}</small>` : ''}</td>
        <td>${h((d.items || []).length > 1 ? d.items.reduce((a, i) => a + Number(i.quantity || 0), 0) : d.quantity)}</td><td>${d.flow ? flowBadge(d.flow) : statusBadge(d.status)}${d.supplierConfirmed ? '<small class="supplier-tag">Supplier Confirmed</small>' : d.supplierClaim ? '<small class="supplier-tag">Supplier Claim</small>' : ''}</td><td>${h(time(d.createdAt))}</td>
      </tr>`).join('')}</tbody>
    </table></div>`;
  }

  function chart(data) {
    return `<section class="card damage-chart" aria-labelledby="damageChartTitle">
      <h3 id="damageChartTitle">Damage percentage by component</h3>
      <p class="note">Each component’s damaged units as a share of all damaged units in the filtered demands.</p>
      ${data.components.length ? `<div class="damage-chart-rows">${data.components.map(row => `
        <div class="damage-chart-row">
          <div><strong>${h(row.label)}</strong><span>${h(row.units)} units · ${h(row.percentage)}%</span></div>
          <meter min="0" max="100" value="${h(row.percentage)}" aria-label="${h(row.label)} damage share">${h(row.percentage)}%</meter>
        </div>`).join('')}</div>` : '<p class="note">No damaged components match these filters.</p>'}
    </section>`;
  }

  function render() {
    const root = el('tab-damage-demand');
    const {pane, filters, data, cursors, listStatus, advanced} = state;
    const queue = pane === 'demand';
    const facets = key => (data?.facets?.[key] || []).map(({value, label}) => [value, label]);
    const tabs = ['demand', 'dashboard'].filter(allowed).map(option =>
      `<button type="button" class="btn ghost ${pane === option ? 'active' : ''}" aria-pressed="${pane === option}"
        data-damage-pane="${option}">${option === 'demand' ? 'Demand' : 'Dashboard'}</button>`).join('');

    root.innerHTML = `<div class="wlf-module damage-workspace">
      <section class="card damage-controls">
        <div class="damage-toolbar">
          <div class="wlf-section-tabs" aria-label="Damage Demand options">${tabs}</div>
          <div class="engineering-actions">
            <button type="button" class="btn ghost" id="damageRefresh">Refresh</button>
            ${queue ? '' : '<button type="button" class="btn ghost" id="damageExport">Download filtered Excel</button>'}
          </div>
        </div>
        <form id="damageFilters">
          <div class="damage-filter-fields">
            ${filterSelect('Support team', 'category', teamChoices, filters.category, 'All teams')}
            ${filterSelect('Warranty status', 'warranty', [['warranty', 'Warranty'], ['non', 'Non-warranty'], ['missing', 'Not specified']], filters.warranty, 'All')}
            ${queue ? filterSelect('Status', 'status', [['Pending', 'Pending'], ['Received', 'Received']], filters.status, 'All statuses') :
              filterSelect('Component', 'component', facets('component'), filters.component)}
            ${queue ? filterInput('Project name', 'project', 'text', filters.project) :
              filterSelect('Controller', 'controller', facets('controller'), filters.controller)}
            <div class="engineering-actions">
            <button type="submit" class="btn">Apply filters</button>
            <button type="button" class="btn ghost" id="damageReset">Reset filters</button>
            </div>
          </div>
          <details class="damage-more-filters" ${advanced ? 'open' : ''}>
            <summary>More filters${filters.from || filters.to || filters.lift || filters.problemCategory ? ' · active' : ''}</summary>
            <div class="damage-filter-fields">
              ${filterInput('From date (Dhaka)', 'from', 'date', filters.from)}
              ${filterInput('To date (Dhaka)', 'to', 'date', filters.to)}
              ${queue ? filterInput('Lift ID', 'lift', 'text', filters.lift) :
                filterSelect('Problem category', 'problemCategory', facets('problemCategory'), filters.problemCategory)}
            </div>
          </details>
        </form>
        <p id="damageStatus" role="status" aria-live="polite"></p>
      </section>
      ${!queue && data ? `<section class="damage-metrics" aria-label="Filtered demand totals">
        ${[['All demands', data.total, '', 'all'], ['Pending', data.pending, 'Pending', 'pending'],
            ['Received', data.received, 'Received', 'received'], ['Damaged units', data.units, null, 'units'],
            ...(data.warrantyUnits ? [['Warranty period (units)', data.warrantyUnits.warranty, null, 'units'], ['Non-warranty (units)', data.warrantyUnits.nonWarranty, null, 'units'],
              ['Warranty not specified (units)', data.warrantyUnits.notSpecified, null, 'units']] : [])]
          .map(([label, value, status, tone]) => {
            const content = `<span>${label}</span><b>${h(value)}</b>`;
            return status === null ? `<div class="damage-metric" data-tone="${tone}">${content}</div>` :
              `<button type="button" class="damage-metric" data-tone="${tone}" data-damage-status="${status}"
                 aria-controls="damageResults" aria-pressed="${listStatus === status}">${content}</button>`;
          }).join('')}
        </section>` : ''}
      ${queue && data ? `<nav class="damage-team-tabs" aria-label="Demands by team">${[['', 'All teams', Object.values(data.teamPending || {}).reduce((a, b) => a + Number(b || 0), 0)],
          ...teams.map(t => [t, teamName(t), Number(data.teamPending?.[t] || 0)])].map(([value, label, n]) =>
          `<button type="button" class="damage-team-tab${(filters.category || '') === value ? ' active' : ''}" aria-pressed="${(filters.category || '') === value}" data-damage-team="${h(value)}">
            <span>${h(label)}</span>${n ? `<b aria-label="${n} pending">${n}</b>` : ''}${allowed('receive') && value && !AccessCore.damageAccess(SESSION, 'receive', value) ? '<small>view only</small>' : ''}</button>`).join('')}</nav>` : ''}
      ${data ? `<section class="card damage-results" id="damageResults">
        <div class="review-heading"><h3 tabindex="-1">${queue ? 'Demand list' : listStatus ? listStatus + ' demands' : 'Filtered demand records'}</h3>
          <span class="note">${h(data.pageTotal ?? data.total)} match · showing ${data.rows.length}</span></div>
        ${!data.rows.length ? '<p class="note">No demands match these filters.</p>' : queue ? teams.map(team => {
          const rows = data.rows.filter(d => d.category === team);
          return rows.length ? `<section class="damage-team"><h4>${h(teamName(team))}</h4>${table(rows, true)}</section>` : '';
        }).join('') : table(data.rows, false)}
        <div class="engineering-actions">
          <button type="button" class="btn ghost" id="damagePrevious" ${cursors.length ? '' : 'disabled'}>Previous page</button>
          <button type="button" class="btn ghost" id="damageNext" ${data.nextCursor ? '' : 'disabled'}>Next page</button>
        </div></section>` : ''}
      ${!queue && data ? chart(data) : ''}
      ${!queue && data ? '<section class="card damage-quality" id="damageQuality" aria-live="polite"><h3>Quality analysis</h3><p class="note">Loading…</p></section>' : ''}
    </div>`;
    if (!queue && data) loadQuality(filters);

    document.querySelectorAll('#nav [data-damage-nav]').forEach(button => {
      const current = button.dataset.damageNav === pane;
      button.classList.toggle('active', current);
    });
    root.querySelectorAll('[data-damage-pane]').forEach(button => button.onclick = () => setPane(button.dataset.damagePane));
    root.querySelectorAll('[data-damage-view]').forEach(button => button.onclick = () => openDetail(button.dataset.damageView));
    root.querySelectorAll('[data-damage-team]').forEach(button => button.onclick = () => {
      state.filters = {...state.filters, category: button.dataset.damageTeam};
      state.cursors = [];
      load(true);
    });
    root.querySelectorAll('[data-damage-status]').forEach(button => button.onclick = () => {
      if (button.dataset.damageStatus === state.listStatus) return;
      state.listStatus = button.dataset.damageStatus;
      state.cursors = [];
      load(true);
    });
    const form = el('damageFilters');
    const more = form.querySelector('details');
    more.ontoggle = () => { if (more.isConnected) state.advanced = more.open; };
    form.oninput = () => { form.dataset.unsavedFilters = ''; };
    form.onsubmit = event => {
      event.preventDefault();
      const next = Object.fromEntries(new FormData(event.currentTarget));
      if (next.from && next.to && next.from > next.to) {
        el('damageStatus').textContent = 'From date must be on or before To date.';
        return;
      }
      delete form.dataset.unsavedFilters;
      state.filters = next;
      state.cursors = [];
      load();
    };
    el('damageReset').onclick = () => setPane(pane);
    el('damageRefresh').onclick = () => load();
    if (el('damageExport')) el('damageExport').onclick = exportReport;
    if (el('damagePrevious')) el('damagePrevious').onclick = () => {
      if (!state.loading) {
        state.cursors.pop();
        load();
      }
    };
    if (el('damageNext')) el('damageNext').onclick = () => {
      if (!state.loading) {
        state.cursors.push(data.nextCursor);
        load();
      }
    };
  }

  /* v2.9.5: damaged pieces and cost by component and supplier, warranty / non-warranty (same filters, tests left out) */
  const money = v => v == null ? '—' : '৳ ' + Number(v).toLocaleString('en-GB', {maximumFractionDigits: 0});
  let quality = null, qualityRun = 0;
  async function loadQuality(filters) {
    const run = ++qualityRun;
    try {
      const q = await call('getDamageQuality', {from: filters.from || '', to: filters.to || '', category: filters.category || '', warranty: filters.warranty || ''});
      if (run !== qualityRun || !el('damageQuality')) return;
      quality = q;
      const t = q.totals || {};
      const rows = (q.rows || []).slice(0, 30);
      el('damageQuality').innerHTML = `<div class="review-heading"><h3>Quality analysis</h3><button type="button" class="btn ghost" id="damageQualityXlsx">Download Excel</button></div>
        <p class="note">Damaged pieces by component and supplier in the filtered period. Cost = price × quantity where a price is known${t.unpriced ? ' (' + h(t.unpriced) + ' piece(s) have no price)' : ''}. Test entries are left out.</p>
        <section class="damage-metrics" aria-label="Quality totals">${[['Damaged pieces', t.pieces], ['Warranty period', t.warranty], ['Non-warranty', t.nonWarranty], ['Damage cost', money(t.cost)]]
          .map(([k, v]) => `<div class="damage-metric"><span>${h(k)}</span><b>${h(v ?? 0)}</b></div>`).join('')}</section>
        <h4>By component and supplier${q.rows.length > 30 ? ' (top 30)' : ''}</h4>
        ${rows.length ? `<div class="tbl-wrap" tabindex="0"><table class="tbl"><thead><tr><th>Component</th><th>Supplier</th><th>Pieces</th><th>Warranty</th><th>Non-warranty</th><th>Not specified</th><th>Demands</th><th>Cost</th></tr></thead><tbody>
          ${rows.map(r => `<tr><td>${h(r.component)}</td><td>${h(r.supplier)}</td><td><b>${h(r.pieces)}</b></td><td>${h(r.warranty)}</td><td>${h(r.nonWarranty)}</td><td>${h(r.notSpecified)}</td><td>${h(r.demands)}</td><td class="nowrap">${h(money(r.cost))}</td></tr>`).join('')}</tbody></table></div>` : '<p class="note">No damaged item in this period.</p>'}
        <h4>By supplier</h4>
        ${(q.suppliers || []).length ? `<div class="tbl-wrap" tabindex="0"><table class="tbl"><thead><tr><th>Supplier</th><th>Pieces</th><th>Components</th><th>Warranty</th><th>Non-warranty</th><th>Demands</th><th>Cost</th></tr></thead><tbody>
          ${q.suppliers.map(r => `<tr><td>${h(r.supplier)}</td><td><b>${h(r.pieces)}</b></td><td>${h(r.components)}</td><td>${h(r.warranty)}</td><td>${h(r.nonWarranty)}</td><td>${h(r.demands)}</td><td class="nowrap">${h(money(r.cost))}</td></tr>`).join('')}</tbody></table></div>` : '<p class="note">No supplier in this period.</p>'}`;
      el('damageQualityXlsx').onclick = () => WlfExports.excel([
        {name: 'By component and supplier', headers: ['Component', 'Supplier', 'Pieces', 'Warranty', 'Non-warranty', 'Not specified', 'Demands', 'Cost (BDT)', 'Pieces with price'],
          rows: quality.rows.map(r => [r.component, r.supplier, r.pieces, r.warranty, r.nonWarranty, r.notSpecified, r.demands, r.cost == null ? '' : Number(r.cost), r.priced])},
        {name: 'By supplier', headers: ['Supplier', 'Pieces', 'Components', 'Warranty', 'Non-warranty', 'Demands', 'Cost (BDT)'],
          rows: quality.suppliers.map(r => [r.supplier, r.pieces, r.components, r.warranty, r.nonWarranty, r.demands, r.cost == null ? '' : Number(r.cost)])}], 'WLF-Damage-Quality');
    } catch (err) {
      if (run === qualityRun && el('damageQuality')) el('damageQuality').innerHTML = '<h3>Quality analysis</h3><p class="note">' + h(/Unsupported|Unknown action/i.test(err.message) ? 'Run UPDATE_V295.sql in Supabase to see the quality analysis.' : cleanError(err)) + '</p>';
    }
  }

  async function load(focusList = false) {
    const target = state;
    const run = ++target.run;
    const message = el('damageStatus');
    target.loading = true;
    message.textContent = 'Loading demands…';
    try {
      const queue = target.pane === 'demand';
      const data = await call(queue ? 'getDamageDemands' : 'getDamageDashboard',
        {...target.filters, status: queue ? target.filters.status : target.listStatus, cursor: target.cursors.at(-1)});
      if (state === target && run === target.run) {
        target.data = data;
        render();
        if (focusList && visible()) el('damageResults').querySelector('h3').focus();
      }
    } catch (err) {
      if (state === target && run === target.run) {
        message.textContent = cleanError(err);
        target.cursors = [...target.loadedCursors];
      }
    } finally {
      if (state === target && run === target.run) {
        target.loading = false;
        target.loadedCursors = [...target.cursors];
      }
    }
  }

  function setPane(pane) {
    if (!allowed(pane)) return;
    detailRun++;
    state = {pane, filters: {}, listStatus: '', advanced: false, cursors: [], loadedCursors: [], run: 0, data: null, loading: false};
    render();
    load();
  }

  function open(pane) {
    setPane(['demand', 'dashboard'].includes(pane) && allowed(pane) ? pane : allowed('demand') ? 'demand' : 'dashboard');
  }

  function detailValues(pairs) {
    return `<dl class="wlf-entry-values damage-details">${pairs.map(([name, value]) =>
      `<dt>${h(name)}</dt><dd>${h(WlfFields.display(value) || 'Not recorded')}</dd>`).join('')}</dl>`;
  }

  const yn = on => `<b class="supplier-yn ${on ? 'yes' : 'no'}">${on ? 'Yes' : 'No'}</b>`;
  const can = option => AccessCore.supplierAccess(SESSION, option);

  const todayIso = () => new Date(Date.now() + 6 * 3600e3).toISOString().slice(0, 10);   /* Dhaka date */
  function supplierBlock(d) {
    const sp = d.supplier || {};
    const received = sp.status === 'Received';
    const root = SESSION?.role === 'Super Admin';
    const claim = can('claim') && !d.supplierClaim;
    const confirm = can('confirm') && d.supplierClaim && !d.supplierConfirmed;
    const editRef = can('confirm') && d.supplierConfirmed && !received;
    return `<section class="supplier-box" aria-labelledby="supplierBoxTitle"><h3 id="supplierBoxTitle">Supplier claim</h3>
      <dl class="wlf-entry-values damage-details">
        <dt>Supplier Claimed</dt><dd>${yn(d.supplierClaim)}${d.supplierClaim ? `<small>${h(sp.name)} · ${h(sp.date || '')} · by ${h(sp.claimBy)} · ${h(time(sp.claimAt))}${sp.note ? ' · ' + h(sp.note) : ''}</small>` : ''}</dd>
        <dt>Supplier Confirmed</dt><dd>${yn(d.supplierConfirmed)}${d.supplierConfirmed ? `<small>by ${h(sp.confirmBy)} · ${h(time(sp.confirmAt))}</small>` : ''}</dd>
        ${d.supplierConfirmed ? `<dt>Claim reference</dt><dd>${sp.reference ? h(sp.reference) : '<span class="supplier-noref">Not provided</span>'}</dd>` : ''}
        ${d.supplierConfirmed ? `<dt>Supplier Claim goods</dt><dd>${statusBadge(sp.status)}${received ? `<small>by ${h(sp.receivedBy)} · ${h(time(sp.receivedAt))}</small>` : ''}${sp.undoAt && !received ? `<small>Received was undone by ${h(sp.undoBy)} · ${h(time(sp.undoAt))}</small>` : ''}</dd>` : ''}
      </dl>
      <form id="supClaimForm" class="supplier-form" hidden>
        <label>Supplier name<input name="supplier" maxlength="120" required autocomplete="off" value="${h(d.demandSupplier || '')}"></label>
        <label>Claim date<input name="date" type="date" value="${h(todayIso())}"></label>
        <label>Note (optional)<textarea name="note" maxlength="500" rows="2"></textarea></label>
        <div class="engineering-actions"><button type="submit" class="btn">Save: Supplier Claimed</button>
          <button type="button" class="btn ghost" id="supClaimCancel">Back</button></div>
      </form>
      <form id="supConfirmForm" class="supplier-form" hidden>
        <label>Claim reference number (optional)<input name="reference" maxlength="60" autocomplete="off" placeholder="e.g. ST-2026-0457"></label>
        <div class="engineering-actions"><button type="submit" class="btn">Save: Supplier Accepted Claim</button>
          <button type="button" class="btn ghost" id="supConfirmCancel">Back</button></div>
      </form>
      <form id="supRefForm" class="supplier-form" hidden>
        <label>Claim reference number<input name="reference" maxlength="60" autocomplete="off" value="${h(sp.reference || '')}"></label>
        <div class="engineering-actions"><button type="submit" class="btn">Save reference</button>
          <button type="button" class="btn ghost" id="supRefCancel">Back</button></div>
      </form>
      <div class="engineering-actions supplier-actions">
        ${claim && d.warranty === 'Warranty' && d.demandSupplier ? `<button type="button" class="btn" id="supClaimQuick" title="Saves Supplier Claimed with today's date and supplier ${h(d.demandSupplier)}">Supplier Claimed (warranty · ${h(d.demandSupplier)} · today)</button>` : ''}
        ${claim ? `<button type="button" class="btn${d.warranty === 'Warranty' && d.demandSupplier ? ' ghost' : ''}" id="supClaimOpen">Supplier Claimed${d.warranty === 'Warranty' && d.demandSupplier ? ' (edit details)' : ''}</button>` : ''}
        ${confirm ? '<button type="button" class="btn" id="supConfirm">Supplier Accepted Claim</button>' : ''}
        ${editRef ? `<button type="button" class="btn ghost" id="supRefOpen">${sp.reference ? 'Edit reference' : 'Add reference'}</button>` : ''}
        ${root && received ? '<button type="button" class="btn ghost-danger" data-sup-undo-received>Undo Received</button>' : ''}
        ${root && d.supplierConfirmed && !received ? '<button type="button" class="btn ghost-danger" data-sup-cancel="confirm">Undo Confirmed</button>' : ''}
        ${root && d.supplierClaim && !received ? '<button type="button" class="btn ghost-danger" data-sup-cancel="claim">Undo Claimed</button>' : ''}
      </div></section>`;
  }

  function bindSupplier(node, d) {
    const status = el('damageDetailStatus');
    const run = async (action, payload, done, buttons) => {
      buttons.forEach(b => b.disabled = true);
      status.textContent = 'Saving…';
      try {
        const saved = await call(action, payload);
        if (node.open) renderDetail(saved, done);
        if (visible() && state?.pane === 'demand') load();
        if (typeof WlfSupplier !== 'undefined') WlfSupplier.refresh();
      } catch (err) {
        if (node.contains(status)) status.textContent = cleanError(err);
        buttons.forEach(b => b.disabled = false);
      }
    };
    const all = () => Array.from(node.querySelectorAll('.supplier-box button'));
    const forms = ['supClaimForm', 'supConfirmForm', 'supRefForm'].map(el);
    const opens = ['supClaimOpen', 'supConfirm', 'supRefOpen'].map(el);
    const show = index => { forms.forEach((f, i) => { if (f) f.hidden = i !== index; }); opens.forEach(b => { if (b) b.hidden = index >= 0; }); const f = forms[index]; if (f) f.elements[0].focus(); };
    opens.forEach((b, i) => { if (b) b.onclick = () => show(i); });
    ['supClaimCancel', 'supConfirmCancel', 'supRefCancel'].forEach(id => { if (el(id)) el(id).onclick = () => show(-1); });
    if (forms[0]) forms[0].onsubmit = event => {
      event.preventDefault();
      const f = forms[0].elements;
      if (!f.supplier.value.trim()) { status.textContent = 'Enter the supplier name.'; f.supplier.focus(); return; }
      run('markSupplierClaim', {id: d.id, supplier: f.supplier.value.trim(), date: f.date.value, note: f.note.value.trim()}, 'Supplier Claimed saved.', all());
    };
    /* v2.9.5: a warranty damage is claimed in one click: the demand's supplier and today's date */
    if (el('supClaimQuick')) el('supClaimQuick').onclick = () =>
      run('markSupplierClaim', {id: d.id, supplier: d.demandSupplier, date: todayIso(), note: 'Warranty claim'}, 'Supplier Claimed saved.', all());
    if (forms[1]) forms[1].onsubmit = event => {
      event.preventDefault();
      run('confirmSupplierClaim', {id: d.id, reference: forms[1].elements.reference.value.trim()}, 'Supplier Accepted Claim saved. The item is now in the Supplier Claim menu as Pending.', all());
    };
    if (forms[2]) forms[2].onsubmit = event => {
      event.preventDefault();
      run('saveSupplierReference', {id: d.id, reference: forms[2].elements.reference.value.trim()}, 'Reference saved.', all());
    };
    const arm = (b, go) => b.onclick = () => {
      if (b.dataset.armed !== '1') { b.dataset.armed = '1'; b.textContent = 'Click again to confirm: ' + b.textContent; return; }
      go();
    };
    node.querySelectorAll('[data-sup-cancel]').forEach(b => arm(b, () => run('cancelSupplierClaim', {id: d.id, step: b.dataset.supCancel}, 'Undone.', all())));
    node.querySelectorAll('[data-sup-undo-received]').forEach(b => arm(b, () => run('undoSupplierReceive', {id: d.id}, 'Received was undone. The item is Pending again.', all())));
  }

  /* v2.9.2: the items of a demand, each with its own step buttons; the Super Admin can undo one step at a time */
  function itemsBlock(d) {
    const items = d.items || [];
    if (!items.length) return '';
    const root = SESSION?.role === 'Super Admin';
    const received = d.status === 'Received';
    const can = {send: AccessCore.damageFlow(SESSION, 'send'), factory: AccessCore.damageFlow(SESSION, 'factory')};
    const step = i => !received || !i.id ? '' : i.stage === 'In Process' && can.send ? 'send' : i.stage === 'Sent to Site' && can.factory ? 'factory' : '';
    const any = items.some(step);
    return `<section class="damage-items-box" aria-labelledby="damageItemsTitle"><h3 id="damageItemsTitle">Items (${items.length})</h3>
      ${!received ? '<p class="note">Receive the demand first. Then each item can be sent to site.</p>' : ''}
      <div class="tbl-wrap"><table class="tbl damage-items"><thead><tr>${any ? '<th scope="col"><span class="sr-only">Select</span></th>' : ''}<th scope="col">#</th><th scope="col">Item</th><th scope="col">Qty</th><th scope="col">Status</th></tr></thead>
      <tbody>${items.map(i => {
        const s = step(i);
        return `<tr>${any ? `<td>${s ? `<input type="checkbox" data-item-pick="${h(i.id)}" data-stage="${h(i.stage)}" aria-label="Select item ${h(i.position)}">` : ''}</td>` : ''}
          <td>${h(i.position)}</td>
          <td data-label="Item">${h(i.itemName)}<small>${h([i.itemCode, i.itemSpec, i.serial && 'SL ' + i.serial, i.supplier, i.itemPrice == null ? '' : '৳ ' + priceText(i.itemPrice)].filter(Boolean).join(' · '))}</small></td>
          <td data-label="Qty">${h(i.quantity)}</td>
          <td data-label="Status">${stageBadge(i.stage)}${itemSteps(i).map(x => `<small>${h(x)}</small>`).join('')}
          <div class="damage-item-actions">${s === 'send' ? `<button type="button" class="btn" data-item-step="send" data-item="${h(i.id)}">Send to Site</button>` : ''}
            ${s === 'factory' ? `<button type="button" class="btn" data-item-step="factory" data-item="${h(i.id)}">Receive at Factory</button>` : ''}
            ${root && i.id && i.lastStep ? `<button type="button" class="btn ghost-danger" data-item-undo="${h(i.id)}" title="${h(i.lastStep.label)} · ${h(i.lastStep.by)} · ${h(time(i.lastStep.at))}">Undo ${h(i.lastStep.label)}</button>` : ''}</div></td></tr>`;
      }).join('')}</tbody></table></div>
      <div class="engineering-actions" id="damageItemBulk"></div>
      ${(d.flowHistory || []).length ? `<details class="damage-flow-history"><summary>Item history (${d.flowHistory.length})</summary><ul>${d.flowHistory.map(e =>
        `<li><b>${h(e.label)}</b> · item ${h(e.position)} ${h(e.item)} · ${h(stageText(e.from))} → ${h(stageText(e.to))} · ${h(e.by)} · ${h(time(e.at))}${e.undoneAt ? ` <small>(undone by ${h(e.undoneBy)} · ${h(time(e.undoneAt))})</small>` : ''}</li>`).join('')}</ul></details>` : ''}
    </section>`;
  }

  function bindItems(node, d) {
    const status = () => el('damageDetailStatus');
    const after = (saved, message) => {
      if (node.open && saved) renderDetail(saved, message);
      if (visible() && state) load();
      if (typeof WlfDamageFlow !== 'undefined') WlfDamageFlow.refresh();
      if (typeof WlfAdmin !== 'undefined') WlfAdmin.refreshBadges(true);
    };
    const go = async (buttons, action, payload, message) => {
      buttons.forEach(b => b.disabled = true);
      status().textContent = 'Saving…';
      try {
        const res = await call(action, payload);
        after(res.demands ? res.demands[0] : res, typeof message === 'function' ? message(res) : message);
      } catch (err) {
        if (node.contains(status())) status().textContent = cleanError(err);
        buttons.forEach(b => b.disabled = false);
      }
    };
    const label = {send: 'Send to Site', factory: 'Receive at Factory'};
    const done = {send: n => `${n} item(s) marked Sent to Site.`, factory: n => `${n} item(s) received at factory. They are now Pending in Damage Repair.`};
    node.querySelectorAll('[data-item-step]').forEach(b => b.onclick = () =>
      go([b], 'damageItemStep', {action: b.dataset.itemStep, ids: [b.dataset.item]}, done[b.dataset.itemStep](1)));
    const arm = (b, fn) => b.onclick = () => {
      if (b.dataset.armed !== '1') { b.dataset.armed = '1'; b.textContent = 'Click again to confirm: ' + b.textContent; return; }
      fn();
    };
    node.querySelectorAll('[data-item-undo]').forEach(b => arm(b, () =>
      go([b], 'undoDamageItem', {id: b.dataset.itemUndo}, res => `Undone: ${res.undone}. The item is back to ${stageText(res.stage)}.`)));
    const undoReceive = el('damageUndoReceive');
    if (undoReceive) arm(undoReceive, () => go([undoReceive], 'undoDamageReceive', {id: d.id}, 'Receive was undone. The demand is Pending again.'));
    const bulk = el('damageItemBulk');
    const picks = () => Array.from(node.querySelectorAll('[data-item-pick]:checked'));
    node.querySelectorAll('[data-item-pick]').forEach(c => c.onchange = () => {
      const chosen = picks();
      const stages = new Set(chosen.map(x => x.dataset.stage));
      if (!chosen.length) { bulk.innerHTML = ''; return; }
      if (stages.size > 1) { bulk.innerHTML = '<p class="note">Select items with the same status to move them together.</p>'; return; }
      const action = stages.has('In Process') ? 'send' : 'factory';
      bulk.innerHTML = `<button type="button" class="btn" id="damageBulkStep">${label[action]} · selected (${chosen.length})</button>`;
      const b = el('damageBulkStep');
      b.onclick = () => go([b], 'damageItemStep', {action, ids: chosen.map(x => x.dataset.itemPick)}, done[action](chosen.length));
    });
  }

  function renderDetail(d, message = '') {
    const node = dialog('Damage Demand ' + d.reference, `
      <div class="damage-detail-header">${d.flow ? flowBadge(d.flow) : statusBadge(d.status)}<span>${h(teamName(d.category))}</span></div>
      ${detailValues([
        ['Support request ID', d.requestReference], ['Request submitted by', d.requesterName],
        ['Requested at (Dhaka)', time(d.requestedAt)], ['Demand submitted (Dhaka)', time(d.createdAt)],
        ['Confirmation by', d.confirmedBy], ['Duration (Min)', d.durationMinutes],
        ...(d.items ? [] : [['Item name', d.itemName], ['Item code', d.itemCode],
          ['Item Model/Spec', d.itemSpec], ['Item price (৳)', d.itemPrice == null ? 'Not entered' : priceText(d.itemPrice)], ['Item Quantity', d.quantity], ['Warranty status', d.warranty || 'Not specified']]),
        ...(d.receivedAt ? [['Received by', d.receivedBy], ['Received at (Dhaka)', time(d.receivedAt)]] : []), ...(d.receivedComment ? [['Received comment', d.receivedComment]] : [])
      ])}
      ${itemsBlock(d)}
      <h3>Solution statement</h3><p class="damage-solution">${h(d.solutionStatement)}</p>
      <details class="support-form-values"><summary>Submitted support form details</summary>
        ${detailValues((d.supportForm?.fields || []).map(field => [field.label, d.supportValues?.[field.id]]))}
      </details>
      ${supplierBlock(d)}
      <p id="damageDetailStatus" role="status" aria-live="polite">${h(message)}</p>
      <div class="engineering-actions">
        ${d.status === 'Pending' && visible() && state?.pane === 'demand' && AccessCore.damageAccess(SESSION, 'receive', d.category) ? '<label class="damage-receive-comment">Comment (optional)<textarea id="damageReceiveComment" rows="2" maxlength="500"></textarea></label><button type="button" class="btn" id="damageReceive">Receive demand</button>' : ''}
        ${SESSION && SESSION.role === 'Super Admin' && d.status === 'Received' && (d.items || []).every(i => i.stage === 'In Process') ? '<button type="button" class="btn ghost-danger" id="damageUndoReceive">Undo Receive demand</button>' : ''}
        ${SESSION && SESSION.role === 'Super Admin' ? '<button type="button" class="btn ghost" id="damageDelete">Delete damage demand</button>' : ''}
        <button type="button" class="btn ghost" data-damage-close>Close</button>
      </div>`);
    const close = node.querySelector('[data-damage-close]');
    close.onclick = () => node.close();
    const del = el('damageDelete');
    if (del) del.onclick = async () => {
      const status = el('damageDetailStatus');
      if (del.dataset.armed !== '1') { del.dataset.armed = '1'; del.textContent = 'Click again to delete this damage demand (the Technical Support request stays)'; return; }
      del.disabled = close.disabled = true;
      try {
        await call('deleteDamageDemand', {id: d.id});
        node.close();
        if (state?.pane === 'demand' && visible()) load();
      } catch (err) {
        if (status) status.textContent = cleanError(err);
        del.disabled = close.disabled = false;
        delete del.dataset.armed;
      }
    };
    bindSupplier(node, d);
    bindItems(node, d);
    const receive = el('damageReceive');
    if (!receive) return;
    receive.onclick = async () => {
      receive.disabled = close.disabled = true;
      receive.dataset.damageBusy = '';
      const status = el('damageDetailStatus');
      status.textContent = 'Receiving demand…';
      try {
        const saved = await call('receiveDamageDemand', {id: d.id, comment: (el('damageReceiveComment')?.value || '').trim()});
        if (node.open && node.contains(receive)) renderDetail(saved, 'Demand received.');
        if (state?.pane === 'demand' && visible()) load();
      } catch (err) {
        if (node.contains(status)) status.textContent = cleanError(err);
      } finally {
        delete receive.dataset.damageBusy;
        receive.disabled = close.disabled = false;
      }
    };
  }

  async function openDetail(id, anywhere = false, onError) {
    const run = ++detailRun;
    const message = el('damageStatus');
    try {
      const d = await call('getDamageDemand', {id});
      if (run === detailRun && (anywhere || visible())) renderDetail(d);
    } catch (err) {
      if (run !== detailRun) return;
      if (onError) onError(cleanError(err));
      else if (message?.isConnected) message.textContent = cleanError(err);
    }
  }

  async function exportReport() {
    const target = state;
    const button = el('damageExport');
    const message = el('damageStatus');
    if (Object.hasOwn(el('damageFilters').dataset, 'unsavedFilters')) {
      message.textContent = 'Apply filters before downloading the report.';
      return;
    }
    const filters = {...target.filters, status: target.listStatus};
    button.disabled = true;
    message.textContent = 'Building Excel report…';
    try {
      const report = await call('getDamageReport', filters);
      if (state !== target) return;
      /* v2.9.3: one line per item, and the pieces by component in the Warranty / Non-warranty period */
      const wk = x => x === 'Warranty' ? 0 : x === 'Non-warranty' ? 1 : 2, byItem = new Map(), itemRows = [];
      for (const d of report.rows) for (const i of (d.items || [])) {
        itemRows.push([d.reference, d.warranty || 'Not specified', d.category, d.project, d.lift, i.itemName, i.itemCode, i.itemSpec, i.serial || '', i.supplier || '',
          i.itemPrice == null ? '' : i.itemPrice, i.quantity, stageText(i.stage)]);
        const k = (i.itemName || '').toLowerCase(), e = byItem.get(k) || {name: i.itemName, n: [0, 0, 0]};
        e.n[wk(d.warranty)] += Number(i.quantity) || 0; byItem.set(k, e);
      }
      await WlfExports.excel([
        {name: 'Damage demands', headers: reportColumns.map(([name]) => name),
          rows: report.rows.map(row => reportColumns.map(([, value]) => value(row)))},
        {name: 'Component breakdown', headers: ['Component', 'Damaged units', 'Demand count', 'Share (%)'],
          rows: report.components.map(row => [row.label, row.units, row.demands, row.percentage])},
        {name: 'Items', headers: ['Demand ID', 'Warranty status', 'Support team', 'Project name', 'Lift ID', 'Item name', 'Item code', 'Item model/spec', 'Serial no.', 'Supplier', 'Item price (BDT)', 'Quantity', 'Item status'],
          rows: itemRows},
        {name: 'Warranty summary (units)', headers: ['Component', 'Warranty', 'Non-warranty', 'Not specified', 'Total'],
          rows: [...byItem.values()].sort((a, b) => (b.n[0] + b.n[1] + b.n[2]) - (a.n[0] + a.n[1] + a.n[2])).map(e => [e.name, ...e.n, e.n[0] + e.n[1] + e.n[2]])}
      ], 'WLF-Damage-Demand-' + AccessCore.dateKey(new Date()));
      message.textContent = `Excel downloaded for ${report.total} demand(s).`;
    } catch (err) {
      message.textContent = cleanError(err);
    } finally {
      button.disabled = false;
    }
  }

  document.addEventListener('DOMContentLoaded', () => {
    document.querySelector('#nav [data-tab="ri-projects"]').insertAdjacentHTML('afterend',
      '<button data-tab="damage-demand" hidden><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><path d="M3 7l9-4 9 4v10l-9 4-9-4zm0 0l9 4 9-4m-9 4v10"/></svg>Damage Demand</button>');
    // v2.5.3: Demand / Dashboard are chosen with the buttons at the top of the page, not in the menu.
    document.querySelector('.content').insertAdjacentHTML('beforeend', '<section id="tab-damage-demand" class="tab-content hidden"></section>');
    document.body.insertAdjacentHTML('beforeend', '<dialog id="wlfDamageDialog" aria-labelledby="damageDialogTitle"></dialog>');
    PAGES['damage-demand'] = ['Damage Demand', 'Replacement demands and component damage reports'];
  });

  function reset() {
    state = null;
    detailRun++;
    const node = el('wlfDamageDialog');
    if (node?.open) node.close();
    node?.replaceChildren();
    el('tab-damage-demand')?.replaceChildren();
  }

  window.addEventListener('wlf-logout', reset);
  window.addEventListener('wlf-ready', reset);
  const showDetail = d => renderDetail(d);
  return {open, showDetail, openDetail: (id, onError) => openDetail(id, true, onError), supportSummary, supportInputs, readReview, bindSupport, stageText, stageBadge, itemSteps, warrantyOf};
})();
