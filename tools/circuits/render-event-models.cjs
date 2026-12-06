'use strict';

// Run with sharp on NODE_PATH. Inputs are the reviewed local paths produced by
// the layout importer; nothing in the drawing depends on the device or network.
const fs = require('node:fs/promises');
const path = require('node:path');
const sharp = require('sharp');

async function render(id, model, directory) {
  const { d, face, rim } = model;
  if (!/^[a-z0-9-]+$/.test(id) || !/^[MmLlHhVvCcSsQqTtAaZz\s.,+0-9eE-]+$/.test(d)) {
    throw new Error('Invalid SVG geometry: ' + id);
  }
  const rgb = face.match(/../g).map(channel => parseInt(channel,16));
  // Project the 500 × 500 drawing into an isometric plane and extrude down.
  let transform = model.transform || '';
  if (transform && !/^translate\([-0-9. ,]+\)$/.test(transform)) throw new Error('Unexpected transform: '+id);
  let strokeScale = 1;
  if (model.bounds) {
    const [x,y,w,h] = model.bounds;
    if (![x,y,w,h].every(Number.isFinite) || w<=0 || h<=0) throw new Error('Invalid source bounds: '+id);
    const scale = 464 / Math.max(w,h);
    strokeScale = scale;
    transform = `translate(${250-scale*(x+w/2)} ${250-scale*(y+h/2)}) scale(${scale})`;
  }
  const course = '<path id="course" '+(transform?'transform="'+transform+'" ':'')+'d="' + d + '" fill="none" stroke-linecap="round" stroke-linejoin="round"/>';
  const stroke = (y, color, width) =>
    '<use xlink:href="#course" transform="translate(0 '+y+')" stroke="'+color+'" stroke-width="'+(width/strokeScale)+'"/>';
  const layers = [];
  for (let y=10;y>0;y--) {
    const shade = rgb.map(v=>Math.round(v*(0.32+0.22*(1-y/10))));
    layers.push(stroke(y,'rgb('+shade.join(',')+')',12));
  }
  layers.push(stroke(0,'#'+rim,14),stroke(0,'#'+face,10));
  const svg = '<svg width="740" height="560" xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink"><defs>'+
    course+'</defs><g transform="matrix(.98 .19 -.30 .68 175 32)">'+layers.join('')+'</g></svg>';
  const png = await sharp(Buffer.from(svg), { density: 180 }).png().toBuffer();
  await sharp(png).trim({threshold:5}).resize({width:580,height:350,fit:'inside'})
    .extend({top:8,bottom:8,left:10,right:10,background:'#00000000'})
    .webp({quality:90,alphaQuality:100}).toFile(path.join(directory,id+'.webp'));
}

async function main() {
  const [library,directory] = process.argv.slice(2);
  const models = JSON.parse(await fs.readFile(library,'utf8'));
  await fs.mkdir(directory,{recursive:true});
  const entries=Object.entries(models);
  for(let i=0;i<entries.length;i+=4) {
    await Promise.all(entries.slice(i,i+4).map(([id,model])=>render(id,model,directory)));
  }
  console.log('Rendered '+entries.length+' event-specific layouts.');
}
main().catch(err=>{console.error(err);process.exitCode=1;});
