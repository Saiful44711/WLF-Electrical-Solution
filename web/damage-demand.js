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

  function statusBadge(status) {
    const style = status === 'Received' ? 'received' : 'pending';
    return `<span class="support-status status-${style}">${h(status)}</span>`;
  }

  function supportSummary(ticket, readOnly) {
    if (!capable()) return '';
    const demand = ticket.damageDemand;
    const details = readOnly ? [
      ticket.durationMinutes != null ? `Duration (Min) ${h(ticket.durationMinutes)}` : '',
      ticket.hardwareIssue != null && ticket.category !== 'sales' ? `Hardware Issue ${ticket.hardwareIssue ? 'Yes' : 'No'}` : ''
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
      ${!teams.includes(ticket.category) ? '<p class="note">Hardware issues are recorded with the support response for this team.</p>' : ''}
    </div>`;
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

  function bindSupport(ticket, isCurrent, onSaved) {
    const hardware = el('supportHardware');
    if (!hardware || hardware.disabled || !teams.includes(ticket.category)) return;
    let previous = readReview().hardwareIssue;
    hardware.onchange = async event => {
      if (event.target.value === 'false') {
        previous = false;
        return;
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
          <label>Item Quantity *<input name="quantity" type="number" inputmode="numeric" min="1" max="999999" step="1" required></label>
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
        const {quantity} = Object.fromEntries(new FormData(form));
        let chosen;
        try { chosen = picker.read(form); } catch (err) { message.textContent = err.message; return; }
        const payload = {id: ticket.id, revision: ticket.revision, ...chosen,
          quantity, durationMinutes: duration.value, solutionStatement: solution};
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
        <td>${allowed('demand') ? `<button type="button" class="btn ghost damage-link" data-damage-view="${h(d.id)}">${h(d.reference)}</button>` : h(d.reference)}
          <small>${h(d.requestReference)}</small></td>
        <td>${h(teamName(d.category))}</td><td>${h(d.project || 'Not recorded')}<small>${h(d.lift)}</small></td>
        ${queue ? '' : `<td>${h(d.controllers.join(', ') || 'Not recorded')}</td><td>${h(d.problemCategories.join(', ') || 'Not recorded')}</td>`}
        <td>${h(d.itemName)}<small>${h([d.itemCode, d.itemSpec, d.itemPrice == null ? '' : '৳ ' + priceText(d.itemPrice)].filter(Boolean).join(' · '))}</small></td>
        <td>${h(d.quantity)}</td><td>${statusBadge(d.status)}${d.supplierConfirmed ? '<small class="supplier-tag">Supplier Confirmed</small>' : d.supplierClaim ? '<small class="supplier-tag">Supplier Claim</small>' : ''}</td><td>${h(time(d.createdAt))}</td>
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
            ['Received', data.received, 'Received', 'received'], ['Damaged units', data.units, null, 'units']]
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
    </div>`;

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
        <label>Claim date<input name="date" type="date"></label>
        <label>Note (optional)<textarea name="note" maxlength="500" rows="2"></textarea></label>
        <div class="engineering-actions"><button type="submit" class="btn">Save: Claim Sent to Supplier</button>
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
        ${claim ? '<button type="button" class="btn" id="supClaimOpen">Claim Sent to Supplier</button>' : ''}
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
      run('markSupplierClaim', {id: d.id, supplier: f.supplier.value.trim(), date: f.date.value, note: f.note.value.trim()}, 'Claim Sent to Supplier saved.', all());
    };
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

  function renderDetail(d, message = '') {
    const node = dialog('Damage Demand ' + d.reference, `
      <div class="damage-detail-header">${statusBadge(d.status)}<span>${h(teamName(d.category))}</span></div>
      ${detailValues([
        ['Support request ID', d.requestReference], ['Request submitted by', d.requesterName],
        ['Requested at (Dhaka)', time(d.requestedAt)], ['Demand submitted (Dhaka)', time(d.createdAt)],
        ['Confirmation by', d.confirmedBy], ['Duration (Min)', d.durationMinutes],
        ['Item name', d.itemName], ['Item code', d.itemCode],
        ['Item Model/Spec', d.itemSpec], ['Item price (৳)', d.itemPrice == null ? 'Not in the Hardware Database' : priceText(d.itemPrice)], ['Item Quantity', d.quantity],
        ...(d.receivedAt ? [['Received by', d.receivedBy], ['Received at (Dhaka)', time(d.receivedAt)]] : []), ...(d.receivedComment ? [['Received comment', d.receivedComment]] : [])
      ])}
      <h3>Solution statement</h3><p class="damage-solution">${h(d.solutionStatement)}</p>
      <details class="support-form-values"><summary>Submitted support form details</summary>
        ${detailValues((d.supportForm?.fields || []).map(field => [field.label, d.supportValues?.[field.id]]))}
      </details>
      ${supplierBlock(d)}
      <p id="damageDetailStatus" role="status" aria-live="polite">${h(message)}</p>
      <div class="engineering-actions">
        ${d.status === 'Pending' && visible() && state?.pane === 'demand' && AccessCore.damageAccess(SESSION, 'receive', d.category) ? '<label class="damage-receive-comment">Comment (optional)<textarea id="damageReceiveComment" rows="2" maxlength="500"></textarea></label><button type="button" class="btn" id="damageReceive">Receive demand</button>' : ''}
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

  async function openDetail(id) {
    const run = ++detailRun;
    const message = el('damageStatus');
    try {
      const d = await call('getDamageDemand', {id});
      if (run === detailRun && visible()) renderDetail(d);
    } catch (err) {
      if (run === detailRun && message.isConnected) message.textContent = cleanError(err);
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
      await WlfExports.excel([
        {name: 'Damage demands', headers: reportColumns.map(([name]) => name),
          rows: report.rows.map(row => reportColumns.map(([, value]) => value(row)))},
        {name: 'Component breakdown', headers: ['Component', 'Damaged units', 'Demand count', 'Share (%)'],
          rows: report.components.map(row => [row.label, row.units, row.demands, row.percentage])}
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
  return {open, showDetail, supportSummary, supportInputs, readReview, bindSupport};
})();
