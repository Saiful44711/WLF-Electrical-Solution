import JSZip from 'jszip';
import PptxGenJS from 'pptxgenjs';
import {buildWorkbook,buildReportWorkbook,qmsReport,qmsSheets,qmsFlatHeaders,qmsFlatRows,excelMime,supportSheets,activitySheets} from '../supabase/functions/_shared/wlf-excel.mjs';

function download(bytes,name) {
  const url=URL.createObjectURL(new Blob([bytes],{type:excelMime}));
  const link=document.createElement('a');
  link.href=url; link.download=name; link.click();
  setTimeout(()=>URL.revokeObjectURL(url),5000);
}
async function excel(groups,name) {
  download(await buildWorkbook(JSZip,groups),name+'.xlsx');
}
async function qmsExcel(lift,name) {
  download(await buildReportWorkbook(JSZip,qmsReport(lift)),name+'.xlsx');
}
/* v2.6.8: reads the first sheet of an .xlsx file into rows of text (used by the Hardware Database import) */
async function readXlsx(buffer) {
  const zip=await JSZip.loadAsync(buffer);
  const parse=text=>new DOMParser().parseFromString(text,'application/xml');
  const kids=(node,name)=>Array.from(node.getElementsByTagName(name));
  const textOf=node=>kids(node,'t').map(t=>t.textContent).join('');
  const shared=zip.file('xl/sharedStrings.xml')?kids(parse(await zip.file('xl/sharedStrings.xml').async('string')),'si').map(textOf):[];
  let path=Object.keys(zip.files).filter(n=>/^xl\/worksheets\/sheet\d+\.xml$/.test(n)).sort((a,b)=>parseInt(a.match(/(\d+)\.xml/)[1])-parseInt(b.match(/(\d+)\.xml/)[1]))[0];
  if (!path) throw Error('This Excel file has no sheet.');
  const column=ref=>{let n=0;for(const ch of ref.replace(/[^A-Z]/gi,'').toUpperCase())n=n*26+ch.charCodeAt(0)-64;return n-1;};
  const rows=[];
  for (const row of kids(parse(await zip.file(path).async('string')),'row')) {
    const out=[];
    for (const c of Array.from(row.children).filter(x=>x.tagName==='c')) {
      const type=c.getAttribute('t'),v=c.getElementsByTagName('v')[0];
      let value='';
      if (type==='s') value=shared[parseInt(v?.textContent,10)]??'';
      else if (type==='inlineStr') value=textOf(c);
      else if (v) value=v.textContent;
      out[c.getAttribute('r')?column(c.getAttribute('r')):out.length]=value;
    }
    rows.push(Array.from(out,x=>x??''));
  }
  return rows.filter(r=>r.some(x=>String(x).trim()));
}
async function qmsFlatExcel(lifts,name) {
  await excel([{name:'QMS Output Tables',headers:qmsFlatHeaders,rows:lifts.flatMap(l=>qmsFlatRows(l))}],name);
}
async function qmsBackupExcel(lifts,name) {   /* same sheets as the Excel backup */
  await excel(qmsSheets(lifts.map(l=>({lift:l}))),name);
}
function progress(tasks) {
  return tasks.length?Math.round(tasks.reduce((total,t)=>total+t.progress,0)/tasks.length):0;
}
function ganttRange(project) {
  const days=value=>Date.parse(value+'T00:00:00Z');
  const start=Math.min(days(project.start),...project.tasks.map(task=>days(task.start)));
  const end=Math.max(days(project.end),...project.tasks.map(task=>days(task.end)))+86400000;
  return {start,end,offset:value=>(days(value)-start)/(end-start),
    length:(from,to)=>(days(to)-days(from)+86400000)/(end-start)};
}
/* the Walton Lift logo the app already shows (company-logo.png), as a picture for the slides; a missing file never stops the export */
async function companyLogo() {
  try {
    const r=await fetch('company-logo.png'); if(!r.ok) return '';
    const bytes=new Uint8Array(await r.arrayBuffer()); let bin='';
    for(let i=0;i<bytes.length;i+=32768) bin+=String.fromCharCode.apply(null,bytes.subarray(i,i+32768));
    return 'image/png;base64,'+btoa(bin);
  } catch(_) { return ''; }
}
async function projectPpt(project,people) {
  const deck=new PptxGenJS();
  const logo=await companyLogo();
  deck.layout='LAYOUT_WIDE'; deck.author='WLF Electrical Solution'; deck.company='WLF';
  deck.subject='R&I project review'; deck.title=project.name;
  const person=id=>people.find(p=>p.id===id)?.name||(id?'Former team member':'Unassigned');
  const palette={background:'101827',accent:'9D86E9',white:'F2F5FC',soft:'C1CDE2',track:'2D3D5D',done:'48C79C'};
  const add=(slide,value,opts)=>slide.addText(String(value??''),{margin:0,color:palette.white,fontFace:'Arial',...opts});
  function slide(title,subtitle) {
    const page=deck.addSlide(); page.background={color:palette.background};
    page.addShape(deck.ShapeType.rect,{x:0,y:0,w:13.333,h:.12,fill:{color:palette.accent},line:{color:palette.accent}});
    add(page,'WLF ELECTRICAL SOLUTION   /   R&I PROJECT MANAGER',{x:.6,y:.38,w:12,h:.24,fontSize:12,color:palette.accent});
    /* Walton Lift logo, top right, on a white card so the blue letters stay readable on the dark slide (logo is 512 x 377) */
    if(logo){
      page.addShape(deck.ShapeType.roundRect,{x:12.18,y:.22,w:.95,h:.7,fill:{color:'FFFFFF'},line:{color:'FFFFFF'},rectRadius:.06});
      page.addImage({data:logo,x:12.26,y:.27,w:.79,h:.58});
    }
    add(page,title,{x:.6,y:.88,w:logo?11.4:12.1,h:.75,fontSize:28,bold:true,fit:'shrink'});
    add(page,subtitle,{x:.6,y:1.64,w:12,h:.32,fontSize:13,color:palette.soft,fit:'shrink'});
    return page;
  }
  const cover=slide(project.name,project.impact+'  •  '+project.status+'  •  '+progress(project.tasks)+'% complete');
  /* v2.8.6: coloured bold labels, fixed font sizes (no auto-shrink, PowerPoint only applies it after an edit), no empty briefing line */
  const label=(name,value,last)=>[{text:name+'   ',options:{bold:true,color:palette.accent}},{text:String(value),options:{color:palette.white,breakLine:!last}}];
  cover.addText([
    ...label('Project lead',person(project.lead)),
    ...label('Collaborators',project.collaborators.map(person).join(', ')||'None'),
    ...label('Schedule',project.start+' to '+project.end),
    ...label('Financial outcome',(project.financial?'Yes':'No')+'      Documentation  '+(project.documentation?'Yes':'No'),true)
  ],{x:.6,y:2.3,w:12.0,h:1.9,margin:0,fontFace:'Arial',fontSize:16,valign:'top',paraSpaceAfter:6});
  const brief=String(project.brief||'').trim();
  if (brief) {
    add(cover,'PROJECT BRIEFING',{x:.6,y:4.5,w:12,h:.28,fontSize:12,bold:true,color:palette.accent});
    add(cover,brief.length>900?brief.slice(0,897)+'…':brief,{x:.6,y:4.9,w:12,h:2.2,fontSize:14,valign:'top'});
  }
  const range=ganttRange(project);
  /* v2.8.6: wide title column, 12 pt titles, every row as tall as its text (up to 3 lines); pages are filled by height, not by a fixed count */
  const titleW=5.1, barX=6.1, barW=6.6, perLine=48, top=2.6, limit=7.1;
  const clip=(text,max)=>text.length>max?text.slice(0,max-1)+'…':text;
  const rows=project.tasks.map(task=>{
    const title=clip(String(task.name||'').trim()||'Untitled task',perLine*3);
    const lines=Math.min(3,Math.max(1,Math.ceil(title.length/perLine)));
    return {task,title,lines,height:lines*.22+.26+.2};
  });
  const pages=[]; let current=[], used=0;
  for (const row of rows) {
    if (current.length && top+used+row.height>limit) { pages.push(current); current=[]; used=0; }
    current.push(row); used+=row.height;
  }
  pages.push(current);
  pages.forEach((chunk,pageNo)=>{
    const timeline=slide('Task schedule and progress',project.name+(pages.length>1?'  •  Page '+(pageNo+1)+' of '+pages.length:''));
    if (!chunk.length) add(timeline,'No tasks recorded.',{x:.6,y:2.8,w:10,h:.4,fontSize:20});
    for (let tick=0;tick<=4 && chunk.length;tick++) {
      const day=new Date(range.start+(range.end-range.start-86400000)*tick/4).toISOString().slice(0,10);
      add(timeline,day,{x:barX-.08+tick*(barW/4),y:2.2,w:1,h:.22,fontSize:9,color:palette.soft});
    }
    let y=top;
    for (const {task,title,lines,height} of chunk) {
      const x=barX+range.offset(task.start)*barW, width=Math.max(.04,range.length(task.start,task.end)*barW);
      const info=clip([task.owner,...(Array.isArray(task.owners)?task.owners:[])].filter(Boolean).map(person).join(', ')||person(task.owner),34)+'  •  '+task.status+'  •  '+task.progress+'%  •  '+task.start+' to '+task.end;
      add(timeline,title,{x:.6,y,w:titleW,h:lines*.22,fontSize:12,bold:true,valign:'top',fit:'none',wrap:true});
      add(timeline,info,{x:.6,y:y+lines*.22+.03,w:titleW,h:.2,fontSize:10,color:palette.soft,valign:'top',fit:'none',wrap:false});
      const barY=y+(lines*.22+.23)/2-.08;
      timeline.addShape(deck.ShapeType.rect,{x:barX,y:barY,w:barW,h:.17,fill:{color:palette.track},line:{transparency:100}});
      timeline.addShape(deck.ShapeType.rect,{x,y:barY,w:width,h:.17,fill:{color:palette.accent},line:{transparency:100}});
      if(task.progress) timeline.addShape(deck.ShapeType.rect,{x,y:barY,w:width*task.progress/100,h:.17,
        fill:{color:palette.done},line:{transparency:100}});
      y+=height;
    }
  });
  const stem=project.name.replace(/[<>:"/\\|?*\u0000-\u001f]+/g,'-').trim().slice(0,90)||'project';
  await deck.writeFile({fileName:'WLF-'+stem+'.pptx'});
}
/* v2.9.6: a ZIP of files (the chat photo backup); STORE, photos are already compressed */
async function zipFiles(files,name) {
  const zip=new JSZip();
  for (const f of files) zip.file(f.name,f.data);
  const blob=await zip.generateAsync({type:'blob',compression:'STORE'});
  const url=URL.createObjectURL(blob);
  const link=document.createElement('a');
  link.href=url; link.download=name+'.zip'; link.click();
  setTimeout(()=>URL.revokeObjectURL(url),10000);
}
window.WlfExportsFull={zipFiles,download,excel,readXlsx,qmsExcel,qmsFlatExcel,qmsBackupExcel,supportSheets,activitySheets,projectPpt,progress,ganttRange};
if(!window.WlfExports)window.WlfExports=window.WlfExportsFull;
