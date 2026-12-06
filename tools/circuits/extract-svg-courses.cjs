// Sample original vector elements with their transforms intact. Candidate numbers are
// only for the review sheets; accepted contours below are keyed by file and element id.
const fs = require('node:fs/promises');
const path = require('node:path');
const { chromium } = require('playwright');

async function main() {
  const [cache, executablePath] = process.argv.slice(2);
  const files = JSON.parse(await fs.readFile(path.join(cache,'files/files.json'),'utf8'));
  const browser = await chromium.launch({executablePath,headless:true});
  try {
    const page = await browser.newPage();
    await page.route('**/*', route=>route.abort());
    const library = {};
    for (const {file} of Object.values(files)) {
      if (!file.endsWith('.svg') || library[file]) continue;
      const source = await fs.readFile(path.join(cache,'files',file),'utf8');
      library[file] = await page.evaluate(xml=>{
        // Never attach parsed third-party documents. Only copy geometric attributes.
        const ns='http://www.w3.org/2000/svg';
        const doc=new DOMParser().parseFromString(xml.replace(/\b(?:inkscape|sodipodi):[\w-]+=(?:"[^"]*"|'[^']*')/g,''),'image/svg+xml');
        const root=document.createElementNS(ns,'svg');
        root.setAttribute('width','800');root.setAttribute('height','600');
        document.body.replaceChildren(root);
        const candidates=[];
        for (const [idx,el] of Array.from(doc.querySelectorAll('path,polyline,polygon,ellipse')).entries()) {
          if (el.closest('defs,clipPath,mask,pattern,marker,symbol')) continue;
          const stroke=(el.getAttribute('style')||'')+';'+(el.getAttribute('stroke')||'');
          if (/font-size|font-family/i.test(stroke)) continue;
          const live=document.createElementNS(ns,el.localName);
          for (const a of ['d','points','cx','cy','rx','ry']) if (el.hasAttribute(a)) live.setAttribute(a,el.getAttribute(a));
          const transforms=[];
          for (let n=el;n;n=n.parentElement) if (n.hasAttribute('transform')) transforms.unshift(n.getAttribute('transform'));
          live.setAttribute('transform',transforms.join(' ')); root.append(live);
          const length=live.getTotalLength();
          if (length<1 || !Number.isFinite(length)) continue;
          const matrix=live.getCTM(), points=[];
          for(let i=0;i<=380;i++) {const pt=live.getPointAtLength(length*i/380).matrixTransform(matrix);points.push([pt.x,pt.y]);}
          const x=points.map(p=>p[0]), y=points.map(p=>p[1]);
          const w=Math.max(...x)-Math.min(...x), h=Math.max(...y)-Math.min(...y);
          if (w<1 || h<1 || Math.min(w,h)/Math.max(w,h)<.12) continue;
          const dist=Math.hypot(x[0]-x.at(-1), y[0]-y.at(-1))/Math.max(w,h);
          if (dist>.12) continue;
          const id=el.getAttribute('id')||('@'+idx), scale=464/Math.max(w,h);
          const cx=(Math.max(...x)+Math.min(...x))/2,cy=(Math.max(...y)+Math.min(...y))/2;
          const d='M'+points.map(([px,py])=>((px-cx)*scale+250).toFixed(1)+' '+((py-cy)*scale+250).toFixed(1)).join('L')+'Z';
          const priority=w*h*(dist<.015?1:.65)*(/track|circuit|course/i.test(id)?1.3:1);
          candidates.push({id,d,priority});
        }
        return candidates.sort((a,b)=>b.priority-a.priority).slice(0,9);
      },source);
    }
    await fs.writeFile(path.join(cache,'svg-courses.json'),JSON.stringify(library));
  } finally { await browser.close(); }
}
main().catch(error=>{console.error(error);process.exitCode=1;});
