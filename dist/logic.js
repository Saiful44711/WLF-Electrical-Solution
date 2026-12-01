(function(root,factory){var api=factory();if(typeof module==='object'&&module.exports)module.exports=api;root.LiftCore=api;})(typeof globalThis!=='undefined'?globalThis:this,function(){
'use strict';
function round2_(n){return Math.round(n*100)/100;}function round3_(n){return Math.round(n*1000)/1000;}function round4_(n){return Math.round(n*10000)/10000;}
/** Lift engineering calculators v4. Helpers ending in _ are private to Apps Script. */
function lcNum_(input, key, label, min, max, integer) {
  var raw = input && input[key];
  if (raw === '' || raw === null || raw === undefined) throw new Error('Enter ' + label + '.');
  var n = Number(raw);
  if (!isFinite(n) || n < min || (max !== null && n > max) || (integer && Math.floor(n) !== n)) {
    throw new Error(label + ': enter ' + (integer ? 'a whole number' : 'a number') + ' from ' + min + (max === null ? ' or greater' : ' to ' + max) + '.');
  }
  return n;
}
function lcPct_(input, key, label, allowZero) {
  return lcNum_(input, key, label, allowZero ? 0 : 0.01, 100, false) / 100;
}
function lcRound_(n, places) {
  if (!isFinite(n)) throw new Error('The result is outside the supported range. Check the inputs.');
  var scale = Math.pow(10, places);
  return Math.round(n * scale) / scale;
}
function lcCeil_(n, places) {
  if (!isFinite(n)) throw new Error('The result is outside the supported range. Check the inputs.');
  var scale = Math.pow(10, places);
  return Math.ceil(n * scale) / scale;
}
function lcMotion_(height, speed, acceleration) {
  var peak = Math.min(speed, Math.sqrt(height * acceleration));
  var accelDistance = peak * peak / (2 * acceleration);
  var cruiseDistance = Math.max(0, height - 2 * accelDistance);
  return { peak: peak, accelDistance: accelDistance, cruiseDistance: cruiseDistance,
    seconds: 2 * peak / acceleration + cruiseDistance / peak };
}

// RPM must be the motor shaft RPM, not gearbox output or sheave RPM.
function lcSpeed_(input) {
  var type = String(input.motorType);
  if (['Gearless', 'Geared'].indexOf(type) < 0) throw new Error('Select gearless or geared machine.');
  var D = lcNum_(input, 'diameter', 'traction sheave diameter (mm)', 1, 5000, false) / 1000;
  var rpm = lcNum_(input, 'ratedRpm', 'motor shaft RPM', 0, 20000, false);
  var roping = lcNum_(input, 'roping', 'roping ratio', 1, 4, true);
  if ([1, 2, 4].indexOf(roping) < 0) throw new Error('Select 1:1, 2:1 or 4:1 roping.');
  var gearRatio = 1, sync = null, slip = null, slipPercent = null, slipRpm = null;
  var warnings = [];
  if (type === 'Geared') {
    gearRatio = lcNum_(input, 'gearA', 'gear ratio numerator A', 0.01, 10000, false) /
      lcNum_(input, 'gearB', 'gear ratio denominator B', 0.01, 10000, false);
    if (gearRatio < 1) throw new Error('For a reduction gearbox, A / B must be at least 1.');
    var f = lcNum_(input, 'frequency', 'motor electrical frequency (Hz)', 0.01, 1000, false);
    var poles = lcNum_(input, 'poles', 'actual motor pole count', 2, 100, true);
    if (poles % 2 !== 0) throw new Error('Motor pole count must be even: 2, 4, 6, 8, etc. Enter poles, not pole pairs.');
    sync = 120 * f / poles;
    slipRpm = sync - rpm;
    var s = slipRpm / sync;
    slipPercent = s * 100;
    slip = s * f;
    if (s < 0) warnings.push('Negative slip: the shaft is above synchronous speed. This can occur in generating operation. For a motoring/nameplate check, verify frequency, RPM and poles.');
    if (s > 0.15) warnings.push('Slip exceeds 15%. Check that RPM and electrical frequency refer to the same operating point and that the pole count is correct.');
  }
  var sheaveRpm = rpm / gearRatio;
  return { motorType: type, gearRatio: type === 'Geared' ? lcRound_(gearRatio, 4) : null,
    sheaveRpm: lcRound_(sheaveRpm, 3), carSpeed: lcRound_(Math.PI * D * sheaveRpm / (60 * roping), 4),
    syncRpm: sync === null ? null : lcRound_(sync, 3),
    slipRpm: slipRpm === null ? null : lcRound_(slipRpm, 3),
    slipPercent: slipPercent === null ? null : lcRound_(slipPercent, 3),
    slipFrequency: slip === null ? null : lcRound_(slip, 4), warnings: warnings };
}

// Trip estimator: integrate F*v through acceleration, constant speed and deceleration.
// Includes counterweight balance, both travel directions and mechanical losses.
// This is an engineering estimate, not an ISO 25745 certification calculation.
function lcEnergy_(input) {
  var capacity = lcNum_(input, 'capacity', 'lift capacity (kg)', 1, 50000, false);
  var speed = lcNum_(input, 'speed', 'rated car speed (m/s)', 0.01, 20, false);
  var motor = lcNum_(input, 'motorPowerKW', 'rated motor output (kW)', 0.01, 1000, false);
  var height = lcNum_(input, 'tripDistance', 'average one-way travel distance (m)', 0.01, 1000, false);
  var trips = lcNum_(input, 'trips', 'one-way trips per operating day', 0, 50000, true);
  var car = lcNum_(input, 'carMass', 'empty car mass (kg)', 1, 100000, false);
  var balance = lcPct_(input, 'balance', 'counterweight balance (%)', true);
  var cw = car + balance * capacity;
  var upLoad = lcPct_(input, 'upLoad', 'average up-trip load (%)', true);
  var downLoad = lcPct_(input, 'downLoad', 'average down-trip load (%)', true);
  var upShare = lcPct_(input, 'upShare', 'upward trips (%)', true);
  var a = lcNum_(input, 'acceleration', 'acceleration/deceleration (m/s²)', 0.01, 3, false);
  var friction = lcNum_(input, 'frictionPercent', 'equivalent friction (% of moving weight)', 0, 20, false) / 100;
  var extraMass = lcNum_(input, 'extraMass', 'additional equivalent inertia (kg)', 0, 100000, false);
  var mechanicalEta = lcPct_(input, 'mechanicalEfficiency', 'transmission efficiency (%)', false);
  var motorEta = lcPct_(input, 'motorEfficiency', 'motor efficiency (%)', false);
  var driveEta = lcPct_(input, 'driveEfficiency', 'drive efficiency (%)', false);
  var regen = lcPct_(input, 'regenEfficiency', 'effective regeneration recovery (%)', true);
  var lightW = lcNum_(input, 'lightW', 'car light total watts', 0, 100000, false);
  var fanW = lcNum_(input, 'fanW', 'car fan total watts', 0, 100000, false);
  var lightH = lcNum_(input, 'lightHours', 'car light hours/day', 0, 24, false);
  var fanH = lcNum_(input, 'fanHours', 'car fan hours/day', 0, 24, false);
  var controlW = lcNum_(input, 'controlW', 'standing control/standby load (W)', 0, 100000, false);
  var brakeW = lcNum_(input, 'brakeW', 'brake coil total watts while moving', 0, 100000, false);
  var doorW = lcNum_(input, 'doorW', 'door drive watts', 0, 100000, false);
  var doorSeconds = lcNum_(input, 'doorSeconds', 'door operating seconds per trip', 0, 600, false);
  var monthDays = lcNum_(input, 'monthDays', 'calendar days in month', 1, 31, true);
  var monthActive = lcNum_(input, 'monthActiveDays', 'operating days in month', 0, monthDays, true);
  var yearDays = lcNum_(input, 'yearDays', 'calendar days in year', 365, 366, true);
  var yearActive = lcNum_(input, 'yearActiveDays', 'operating days in year', 0, yearDays, true);
  var motion = lcMotion_(height, speed, a);
  var movingHours = trips * motion.seconds / 3600;
  var doorHours = trips * doorSeconds / 3600;
  if (movingHours + doorHours > 24) throw new Error('Travel plus door operating time exceeds 24 hours/day. Check trips, distance and door time.');
  function trip(load, direction) {
    var payload = capacity * load;
    var movingMass = car + payload + cw;
    var inertia = movingMass + extraMass;
    var gravityForce = direction * (car + payload - cw) * 9.80665;
    var frictionForce = movingMass * 9.80665 * friction;
    var phases = [[a, motion.accelDistance], [0, motion.cruiseDistance], [-a, motion.accelDistance]];
    var consumed = 0, recovered = 0, peakShaft = 0;
    phases.forEach(function (phase) {
      var force = gravityForce + frictionForce + inertia * phase[0];
      var joules = force * phase[1];
      if (phase[1] === 0) return;
      if (joules > 0) consumed += joules / (mechanicalEta * motorEta * driveEta);
      else recovered += -joules * mechanicalEta * regen;
      peakShaft = Math.max(peakShaft, force * motion.peak / mechanicalEta / 1000);
    });
    return { consumed: consumed / 3600000, recovered: recovered / 3600000, peakShaft: peakShaft };
  }
  var up = trip(upLoad, 1), down = trip(downLoad, -1);
  var peakShaft = trips === 0 ? 0 : Math.max(upShare > 0 ? up.peakShaft : 0, upShare < 1 ? down.peakShaft : 0);
  var driveConsumed = trips * (upShare * up.consumed + (1 - upShare) * down.consumed);
  var recovered = trips * (upShare * up.recovered + (1 - upShare) * down.recovered);
  var brakeEnergy = brakeW * movingHours / 1000;
  var doorEnergy = doorW * doorHours / 1000;
  var standing = (lightW * lightH + fanW * fanH + controlW * 24) / 1000;
  var variableEnergy = driveConsumed + brakeEnergy + doorEnergy;
  // Import-energy estimate excludes export revenue. Negative daily energy is not a negative bill.
  var usedRecovery = Math.min(recovered, variableEnergy + standing);
  var daily = Math.max(0, variableEnergy + standing - usedRecovery);
  var monthly = monthActive * daily + (monthDays - monthActive) * standing;
  var annually = yearActive * daily + (yearDays - yearActive) * standing;
  var tariff = null;
  if (input.tariff !== '' && input.tariff !== null && input.tariff !== undefined) tariff = lcNum_(input, 'tariff', 'energy tariff per kWh', 0, 100000, false);
  var currency = String(input.currency || 'BDT').trim().slice(0, 12);
  var warnings = ['Estimate for the entered trip pattern. Calibrate friction, efficiencies and loads using the lift energy meter.'];
  if (peakShaft > motor) warnings.push('Estimated peak shaft demand ' + lcRound_(peakShaft, 2) + ' kW exceeds the entered motor rating. Check the lift data and motor overload capability; the model does not cap the energy to hide this mismatch.');
  if (motion.peak < speed) warnings.push('Average trip is too short to reach rated speed; a triangular speed profile is used.');
  if (regen > 0) warnings.push('Regeneration is an approximate daily energy credit. Actual billed imports depend on simultaneous loads and metering; no export payment is included.');
  if (tariff === null) warnings.push('Enter your actual electricity tariff to calculate the cost.');
  return { capacity: capacity, counterweightKg: lcRound_(cw, 2), tripSeconds: lcRound_(motion.seconds, 2),
    peakSpeed: lcRound_(motion.peak, 3), movingHours: lcRound_(movingHours, 3),
    tractionKWh: lcRound_(driveConsumed, 4), brakeKWh: lcRound_(brakeEnergy, 4), doorKWh: lcRound_(doorEnergy, 4),
    standingKWh: lcRound_(standing, 4), recoveredKWh: lcRound_(usedRecovery, 4),
    peakShaftKW: lcRound_(peakShaft, 3), dailyKWh: lcRound_(daily, 4), monthlyKWh: lcRound_(monthly, 4), annualKWh: lcRound_(annually, 4),
    dailyCost: tariff === null ? null : lcRound_(daily * tariff, 2),
    monthlyCost: tariff === null ? null : lcRound_(monthly * tariff, 2),
    annualCost: tariff === null ? null : lcRound_(annually * tariff, 2), currency: currency,
    monthActiveDays: monthActive, monthDays: monthDays, yearActiveDays: yearActive, yearDays: yearDays,
    motorPowerKW: motor, auxiliaryW: lightW + fanW + controlW + brakeW, warnings: warnings };
}


// Size an AC solar/battery supply feeding the existing elevator controller/drive.
// Candidate ratings are sourcing requirements, not validated manufacturer models.
function lcSolar_(input) {
  var motor = lcNum_(input, 'motorPowerKW', 'motor output (kW)', 0.01, 1000, false);
  var amps = lcNum_(input, 'motorCurrent', 'motor nameplate current (A)', 0.01, 10000, false);
  var voltage = lcNum_(input, 'voltage', 'three-phase AC line voltage (V)', 100, 1000, false);
  var motorEta = lcPct_(input, 'motorEfficiency', 'motor efficiency (%)', false);
  var driveEta = lcPct_(input, 'driveEfficiency', 'elevator drive efficiency (%)', false);
  var auxiliary = lcNum_(input, 'auxiliaryW', 'simultaneous lights, fan, controls and brake watts', 0, 100000, false) / 1000;
  var pf = lcPct_(input, 'inputPF', 'true power factor at elevator drive input (%)', false);
  var margin = lcNum_(input, 'margin', 'supply sizing margin (%)', 0, 100, false) / 100;
  var surge = lcNum_(input, 'surgePercent', 'short-duration motor demand (%)', 100, 400, false) / 100;
  var duration = lcNum_(input, 'surgeSeconds', 'required overload duration (seconds)', 1, 600, false);
  var dayEnergy = lcNum_(input, 'dailyKWh', 'daily AC energy (kWh)', 0, 100000, false);
  var coverage = lcPct_(input, 'solarCoverage', 'daily solar energy coverage (%)', true);
  var psh = lcNum_(input, 'sunHours', 'design peak sun hours/day', 0.1, 12, false);
  var yieldFactor = lcPct_(input, 'solarYield', 'PV-to-load yield factor (%)', false);
  var panelW = lcNum_(input, 'panelW', 'one panel rated watts', 1, 2000, false);
  var backupHours = lcNum_(input, 'backupHours', 'backup duration (hours)', 0.01, 168, false);
  var duty = lcPct_(input, 'backupDuty', 'motor running time during backup (%)', true);
  var inverterEta = lcPct_(input, 'inverterEfficiency', 'battery inverter efficiency (%)', false);
  var batteryEta = lcPct_(input, 'batteryEfficiency', 'battery discharge efficiency (%)', false);
  var dod = lcPct_(input, 'dod', 'usable battery depth of discharge (%)', false);
  var retained = lcPct_(input, 'retainedCapacity', 'battery end-of-life capacity (%)', false);
  var moduleV = lcNum_(input, 'moduleV', 'battery module nominal voltage (V)', 1, 1000, false);
  var minV = lcNum_(input, 'minimumV', 'minimum battery operating voltage (V)', 1, moduleV, false);
  var moduleAh = lcNum_(input, 'moduleAh', 'one battery module capacity (Ah)', 1, 100000, false);
  var moduleA = lcNum_(input, 'moduleCurrent', 'one battery module continuous discharge (A)', 0.01, 100000, false);
  var modulePeakA = lcNum_(input, 'modulePeakCurrent', 'one battery module peak discharge (A)', moduleA, 100000, false);
  var modulePeakSeconds = lcNum_(input, 'modulePeakSeconds', 'battery module peak rating duration (seconds)', 1, 3600, false);
  var parallelLimit = lcNum_(input, 'parallelLimit', 'manufacturer maximum parallel modules', 1, 1000, true);
  var motorInput = motor / (motorEta * driveEta);
  var running = motorInput + auxiliary;
  var peak = motorInput * surge + auxiliary;
  var minimumKW = running * (1 + margin);
  var minimumKVA = minimumKW / pf;
  var minimumPeakKW = peak * (1 + margin);
  var minimumPeakKVA = minimumPeakKW / pf;
  var acCurrent = minimumKVA * 1000 / (Math.sqrt(3) * voltage);
  var backupEnergy = (motorInput * duty + auxiliary) * backupHours;
  var nominalRequired = backupEnergy * (1 + margin) / (inverterEta * batteryEta * dod * retained);
  var moduleKWh = moduleV * moduleAh / 1000;
  var continuousDC = minimumKW * 1000 / (minV * inverterEta);
  var peakDC = minimumPeakKW * 1000 / (minV * inverterEta);
  var energyCount = Math.ceil(nominalRequired / moduleKWh);
  var continuousCount = Math.ceil(continuousDC / moduleA);
  var usablePeakA = duration <= modulePeakSeconds ? modulePeakA : moduleA;
  var peakCount = Math.ceil(peakDC / usablePeakA);
  var count = Math.max(1, energyCount, continuousCount, peakCount);
  var requiredPV = dayEnergy * coverage / (psh * yieldFactor);
  var panelCount = Math.ceil(requiredPV * 1000 / panelW);
  var installedPV = panelCount * panelW / 1000;
  var nominalBank = count * moduleKWh;
  var usableBankAC = nominalBank * inverterEta * batteryEta * dod * retained;
  var driveSizes = [1.5, 2.2, 3, 4, 5.5, 7.5, 11, 15, 18.5, 22, 30, 37, 45, 55, 75, 90, 110, 132, 160, 200, 250, 315, 400, 500, 630, 800, 1000];
  var driveClass = driveSizes.filter(function (v) { return v >= motor; })[0];
  var warnings = ['Use an elevator-compatible three-phase solar/battery inverter supplying the existing elevator controller. A solar pump VFD is not an interchangeable elevator drive.',
    'Verify regenerative-energy handling, supply neutral/earthing, inverter transfer time, protections and controller compatibility with the equipment suppliers.',
    'Panel quantity is an energy estimate. Series/parallel strings require panel Voc/Vmp, temperature and inverter MPPT/DC limits.',
    'Battery modules below are parallel units at the stated module voltage. Never series-connect modules unless the manufacturer explicitly supports it.'];
  if (count > parallelLimit) warnings.push('This module configuration exceeds the manufacturer parallel limit (' + parallelLimit + '). Select higher-capacity/current modules or a compatible higher-voltage system; do not use the calculated bank as-is.');
  if (duration > modulePeakSeconds) warnings.push('The required overload lasts longer than the battery peak-current rating. The module count therefore uses its continuous current limit for the peak duty.');
  if (moduleV <= 60 && continuousDC > 150) warnings.push('High DC current at this battery voltage. Review a compatible higher-voltage storage system and battery/inverter current ratings.');
  if (duty === 0) warnings.push('Zero motor running time sizes backup energy for auxiliaries only. Power ratings still allow the motor to run.');
  return { driveClassKW: driveClass, driveCurrentA: lcCeil_(amps, 2), drivePeakCurrentA: lcCeil_(amps * surge, 2),
    voltage: voltage, overloadSeconds: duration, runningKW: lcRound_(running, 3),
    inverterKW: lcCeil_(minimumKW, 3), inverterKVA: lcCeil_(minimumKVA, 3), inverterCurrentA: lcCeil_(acCurrent, 2),
    inverterPeakKW: lcCeil_(minimumPeakKW, 3), inverterPeakKVA: lcCeil_(minimumPeakKVA, 3),
    backupEnergyKWh: lcRound_(backupEnergy, 3), requiredBatteryKWh: lcRound_(nominalRequired, 3),
    moduleCount: count, moduleVoltage: moduleV, bankAh: lcRound_(count * moduleAh, 2),
    bankKWh: lcRound_(nominalBank, 3), usableACKWh: lcRound_(usableBankAC, 3),
    dcCurrentA: lcCeil_(continuousDC, 2), dcPeakCurrentA: lcCeil_(peakDC, 2),
    configurationValid: count <= parallelLimit, energyModuleCount: energyCount,
    continuousModuleCount: continuousCount, peakModuleCount: peakCount,
    pvRequiredKWp: lcRound_(requiredPV, 3), panelCount: panelCount, panelW: panelW,
    installedPVKWp: lcRound_(installedPV, 3), pvDailyKWh: lcRound_(installedPV * psh * yieldFactor, 3),
    warnings: warnings };
}


function calculateTravelTime(input) {
  var H = Number(input.height), V = Number(input.speed), a = Number(input.accDec);
  if (!(H > 0) || !(V > 0) || !(a > 0)) {
    throw new Error('Travel Height, Rated Speed and Acc/Dec must all be positive numbers.');
  }
  var t1 = V / a;
  var d1 = 0.5 * a * t1 * t1;
  var totalAccDecTime = 2 * t1;
  var totalAccDecDist = 2 * d1;
  var d2 = H - totalAccDecDist;
  var warning = null, t2, totalTime;

  if (d2 < 0) {
    // Travel is too short to reach rated speed (triangular profile)
    var t1b = Math.sqrt(H / a);
    t1 = t1b; d1 = H / 2; totalAccDecDist = H; d2 = 0; t2 = 0;
    totalAccDecTime = 2 * t1b; totalTime = 2 * t1b;
    warning = 'For this travel height the lift cannot reach rated speed; a triangular speed profile was used.';
  } else {
    t2 = d2 / V;
    totalTime = totalAccDecTime + t2;
  }
  return {
    t1: round2_(t1), accelDistance: round2_(d1),
    totalAccDecTime: round2_(totalAccDecTime), totalAccDecDist: round2_(totalAccDecDist),
    remainingDistance: round2_(d2), timeAtRatedSpeed: round2_(t2),
    totalTime: round2_(totalTime), warning: warning
  };
}
/* v2.7.5: Total Power follows the reference "Total consumed power calculation in the elevator":
   G1 motor, G2 = G1 x k2 driver, G3 = G1 x k3 brake, G4 = G1 x k4 general equipment, G5 cabin light, G6 shaft light,
   G7 machine room light, G8 sockets, G9 ventilation fans, G10 air conditioning, G11 other.
   Each line is rounded to 2 decimals (as printed) and the total is the sum of the printed lines. */
function calculatePowerAndAVR(input) {
  function num(v, def, label) {
    if (v === '' || v === null || v === undefined) return def;
    var n = Number(v);
    if (isNaN(n) || n < 0) throw new Error((label || 'All values') + ' must be zero or a positive number.');
    return n;
  }
  function kw(n) { return Math.round((n + 1e-9) * 100) / 100; }
  var motorPowerKW = Number(input.motorPowerKW);
  if (!(motorPowerKW > 0)) throw new Error('Motor Power (kW) must be a positive number.');
  // every lift has a drive (inverter), so the driver load G2 is always counted
  var k2 = num(input.k2, 0.1, 'Inverter factor k2'), k3 = num(input.k3, 0.05, 'Brake factor k3'), k4 = num(input.k4, 0.05, 'General equipment factor k4');
  var brakeW = num(input.brakeW, 0, 'Brake power (W)');
  var pf = num(input.powerFactor, 0.9, 'Power factor');
  if (!(pf > 0 && pf <= 1)) throw new Error('Power factor must be more than 0 and not more than 1.');
  var carQty = num(input.carLightQty, 0), carW = num(input.carLightW, 15);
  // v2.8.8: cabin lighting is entered as spotlights (5 W), tube lights (10 W) and panel lights (24 W); the old single cabin light line still works for saved scripts
  var spotQty = num(input.spotLightQty, 0), spotW = num(input.spotLightW, 5);
  var tubeQty = num(input.tubeLightQty, 0), tubeW = num(input.tubeLightW, 10);
  var panelQty = num(input.panelLightQty, 0), panelW = num(input.panelLightW, 24);
  var shaftQty = num(input.shaftLightQty, 0), shaftW = num(input.shaftLightW, 15);
  var mrQty = num(input.machineRoomLightQty, 0), mrW = num(input.machineRoomLightW, 15);
  var sockQty = num(input.socketQty, 0), sockW = num(input.socketW, 300);
  var carFanQty = num(input.carFanQty, 0), carFanW = num(input.carFanW, 25);
  var mrFanQty = num(input.machineRoomFanQty, 0), mrFanW = num(input.machineRoomFanW, 0);
  var acQty = num(input.acQty, 0), acW = num(input.acW, 0);
  var otherW = num(input.otherW, 0);
  var g = {
    g1: kw(motorPowerKW), g2: kw(motorPowerKW * k2), g3: brakeW > 0 ? kw(brakeW / 1000) : kw(motorPowerKW * k3), g4: kw(motorPowerKW * k4),
    g5: kw((carQty * carW + spotQty * spotW + tubeQty * tubeW + panelQty * panelW) / 1000), g6: kw(shaftQty * shaftW / 1000), g7: kw(mrQty * mrW / 1000), g8: kw(sockQty * sockW / 1000),
    g9: kw((carFanQty * carFanW + mrFanQty * mrFanW) / 1000), g10: kw(acQty * acW / 1000), g11: kw(otherW / 1000)
  };
  var total = kw(g.g1 + g.g2 + g.g3 + g.g4 + g.g5 + g.g6 + g.g7 + g.g8 + g.g9 + g.g10 + g.g11);
  // Generator: the inverter limits the motor current to 150 %, so the motor and inverter count 1.5 times; every other load counts once.
  // The sum is divided by the power factor (default 0.9) and shown as the next whole kVA up.
  var peakRaw = (g.g1 + g.g2) * 1.5 + (g.g3 + g.g4 + g.g5 + g.g6 + g.g7 + g.g8 + g.g9 + g.g10 + g.g11);
  var peakKW = kw(peakRaw);
  var suggestGenerator = Math.ceil(peakRaw / pf - 1e-9);
  return {
    g1: g.g1, g2: g.g2, g3: g.g3, g4: g.g4, g5: g.g5, g6: g.g6, g7: g.g7, g8: g.g8, g9: g.g9, g10: g.g10, g11: g.g11,
    carFanKW: kw(carFanQty * carFanW / 1000), machineRoomFanKW: kw(mrFanQty * mrFanW / 1000),
    totalPowerKW: total, brakeFromNameplate: brakeW > 0, peakKW: peakKW, powerFactor: pf, suggestGeneratorKVA: suggestGenerator
  };
}
/* v2.7.5: Traffic calculation (ISO 8100-32 up-peak method) as in the reference "Traffic calculation" */
var TRAFFIC_BUILDINGS = {'Office': {min: 12, max: 30}, 'Hotel': {min: 12, max: 40}, 'Residence': {min: 6, max: 60}};
var TRAFFIC_LOAD_FACTOR = [[300, 83], [400, 82], [450, 82], [630, 79], [750, 76], [800, 76], [1000, 70], [1200, 69], [1500, 66], [1600, 64], [2000, 62], [2500, 58]];
var TRAFFIC_TRANSFER = [[900, 1.1], [1000, 1.0], [1100, 1.0], [1200, 0.9]];
function trafficTable_(table, x) {
  var best = table[0], d = Infinity;
  for (var i = 0; i < table.length; i++) { var k = Math.abs(table[i][0] - x); if (k < d) { d = k; best = table[i]; } }
  return best[1];
}
function calculateTraffic(input) {
  function pos(v, label, whole) {
    var n = Number(v);
    if (!(n > 0) || (whole && Math.floor(n) !== n)) throw new Error(label + ' must be a positive' + (whole ? ' whole' : '') + ' number.');
    return n;
  }
  function nonneg(v, def, label) {
    if (v === '' || v === null || v === undefined) return def;
    var n = Number(v);
    if (isNaN(n) || n < 0) throw new Error(label + ' must be zero or a positive number.');
    return n;
  }
  var building = String(input.building || 'Residence');
  if (!TRAFFIC_BUILDINGS[building]) throw new Error('Choose the building type.');
  var N = pos(input.floors, 'Number of floors served', true);
  var Np = pos(input.peoplePerFloor, 'Number of people on the floor');
  var Q = pos(input.load, 'Actual load (kg)');
  var V = pos(input.speed, 'Cabin speed (m/s)');
  var D = pos(input.travel, 'Travel distance to the highest serviced floor (m)');
  var L = pos(input.lifts, 'Number of elevators in the group', true);
  var SO = pos(input.doorWidth, 'Door width (mm)');
  var Vo = pos(input.doorOpenSpeed, 'Door opening speed (m/s)');
  var Vc = pos(input.doorCloseSpeed, 'Door closing speed (m/s)');
  var an = pos(input.accel, 'Acceleration (m/s²)');
  var tpre = nonneg(input.preOpen, 0, 'Pre-opening door time');
  var coef = /cent(er|re)/i.test(String(input.doorType)) ? 2 : 1;   // centre opening doors open from two sides (2); telescopic / side opening (1)
  var tsd = nonneg(input.startDelay, 0.6, 'Delay after the door is closed');
  var mp = nonneg(input.passengerMass, 75, 'Standard passenger mass');
  if (!(mp > 0)) throw new Error('Standard passenger mass must be positive.');
  var tcd = nonneg(input.doorDelay, 2, 'Delay before the door closes');
  var F = trafficTable_(TRAFFIC_LOAD_FACTOR, Q);
  var tp = trafficTable_(TRAFFIC_TRANSFER, SO);
  var U = N * Np;
  var df = D / N;
  var Pcalc = (Q / mp) * (F / 100);
  var sum = 0; for (var i = 1; i <= N - 1; i++) sum += Math.pow(i / N, Pcalc);
  var H = N - sum;
  var S = N * (1 - Math.pow(1 - 1 / N, Pcalc));
  var tv = df / V;
  var k = coef;
  var tc = (SO / 1000) / (Vc * k);
  var to = (SO / 1000) / (Vo * k);
  // time to run one floor distance: with or without reaching rated speed
  var m = df / 2, Vx = Math.sqrt(2 * m * an), tf, reached = Vx > V, t1, m1, m2, t2;
  if (reached) {
    t1 = V / an; m1 = (V * t1) / 2; m2 = df - 2 * m1; t2 = m2 / V; tf = 2 * t1 + t2;
  } else {
    tf = 2 * Vx / an;
  }
  var ts = tc + tsd + tf - tpre + to + tcd - tv;
  var trt = 2 * H * tv + (S + 1) * ts + 2 * Pcalc * tp;
  var Ch1 = (300 / trt) * Pcalc;
  var Ch = Ch1 * L;
  var pctCh = (Ch / U) * 100;
  var tint = trt / L;
  var rule = TRAFFIC_BUILDINGS[building];
  var okCapacity = pctCh >= rule.min, okWait = tint <= rule.max;
  return {
    totalPeople: U, avgFloorDistance: round2_(df), runTimeToTop: round2_(D / V), occupancy: F,
    passengersPerTrip: round2_(Pcalc), highestReturnFloor: round2_(H), stops: round2_(S), timeBetweenStops: round2_(tv),
    stopTime: round2_(ts), doorClose: round2_(tc), doorOpen: round2_(to), startDelay: tsd, floorRunTime: round2_(tf), reachedRatedSpeed: reached,
    transferTime: tp, roundTrip: round2_(trt), fiveMinuteOne: round2_(Ch1), fiveMinuteGroup: round2_(Ch), fiveMinutePercent: round2_(pctCh),
    interval: round2_(tint), minPercent: rule.min, maxInterval: rule.max, okCapacity: okCapacity, okInterval: okWait, pass: okCapacity && okWait
  };
}
function calculateMotorPower(input) {
  var rpm = Number(input.ratedRpm), torque = Number(input.torque);
  if (!(rpm > 0)) throw new Error('Rated RPM must be a positive number.');
  if (!(torque > 0)) throw new Error('Torque must be a positive number.');
  var kw = torque * rpm / 9550;
  var out = { motorPowerKW: round2_(kw), calculatedKW: round4_(kw) };
  /* v2.7.5: compare with the kW written on the nameplate, so a customer can see the plate is genuine */
  var plate = input.nameplateKW === '' || input.nameplateKW == null ? NaN : Number(input.nameplateKW);
  if (input.nameplateKW !== '' && input.nameplateKW != null) {
    if (!(plate > 0)) throw new Error('Nameplate kW must be a positive number.');
    var diff = (kw - plate) / plate * 100;
    out.nameplateKW = plate; out.differencePercent = round2_(diff);
    out.verdict = Math.abs(diff) <= 2 ? 'match' : Math.abs(diff) <= 5 ? 'close' : 'differs';
  }
  /* synchronous (gearless) motor: rpm = 120 x frequency / poles */
  var f = input.frequency === '' || input.frequency == null ? NaN : Number(input.frequency);
  var poles = input.poles === '' || input.poles == null ? NaN : Number(input.poles);
  if ((input.frequency !== '' && input.frequency != null) || (input.poles !== '' && input.poles != null)) {
    if (!(f > 0) || !(poles > 0) || Math.floor(poles) !== poles || poles % 2) throw new Error('Frequency must be positive and poles an even whole number.');
    var sync = 120 * f / poles;
    out.syncRpm = round2_(sync); out.rpmDifferencePercent = round2_((rpm - sync) / sync * 100);
  }
  return out;
}
var calculators={calculateSpeedSlip:lcSpeed_,calculateEnergyBill:lcEnergy_,calculateSolarSizing:lcSolar_,calculateTravelTime:calculateTravelTime,calculatePowerAndAVR:calculatePowerAndAVR,calculateMotorPower:calculateMotorPower,calculateTraffic:calculateTraffic};
var publicActions=['login','register','ping'];
var userActions=['getSession','refreshIndex','getComponentDetails','changePassword','logAction'];
var adminActions=['adminListUsers','adminUpdateUser','adminResetPassword','adminGetComponents','adminSaveComponent','adminDeleteComponent','adminStats'];
function roles(scope){return scope==='admin'?['Super Admin']:scope==='read'?['Super Admin','R&I']:['Super Admin','R&I','User'];}
function allowed(action){if(typeof AccessCore!=='undefined'&&AccessCore.apiAllowed(action))return true;if(typeof TroubleCore!=='undefined'&&TroubleCore.allowed(action))return true;return publicActions.concat(userActions,adminActions,Object.keys(calculators),['saveEngineeringRecord','listEngineeringRecords']).indexOf(action)>=0;}
function can(role,action,actor){if(typeof AccessCore!=='undefined'){if(!actor&&typeof SESSION!=='undefined'&&SESSION&&SESSION.role===role)actor=SESSION;return allowed(action)&&AccessCore.apiCan(actor||{role:role,status:'Approved',permissions:[]},action);}if(typeof TroubleCore!=='undefined'&&TroubleCore.allowed(action))return TroubleCore.can(role,action);if(!allowed(action))return false;if(publicActions.indexOf(action)>=0)return true;if(adminActions.indexOf(action)>=0)return role==='Admin';if(calculators[action]||action==='saveEngineeringRecord'||action==='listEngineeringRecords')return roles('calculate').indexOf(role)>=0;return ['Admin','Full','Selection'].indexOf(role)>=0;}
function calculate(action,input){if(!calculators[action])throw new Error('Unknown calculator.');return calculators[action](input);}
function record(data){if(!data||data.version!==1||!/^[-a-zA-Z0-9]{12,100}$/.test(String(data.id||'')))throw new Error('Invalid record ID/version.');if(!calculators[data.action])throw new Error('Invalid calculation record.');var result=calculate(data.action,data.inputs);var date=new Date(data.createdAt);if(isNaN(date.getTime()))throw new Error('Invalid record date.');return {version:1,id:String(data.id),action:data.action,inputs:data.inputs,result:result,note:String(data.note||'').slice(0,500),createdAt:date.toISOString()};}
var SECTIONS=['Sales','R&I Electrical','R&I Mechanical','Production','QM','Installation','Commissioning','After Sales','SCM','Dispatch','Process','Business Planning & Development','Factory Maintenance'];
function registration(name,email,password,employeeId,section){name=String(name||'').trim().replace(/^[=+\-@\s]+/,'');email=String(email||'').trim().toLowerCase();password=String(password||'');employeeId=String(employeeId||'').trim();section=String(section||'').trim();if(!name)throw new Error('Please enter your name.');if(name.length>120)throw new Error('Name is too long.');if(!/^[A-Za-z0-9][A-Za-z0-9 ./_-]{0,29}$/.test(employeeId))throw new Error('Please enter your ID (letters or digits, up to 30).');if(SECTIONS.indexOf(section)<0)throw new Error('Please choose your section.');if(!/^[A-Za-z0-9][^\s@]*@[^\s@]+\.[^\s@]+$/.test(email))throw new Error('Please enter a valid email address.');if(password.length<8)throw new Error('Password must be at least 8 characters.');return {name:name,email:email,password:password,employeeId:employeeId,section:section};}
function scalar(v){var s=String(v===null||v===undefined?'':v).trim();if(s==='')return '';if(/^-?\d+(\.\d+)?$/.test(s))return Number(s);return /^[=+@]/.test(s)?"'"+s:s;}
function component(values,n){if(!Array.isArray(values)||values.length!==n)throw new Error('Component column count mismatch.');var clean=values.map(scalar);for(var i=0;i<4;i++)if(clean[i]==='')throw new Error('Capacity, speed, usage and roping are required.');if(!(Number(clean[0])>0)||!(Number(clean[1])>0))throw new Error('Capacity and speed must be positive.');return clean;}
function backendURL(url){return /^https:\/\/script\.google\.com\/macros\/s\/[^/]+\/exec(?:\?.*)?$/.test(String(url||''));}
function csv(rows){return rows.map(function(row){return row.map(function(value){var s=String(value==null?'':value);if(typeof value!=='number'&&/^[=+@-]/.test(s))s="'"+s;return '"'+s.replace(/"/g,'""')+'"';}).join(',');}).join('\r\n');}
return {categories:[
  {
    title: '1. Selected Motor Data',
    fields: [
      ['Motor brand', 'Motor Brand'],
      ['Motor Model', 'Motor Model'],
      ['Motor Type', 'Motor Type'],
      ['Motor Power (KW)', 'Motor Power (kW)'],
      ['Motor Rated (A)', 'Motor Rated Current (A)'],
      ['Traction Sheave Dia (mm)', 'Traction Sheave Diameter (mm)'],
      ['Speed (m/s)', 'Speed (m/s)'],
      ['Rope Dia (mm)', 'Rope Diameter (mm)'],
      ['Rope Num', 'Rope Number'],
      ['Usage Type', 'Usage Type']
    ]
  },
  {
    title: '2. Recommended MOT Control System',
    fields: [
      ['Recommended ARKEL Controller KW', 'Controller Power (kW)'],
      ['Recommended ARKEL Controller Amp', 'Controller Current (A)'],
      ['Brake Resistor for ARKEL', 'Brake Resistor'],
      ['UPS for ARKEL', 'UPS (VA)']
    ]
  },
  {
    title: '3. Recommended NICE3000+ Control System',
    fields: [
      ['Recommended NICE3000+ Controller KW', 'Controller Power (kW)'],
      ['Recommended NICE3000+ Controller Amp', 'Controller Current (A)'],
      ['Brake Resistor for NICE3000+', 'Brake Resistor'],
      ['ARD For NICE3000+', 'ARD (A)']
    ]
  },
  {
    title: '4. Power Supply Recommendation',
    fields: [
      ['Recommended AVR', 'Recommended AVR Rating (KVA)'],
      ['Main Power Cable (RM)', 'Main Power Cable Size (RM)'],
      ['SDB main breaker', 'SDB Main Breaker Rating (A)']
    ]
  }
],version:1,sections:SECTIONS,registration:registration,allowed:allowed,can:can,roles:roles,calculate:calculate,record:record,scalar:scalar,component:component,backendURL:backendURL,csv:csv};
});
