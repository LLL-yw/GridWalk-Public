// Import only reviewed name/rank/total columns from official 2025 final-event PDFs.
// Extract columns with pdfplumber first; raw PDFs and page renders stay out of the HAP.
const fs=require('node:fs');
const path=require('node:path');
const crypto=require('node:crypto');
const documents={
  'F2/drivers':'https://www.fia.com/sites/default/files/2025_24_uae_f2_r2_timing_driverschampionship_v01.pdf',
  'F2/teams':'https://www.fia.com/sites/default/files/2025_24_uae_f2_r2_timing_teamschampionship_v01.pdf',
  'F3/drivers':'https://www.fia.com/system/files/decision-document/2025_monza_event_-_f3_driver_championship_-_monza_2025.pdf',
  'F3/teams':'https://www.fia.com/system/files/decision-document/2025_monza_event_-_f3_team_championship_-_monza_2025.pdf'
};
function parseTotals(text) {
  const rows=[]; let active=false, initial='', wrapped;
  for(const raw of text.split(/\r?\n/)) {
    const line=raw.trim();
    if(/^PAGE \d+$/.test(line)){active=true;continue;}
    if(line.startsWith('©')){active=false;continue;}
    if(!active || !line || /^(?:DRIVER|TEAM) TOTAL$/.test(line))continue;
    if(line==='T.'){initial=line;continue;}
    const short=/^(\d+)\s+(\d+(?:\.\d+)?)$/.exec(line);
    if(short && initial){wrapped={position:Number(short[1]),points:Number(short[2])};continue;}
    if(wrapped){
      if(!/^[A-Z]+$/.test(line))throw Error(`Unexpected wrapped name ${line}`);
      rows.push({...wrapped,name:`${initial} ${line}`}); wrapped=undefined; initial='';continue;
    }
    const match=/^(\d+)\s+(.+?)\s+(\d+(?:\.\d+)?)$/.exec(line);
    if(!match)throw Error(`Unreviewed totals line: ${line}`);
    rows.push({position:Number(match[1]),name:match[2],points:Number(match[3])});
  }
  if(wrapped || initial || rows.length===0)throw Error('Incomplete totals');
  rows.forEach((row,index)=>{
    if(row.position!==index+1 || !Number.isFinite(row.points) || row.points<0 ||
      (index && row.points>rows[index-1].points))throw Error('Invalid official order or total');
  });
  return rows;
}
function slug(name){return name.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().replace(/[^a-z0-9]+/g,'-').replace(/^-|-$/g,'');}
function importArchive(directory) {
  const out={verifiedAt:'2026-11-06',documents:[],snapshots:[]};
  const fetchedAt=new Date().toISOString();
  for(const series of ['F2','F3']){
    const tables={};
    for(const kind of ['drivers','teams']){
      const basename=`${series.toLowerCase()}-${kind}`;
      const rows=parseTotals(fs.readFileSync(path.join(directory,basename+'-totals.txt'),'utf8'));
      const expected=kind==='teams'?(series==='F2'?11:10):(series==='F2'?27:37);
      if(rows.length!==expected)throw Error(`Incomplete ${series}/${kind}: ${rows.length}`);
      tables[kind]=rows.map(row=>({...row,id:`${series.toLowerCase()}-2025-${kind}-${slug(row.name)}`,
        code:kind==='drivers'?row.name.split(' ').at(-1).slice(0,3):row.name.split(' ').map(w=>w[0]).join('').slice(0,3),color:'#84909F'}));
      out.documents.push({series,kind,url:documents[`${series}/${kind}`],
        sha256:crypto.createHash('sha256').update(fs.readFileSync(path.join(directory,basename+'.pdf'))).digest('hex'),rows:rows.length});
    }
    const total=rows=>rows.reduce((sum,row)=>sum+row.points,0);
    if(total(tables.drivers)!==total(tables.teams))throw Error(`${series}: driver and team total mismatch`);
    out.snapshots.push({series,season:2025,round:series==='F2'?14:10,fetchedAt,sourceType:'fia-final-document',
      verifiedAt:out.verifiedAt,publishedAt:series==='F2'?'2025-12-07':'2025-09-07',
      sourceUrl:documents[`${series}/drivers`],teamSourceUrl:documents[`${series}/teams`],...tables});
  }
  return out;
}
if(require.main===module){
  const result=importArchive(process.argv[2]||'.cache/standings-2025');
  fs.writeFileSync(path.join(__dirname,'archive-2025-source.json'),JSON.stringify(result,null,2)+'\n');
  console.log(result.snapshots.map(s=>`${s.series} 2025: ${s.drivers.length} drivers / ${s.teams.length} teams; ${s.drivers[0].points} / ${s.teams[0].points}`).join('\n'));
}
module.exports={parseTotals,importArchive};
