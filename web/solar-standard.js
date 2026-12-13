/* WLF v3.1.0: Walton Standard solar calculation (Calculations → Solar).
   Motor-wise solar inverter, battery and panel selection by the Walton standard from the concerned section
   ("Major Electrical components selection Standard based on the motor data V1.0").
   The motors come from Components Data (the same list as Component Selection), so a motor added or edited
   there is calculated here as well. The standard's values live in the database; the Super Admin can change them.
   The rule, as in the standard's workbook:
     surge current = ROUND(rated current × surge factor, 1)
     surge ≤ Inverter 1 rated current → one Inverter 1 (12 kW); else ROUNDUP(surge ÷ Inverter 2 current) × Inverter 2 (15 kW), up to the maximum
     surge load (kW) = surge current × inverter kW ÷ inverter rated current; shared equally by parallel inverters
     batteries per inverter by the load per inverter (12 kW: ≤ threshold → low, else high; 15 kW: < threshold → low, else high)
     battery energy = batteries × V × Ah; PV = energy ÷ (sun hours × efficiency); panels = ROUNDUP(PV ÷ panel W) */
const WlfSolarStd = (() => {
  'use strict';
  const DEFAULTS = {name: 'Walton Standard V1.0', surgeFactor: 1.3, inv1KW: 12, inv1A: 18.2, inv2KW: 15, inv2A: 22.8, inv2Max: 6,
    inv1Threshold: 10, inv2Threshold: 12, inv1BattLow: 2, inv1BattHigh: 3, inv2BattLow: 3, inv2BattHigh: 4,
    batteryV: 51.2, batteryAh: 100, sunHours: 3, panelW: 615, efficiency: 1,
    backupHours: 4, backupDuty: 15, auxW: 500, dod: 80, inverterEff: 92, motorEff: 90, driveEff: 95};
  const FIELDS = [
    ['surgeFactor', 'Surge factor (× rated current)'], ['inv1KW', 'Inverter 1 rating (kW)'], ['inv1A', 'Inverter 1 rated current (A)'],
    ['inv2KW', 'Inverter 2 rating (kW)'], ['inv2A', 'Inverter 2 rated current (A) each'], ['inv2Max', 'Max Inverter 2 in parallel (pcs)'],
    ['inv1Threshold', 'Inverter 1: surge load threshold (kW)'], ['inv2Threshold', 'Inverter 2: surge load threshold (kW)'],
    ['inv1BattLow', 'Inverter 1: batteries if load ≤ threshold'], ['inv1BattHigh', 'Inverter 1: batteries if load > threshold'],
    ['inv2BattLow', 'Inverter 2: batteries if load < threshold'], ['inv2BattHigh', 'Inverter 2: batteries if load ≥ threshold'],
    ['batteryV', 'Battery voltage (V)'], ['batteryAh', 'Battery capacity (Ah)'], ['sunHours', 'Sun peak hours (h)'],
    ['panelW', 'Solar panel rating (W)'], ['efficiency', 'System efficiency, PV to battery (0.1 – 1)'],
    ['backupHours', 'Backup: default backup time (h)'], ['backupDuty', 'Backup: motor running time (%)'], ['auxW', 'Backup: lights, fan, controller, brake (W)'],
    ['dod', 'Backup: usable depth of discharge (%)'], ['inverterEff', 'Backup: inverter efficiency (%)'], ['motorEff', 'Backup: motor efficiency (%)'], ['driveEff', 'Backup: drive efficiency (%)']];
  const ceil = x => Math.ceil(x - 1e-9);
  const round1 = x => Math.round(x * 10 + 1e-7) / 10;
  const r2 = x => Math.round(x * 100) / 100;
  const num = v => { const n = parseFloat(String(v ?? '').replace(/,/g, '')); return isFinite(n) ? n : NaN; };

  function compute(ratedA, s) {
    s = {...DEFAULTS, ...(s || {})};
    const amps = num(ratedA);
    if (!(amps > 0)) throw new Error('The motor has no rated current (A). Add it in Components Data or enter it by hand.');
    const surgeA = round1(amps * s.surgeFactor);
    let type, count;
    if (surgeA <= s.inv1A) { type = 1; count = 1; } else {
      count = ceil(surgeA / s.inv2A);
      if (count > s.inv2Max) return {ratedA: amps, surgeA, exceeds: true, needed: count, standard: s};
      type = 2;
    }
    const kw = type === 1 ? s.inv1KW : s.inv2KW, ia = type === 1 ? s.inv1A : s.inv2A;
    const surgeKW = surgeA * kw / ia, perInverter = surgeKW / count;
    const batteriesPer = type === 1 ? (perInverter <= s.inv1Threshold ? s.inv1BattLow : s.inv1BattHigh)
      : (perInverter < s.inv2Threshold ? s.inv2BattLow : s.inv2BattHigh);
    const batteries = batteriesPer * count, energy = batteries * s.batteryV * s.batteryAh / 1000;
    const pv = energy / (s.sunHours * s.efficiency), panels = ceil(pv * 1000 / s.panelW);
    return {ratedA: amps, surgeA, exceeds: false, inverterType: type, inverterKW: kw, inverterModel: kw + ' kW', inverters: count,
      totalKW: kw * count, totalA: r2(ia * count), surgeKW: r2(surgeKW), perInverterKW: r2(perInverter), batteriesPer, batteries,
      batteryKWh: r2(energy), pvKW: r2(pv), panels, panelW: s.panelW, arrayKW: r2(panels * s.panelW / 1000), standard: s};
  }

  /* v3.1.1: battery for a backup time (an addition to the standard). The standard's inverter stays; only the batteries
     grow when a longer backup is needed, equal per inverter and never fewer than the standard's. The panels follow the
     new battery count by the standard's own rule (recharge in sun hours). */
  function backup(r, motorKW, o, s) {
    s = {...DEFAULTS, ...(s || {})};
    o = {hours: s.backupHours, duty: s.backupDuty, auxW: s.auxW, dod: s.dod, inverterEff: s.inverterEff, ...(o || {})};
    const kw = num(motorKW), hours = num(o.hours), duty = num(o.duty), aux = num(o.auxW), dod = num(o.dod), ie = num(o.inverterEff);
    if (!r || r.exceeds) throw new Error('No standard result to add a backup time to.');
    if (!(kw > 0)) throw new Error('The motor has no power (kW). Add it in Components Data or enter it by hand.');
    if (!(hours > 0 && hours <= 72)) throw new Error('Enter a backup time from 0.5 to 72 hours.');
    if (!(duty > 0 && duty <= 100)) throw new Error('Enter the motor running time from 1 to 100 %.');
    if (!(aux >= 0 && aux <= 20000)) throw new Error('Enter the other load from 0 to 20000 W.');
    if (!(dod >= 10 && dod <= 100)) throw new Error('Enter the depth of discharge from 10 to 100 %.');
    if (!(ie >= 50 && ie <= 100)) throw new Error('Enter the inverter efficiency from 50 to 100 %.');
    const avgKW = kw / (s.motorEff / 100 * s.driveEff / 100) * duty / 100 + aux / 1000;
    const energy = avgKW * hours, perBattery = s.batteryV * s.batteryAh / 1000 * dod / 100 * ie / 100;
    const needed = ceil(energy / perBattery), per = Math.max(r.batteriesPer, ceil(needed / r.inverters)), batteries = per * r.inverters;
    const bankKWh = batteries * s.batteryV * s.batteryAh / 1000, pv = bankKWh / (s.sunHours * s.efficiency), panels = ceil(pv * 1000 / s.panelW);
    return {hours, duty, auxW: aux, dod, inverterEff: ie, avgKW: r2(avgKW), energyKWh: r2(energy), ahNeeded: Math.round(energy / (dod / 100 * ie / 100) / s.batteryV * 1000),
      usablePerBattery: r2(perBattery), byEnergy: needed, batteriesPer: per, batteries, extra: batteries - r.batteries, standardHours: Math.round(r.batteries * perBattery / avgKW * 10) / 10,
      backupHoursGot: Math.round(batteries * perBattery / avgKW * 10) / 10, batteryKWh: r2(bankKWh), pvKW: r2(pv), panels, arrayKW: r2(panels * s.panelW / 1000)};
  }

  if (typeof document === 'undefined') return {compute, backup, DEFAULTS};

  /* ---------------------------------------------------------------- page */
  const el = id => document.getElementById(id);
  const h = v => esc(String(v ?? ''));
  let std = {...DEFAULTS}, canEdit = false, loaded = false, mode = 'walton', manual = false, current = null, bk = null;
  try { mode = localStorage.getItem('wlf-solar-mode') === 'engineering' ? 'engineering' : 'walton'; } catch (e) {}

  function motors() {
    const details = (typeof SESSION !== 'undefined' && SESSION && SESSION.componentDetails) || {};
    const idx = typeof INDEX !== 'undefined' ? INDEX : [];
    return idx.map(r => {
      const d = details[r.r] || (typeof COMPONENT_DETAIL_CACHE !== 'undefined' && COMPONENT_DETAIL_CACHE[r.r] && COMPONENT_DETAIL_CACHE[r.r].value) || null;
      const v = {};
      if (d && d.categories) d.categories.forEach(c => c.items.forEach(it => { v[it.label] = it.value; }));
      return {row: r.r, capacity: r.c, speed: r.s, usage: r.u, roping: r.p, brand: r.b, model: r.m, type: r.t,
        kw: num(v['Motor Power (kW)']), amps: num(v['Motor Rated Current (A)'])};
    });
  }
  const uniq = (list, key) => [...new Set(list.map(m => m[key]).filter(x => x !== '' && x != null))].sort((a, b) => (typeof a === 'number' && typeof b === 'number') ? a - b : String(a).localeCompare(String(b)));

  function frame() {
    const pane = el('pane-solar');
    if (!pane || el('solarStdCard')) return;
    const old = pane.querySelector('.card');
    pane.insertAdjacentHTML('afterbegin', `<div class="ss-switch" role="tablist" aria-label="Solar calculation">
        <button type="button" role="tab" data-ss-mode="walton">Walton Standard calculation</button>
        <button type="button" role="tab" data-ss-mode="engineering">Engineering sizing</button></div>
      <div class="card" id="solarStdCard"><div class="card-head"><div><h3>Walton Standard calculation</h3>
        <p>Motor-wise solar inverter, battery and solar panel selection by the Walton standard. The motors come from Components Data; a motor added or edited there appears here.</p></div></div>
        <p class="note" id="wsdStdName"></p>
        <div class="ss-pick">
          <label>Capacity (kg)<select id="wsdCap"></select></label><label>Speed (m/s)<select id="wsdSpeed"></select></label>
          <label>Usage type<select id="wsdUsage"></select></label><label>Roping<select id="wsdRoping"></select></label>
          <label class="ss-wide">Motor<select id="wsdMotor"></select></label></div>
        <div class="engineering-actions"><button type="button" class="btn ghost sm" id="wsdUseSel">Use selected motor (Component Selection)</button>
          <button type="button" class="btn ghost sm" id="wsdManualBtn" aria-expanded="false">Enter a motor by hand</button></div>
        <div class="ss-manual" id="wsdManual" hidden><label>Motor power (kW)<input type="number" id="wsdKW" min="0" step="any" inputmode="decimal"></label>
          <label>Motor rated current (A)<input type="number" id="wsdA" min="0" step="any" inputmode="decimal"></label>
          <button type="button" class="btn sm" id="wsdCalc">Calculate</button></div>
        <p class="note" id="wsdHint" role="status"></p>
        <div id="wsdResult" aria-live="polite"></div>
        <details class="assumptions" id="wsdStdBox"><summary>Standard values</summary><div id="wsdStd"></div></details>
        <details class="assumptions" id="wsdAllBox"><summary>All motors in Components Data by this standard</summary>
          <div class="engineering-actions"><button type="button" class="btn ghost sm" id="wsdAllExcel">Download Excel (all motors)</button></div><div id="wsdAll"></div></details>
      </div>`);
    if (old) old.id = old.id || 'solarEngineeringCard';
    pane.querySelectorAll('[data-ss-mode]').forEach(b => b.onclick = () => setMode(b.dataset.ssMode));
    ['wsdCap', 'wsdSpeed', 'wsdUsage', 'wsdRoping'].forEach(id => el(id).onchange = () => fill(id));
    el('wsdMotor').onchange = calcPicked;
    el('wsdUseSel').onclick = useSelected;
    el('wsdManualBtn').onclick = () => { manual = !manual; el('wsdManual').hidden = !manual; el('wsdManualBtn').setAttribute('aria-expanded', manual); if (manual) el('wsdA').focus(); };
    el('wsdCalc').onclick = calcManual;
    el('wsdAllBox').ontoggle = () => { if (el('wsdAllBox').open) paintAll(); };
    el('wsdAllExcel').onclick = excelAll;
    setMode(mode);
  }
  function setMode(m) {
    mode = m;
    try { localStorage.setItem('wlf-solar-mode', m); } catch (e) {}
    const pane = el('pane-solar');
    pane.querySelectorAll('[data-ss-mode]').forEach(b => { const on = b.dataset.ssMode === m; b.classList.toggle('on', on); b.setAttribute('aria-selected', on); });
    el('solarStdCard').hidden = m !== 'walton';
    const eng = pane.querySelector('.card:not(#solarStdCard)');
    if (eng) eng.hidden = m === 'walton';
    if (m === 'walton') open();
  }

  async function open() {
    if (!el('solarStdCard')) return;
    if (!loaded) {
      try { const r = await rpc('getSolarStandard', [T()]); std = {...DEFAULTS, ...(r.standard || {})}; canEdit = !!r.canEdit; loaded = true; }
      catch (err) { el('wsdHint').textContent = 'Standard values could not be loaded (' + cleanError(err) + '). The V1.0 values are used.'; }
    }
    el('wsdStdName').textContent = 'Standard: ' + (std.name || 'Walton Standard') + ' · from the concerned section. Shown by the motor rated current (A).';
    paintStd();
    fill();
  }
  function fill(changed) {
    const all = motors(), keep = {};
    ['wsdCap', 'wsdSpeed', 'wsdUsage', 'wsdRoping', 'wsdMotor'].forEach(id => keep[id] = el(id).value);
    const order = [['wsdCap', 'capacity', 'Any capacity'], ['wsdSpeed', 'speed', 'Any speed'], ['wsdUsage', 'usage', 'Any usage'], ['wsdRoping', 'roping', 'Any roping']];
    let list = all;
    for (const [id, key, any] of order) {
      const opts = uniq(list, key), cur = opts.map(String).includes(keep[id]) ? keep[id] : '';
      el(id).innerHTML = `<option value="">${any}</option>` + opts.map(o => `<option value="${h(o)}">${h(o)}</option>`).join('');
      el(id).value = cur;
      if (cur) list = list.filter(m => String(m[key]) === cur);
    }
    el('wsdMotor').innerHTML = `<option value="">${list.length ? 'Select a motor (' + list.length + ')' : 'No motor for this choice'}</option>` + list.map(m =>
      `<option value="${h(m.row)}">${h(m.brand)} · ${h(m.model)} · ${h(m.capacity)} kg · ${h(m.speed)} m/s · ${h(m.usage)} · ${h(m.roping)} · ${isFinite(m.kw) ? h(m.kw) + ' kW' : '— kW'} · ${isFinite(m.amps) ? h(m.amps) + ' A' : '— A'}</option>`).join('');
    if (list.some(m => String(m.row) === keep.wsdMotor)) el('wsdMotor').value = keep.wsdMotor;
    else if (list.length === 1) el('wsdMotor').value = String(list[0].row);
    if (!all.length) el('wsdHint').textContent = 'No motor in Components Data yet, or the list is still loading. You can enter a motor by hand.';
    else el('wsdHint').textContent = all.length + ' motors in Components Data.';
    if (changed !== undefined || el('wsdMotor').value) calcPicked();
  }
  function calcPicked() {
    const row = el('wsdMotor').value;
    if (!row) { el('wsdResult').innerHTML = ''; return; }
    const m = motors().find(x => String(x.row) === row);
    if (m) show(m);
  }
  function calcManual() {
    const a = num(el('wsdA').value), kw = num(el('wsdKW').value);
    show({brand: 'Entered by hand', model: '', kw, amps: a, manual: true});
  }
  function useSelected() {
    if (typeof ENGINE_SELECTED === 'undefined' || !ENGINE_SELECTED) { showMsg('First search components and open a motor recommendation in Component Selection. Then return here.', 'info'); return; }
    const v = {};
    ENGINE_SELECTED.categories.forEach(c => c.items.forEach(it => { v[it.label] = it.value; }));
    const i = ENGINE_SELECTED.inputs || {};
    show({brand: v['Motor brand'] || v['Motor Brand'] || '', model: v['Motor Model'] || v['Motor model'] || '', capacity: i.capacity, speed: i.speed, usage: i.usageType, roping: i.roping,
      kw: num(v['Motor Power (kW)']), amps: num(v['Motor Rated Current (A)'])});
  }

  const metric = (label, value, unit) => `<div class="engineering-metric"><span>${h(label)}</span><b>${h(value)}</b><small>${h(unit)}</small></div>`;
  function show(m) {
    const out = el('wsdResult');
    let r;
    current = null;
    if (!bk) bk = {hours: std.backupHours, duty: std.backupDuty, auxW: std.auxW, dod: std.dod, inverterEff: std.inverterEff};
    try { r = compute(m.amps, std); } catch (err) { out.innerHTML = `<div class="msg error">${h(err.message)}</div>`; return; }
    const who = [m.brand, m.model].filter(Boolean).join(' · ') + (m.capacity ? ' · ' + m.capacity + ' kg · ' + m.speed + ' m/s · ' + (m.usage || '') + ' · ' + (m.roping || '') : '');
    if (r.exceeds) {
      out.innerHTML = `<p class="note"><b>${h(who)}</b></p><div class="msg error">Exceeds the standard: surge current ${h(r.surgeA)} A needs ${h(r.needed)} × ${h(std.inv2KW)} kW inverters, more than the maximum of ${h(std.inv2Max)}. Refer to the concerned section.</div>`;
      return;
    }
    out.innerHTML = `<p class="note"><b>${h(who)}</b>${isFinite(m.kw) ? ' · ' + h(m.kw) + ' kW' : ''} · ${h(r.ratedA)} A</p>
      <div class="engineering-metrics">${metric('Solar inverter', r.inverters + ' × ' + r.inverterModel, r.inverters > 1 ? 'in parallel' : 'single')}
        ${metric('Batteries', r.batteries + ' pcs', r.batteriesPer + ' per inverter · ' + std.batteryV + ' V ' + std.batteryAh + ' Ah')}
        ${metric('Solar panels', r.panels + ' pcs', r.panelW + ' W each · ' + r.arrayKW + ' kW')}</div>
      <div class="tbl-wrap" tabindex="0"><table class="tbl ss-steps"><tbody>
        <tr><td>Motor rated current</td><td>${h(r.ratedA)} A</td></tr>
        <tr><td>Surge current (${h(std.surgeFactor)} × rated)</td><td>${h(r.surgeA)} A</td></tr>
        <tr><td>Suggested inverter model</td><td>${h(r.inverterModel)}</td></tr>
        <tr><td>No. of inverters (parallel)</td><td>${h(r.inverters)}</td></tr>
        <tr><td>Total inverter capacity</td><td>${h(r.totalKW)} kW</td></tr>
        <tr><td>Total inverter rated current</td><td>${h(r.totalA)} A</td></tr>
        <tr><td>Surge load</td><td>${h(r.surgeKW)} kW</td></tr>
        <tr><td>Surge load per inverter</td><td>${h(r.perInverterKW)} kW</td></tr>
        <tr><td>Batteries per inverter (${h(std.batteryV)} V ${h(std.batteryAh)} Ah)</td><td>${h(r.batteriesPer)}</td></tr>
        <tr><td>Total batteries</td><td>${h(r.batteries)} pcs</td></tr>
        <tr><td>Total battery energy</td><td>${h(r.batteryKWh)} kWh</td></tr>
        <tr><td>Required PV for charging (${h(std.sunHours)} h, efficiency ${h(std.efficiency)})</td><td>${h(r.pvKW)} kW</td></tr>
        <tr><td>No. of ${h(r.panelW)} W panels</td><td>${h(r.panels)}</td></tr>
        <tr><td>Installed solar array</td><td>${h(r.arrayKW)} kW</td></tr></tbody></table></div>
      <section class="ss-backup" aria-label="Battery for a backup time"><h4>Battery for a backup time</h4>
        <p class="note">An addition to the standard: the inverter stays the same; only the batteries grow when a longer backup is needed (equal per inverter, never fewer than the standard).</p>
        <div class="ss-bk-in">
          <label>Backup time needed (h)<input type="number" id="wsdBkH" min="0.5" max="72" step="0.5" value="${h(bk.hours)}"></label>
          <label>Motor running time during backup (%)<input type="number" id="wsdBkDuty" min="1" max="100" step="1" value="${h(bk.duty)}"></label>
          <label>Lights, fan, controller, brake (W)<input type="number" id="wsdBkAux" min="0" max="20000" step="50" value="${h(bk.auxW)}"></label>
          <label>Usable depth of discharge (%)<input type="number" id="wsdBkDod" min="10" max="100" step="5" value="${h(bk.dod)}"></label>
          <label>Inverter efficiency (%)<input type="number" id="wsdBkEff" min="50" max="100" step="1" value="${h(bk.inverterEff)}"></label></div>
        <div id="wsdBkOut" aria-live="polite"></div></section>`;
    current = {m, r};
    ['wsdBkH', 'wsdBkDuty', 'wsdBkAux', 'wsdBkDod', 'wsdBkEff'].forEach(id => { el(id).oninput = () => { bk = {hours: el('wsdBkH').value, duty: el('wsdBkDuty').value, auxW: el('wsdBkAux').value, dod: el('wsdBkDod').value, inverterEff: el('wsdBkEff').value}; paintBackup(); }; });
    paintBackup();
  }
  function paintBackup() {
    const out = el('wsdBkOut');
    if (!out || !current) return;
    let b;
    try { b = backup(current.r, current.m.kw, bk, std); } catch (err) { out.innerHTML = `<p class="error-text">${h(err.message)}</p>`; return; }
    const r = current.r;
    out.innerHTML = `<div class="engineering-metrics">${metric('Standard batteries', r.batteries + ' pcs', 'about ' + b.standardHours + ' h backup at this use')}
        ${metric('For ' + b.hours + ' h backup', b.batteries + ' pcs', b.batteriesPer + ' per inverter · about ' + b.backupHoursGot + ' h')}
        ${metric('Solar panels to charge', b.panels + ' pcs', std.panelW + ' W · ' + b.arrayKW + ' kW')}</div>
      <p class="ss-bk-say ${b.extra > 0 ? 'more' : 'ok'}">${b.extra > 0 ? 'Add ' + b.extra + ' batteries: the standard\'s ' + r.batteries + ' give about ' + b.standardHours + ' h; ' + b.hours + ' h needs ' + b.batteries + '.'
        : 'The standard is enough: its ' + r.batteries + ' batteries give about ' + b.standardHours + ' h, at least ' + b.hours + ' h. The standard count is kept.'}</p>
      <div class="tbl-wrap" tabindex="0"><table class="tbl ss-steps"><tbody>
        <tr><td>Average power during backup = ${h(current.m.kw)} kW ÷ (${h(std.motorEff)}% × ${h(std.driveEff)}%) × ${h(b.duty)}% + ${h(b.auxW)} W</td><td>${h(b.avgKW)} kW</td></tr>
        <tr><td>Energy for ${h(b.hours)} h</td><td>${h(b.energyKWh)} kWh</td></tr>
        <tr><td>Battery needed at ${h(std.batteryV)} V (÷ DoD ${h(b.dod)}% ÷ inverter ${h(b.inverterEff)}%)</td><td>${h(b.ahNeeded)} Ah</td></tr>
        <tr><td>One ${h(std.batteryV)} V ${h(std.batteryAh)} Ah battery gives (usable)</td><td>${h(b.usablePerBattery)} kWh</td></tr>
        <tr><td>Batteries by energy</td><td>${h(b.byEnergy)} pcs</td></tr>
        <tr><td>Per inverter, never fewer than the standard's ${h(r.batteriesPer)}</td><td>${h(b.batteriesPer)} × ${h(r.inverters)} = ${h(b.batteries)} pcs</td></tr>
        <tr><td>Battery energy</td><td>${h(b.batteryKWh)} kWh</td></tr>
        <tr><td>PV to recharge in ${h(std.sunHours)} h (standard rule)</td><td>${h(b.pvKW)} kW → ${h(b.panels)} panels</td></tr></tbody></table></div>`;
  }

  function paintStd() {
    const box = el('wsdStd');
    box.innerHTML = `<div class="engineering-grid">${FIELDS.map(([k, t]) => `<div class="field"><label for="wsd-${k}">${h(t)}</label><input id="wsd-${k}" type="number" step="any" value="${h(std[k])}" ${canEdit ? '' : 'readonly'}></div>`).join('')}
      <div class="field"><label for="wsd-name">Standard name</label><input id="wsd-name" maxlength="80" value="${h(std.name)}" ${canEdit ? '' : 'readonly'}></div></div>
      ${canEdit ? '<div class="engineering-actions"><button type="button" class="btn sm" id="wsdSave">Save standard values</button><button type="button" class="btn ghost sm" id="wsdReset">Put back V1.0 values</button></div><p class="note" id="wsdStdMsg" role="status">Only the Super Admin can change these values. Change them only when the concerned section issues a new standard.</p>'
        : '<p class="note">Set by the Super Admin from the concerned section\'s standard.</p>'}`;
    if (!canEdit) return;
    el('wsdReset').onclick = () => { FIELDS.forEach(([k]) => { el('wsd-' + k).value = DEFAULTS[k]; }); el('wsd-name').value = DEFAULTS.name; el('wsdStdMsg').textContent = 'V1.0 values put back. Press Save standard values to keep them.'; };
    el('wsdSave').onclick = async () => {
      const next = {name: el('wsd-name').value};
      FIELDS.forEach(([k]) => { next[k] = el('wsd-' + k).value; });
      el('wsdSave').disabled = true;
      try {
        const r = await rpc('saveSolarStandard', [T(), {standard: next}]);
        std = {...DEFAULTS, ...r.standard};
        bk = null;
        paintStd(); fill(); if (el('wsdAllBox').open) paintAll();
        el('wsdStdMsg').textContent = 'Saved. Every motor is now calculated with these values.';
      } catch (err) { el('wsdStdMsg').textContent = cleanError(err); }
      finally { if (el('wsdSave')) el('wsdSave').disabled = false; }
    };
  }

  function allRows() {
    return motors().map((m, i) => {
      let r = null, err = '';
      try { r = compute(m.amps, std); } catch (e) { err = 'No rated current'; }
      return {m, r, err, n: i + 1};
    });
  }
  function paintAll() {
    const rows = allRows();
    el('wsdAll').innerHTML = rows.length ? `<div class="tbl-wrap" tabindex="0"><table class="tbl ss-all"><thead><tr><th>#</th><th>Capacity</th><th>Speed</th><th>Usage</th><th>Roping</th><th>Motor</th><th>kW</th><th>A</th><th>Surge A</th><th>Inverter</th><th>Batteries</th><th>kWh</th><th>Panels</th><th>Array kW</th></tr></thead><tbody>
      ${rows.map(({m, r, err, n}) => `<tr><td>${n}</td><td>${h(m.capacity)}</td><td>${h(m.speed)}</td><td>${h(m.usage)}</td><td>${h(m.roping)}</td><td>${h(m.brand)} · ${h(m.model)}</td><td>${isFinite(m.kw) ? h(m.kw) : '—'}</td><td>${isFinite(m.amps) ? h(m.amps) : '—'}</td>
        ${err ? `<td colspan="6" class="ss-bad">${h(err)}</td>` : r.exceeds ? `<td>${h(r.surgeA)}</td><td colspan="5" class="ss-bad">Exceeds the standard (${h(r.needed)} × ${h(std.inv2KW)} kW)</td>`
        : `<td>${h(r.surgeA)}</td><td>${h(r.inverters)} × ${h(r.inverterModel)}</td><td>${h(r.batteries)}</td><td>${h(r.batteryKWh)}</td><td>${h(r.panels)}</td><td>${h(r.arrayKW)}</td>`}</tr>`).join('')}</tbody></table></div>`
      : '<p class="note">No motor in Components Data yet.</p>';
  }
  async function excelAll() {
    const rows = allRows();
    if (!rows.length) return;
    const head = ['SL.N', 'Capacity (KG)', 'Speed (m/s)', 'Usage Type', 'Roping', 'Motor brand', 'Motor Model', 'Motor Type', 'Motor Power (KW)', 'Motor Rated (A)',
      'Surge Current (A) (' + std.surgeFactor + ' x Rated)', 'Suggested Inverter Model', 'No. of Inverters (parallel)', 'Total Inverter Capacity (kW)', 'Total Inverter Rated Current (A)',
      'Surge Load (kW)', 'Surge Load per Inverter (kW)', 'Batteries per Inverter (' + std.batteryV + 'V ' + std.batteryAh + 'Ah)', 'Total Batteries (pcs)', 'Total Battery Energy (kWh)',
      'Required PV for Charging (kW)', 'No. of ' + std.panelW + ' W Panels', 'Installed Solar Array (kW)',
      'Standard batteries give (h)', 'Batteries for ' + std.backupHours + ' h backup (pcs)', 'Extra batteries (pcs)', 'Panels for ' + std.backupHours + ' h batteries (pcs)'];
    const data = rows.map(({m, r, err, n}) => {
      const base = [n, m.capacity, m.speed, m.usage, m.roping, m.brand, m.model, m.type, isFinite(m.kw) ? m.kw : '', isFinite(m.amps) ? m.amps : ''];
      if (err) return [...base, '', err];
      if (r.exceeds) return [...base, r.surgeA, 'Exceeds max', 'N/A'];
      let b = null;
      try { b = backup(r, m.kw, null, std); } catch (e) { b = null; }
      return [...base, r.surgeA, r.inverterModel, r.inverters, r.totalKW, r.totalA, r.surgeKW, r.perInverterKW, r.batteriesPer, r.batteries, r.batteryKWh, r.pvKW, r.panels, r.arrayKW,
        ...(b ? [b.standardHours, b.batteries, b.extra, b.panels] : ['No motor kW', '', '', ''])];
    });
    await WlfExports.excel([
      {name: 'Solar by Walton Standard', headers: head, rows: data},
      {name: 'Standard values', headers: ['Item', 'Value'], rows: [['Standard', std.name], ...FIELDS.map(([k, t]) => [t, std[k]]), ['Energy per battery (kWh)', r2(std.batteryV * std.batteryAh / 1000)],
        ['Note', 'Motors from Components Data. Calculated by the motor rated current (A).'],
        ['Backup columns', 'An addition to the standard: average power = motor kW ÷ (motor × drive efficiency) × running time + other load; batteries equal per inverter and never fewer than the standard.']]}
    ], 'WLF-Solar-Walton-Standard');
  }

  document.addEventListener('DOMContentLoaded', () => { frame(); });
  /* the motor list follows Components Data: when the list is reloaded (sign-in, live update after an edit), refresh this page */
  function refreshSoon() { setTimeout(() => { if (el('solarStdCard') && mode === 'walton' && loaded) { fill(); if (el('wsdAllBox').open) paintAll(); } }, 0); }
  if (typeof setIndex === 'function') { const orig = setIndex; window.setIndex = function () { const out = orig.apply(this, arguments); refreshSoon(); return out; }; }
  if (typeof openCalcPane === 'function') { const orig = openCalcPane; window.openCalcPane = function (name) { const out = orig.apply(this, arguments); if (name === 'solar' && mode === 'walton') open(); return out; }; }
  window.addEventListener('wlf-logout', () => { loaded = false; canEdit = false; std = {...DEFAULTS}; bk = null; current = null; const o = el('wsdResult'); if (o) o.innerHTML = ''; });
  return {compute, backup, DEFAULTS, open};
})();
if (typeof module !== 'undefined') module.exports = WlfSolarStd;
