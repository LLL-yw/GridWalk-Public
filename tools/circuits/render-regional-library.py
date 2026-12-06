"""Prepare reviewed regional racing lines for the common offline model renderer."""
import argparse
import hashlib
import json
import re
from pathlib import Path

import numpy as np
import cv2

ROOT = Path(__file__).resolve().parents[2]
PALETTE = json.loads((ROOT/'tools/circuits/venue-colors.json').read_text('utf8'))
# These traced outlines were compared with the original diagram (including internal branches).
REVIEWED = set("""
f2b468c385f0ced2 9868dfaaa2de870e 98846cf75f4a7a24 25f433b938778f7f e4009626d6887d08
d9fe9538bf313d93 adcf9703257c340c 8fef3a6800ebd5bb 89bf63888d29f247 69304831bf80bfff
e9963128ac314658 21c05e16989b5983 c294bd92be2c6b8a f322a7278071a7e9 998bc74e2d644727
7722e47a7baea42c 90197d9b02f427ca 5f95737e12717a23 8cf1d358b445ff80 27060a71f5657b23
96f65d8a84e4375b ef865750d5733a3d 04ab21537789b3bc c2d7acce3e278138
4d780907072a2425
""".split())
# Pixel coordinates on the 640-wide published map. Follow the two Mulsanne chicanes
# and Porsche curves, excluding the yellow public-road bypass and grey Bugatti course.
LE_MANS_2018 = [
    (3,320),(7,334),(15,348),(24,355),(35,368),(47,384),(60,400),(73,405),
    (81,403),(92,414),(106,422),(120,422),(140,419),(159,416),(178,412),
    (190,412),(192,404),(201,404),(204,400),(213,398),(221,392),(225,391),
    (246,384),(263,376),(272,370),(280,369),(291,369),(308,364),(316,363),
    (327,369),(339,366),(347,360),(351,351),(362,346),(374,343),(381,344),
    (391,349),(399,353),(408,354),(416,350),(425,341),(433,331),(444,322),
    (455,313),(474,299),(489,288),(508,280),(524,274),(539,268),(539,265),
    (527,245),(521,234),(521,231),(524,228),(540,224),(548,216),(560,190),
    (572,159),(581,129),(589,95),(593,60),(595,25),(595,6),(590,3),
    (570,7),(526,20),(482,32),(454,39),(441,44),(423,54),(412,54),(407,54),
    (404,57),(404,63),(398,67),(365,86),(331,106),(297,126),(276,136),
    (264,138),(257,139),(252,143),(251,150),(245,155),(232,165),(225,166),
    (220,169),(215,178),(210,182),(170,204),(131,226),(100,243),(90,246),
    (85,245),(79,249),(75,255),(64,259),(52,264),(35,280),(16,300),(6,309)
]


def normalized_line(points):
    points = np.asarray(points, dtype=float)
    points = (points - (points.max(axis=0)+points.min(axis=0))/2) * (464/np.ptp(points,axis=0).max())+250
    return 'M'+'L'.join(f'{x:.1f} {y:.1f}' for x,y in points)+'Z'


def clean_pixel_line(path):
    """Remove staircase edges below one unit on a 464-unit course diagram."""
    points = np.array(re.findall(r'[ML]([-.\d]+) ([-.\d]+)', path), dtype=np.float32)
    if len(points) < 3 or not path.endswith('Z'):
        raise ValueError('Expected a closed, normalized pixel trace')
    corners = cv2.approxPolyDP(points, 1.05, True).reshape(-1, 2)
    return 'M' + 'L'.join(f'{x:.1f} {y:.1f}' for x, y in corners) + 'Z'


