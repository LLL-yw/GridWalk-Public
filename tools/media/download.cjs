'use strict';

const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const manifestPath = path.join(__dirname, 'manifest.json');
const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
const mediaRoot = path.resolve(__dirname, '../../entry/src/main/resources/base/media');

function webpDimensions(bytes) {
  if (bytes.toString('ascii', 0, 4) !== 'RIFF' || bytes.toString('ascii', 8, 12) !== 'WEBP') throw new Error('Not WebP');
  for (let offset = 12; offset + 8 <= bytes.length;) {
    const type = bytes.toString('ascii', offset, offset + 4);
    const size = bytes.readUInt32LE(offset + 4);
    const start = offset + 8;
    if (type === 'VP8X') return { width: 1 + bytes.readUIntLE(start + 4, 3), height: 1 + bytes.readUIntLE(start + 7, 3) };
    if (type === 'VP8L') {
      const packed = bytes.readUInt32LE(start + 1);
      return { width: 1 + (packed & 0x3fff), height: 1 + ((packed >>> 14) & 0x3fff) };
    }
    if (type === 'VP8 ') return { width: bytes.readUInt16LE(start + 6) & 0x3fff, height: bytes.readUInt16LE(start + 8) & 0x3fff };
    offset = start + size + (size & 1);
  }
  throw new Error('Missing WebP frame');
}

async function download() {
  const requested = process.argv[2] ? new Set(process.argv[2].split(',')) : undefined;
  const pending = manifest.assets.filter(asset => requested ? requested.has(asset.key) :
    !asset.downloaded || !fs.existsSync(path.join(mediaRoot, asset.file)));
  let nextIndex = 0;
  async function worker() {
    while (nextIndex < pending.length) {
      const asset = pending[nextIndex++];
      const file = path.join(mediaRoot, asset.file);
      try {
        const response = await fetch(asset.downloadUrl, { headers: { 'User-Agent': 'HarF1-local-prototype/0.1' }, signal: AbortSignal.timeout(25000) });
        if (!response.ok) throw new Error(`HTTP ${response.status}`);
        const type = response.headers.get('content-type') || '';
        if (!type.includes('image/webp')) throw new Error(`Unexpected content type ${type}`);
        const bytes = Buffer.from(await response.arrayBuffer());
        const dimensions = webpDimensions(bytes);
        if (dimensions.width > 512 || dimensions.height > 512) throw new Error('Rendition exceeds 512 px');
        fs.writeFileSync(file, bytes);
        Object.assign(asset, dimensions, { bytes: bytes.length, sha256: crypto.createHash('sha256').update(bytes).digest('hex'), downloaded: true });
        delete asset.failure;
        console.log(`${asset.key}: ${dimensions.width}x${dimensions.height} ${bytes.length} bytes`);
      } catch (error) {
        // Missing assets remain explicit and are excluded by the catalog generator.
        asset.downloaded = false;
        asset.failure = String(error.message || error);
        console.log(`${asset.key}: unavailable (${asset.failure})`);
      }
      fs.writeFileSync(manifestPath, JSON.stringify(manifest, null, 2) + '\n');
    }
  }
  await Promise.all(Array.from({ length: Math.min(4, pending.length) }, () => worker()));
}

if (require.main === module) download().catch(error => { console.error(error.message); process.exitCode = 1; });
module.exports = { webpDimensions };
