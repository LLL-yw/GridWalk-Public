const fs = require('node:fs/promises');
const path = require('node:path');
const sharp = require('sharp');

async function main() {
  const [folder, output] = process.argv.slice(2);
  await fs.mkdir(output,{recursive:true});
  for(const name of await fs.readdir(folder)) {
    if (!/\.(svg|png)$/i.test(name)) continue;
    const target = path.join(output,name+'.png');
    try { await fs.access(target); continue; } catch {}
    let data = await fs.readFile(path.join(folder,name));
    if (name.endsWith('.svg')) {
      // Suppress printed annotations without altering the actual course paths.
      let svg=data.toString('utf8').replace(/<text\b[^>]*>[\s\S]*?<\/text>/gi,'');
      if (svg.includes('sodipodi:') && !svg.includes('xmlns:sodipodi=')) {
        svg=svg.replace('<svg ', '<svg xmlns:sodipodi="http://sodipodi.sourceforge.net/DTD/sodipodi-0.dtd" ');
      }
      if (svg.includes('inkscape:') && !svg.includes('xmlns:inkscape=')) {
        svg=svg.replace('<svg ', '<svg xmlns:inkscape="http://www.inkscape.org/namespaces/inkscape" ');
      }
      data=Buffer.from(svg);
    }
    try {
      await sharp(data,{density:135,limitInputPixels:70000000})
        .resize(640,640,{fit:'inside'}).flatten({background:'#ffffff'}).png().toFile(target);
    } catch(e) { console.error(name+': '+e.message); }
  }
}
main().catch(e=>{console.error(e);process.exitCode=1;});
