/* v2.6.1: Storage & Backup for the newer options: database use per option, Hardware Database and QMS backup files, restore. Super Admin only. */
const WlfDataBackup=(()=>{
  'use strict';
  const h=v=>esc(String(v==null?'':v));
  const OPTIONS=[
    ['Technical Support',/^public\.wlf_(requests|history|operations|records|forms)$|^wlf_private\.(support_form_updates|archived_operations|purge_log|site_waits)$/],
    ['Support chat (text; photos are in file storage)',/^wlf_private\.support_chat(_reads)?$/],
    ['Damage Demand and Supplier Claim',/^wlf_private\.damage_(demands|items|item_events)$/],
    ['QMS lift records',/^wlf_private\.(qms_lifts|qms_components|hw_snap)$/],
    ['Hardware Database',/^wlf_private\.(hw_catalogue|hw_suggest)$/],
    ['Components Data',/^public\.wlf_components$|^wlf_private\.component_log$/],
    ['R&I Team Activity and Projects',/^public\.wlf_ri_|^wlf_private\.ri_entry_archive$/],
    ['Documents Links',/^public\.wlf_document/],
    ['Activity log (usage)',/^public\.wlf_usage$|^wlf_private\.(access_log|usage_housekeeping)$/],
    ['Super Admin action log (7 days, no backup)',/^wlf_private\.admin_log$/],
    ['Storage and Backup records',/^wlf_private\.(backup_|excel_runs)/],
    ['Recycle bin',/^wlf_private\.recycle_bin$/],
    ['Users, settings and notifications',/^public\.wlf_(profiles|settings)$|^wlf_private\.(announcement|push_|deleting_users)/],
    ['Troubleshooting content',/^public\.wlf_troubleshooting$/]
  ];
  const optionOf=name=>(OPTIONS.find(o=>o[1].test(name))||['Other'])[0];
  const mb=n=>(Number(n)/1000000).toFixed(2)+' MB';
  const day=()=>new Date().toISOString().slice(0,10);
  function save(name,object){
    const blob=new Blob([JSON.stringify(object)],{type:'application/json'});
    const a=document.createElement('a');a.href=URL.createObjectURL(blob);a.download=name;document.body.appendChild(a);a.click();
    setTimeout(()=>{URL.revokeObjectURL(a.href);a.remove();},800);
  }
  function mount(host,api){
    if(!host||host.querySelector('#wlfDataBackup'))return;
    const account=T();
    const section=document.createElement('section');section.className='card wlf-module';section.id='wlfDataBackup';
    section.innerHTML='<h3>Database use by option</h3><div id="wlfUsageTable" aria-live="polite">Loading…</div>'+
      '<h3 style="margin-top:22px">QMS, Hardware Database and Components Data backup</h3>'+
      '<p class="note">Download a backup file and keep it on your computer or in Google Drive. Restoring only adds what is missing (and refreshes catalogue rows with the same ID); it never deletes. Components Data has its own CSV (Download CSV and Import CSV on the Components Data page).</p>'+
      '<div class="wlf-tools-actions"><button type="button" class="btn" id="wlfBackupCatalogue">Download Hardware Database backup</button>'+
      '<button type="button" class="btn" id="wlfBackupQms">Download QMS lift records backup</button>'+
      '<button type="button" class="btn ghost" id="wlfDataRestore">Restore from a backup file</button>'+
      '<input type="file" id="wlfDataRestoreFile" accept=".json,application/json" hidden></div>'+
      '<div id="wlfDataStatus" role="status" aria-live="polite" class="wlf-tool-status"></div>';
    host.appendChild(section);
    const get=s=>section.querySelector(s);
    const current=()=>section.isConnected&&T()===account;
    const status=(m,err)=>{if(!current())return;const n=get('#wlfDataStatus');n.textContent=m;n.classList.toggle('error',!!err);};
    const call=(action,payload)=>rpc(action,[T(),payload||{}]);
    const lock=on=>{section.querySelectorAll('button').forEach(b=>{b.disabled=on;});if(api&&api.lock)api.lock(on);};
    async function usage(){
      try{
        const data=await call('adminDataUsage');
        if(!current())return;
        const groups=new Map();
        for(const t of data.tables){const g=groups.get(optionOf(t.table))||{rows:0,bytes:0};g.rows+=Number(t.rows);g.bytes+=Number(t.bytes);groups.set(optionOf(t.table),g);}
        const list=[...groups.entries()].sort((a,b)=>b[1].bytes-a[1].bytes);
        const total=list.reduce((s,x)=>s+x[1].bytes,0)||1;
        get('#wlfUsageTable').innerHTML='<div class="tbl-wrap"><table class="tbl"><thead><tr><th>Option</th><th>Records</th><th>Size</th><th>Share</th></tr></thead><tbody>'+
          list.map(([name,g])=>'<tr><td>'+h(name)+'</td><td>'+g.rows+'</td><td>'+mb(g.bytes)+'</td><td>'+(g.bytes/total*100).toFixed(1)+'%</td></tr>').join('')+
          '</tbody></table></div><p class="note">Sizes include indexes. Support and Excel backups only show what is inside the database, not the files on Google Drive.</p>';
      }catch(err){if(current())get('#wlfUsageTable').textContent=err.message;}
    }
    async function backupCatalogue(){
      status('Preparing the Hardware Database backup…');
      const data=await call('adminExportData',{kind:'catalogue'});
      save('WLF-Hardware-Database-backup-'+day()+'.json',data);
      status('Hardware Database backup downloaded ('+data.rows.length+' rows).');
    }
    async function backupQms(){
      const out={app:'WLF',kind:'qms',version:'2.9.8',exportedAt:new Date().toISOString(),rows:[]};
      for(let offset=0;;){
        status('Preparing the QMS backup… '+out.rows.length+' lifts');
        const part=await call('adminExportData',{kind:'qms',offset,limit:100});
        out.rows.push(...part.rows);offset+=part.rows.length;
        if(!part.rows.length||offset>=Number(part.total))break;
      }
      save('WLF-QMS-lifts-backup-'+day()+'.json',out);
      status('QMS backup downloaded ('+out.rows.length+' lifts).');
    }
    async function restore(file){
      let data;
      try{data=JSON.parse(await file.text());}catch(e){throw Error('This file is not a WLF backup (not valid JSON).');}
      if(!data||data.app!=='WLF'||!Array.isArray(data.rows)||!['catalogue','qms'].includes(data.kind))throw Error('This file is not a WLF Hardware Database or QMS backup.');
      const label=data.kind==='qms'?'QMS lift records':'Hardware Database';
      if(!confirm('Restore '+data.rows.length+' '+(data.kind==='qms'?'lift record(s)':'catalogue row(s)')+' from this '+label+' backup? Nothing is deleted.'))return;
      if(data.kind==='catalogue'){
        status('Restoring the Hardware Database…');
        const r=await call('adminImportData',{kind:'catalogue',rows:data.rows,suggest:data.suggest||[]});
        status('Hardware Database restored: '+r.added+' row(s) added, '+r.updated+' row(s) refreshed. Reload the catalogue page to see it.');
      }else{
        let added=0,skipped=0;
        for(let i=0;i<data.rows.length;i+=50){
          status('Restoring QMS lifts… '+i+' of '+data.rows.length);
          const r=await call('adminImportData',{kind:'qms',rows:data.rows.slice(i,i+50)});
          added+=r.added;skipped+=r.skipped;
        }
        status('QMS restored: '+added+' lift(s) added, '+skipped+' already present or with an existing Lift ID (skipped).');
      }
      usage();
    }
    const guard=fn=>async()=>{if(api&&api.busy&&api.busy())return;lock(true);try{await fn();}catch(err){status(err.message,true);}finally{if(current())lock(false);}};
    get('#wlfBackupCatalogue').onclick=guard(backupCatalogue);
    get('#wlfBackupQms').onclick=guard(backupQms);
    get('#wlfDataRestore').onclick=()=>{const f=get('#wlfDataRestoreFile');f.value='';f.click();};
    get('#wlfDataRestoreFile').onchange=function(){const f=this.files[0];if(f)guard(()=>restore(f))();};
    usage();
  }
  return {mount,optionOf};
})();
