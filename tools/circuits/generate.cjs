'use strict';

const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const catalog = require('./catalog.cjs');

const VIEWBOX_WIDTH = 512;
const VIEWBOX_HEIGHT = 320;
const PADDING = 24;

/** North-up local equirectangular projection, with one uniform fit scale. */
function normalizeCoordinates(coordinates, width = VIEWBOX_WIDTH, height = VIEWBOX_HEIGHT, padding = PADDING) {
  if (!Array.isArray(coordinates) || coordinates.length < 4 ||
      coordinates.some(point => !Array.isArray(point) || point.length < 2 ||
        !Number.isFinite(point[0]) || !Number.isFinite(point[1]) ||
        Math.abs(point[0]) > 180 || Math.abs(point[1]) > 90)) {
    throw new Error('Circuit coordinates must contain finite geographic pairs.');
  }
  if (!Number.isFinite(width) || !Number.isFinite(height) || !Number.isFinite(padding) ||
      padding <= 0 || width <= padding * 2 || height <= padding * 2) {
    throw new Error('Invalid viewBox or padding.');
  }
  const first = coordinates[0];
  const last = coordinates[coordinates.length - 1];
  if (Math.abs(first[0] - last[0]) > 1e-9 || Math.abs(first[1] - last[1]) > 1e-9) {
    throw new Error('Source circuit must be closed; never invent a closing segment.');
  }
  const longitudes = coordinates.map(point => point[0]);
  const latitudes = coordinates.map(point => point[1]);
  const centerLon = (Math.min(...longitudes) + Math.max(...longitudes)) / 2;
  const centerLat = (Math.min(...latitudes) + Math.max(...latitudes)) / 2;
  const radians = Math.PI / 180;
  const earthRadius = 6371008.8;
  const cosLat = Math.cos(centerLat * radians);
  const projected = coordinates.map(point => [
    earthRadius * radians * (point[0] - centerLon) * cosLat,
    -earthRadius * radians * (point[1] - centerLat)
  ]);
  const projectedX = projected.map(point => point[0]);
  const projectedY = projected.map(point => point[1]);
  const spanX = Math.max(...projectedX) - Math.min(...projectedX);
  const spanY = Math.max(...projectedY) - Math.min(...projectedY);
  if (spanX <= 0 || spanY <= 0) {
    throw new Error('Circuit geometry must have a nonzero extent in both axes.');
  }
  const scale = Math.min((width - padding * 2) / spanX, (height - padding * 2) / spanY);
  const points = projected.map(point => [
    Number((width / 2 + point[0] * scale).toFixed(3)),
    Number((height / 2 + point[1] * scale).toFixed(3))
  ]);
  const commands = points.slice(0, -1).map((point, index) => `${index === 0 ? 'M' : 'L'}${point[0]} ${point[1]}`);
  return { points, path: `${commands.join(' ')} Z`, centerLat, scale, spanX, spanY };
}

function resolveCatalogEntry(circuitId = '', raceId = '') {
  const lookupId = circuitId || raceId;
  return catalog.find(entry => entry.id === lookupId || entry.aliases.includes(lookupId));
}

