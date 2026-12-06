"""Package the season-matched, transparent Formula E car profiles for focus widgets."""
import argparse
import io
import json
from pathlib import Path
from urllib.parse import unquote, urlsplit
from urllib.request import urlopen

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / 'entry/src/main/resources/rawfile'


def read_image(url, directory):
    if directory:
        return Image.open(directory / unquote(urlsplit(url).path.rsplit('/', 1)[1]))
    with urlopen(url, timeout=30) as response:
        return Image.open(io.BytesIO(response.read()))


def ground_shadow(car):
    width, height = car.size
    alpha = car.getchannel('A').point(lambda value: 255 if value >= 160 else 0)
    bottom = alpha.getbbox()[3]
    depth = max(4, round(height * 0.045))
    mask = Image.new('L', (width, height + depth * 2))
    draw = ImageDraw.Draw(mask)
    draw.ellipse((width * 0.04, bottom - depth, width * 0.96, bottom + depth), fill=115)
    # The two lowest opaque patches follow the tyres, including on reversed profiles.
    band = alpha.crop((0, bottom - max(2, depth // 3), width, bottom))
    columns = band.getprojection()[0]
    start = None
    for x, occupied in enumerate([*columns, 0]):
        if occupied and start is None:
            start = x
        elif not occupied and start is not None:
            if x - start > width * 0.008:
                draw.ellipse((start - depth, bottom - depth, x + depth, bottom + depth // 2), fill=210)
            start = None
    plate = Image.new('RGBA', mask.size)
    plate.putalpha(mask.filter(ImageFilter.GaussianBlur(depth * 0.43)))
    plate.alpha_composite(car)
    return plate


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--sources', type=Path, help='Offline originals named as in the source URLs')
    options = parser.parse_args()
    manifest = json.loads((ROOT / 'tools/media/series-widget-car-sources.json').read_text('utf-8'))
    output = RAW / 'team-sideviews'
    output.mkdir(parents=True, exist_ok=True)
    for team, url in manifest['sources'].items():
        if not team.startswith('fe-'):
            continue
        image = read_image(url, options.sources).convert('RGBA')
        assert image.getchannel('A').getextrema() == (0, 255), team
        # Keep both wings and original sponsor lettering, including right-facing cars.
        image = image.crop(image.getbbox())
        image.thumbnail((1644, 500), Image.Resampling.LANCZOS)
        ground_shadow(image).save(output / (team + '.webp'), quality=94, method=6, alpha_quality=100)


if __name__ == '__main__':
    main()