PLACES = {
    'shanghai':'shanghai|pekin|pekín|sanya|hong kong', 'losail':'lusail|losail|qatar',
    'suzuka':'fuji|tokyo|motegi', 'bahrain':'bahrain', 'jeddah':'diriyah|jeddah',
    'monza':'rome|roma|monza|misano', 'imola':'imola', 'silverstone':'silverstone|battersea|london',
    'monaco':'monaco|mónaco|monte carlo', 'catalunya':'catalunya|jarama|valencia|madrid',
    'vegas':'las vegas', 'miami':'miami|homestead', 'interlagos':'sao paulo|são paulo|interlagos|anhembi',
    'rodriguez':'rodríguez|rodriguez|mexico|puebla|abed', 'villeneuve':'montreal|toronto|edmonton|markham',
    'spa':'francorchamps', 'sepang':'putrajaya', 'france':'sarthe|le mans|paris',
    'germany':'berlin|tempelhof|nürburg', 'switzerland':'bern|zurich', 'morocco':'marrakech',
    'south-africa':'cape town', 'south-korea':'seoul', 'india':'hyderabad',
    'portugal':'algarve', 'russia':'москва', 'argentina':'buenos aires', 'americas':'austin|americas',
}


def colors(title, series):
    for key, pattern in PLACES.items():
        if re.search(pattern, title, re.I):
            return PALETTE['venues'].get(key) or PALETTE['countries'][key]
    return PALETTE['countries']['united-states-of-america'] if series == 'indycar' else PALETTE['venues']['neutral']


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('cache',type=Path)
    parser.add_argument('manifest',type=Path)
    args = parser.parse_args()
    def read(name): return json.loads((args.cache/name).read_text('utf8'))
    files, traces = read('files/files.json'), read('traces.json')
    vector_paths = read('svg-courses.json')
    selected_elements = json.loads((ROOT/'tools/circuits/reviewed-vector-elements.json').read_text('utf8'))
    ink_paths = read('ink-courses.json')
    recipes = json.loads(Path(__file__).with_name('reviewed-raster-inks.json').read_text('utf8'))
    drawings = json.loads(Path(__file__).with_name('reviewed-drawings.json').read_text('utf8'))
    fingerprints = json.loads(Path(__file__).with_name('reviewed-originals.sha256.json').read_text('utf8'))
    models, events, geometry, evidence = {}, {}, {}, {}
    for event, row in sorted(read('matches.json').items()):
        original = files[row['file']]
        filename = original['file']
        stem = Path(filename).stem
        model = 'archive-'+stem
        events[event] = model
        evidence[event] = {k:row[k] for k in ('source','layoutSource') if k in row}
        if event.startswith('fe:2019-2020:') and row['race']=='Berlin':
            evidence[event]['variant'] = {
                'Berlin Layout 2020reverse.png':'反向布局',
                'Berlin Tempelhof 2020 circuit.svg':'标准布局',
                'Berlin Layout 2020extended.png':'延长布局'
            }[row['file']]
            evidence[event]['layoutSource']='https://www.fia.com/news/fia-formula-e-returns-racing-six-races-row-berlin'
        if model in models: continue
        if hashlib.sha256((args.cache/'files'/filename).read_bytes()).hexdigest() != fingerprints.get(filename):
            raise ValueError('Original changed; review the racing line again: '+original['title'])
        face,rim = colors(original['title'], row['series'])
        shape = dict(face=face,rim=rim)
        if original['title'] in drawings:
            shape['bounds'], shape['d'] = drawings[original['title']]
        elif original['title']=='Circuit de la Sarthe v2.png':
            shape['d'] = normalized_line(LE_MANS_2018)
        elif filename in selected_elements:
            shape['d'] = next(item['d'] for item in vector_paths[filename] if item['id']==selected_elements[filename])
        elif filename in recipes:
            shape['d'] = clean_pixel_line(ink_paths[filename][recipes[filename][1]])
        elif stem in REVIEWED:
            shape['d'] = clean_pixel_line(traces[filename])
        else:
            raise ValueError('No reviewed racing line for '+original['title'])
        geometry[model] = shape
        models[model] = dict(title=original['title'],url=original['url'],
            credit=' · '.join(filter(None,(original['artist'], original['license'], '依据原线路制作浮雕'))),
            licenseUrl=original['licenseUrl'])
    args.manifest.write_text(json.dumps(dict(models=models,events=events,evidence=evidence,
        geometry=geometry),ensure_ascii=False),'utf8')
    print(f'{len(events)} races, {len(geometry)} reviewed racing lines')


if __name__ == '__main__':
    main()