function generate() {
  const projectRoot = path.resolve(__dirname, '../..');
  const sourceRoot = path.join(__dirname, 'source');
  const upstream = JSON.parse(fs.readFileSync(path.join(sourceRoot, 'f1-circuits.geojson'), 'utf8'));
  const revision = fs.readFileSync(path.join(sourceRoot, 'revision.txt'), 'utf8').trim();
  const license = fs.readFileSync(path.join(sourceRoot, 'LICENSE.md'), 'utf8').trim();
  const mediaRoot = path.join(projectRoot, 'entry/src/main/resources/base/media');
  const rawfileRoot = path.join(projectRoot, 'entry/src/main/resources/rawfile');
  const sourceBase = `https://github.com/bacinger/f1-circuits/blob/${revision}/f1-circuits.geojson`;
  fs.mkdirSync(mediaRoot, { recursive: true });
  fs.mkdirSync(rawfileRoot, { recursive: true });
  const manifest = { schemaVersion: 1, source: sourceBase, revision,
    projection: 'local equirectangular; north up; uniform scale; no rotation',
    viewBox: [0, 0, VIEWBOX_WIDTH, VIEWBOX_HEIGHT], padding: PADDING, circuits: [] };

  for (const entry of catalog) {
    const feature = upstream.features.find(item => item.properties.id === entry.sourceId);
    if (!feature || feature.geometry.type !== 'LineString') {
      throw new Error(`No source LineString for ${entry.id}.`);
    }
    const normalized = normalizeCoordinates(feature.geometry.coordinates);
    const pathHash = crypto.createHash('sha256').update(normalized.path).digest('hex');
    const xs = normalized.points.map(point => point[0]);
    const ys = normalized.points.map(point => point[1]);
    const bounds = [Math.min(...xs), Math.min(...ys), Math.max(...xs), Math.max(...ys)];
    // Keep the outer 7.5-unit halo inside the cover crop, including fractional coordinates.
    const left = Math.floor(bounds[0]) - 12;
    const top = Math.floor(bounds[1]) - 12;
    const coverWidth = Math.ceil(bounds[2]) + 12 - left;
    const coverHeight = Math.ceil(bounds[3]) + 12 - top;
    manifest.circuits.push({ ...entry, sourceName: feature.properties.Name,
      sourcePointCount: feature.geometry.coordinates.length, pathSha256: pathHash,
      normalizedBounds: bounds });
    for (const theme of ['dark', 'light', 'cover']) {
      const width = theme === 'cover' ? coverWidth : VIEWBOX_WIDTH;
      const height = theme === 'cover' ? coverHeight : VIEWBOX_HEIGHT;
      const origin = theme === 'cover' ? `${left} ${top}` : '0 0';
      const stroke = theme === 'dark' ? '#FFB78B' : '#9F471D';
      const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="${origin} ${width} ${height}">\n` +
        `<!-- Derived from ${sourceBase}; ${entry.sourceId}: ${feature.properties.Name}.\n` +
        `North up. Coordinate order does not identify a verified start/finish point.\n${license}\n-->\n` +
        `<path d="${normalized.path}" fill="none" stroke="${stroke}" stroke-width="15" transform="translate(0 1.8)" stroke-opacity="0.15" stroke-linejoin="round" stroke-linecap="round"/>\n` +
        `<path d="${normalized.path}" fill="none" stroke="${stroke}" stroke-width="5" stroke-linejoin="round" stroke-linecap="round"/>\n</svg>\n`;
      fs.writeFileSync(path.join(mediaRoot, `circuit_${entry.id}_${theme}.svg`), svg, 'utf8');
    }
  }
  fs.writeFileSync(path.join(__dirname, 'manifest.json'), `${JSON.stringify(manifest, null, 2)}\n`, 'utf8');
  fs.writeFileSync(path.join(rawfileRoot, 'circuit-data-license.txt'),
    `Circuit geometry: bacinger/f1-circuits\nSource: ${sourceBase}\nRevision: ${revision}\n\n${license}\n`, 'utf8');

  const entries = manifest.circuits.map(entry =>
    `  { id: '${entry.id}', sourceId: '${entry.sourceId}', name: '${entry.name}',\n` +
    `    darkResource: $r('app.media.circuit_${entry.id}_dark'), lightResource: $r('app.media.circuit_${entry.id}_light'), coverResource: $r('app.media.circuit_${entry.id}_cover'),\n` +
    `    aliases: [${entry.aliases.map(alias => `'${alias}'`).join(', ')}] }`).join(',\n');
  const catalogSource = `// Generated by tools/circuits/generate.cjs from the MIT-licensed pinned source.\n` +
    `// Do not substitute a generic circuit when an ID is unknown.\n` +
    `export interface CircuitMapInfo {\n  id: string;\n  sourceId: string;\n  name: string;\n` +
    `  darkResource: Resource;\n  lightResource: Resource;\n  coverResource: Resource;\n  aliases: string[];\n}\n\n` +
    `export const CIRCUIT_MAP_SOURCE: string = '${sourceBase}';\n\n` +
    `export const CIRCUIT_MAPS: CircuitMapInfo[] = [\n${entries}\n];\n\n` +
    `/** An explicit unknown circuit ID must not fall back to a demo race alias. */\n` +
    `export function findCircuitMap(circuitId: string = '', raceId: string = ''): CircuitMapInfo | undefined {\n` +
    `  const lookupId: string = circuitId.length > 0 ? circuitId : raceId;\n` +
    `  return CIRCUIT_MAPS.find((entry: CircuitMapInfo) =>\n    entry.id === lookupId || entry.aliases.includes(lookupId));\n}\n`;
  fs.mkdirSync(path.join(projectRoot, 'entry/src/main/ets/data'), { recursive: true });
  fs.writeFileSync(path.join(projectRoot, 'entry/src/main/ets/data/CircuitCatalog.ets'), catalogSource, 'utf8');
  console.log(`Generated ${manifest.circuits.length} circuit maps with light, dark and cover views from ${revision}.`);
}

if (require.main === module) generate();
module.exports = { normalizeCoordinates, resolveCatalogEntry, generate, VIEWBOX_WIDTH, VIEWBOX_HEIGHT, PADDING };
