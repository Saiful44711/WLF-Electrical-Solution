(function(root,factory){var api=factory();if(typeof module==='object'&&module.exports)module.exports=api;root.AccessCore=api;})(typeof globalThis!=='undefined'?globalThis:this,function(){
'use strict';
var supportTitles={
 commissioning:'Commissioning Team Support Request', aftersales:'After Sales Team Support Request',
 production:'Production Team Support Request', maintenance:'Factory Maintenance Team Support Request',
 qc:'QC Team Support Request', installation:'Installation Team Support Request',
 sales:'Sales Team Support Request'
};
var categories=Object.keys(supportTitles),roles=['Super Admin','R&I','User'];
/* v2.9.0: Solved, Cancelled (Sales) and Under Observation are not counted as unsolved; Hold is (Sales only) */
var closedStatuses=['Solved','Not Solved','Cancelled','Under Observation'];
function isClosed(status){return closedStatuses.indexOf(status)>=0;}
var sections=['Sales','R&I Electrical','R&I Mechanical','Production','QM','Installation','Commissioning','After Sales','SCM','Dispatch','Process','Business Planning & Development','Factory Maintenance'];
var teamSections={commissioning:'Commissioning',aftersales:'After Sales',installation:'Installation',production:'Production',qc:'QM',maintenance:'Factory Maintenance',sales:'Sales'};
function roleFor(section){return section==='R&I Electrical'||section==='R&I Mechanical'?'R&I':'User';}
function label(u){if(!u)return '';var n=u.name||u.email||'';return u.empId?n+' ('+u.empId+')':n;}
var calculators={calculateTravelTime:'calc:travel',calculatePowerAndAVR:'calc:power',calculateSpeedSlip:'calc:speed',calculateMotorPower:'calc:motor',calculateTraffic:'calc:traffic',calculateEnergyBill:'calc:energy',calculateSolarSizing:'calc:solar'};
function superUser(u){return !!u&&u.status==='Approved'&&u.role==='Super Admin';}
function approved(u){return !!u&&u.status==='Approved'&&roles.indexOf(u.role)>=0;}
function read(u,key){
 if(!approved(u))return false;
 return superUser(u)||(u.permissions||[]).includes(key);
}
function operate(u,key){return approved(u)&&(key.slice(-8)===':request'?(u.role==='User'&&read(u,key)||superUser(u)):key.slice(-7)===':handle'?u.role==='R&I':superUser(u));}
function damageAccess(u,option,team){
 if(!approved(u)||u.damageDemand!==true)return false;
 var permissions=u.permissions||[];
 // v2.5.2: Receive is given per team (damage:receive:<team>); without a team: any team
 if(option==='receive')return damageAccess(u,'demand')&&(superUser(u)||(team?permissions.includes('damage:receive:'+team):permissions.some(function(k){return k.indexOf('damage:receive:')===0;})));
 return superUser(u)||permissions.includes('damage:'+option);
}
/* v2.9.2: damage item steps and the Damage Repair / Damage Waste pages, each tick given by the Super Admin */
function damageFlow(u,key){if(!approved(u))return false;if(superUser(u))return true;var p=u.permissions||[];
 if(key==='repair:view')return ['damage:repair:view','damage:repair','damage:store','damage:waste'].some(function(k){return p.indexOf(k)>=0;});
 if(key==='waste:view')return p.indexOf('damage:waste:view')>=0||p.indexOf('damage:waste')>=0||p.indexOf('damage:wastedone')>=0;
 if(key==='undo')return false;
 return p.indexOf('damage:'+key)>=0;}
/* v2.7.4: the Hardware Catalogue page is for the Super Admin only; other users still read it inside QMS and Damage Demand */
function catalogueAccess(u){return approved(u)&&superUser(u);}
function catalogueRead(u){return approved(u)&&(superUser(u)||u.role==='R&I'||['qms:components','qms:view','damage:demand'].some(function(k){return (u.permissions||[]).includes(k);}));}
function workspaceAccess(u,key){return approved(u)&&u.workspaceUpdate===true&&(superUser(u)||(u.permissions||[]).includes(key));}
function categoryRead(u,c){return categories.indexOf(c)>=0&&['request','handle','senior','status','report'].some(function(k){return read(u,'support:'+c+':'+k);});}
/* v2.9.1: section ticks. Status: see every request of the section as cards (cards only). Report: download the filtered section report. */
function statusTick(u,c){return approved(u)&&categories.indexOf(c)>=0&&read(u,'support:'+c+':status');}
function reportTick(u,c){return approved(u)&&categories.indexOf(c)>=0&&read(u,'support:'+c+':report');}
function reportAccess(u,c){return canReport(u)||(approved(u)&&u.role==='User'&&reportTick(u,c));}
function statusView(u,c){return approved(u)&&u.role==='User'&&statusTick(u,c);}
function handler(u,c){return approved(u)&&u.role==='R&I'&&categories.indexOf(c)>=0&&((u.permissions||[]).includes('support:'+c+':request')||(u.teams||[]).includes(c));}
function canReport(u){return approved(u)&&['Super Admin','R&I'].indexOf(u.role)>=0;}
function usageAccess(u){return approved(u)&&(superUser(u)||(u.permissions||[]).includes('usage:dashboard'));}
/* v2.7.4: the Component change log lives in Components Data; the Super Admin gives it per user (components:log) */
function componentLogAccess(u){return approved(u)&&(superUser(u)||(u.permissions||[]).includes('components:log'));}
/* v2.7.4: the Hardware Catalogue change log is given per user by the Super Admin (catalogue:log) */
function catalogueLogAccess(u){return approved(u)&&(superUser(u)||(u.permissions||[]).includes('catalogue:log'));}
/* v2.7.4: Announcement is given per user by the Super Admin (announcements:manage) */
function announcementAccess(u){return approved(u)&&(superUser(u)||(u.permissions||[]).includes('announcements:manage'));}
function visible(u,t){return !t.deletedAt&&categoryRead(u,t.category)&&(superUser(u)||handler(u,t.category)||t.createdBy===u.email);}
function reference(t){
 if(t.reference)return t.reference;
 var values=t.values||{},schema=t.formSchema||{},fields=schema.fields||[],liftField=fields.find(function(f){return f.id==='field_1369800003'||/^(project\s*)?lift\s*id$/i.test(f.label||'');}),dateField=fields.find(function(f){return f.id==='submitted_date';})||fields.find(function(f){return f.id==='field_2064608726'||/^(submitted date|date|date of incident)$/i.test(f.label||'');});
 var lift=String(values[liftField?liftField.id:'field_1369800003']||'').trim(),date=String(values[dateField?dateField.id:'field_2064608726']||'').trim();
 if(!lift||!/^\d{4}-\d{2}-\d{2}$/.test(date))return t.id;
 return (t.category==='commissioning'?'TCS-':'TAS-')+lift+'-'+date.replace(/-/g,'');
}
function unresolvedCount(tickets,user,category){return tickets.filter(function(t){return !isClosed(t.status)&&visible(user,t)&&(!category||t.category===category);}).length;}
function pendingCount(tickets,user,category){return tickets.filter(function(t){return t.status==='Pending'&&visible(user,t)&&(!category||t.category===category);}).length;}
function clean(v,n){var s=String(v==null?'':v).trim();if(s.length>n)throw Error('Text is too long.');return s;}
function validateForm(schema,values){
 var result={};schema.fields.forEach(function(f){var v=f.type==='multi'?(Array.isArray(values[f.id])?values[f.id].map(function(x){return clean(x,300);}):[]):clean(values[f.id],4000);if(f.required&&(!v||Array.isArray(v)&&!v.length))throw Error('Required: '+f.label);if(f.options.length){var opts=Array.isArray(v)?v:[v];if(opts.some(function(o){return o&&f.options.indexOf(o)<0;}))throw Error('Invalid choice: '+f.label);}if(f.type==='date'&&v){var d=new Date(v+'T00:00:00Z');if(!/^\d{4}-\d{2}-\d{2}$/.test(v)||isNaN(d)||d.toISOString().slice(0,10)!==v)throw Error('Invalid date.');}result[f.id]=v;});return result;
}
function transition(ticket,action,actor,payload,users,now){
 if(!visible(actor,ticket)||!handler(actor,ticket.category))throw Error('You do not have permission to process this request.');
 if(Number(payload.revision)!==ticket.revision)throw Error('CONFLICT: Request changed. Refresh and review.');
 var t=JSON.parse(JSON.stringify(ticket)),comment=clean(payload.comment,6000),to=null;
 if(t.status==='Solved')throw Error('Solved requests are closed.');
 if(action==='receive'){
  if(!(t.status==='Pending'&&(!t.assignedTo||t.assignedTo===actor.email))&&!(['Forwarded','Not Solved'].indexOf(t.status)>=0&&t.assignedTo===actor.email))throw Error('This request is already assigned.');
  t.status='Received';t.assignedTo=actor.email;
 }else{
  if(t.status!=='Received')throw Error('Receive this request before recording a solution or forwarding it.');
  if(t.assignedTo!==actor.email)throw Error('Only the assigned R&I user can update this request.');
  if(!comment&&action!=='pending')throw Error(action==='solve'?'Describe the solution before marking solved.':action==='notSolved'?'Explain why the request could not be solved.':'Add a comment before forwarding.');
  if(action==='solve'){t.status='Solved';t.solution=comment;t.solvedBy=actor.email;t.solvedAt=now;}
  else if(action==='forward'){
   to=users.find(function(u){return u.email===payload.to&&u.email!==actor.email&&handler(u,t.category);});
   if(!to)throw Error('Select another approved R&I user.');
   t.status='Forwarded';t.assignedTo=to.email;
  }else if(action==='notSolved'){t.status='Not Solved';t.notSolvedBy=actor.email;t.notSolvedAt=now;}
  else if(action==='pending'){t.status='Pending';if(!comment)comment='Kept pending by assigned R&I user.';}
  else throw Error('Unknown request action.');
 }
 t.revision++;t.updatedAt=now;t.history.push({at:now,actor:actor.email,action:action,comment:comment,to:to?to.email:t.assignedTo});return t;
}
function dateKey(value){if(!value)return '';var d=new Date(value);if(isNaN(d))return '';var p=new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Dhaka',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(d),o={};p.forEach(function(x){o[x.type]=x.value;});return o.year+'-'+o.month+'-'+o.day;}
function filterTickets(tickets,f){f=f||{};return tickets.filter(function(t){var date=dateKey(f.dateBasis==='solved'?t.solvedAt:t.createdAt);return !t.deletedAt&&(!f.category||t.category===f.category)&&(!f.status||t.status===f.status)&&(!f.assignee||t.assignedTo===f.assignee)&&(!f.engineer||((f.status==='Solved'||f.dateBasis==='solved')?t.solvedBy===f.engineer:t.assignedTo===f.engineer||t.solvedBy===f.engineer||(t.history||[]).some(function(ev){return ev.actor===f.engineer&&['receive','solve','forward','notSolved','pending'].indexOf(ev.action)>=0;})))&&(!f.controller||(t.controller||[]).some(function(x){return x.toLowerCase()===f.controller.toLowerCase();}))&&(!f.sub||(t.sub||[]).some(function(x){return x.toLowerCase()===f.sub.toLowerCase();}))&&(!f.area||String((t.values||{}).area||'').trim().toLowerCase()===String(f.area).trim().toLowerCase())&&(!f.from||date>=f.from)&&(!f.to||date<=f.to)&&(!f.query||(reference(t)+' '+t.id+' '+Object.values(t.values||{}).join(' ')+' '+(t.solution||'')).toLowerCase().indexOf(f.query.toLowerCase())>=0);});}
function performance(tickets,users){return users.filter(function(u){return u.role==='R&I';}).map(function(u){function count(fn){return tickets.filter(fn).length;}return {email:u.email,name:u.name,received:count(function(t){return t.history.some(function(ev){return ev.actor===u.email&&ev.action==='receive';});}),solved:count(function(t){return t.status==='Solved'&&t.solvedBy===u.email;}),notSolved:count(function(t){return t.status==='Not Solved'&&t.notSolvedBy===u.email;}),pending:count(function(t){return t.status==='Pending'&&t.assignedTo===u.email;}),inProgress:count(function(t){return t.status==='Received'&&t.assignedTo===u.email;}),forwarded:count(function(t){return t.history.some(function(ev){return ev.actor===u.email&&ev.action==='forward';});})};});}
/* v2.5.4: Supplier Claim permissions are given one by one by the Super Admin */
function supplierAccess(u,option){if(!approved(u))return false;if(superUser(u))return true;var perms=u.permissions||[];if(option==='view')return perms.indexOf('supplier:view')>=0||perms.indexOf('supplier:receive')>=0;return perms.indexOf('supplier:'+option)>=0;}
var liveActions=['adminDataUsage','adminExportData','adminImportData','adminImportComponents','getDocuments','saveDocumentCategory','deleteDocumentCategory','saveDocument','deleteDocument','saveDocumentFolder','deleteDocumentFolder','getDashboardSupport','getAppContext','listAppUsers','saveAppUserAccess','resetAppUserPassword','getSupportWorkspace','getSupportRequest','getSupportSummary','getSupportReport','getSupportCards','createSupportRequest','transitionSupportRequest','editSupportRequest','deleteSupportRequest','saveSupportSchema','getTroubleshootingSummary','getRiCategories','getRiEntries','saveRiCategory','setRiCategoryActive','saveRiEntry','deleteRiEntry','getRiProjects','saveRiProject','deleteRiProject','setRiProjectHidden','getRiDashboard',
 'createDamageDemand','getDamageDemands','getDamageDemand','getDamageDashboard','getDamageReport','receiveDamageDemand','deleteDamageDemand','damageItemStep','undoDamageItem','undoDamageReceive','getDamageFlow','getDamageFlowReport',
 'getMyWorkspaceProfile','getReturnedToMe','lookupSupportQmsLift','getSupportActivity','getSupportOverview','getOnlinePresence','getWorkspaceDashboard','getWorkspaceReport','getAdminPanel','getAdminSeries','getAdminInsights','logClientError','getLiftHistory','getRepeatLifts','setRequestTest','getDamageQuality','getDbSize','getAdminLog','getClientErrors','clearClientErrors','getQmsComponents','saveQmsComponent','getCatalogue','saveCatalogueRow','deleteCatalogueRow','newCatalogueModel','renameCatalogueModel','deleteCatalogueModel','importCatalogue','replaceCatalogueTables','saveCatalogueMap','getQmsLifts','getQmsLift','saveQmsLift','deleteQmsLift','getQmsFields','saveQmsField','deleteQmsField','returnSupportRequest','resubmitSupportRequest',
 'savePushSubscription','deletePushSubscription','getPushStatus','getUserAccessLog','saveSupportAging','getMyForwarded',
 'getNavBadges','getAnnouncements','markAnnouncementRead','getAnnouncementAdmin','saveAnnouncement','deleteAnnouncement','getRecycleBin','restoreRecycleItem','purgeRecycleItems','getUsageLog','exportOldUsageLog','purgeUsageLog','countUsageRange','purgeUsageRange','getComponentLog','getCatalogueLog','getManagementDashboard','getSupplierClaims','markSupplierClaim','confirmSupplierClaim','cancelSupplierClaim','receiveSupplierClaim','saveSupplierReference','undoSupplierReceive',
 'siteData','getSupportChat','sendSupportChat','deleteSupportChat','getChatExport','countChat','purgeChat','findUserAccess','chatOrphans','getQmsDrafts','getQmsDraft','saveQmsDraft','deleteQmsDraft','autoCheckAnswer','getLiftFittedItems','getProblemAnalysis','getSolarStandard','saveSolarStandard'];
function apiAllowed(a){return liveActions.indexOf(a)>=0;}
function apiCan(u,a){if(!approved(u))return false;
 if(a==='logClientError')return true;
 if(a==='getClientErrors'||a==='clearClientErrors'||a==='getDbSize'||a==='getAdminLog'||a==='findUserAccess'||a==='chatOrphans')return superUser(u);
 if(a==='getChatExport'||a==='countChat'||a==='purgeChat')return superUser(u)||(u.permissions||[]).includes('chat:delete');
 if(a==='siteData'||a==='getSupportChat'||a==='sendSupportChat'||a==='deleteSupportChat')return true;
 if(a==='getLiftHistory'||a==='getRepeatLifts')return read(u,'lift:history');
 if(a==='setRequestTest')return superUser(u);
 if(a==='getDamageQuality')return damageAccess(u,'dashboard');
 if(a==='createDamageDemand')return u.damageDemand===true&&u.role==='R&I';
 if(a==='receiveDamageDemand')return damageAccess(u,'receive');
 if(a==='deleteDamageDemand'||a==='undoDamageItem'||a==='undoDamageReceive')return superUser(u);
 if(a==='getDamageFlow'||a==='getDamageFlowReport')return damageFlow(u,'repair:view')||damageFlow(u,'waste:view');
 if(a==='damageItemStep')return ['send','factory','repair','store','waste','wastedone'].some(function(k){return damageFlow(u,k);});
 if(a==='getDamageDemands'||a==='getDamageDemand')return damageAccess(u,'demand');
 if(a==='getDamageDashboard'||a==='getDamageReport')return damageAccess(u,'dashboard');
 if(a==='getWorkspaceDashboard'||a==='getWorkspaceReport'||a==='getManagementDashboard'||a==='getAdminPanel'||a==='getAdminSeries'||a==='getAdminInsights')return workspaceAccess(u,'workspace:dashboard');
 if(['getAnnouncementAdmin','saveAnnouncement','deleteAnnouncement'].indexOf(a)>=0)return announcementAccess(u);
 if(['getRecycleBin','restoreRecycleItem','purgeRecycleItems','exportOldUsageLog','purgeUsageLog','countUsageRange','purgeUsageRange'].indexOf(a)>=0)return superUser(u);
 if(a==='getUsageLog'||a==='adminStats')return usageAccess(u);
 if(a==='getComponentLog')return componentLogAccess(u);
 if(a==='getCatalogueLog')return catalogueLogAccess(u);
 if(a==='getSupplierClaims')return supplierAccess(u,'view');
 if(a==='markSupplierClaim')return supplierAccess(u,'claim');
 if(a==='confirmSupplierClaim')return supplierAccess(u,'confirm');
 if(a==='receiveSupplierClaim')return supplierAccess(u,'receive');
 if(a==='cancelSupplierClaim'||a==='undoSupplierReceive')return superUser(u);
 if(a==='saveSupplierReference')return supplierAccess(u,'confirm');
 if(a==='getQmsComponents'||a==='saveQmsComponent')return workspaceAccess(u,'qms:components');
 if(a==='getQmsFields')return workspaceAccess(u,'qms:components')||workspaceAccess(u,'qms:view');
 if(a==='saveQmsLift')return workspaceAccess(u,'qms:components');
 if(a==='getQmsDrafts'||a==='getQmsDraft'||a==='saveQmsDraft')return workspaceAccess(u,'qms:components');
 if(a==='deleteQmsDraft')return superUser(u);
 if(a==='autoCheckAnswer')return !!u;
 if(a==='getProblemAnalysis')return read(u,'support:analysis');
 if(a==='getSolarStandard')return read(u,'calc:solar');
 if(a==='saveSolarStandard')return superUser(u);
 if(a==='getLiftFittedItems')return !!u&&(u.role==='R&I'||superUser(u)||workspaceAccess(u,'damage:demand'));
 if(a==='getQmsLifts'||a==='getQmsLift')return workspaceAccess(u,'qms:view');
 if(a==='saveQmsField'||a==='deleteQmsField')return superUser(u);
 if(a==='deleteQmsLift')return workspaceAccess(u,'qms:delete');
 if(a==='getDocuments')return read(u,'documents:view');
 if(['saveDocumentCategory','deleteDocumentCategory','saveDocument','deleteDocument','saveDocumentFolder','deleteDocumentFolder'].indexOf(a)>=0)return superUser(u);
 if(a==='getCatalogue')return catalogueRead(u);
 if(['saveCatalogueRow','deleteCatalogueRow','newCatalogueModel','renameCatalogueModel','deleteCatalogueModel','importCatalogue','replaceCatalogueTables','saveCatalogueMap'].indexOf(a)>=0)return catalogueAccess(u);
 if(calculators[a])return read(u,calculators[a]);if(['adminSaveComponent','adminDeleteComponent','adminImportComponents','adminDataUsage','adminExportData','adminImportData','adminUpdateUser','adminResetPassword','saveEngineeringRecord','saveAppUserAccess','resetAppUserPassword','editSupportRequest','deleteSupportRequest','saveSupportSchema','saveTroubleshootingEntry','deleteTroubleshootingEntry'].indexOf(a)>=0)return superUser(u);if(['adminListUsers','listAppUsers'].indexOf(a)>=0)return superUser(u);if(a==='adminGetComponents')return superUser(u);if(['saveDocumentCategory','deleteDocumentCategory','saveDocument','deleteDocument','saveDocumentFolder','deleteDocumentFolder','getUserAccessLog','saveSupportAging'].indexOf(a)>=0)return superUser(u);if(['getSupportReport','getDashboardSupport'].indexOf(a)>=0)return canReport(u);if(a==='transitionSupportRequest'||a==='returnSupportRequest')return u.role==='R&I';if(a==='resubmitSupportRequest')return u.role==='User'||superUser(u);if(a==='createSupportRequest')return superUser(u)||u.role==='User';if(a==='getComponentDetails'||a==='refreshIndex')return read(u,'selection')||read(u,'calc:energy')||read(u,'calc:solar');return true;}
function validateSchema(raw){if(!raw||!Array.isArray(raw.fields)||raw.fields.length<1||raw.fields.length>60)throw Error('A form needs 1–60 valid fields.');var seen={};var fields=raw.fields.map(function(f){var id=clean(f.id,100),label=clean(f.label,180),help=clean(f.help,2000),type=String(f.type||'text');if(!/^[-a-zA-Z0-9_]{4,100}$/.test(id)||seen[id]||!label||['text','date','select','multi'].indexOf(type)<0)throw Error('Check field name, type and unique ID.');seen[id]=true;var options=Array.from(new Set((Array.isArray(f.options)?f.options:[]).map(function(o){return clean(o,300);}).filter(Boolean)));if(options.length>100||(['select','multi'].indexOf(type)>=0&&!options.length))throw Error('Choice fields need 1–100 valid options.');return {id:id,label:label,help:help,type:type,required:!!f.required,options:['select','multi'].indexOf(type)>=0?options:[]};});if(JSON.stringify(fields).length>28000)throw Error('Form definition is too large.');return fields;}
function entryKey(e){return e.controller==='GENERAL'?'tb:general:'+e.id:e.kind==='procedure'?'tb:option:'+e.id:'tb:'+e.controller+':error';}
/* v2.5.8: readable names for the stored activity-history actions (submit, receive, notSolved ...) */
var historyNames={submit:'Submitted',receive:'Received',forward:'Forwarded',forwarded:'Forwarded',solve:'Solved',solved:'Solved',notSolved:'Not Solved',pending:'Kept Pending',observe:'Under observation',hold:'Hold',cancel:'Cancelled',comment:'Comment',restore:'Restored',delete:'Deleted',edit:'Edited',reassign:'Reassigned','return':'Returned to requester',resubmit:'Resubmitted',siteWait:'Waiting for site data',siteDataSent:'Site data sent',siteDataReceived:'Site data received'};
function historyLabel(action){var a=String(action==null?'':action).trim();if(!a)return '';if(Object.prototype.hasOwnProperty.call(historyNames,a))return historyNames[a];return a.replace(/([a-z])([A-Z])/g,'$1 $2').replace(/[_-]+/g,' ').replace(/\b([a-z])/g,function(m){return m.toUpperCase();});}
return {damageFlow:damageFlow,statusTick:statusTick,reportTick:reportTick,reportAccess:reportAccess,statusView:statusView,isClosed:isClosed,closedStatuses:closedStatuses,catalogueAccess:catalogueAccess,catalogueRead:catalogueRead,historyLabel:historyLabel,usageAccess:usageAccess,componentLogAccess:componentLogAccess,announcementAccess:announcementAccess,catalogueLogAccess:catalogueLogAccess,sections:sections,teamSections:teamSections,roleFor:roleFor,label:label,dateKey:dateKey,reference:reference,unresolvedCount:unresolvedCount,categories:categories,supportTitles:supportTitles,roles:roles,calculators:calculators,superUser:superUser,approved:approved,read:read,operate:operate,categoryRead:categoryRead,damageAccess:damageAccess,supplierAccess:supplierAccess,workspaceAccess:workspaceAccess,handler:handler,visible:visible,validateForm:validateForm,transition:transition,entryKey:entryKey,apiAllowed:apiAllowed,apiCan:apiCan,liveActions:liveActions,validateSchema:validateSchema,canReport:canReport,pendingCount:pendingCount,filterTickets:filterTickets,performance:performance};
});
