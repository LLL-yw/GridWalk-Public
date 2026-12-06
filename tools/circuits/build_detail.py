"""Build the offline round-detail artwork and facts from the project's circuit traces and F1DB split release."""
from pathlib import Path
import argparse
import json
import math
import re
from zipfile import ZipFile

from PIL import Image, ImageColor, ImageDraw, ImageFilter


def mix(start, end, fraction):
    a, b = (ImageColor.getrgb('#' + item) for item in (start, end))
    return '#' + ''.join(f'{round(x + (y-x)*fraction):02X}' for x, y in zip(a, b))


def palette(base, edge):
    return {
        'night': mix(base, '06080B', .955), 'mid': mix(base, '090A0C', .89),
        'glow': mix(base, '100D14', .65), 'paper': mix(base, 'FFFFFF', .975),
        'wash': mix(base, 'FFFFFF', .936), 'tint': mix(base, 'FFFFFF', .83),
        'bright': mix(base, 'FFFFFF', .55), 'deep': mix(base, '100F16', .39),
        'edge': '#' + edge, 'face': '#' + base,
    }


def write_themes(resources, palettes, country_keys, previews):
    fields = '\n'.join(f'  {key}: string;' for key in palettes['neutral'])
    encoded = json.dumps(palettes, indent=2)
    countries = json.dumps(country_keys, indent=2)
    module = f"""// Generated from tools/circuits/venue-colors.json by build_detail.py.
export interface RoundPalette {{
{fields}
}}
const palettes: Record<string, RoundPalette> = {encoded};
const countries: Record<string, string> = {countries};

export function roundPalette(venue: string, country: string): RoundPalette {{
  const countryKey = country.trim().toLowerCase().replace(/\\s+/g, '-');
  return palettes[venue] || palettes[countries[countryKey]] || palettes.neutral;
}}
"""
    (resources.parent / 'ets/data/RoundPalette.ets').write_text(module, encoding='utf8')
    for preview in previews:
        html = preview.read_text(encoding='utf8')
        html, count = re.subn(r'^const roundPalettes=.*?;$',
                              lambda _: 'const roundPalettes='+json.dumps(palettes, separators=(',', ':'))+';',
                              html, count=1, flags=re.MULTILINE)
        if count != 1:
            raise ValueError(f'No round palette declaration in {preview}')
        preview.write_text(html, encoding='utf8')


def relief(source, target, base, edge):
    text = source.read_text(encoding="utf8")
    path = re.search(r'<path d="([^"]+)"', text)[1]
    coords = [float(v) for v in re.findall(r'-?\d+(?:\.\d+)?', path)]
    points = list(zip(coords[::2], coords[1::2]))
    # Orthographic projection. Offset the walls along screen Y; shade by surface normal.
    points = [(0.95*x - 0.31*y, 0.21*x + 0.64*y) for x, y in points]
    x0, x1 = min(x for x,y in points), max(x for x,y in points)
    y0, y1 = min(y for x,y in points), max(y for x,y in points)
    scale = min(660/(x1-x0), 415/(y1-y0))
    points = [((x-x0)*scale + (760-(x1-x0)*scale)/2, (y-y0)*scale+34) for x,y in points]
    if points[0] != points[-1]: points.append(points[0])
    height = math.ceil((y1-y0)*scale+125)
    canvas = Image.new("RGBA", (760,height))
    shadow = ImageDraw.Draw(canvas)
    shadow.line([(x+4,y+59) for x,y in points], fill=(20,0,9,150), width=31,joint="curve")
    canvas=canvas.filter(ImageFilter.GaussianBlur(14))
    draw=ImageDraw.Draw(canvas)
    segments=sorted(zip(points,points[1:]),key=lambda e:(e[0][1]+e[1][1])/2)
    for (x,y),(u,v) in segments:
        dx,dy=u-x,v-y
        norm=math.hypot(dx,dy) or 1
        light=0.4+0.6*abs(dy/norm)
        color=mix(base, '080810', .82-.41*light)
        for offset in range(56,0,-2):
            draw.line([(x,y+offset),(u,v+offset)],fill=color,width=21)
            draw.ellipse((x-10,y+offset-8,x+10,y+offset+8),fill=color)
    draw.line(points,fill='#'+edge,width=24,joint="curve")
    draw.line(points,fill='#'+base,width=19,joint="curve")
    canvas.save(target,'WEBP',quality=92,method=6)


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("release", type=Path)
    ap.add_argument("resources",type=Path)
    ap.add_argument("--preview", type=Path, action="append", default=[])
    args=ap.parse_args()
    out=args.resources/'rawfile'/'round-detail'
    out.mkdir(exist_ok=True,parents=True)
    colors = json.loads(Path(__file__).with_name('venue-colors.json').read_text(encoding='utf8'))
    swatches = colors['venues'].copy()
    countries = {}
    for country, value in colors['countries'].items():
        if isinstance(value, list):
            swatches[country] = value
        countries[country] = country if isinstance(value, list) else value
    for alias, country in colors['countryAliases'].items():
        countries[alias] = countries[country]
    write_themes(args.resources, {k: palette(*v) for k,v in swatches.items()}, countries, args.preview)
    for src in (args.resources/'base'/'media').glob('circuit_*_dark.svg'):
        venue = src.stem[8:-5]
        relief(src, out/(venue+'.webp'), *swatches[venue])
    with ZipFile(args.release) as release:
        circuits={r['id']: r for r in json.loads(release.read('f1db-circuits.json'))}
        themes = {key: colors['circuitAliases'].get(key, key if key in swatches else countries[c['countryId']])
                  for key, c in circuits.items()}
        facts={r['date']:{'circuit':circuits[r['circuitId']]['fullName'],'theme':themes[r['circuitId']],'length':r['courseLength'],'laps':r['scheduledLaps'] or r['laps'],
                          'turns':r['turns'],'distance':r['scheduledDistance'] or r['distance'],'direction':r['direction']}
               for r in json.loads(release.read('f1db-races.json'))}
    (out/'facts.json').write_text(json.dumps(facts,ensure_ascii=False,separators=(',',':')),encoding='utf8')


if __name__=='__main__':
    main()
