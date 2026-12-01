const test=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm');
const core=require('../shared/logic.js');
test('shared module is identical in backend/browser',()=>{assert.equal(fs.readFileSync('shared/logic.js','utf8'),fs.readFileSync('dist/logic.js','utf8'));});
test('gearless has no slip and uses mm',()=>{const r=core.calculate('calculateSpeedSlip',{motorType:'Gearless',diameter:240,ratedRpm:168,roping:2});assert.equal(r.carSpeed,1.0556);assert.equal(r.slipFrequency,null);});
test('geared frequency and roping are correct',()=>{const r=core.calculate('calculateSpeedSlip',{motorType:'Geared',diameter:700,ratedRpm:1750,roping:2,gearA:61,gearB:2,frequency:60,poles:4});assert.equal(r.syncRpm,1800);assert.equal(r.slipFrequency,1.6667);});
test('registration validation and component shape',()=>{assert.throws(()=>core.registration('','bad','short'));assert.equal(core.registration('Team',' X@example.test ','12345678','T-1','Sales').email,'x@example.test');assert.throws(()=>core.registration('Team','x@example.test','12345678'),/ID/);assert.throws(()=>core.component([0,1,'MR','2:1'],4));assert.equal(core.scalar('=IMPORTXML(1)'),"'=IMPORTXML(1)");});
test('record recomputes untrusted client results',()=>{const r=core.record({version:1,id:'test-record-1234',action:'calculateMotorPower',inputs:{ratedRpm:1465,torque:192},result:{motorPowerKW:999},createdAt:new Date().toISOString()});assert.equal(r.result.motorPowerKW,29.45);});
test('CSV injection and backend URL checks',()=>{assert.ok(core.csv([['=1+1']]).includes("'=1+1"));assert.ok(!core.backendURL('http://evil.test'));assert.ok(core.backendURL('https://script.google.com/macros/s/demo/exec'));});
test('Total Power follows the reference calculation (G1 to G11); generator = (G1+G2) x 1.5 + rest, / power factor, rounded up',()=>{
 // reference: motor 11.3 kW, inverter 0.1, brake 0.05, equipment 0.05, 4 cabin + 13 shaft lights of 15 W, 2 sockets of 300 W, 1 kW ventilation = 15.43 kW
 const r=core.calculate('calculatePowerAndAVR',{motorPowerKW:11.3,k2:.1,k3:.05,k4:.05,carLightQty:4,carLightW:15,shaftLightQty:13,shaftLightW:15,socketQty:2,socketW:300,carFanQty:0,machineRoomFanQty:1,machineRoomFanW:1000});
 assert.deepEqual([r.g1,r.g2,r.g3,r.g4,r.g5,r.g6,r.g7,r.g8,r.g9,r.g10,r.g11],[11.3,1.13,.57,.57,.06,.2,0,.6,1,0,0]);
 assert.equal(r.totalPowerKW,15.43);
 // the inverter is always counted; (11.3+1.13) x 1.5 + 3.00 = 21.645 kW; / 0.9 = 24.05 -> 25 kVA
 assert.equal(r.peakKW,21.65);assert.equal(r.powerFactor,.9);assert.equal(r.suggestGeneratorKVA,25);
 // power factor can be changed: / 1 = 21.645 -> 22 kVA
 assert.equal(core.calculate('calculatePowerAndAVR',{motorPowerKW:11.3,carLightQty:4,shaftLightQty:13,socketQty:2,machineRoomFanQty:1,machineRoomFanW:1000,powerFactor:1}).suggestGeneratorKVA,22);
 // brake watt from the nameplate replaces the k3 estimate; machine room light (G7) is counted
 const n=core.calculate('calculatePowerAndAVR',{motorPowerKW:10,brakeW:80,machineRoomLightQty:2,machineRoomLightW:20,acQty:1,acW:1500,otherW:200});
 assert.equal(n.g2,1);assert.equal(n.g3,.08);assert.equal(n.brakeFromNameplate,true);assert.equal(n.g7,.04);assert.equal(n.g10,1.5);assert.equal(n.g11,.2);assert.equal(n.totalPowerKW,13.32);
 assert.throws(()=>core.calculate('calculatePowerAndAVR',{motorPowerKW:0}),/Motor Power/);
 assert.throws(()=>core.calculate('calculatePowerAndAVR',{motorPowerKW:5,k2:-1}),/Inverter factor/);
 assert.throws(()=>core.calculate('calculatePowerAndAVR',{motorPowerKW:5,powerFactor:1.2}),/Power factor/);
 assert.throws(()=>core.calculate('calculatePowerAndAVR',{motorPowerKW:5,powerFactor:0}),/Power factor/);
});
test('Traffic Calculation reproduces the reference (ISO 8100-32) and judges pass or fail',()=>{
 const input={building:'Residence',floors:10,peoplePerFloor:16,load:800,speed:1.6,travel:29,lifts:2,doorType:'Telescope',doorWidth:900,preOpen:0,doorOpenSpeed:.4,doorCloseSpeed:.33,accel:1};
 const r=core.calculate('calculateTraffic',input);
 assert.equal(r.totalPeople,160);assert.equal(r.avgFloorDistance,2.9);assert.equal(r.occupancy,76);assert.equal(r.passengersPerTrip,8.11);
 assert.equal(r.highestReturnFloor,9.33);assert.equal(r.stops,5.74);assert.equal(r.timeBetweenStops,1.81);assert.equal(r.doorClose,2.73);assert.equal(r.doorOpen,2.25);
 assert.equal(r.floorRunTime,3.41);assert.equal(r.stopTime,9.18);assert.equal(r.roundTrip,113.56);assert.equal(r.fiveMinuteOne,21.42);assert.equal(r.fiveMinuteGroup,42.83);
 assert.equal(r.fiveMinutePercent,26.77);assert.equal(r.interval,56.78);assert.equal(r.pass,true);assert.equal(r.minPercent,6);assert.equal(r.maxInterval,60);
 // an office needs at least 12 % and at most 30 s: the same building fails there
 const office=core.calculate('calculateTraffic',{...input,building:'Office'});
 assert.equal(office.okCapacity,true);assert.equal(office.okInterval,false);assert.equal(office.pass,false);
 // centre opening doors are faster (both leaves move)
 assert.ok(core.calculate('calculateTraffic',{...input,doorType:'Centre opening'}).doorClose<r.doorClose);
 // a very short floor distance: rated speed is not reached
 assert.equal(core.calculate('calculateTraffic',{...input,travel:10,floors:10,speed:2.5}).reachedRatedSpeed,false);
 assert.throws(()=>core.calculate('calculateTraffic',{...input,floors:2.5}),/whole number/);
 assert.throws(()=>core.calculate('calculateTraffic',{...input,building:'Shop'}),/building type/);
 assert.throws(()=>core.calculate('calculateTraffic',{...input,lifts:0}),/group/);
});
test('Motor Power justification checks the nameplate kW (Ziehl-Abegg SM500.16AL-B-24: 6.4 kW, 640 Nm, 95 rpm, 24 poles, 19 Hz)',()=>{
 const r=core.calculate('calculateMotorPower',{ratedRpm:95,torque:640,nameplateKW:6.4,frequency:19,poles:24});
 assert.equal(r.motorPowerKW,6.37);assert.equal(r.verdict,'match');assert.equal(r.syncRpm,95);assert.equal(r.rpmDifferencePercent,0);
 assert.equal(core.calculate('calculateMotorPower',{ratedRpm:95,torque:640,nameplateKW:6.6}).verdict,'close');
 assert.equal(core.calculate('calculateMotorPower',{ratedRpm:95,torque:640,nameplateKW:8}).verdict,'differs');
 assert.equal(core.calculate('calculateMotorPower',{ratedRpm:1465,torque:192}).nameplateKW,undefined);
 assert.throws(()=>core.calculate('calculateMotorPower',{ratedRpm:95,torque:640,frequency:19,poles:23}),/even whole number/);
});
test('component adapter preserves input and selected report mapping',()=>{const c={};vm.createContext(c);vm.runInContext(fs.readFileSync('web/component-core.js','utf8'),c);const source=JSON.parse(fs.readFileSync('data/component-source.json','utf8'));const snap=c.componentSnapshot({headers:source.headers,records:source.records.map(r=>({sheetRow:r.id,values:r.values}))});assert.equal(snap.index.length,77);assert.equal(snap.componentDetails[3].inputs.capacity,450);assert.equal(snap.componentDetails[3].categories[0].items.find(i=>i.label==='Motor Power (kW)').value,'3.9');});
test('v2.8.8: cabin lighting = spotlights (5 W) + tube lights (10 W) + panel lights (24 W), watts editable',()=>{
 const r=core.calculate('calculatePowerAndAVR',{motorPowerKW:10,spotLightQty:6,tubeLightQty:2,panelLightQty:1});
 // 6x5 + 2x10 + 1x24 = 74 W
 assert.equal(r.g5,.07);
 const e=core.calculate('calculatePowerAndAVR',{motorPowerKW:10,spotLightQty:10,spotLightW:8,panelLightQty:2,panelLightW:30});
 assert.equal(e.g5,.14);
 // the old single cabin light line still adds on
 assert.equal(core.calculate('calculatePowerAndAVR',{motorPowerKW:10,carLightQty:4,carLightW:15,tubeLightQty:1}).g5,.07);
});
