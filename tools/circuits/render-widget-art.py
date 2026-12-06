"""Generate track SVGs from the reviewed event geometry. Team cards use official side views."""
import argparse
import json
import math
from xml.etree import ElementTree
from pathlib import Path

from shapely import affinity
from shapely.geometry import LineString, Polygon
from shapely.ops import unary_union
from svg.path import Move, parse_path

RAW = Path(__file__).resolve().parents[2] / 'entry/src/main/resources/rawfile'


def shade(color, factor):
    rgb = bytes.fromhex(color.lstrip('#'))
    return '#' + ''.join(f'{round(min(255, c * factor)):02x}' for c in rgb)


def highlight(color):
    channels = bytes.fromhex(color.lstrip('#'))
    return '#' + ''.join(f'{round(c + (255 - c) * .19):02x}' for c in channels)


def command(points):
    return 'M' + ' '.join(f'{x:.1f},{y:.1f}' for x, y in points) + 'Z'


def track(source, face, rim):
    # Normalize after tracing: source translations cancel when the layout is centered.
    strokes, points = [], []
    for segment in parse_path(source):
        if isinstance(segment, Move):
            if len(points) > 1:
                strokes.append(LineString(points))
            points = []
            continue
        steps = max(1, min(450, math.ceil(segment.length(error=0.02) / 1.8)))
        if not points:
            points.append((segment.start.real, segment.start.imag))
        for i in range(1, steps + 1):
            p = segment.point(i / steps)
            points.append((p.real, p.imag))
    if len(points) > 1:
        strokes.append(LineString(points))
    line = unary_union(strokes)
    x0, y0, x1, y1 = line.bounds
    scale = 470 / max(x1 - x0, y1 - y0)
    line = affinity.scale(line, scale, scale, origin=(x0, y0))
    ribbon = line.simplify(.38).buffer(8.4, quad_segs=4)
    deck = affinity.affine_transform(ribbon, [.96, -.40, .22, .67, 0, 0]).simplify(.35)
    x0, y0, x1, y1 = deck.bounds
    deck = affinity.translate(deck, 6-x0, 6-y0)
    width, height, depth = x1-x0+12, y1-y0+12, 29
    polys = deck.geoms if deck.geom_type == 'MultiPolygon' else [deck]
    top = []
    # Union the side faces before painting. Adjacent quads otherwise leave hairline
    # seams in the HarmonyOS SVG rasterizer, especially on the small form.
    solid = [deck, affinity.translate(deck, 0, depth)]
    for poly in polys:
        for ring in [poly.exterior, *poly.interiors]:
            coords = list(ring.coords)
            top.append(command(coords[:-1]))
            for (x, y), (u, v) in zip(coords, coords[1:]):
                if abs(x-u) > .001:
                    solid.append(Polygon([(x,y),(u,v),(u,v+depth),(x,y+depth)]))
    body = unary_union(solid).simplify(.3)
    bodies = body.geoms if body.geom_type == 'MultiPolygon' else [body]
    wall = ''.join(command(list(ring.coords)[:-1]) for part in bodies for ring in [part.exterior, *part.interiors])
    data = ''.join(top)
    layers = [f'<path d="{wall}" fill="url(#wall)" fill-rule="evenodd"/>']
    layers.append(f'<path d="{data}" fill="url(#paint)" fill-rule="evenodd" stroke="{shade(rim,.89)}" stroke-width="1.25" stroke-linejoin="round"/>')
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{math.ceil(width)}" height="{math.ceil(height+depth)}" viewBox="0 0 {width:.1f} {height+depth:.1f}">'
            f'<defs><linearGradient id="wall" x1="0%" y1="0%" x2="75%" y2="100%"><stop stop-color="{shade(face,.72)}"/><stop offset=".48" stop-color="{shade(face,.48)}"/><stop offset="1" stop-color="{shade(face,.34)}"/></linearGradient><linearGradient id="paint" x1="0%" y1="0%" x2="85%" y2="100%"><stop stop-color="{shade(face,1.10)}"/><stop offset=".34" stop-color="{highlight(face)}"/><stop offset=".68" stop-color="{face}"/><stop offset="1" stop-color="{shade(face,.93)}"/></linearGradient></defs>'
            + ''.join(layers) + '</svg>')


def render_cover_models():
    models = json.loads((RAW / 'event-tracks/index.json').read_text('utf-8'))['models']
    shared = json.loads(Path(__file__).with_name('shared-wec-layouts.json').read_text('utf-8'))
    for flat in sorted((RAW / 'cover-tracks').glob('*.svg')):
        if flat.stem in models or flat.stem in shared:
            continue
        paths = ElementTree.parse(flat).getroot().findall('.//{*}path')
        # The light/dark covers draw the same reviewed centerline with two stroke widths.
        shapes = {path.attrib['d'] for path in paths}
        if len(shapes) != 1:
            raise ValueError(f'Expected one course geometry in {flat}')
        rim = ElementTree.parse(RAW / 'cover-tracks-dark' / flat.name).getroot().findall('.//{*}path')[-1]
        (RAW / 'widget-tracks' / flat.name).write_text(
            track(shapes.pop(), paths[-1].attrib['stroke'], rim.attrib['stroke']), encoding='utf-8')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('geometry', type=Path, nargs='?', help='Event geometry. Omit to render additional calendar layouts only.')
    args = parser.parse_args()
    render_cover_models()
    if args.geometry is None:
        return
    geometry = json.loads(args.geometry.read_text('utf-8'))
    models = json.loads((RAW / 'event-tracks/index.json').read_text('utf-8'))['models']
    directory = RAW / 'widget-tracks'
    directory.mkdir(exist_ok=True)
    for key, model in models.items():
        (directory / (key+'.svg')).write_text(track(geometry[key]['d'], model['face'], model['rim']), 'utf-8')


if __name__ == '__main__':
    main()
