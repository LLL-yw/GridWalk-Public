"""Generate transparent, theme-specific team marks from the audited originals."""
import argparse
import json
from pathlib import Path

from PIL import Image, ImageChops, ImageFilter, ImageOps


MEDIA = Path(__file__).resolve().parent
RAW = MEDIA.parents[1] / 'entry/src/main/resources/rawfile'
OUT = RAW / 'team-contours'


def variants():
    for mark in json.loads((MEDIA / 'team-marks.json').read_bytes()):
        yield RAW / 'team-marks' / mark['file'], mark.get('presentation')
    for choices in json.loads((MEDIA / 'standings-marks.json').read_bytes()).values():
        mark = choices['standard']
        yield RAW / 'f1-standings-marks' / mark['file'], mark.get('presentation')


def contour(path, style):
    im = Image.open(path).convert('RGBA')
    if style == 'single-ink':
        inverted = ImageOps.invert(im.convert('RGB')).convert('RGBA')
        inverted.putalpha(im.getchannel('A'))
        return inverted
    im.thumbnail((480, 480), Image.Resampling.LANCZOS)
    # A sub-vp contour at standings-row scale. Extend the canvas to protect cropped wordmarks.
    radius = max(1, round(max(im.size) * 0.010))
    im = ImageOps.expand(im, border=radius + 2, fill=(0, 0, 0, 0))
    dark_surface = style == 'dark-detail'
    ink = (233, 235, 230) if dark_surface else (49, 54, 61)
    luminance = im.convert('L')
    weight = luminance.point(lambda x: max(0, min(210, (165 - x) * 3 if dark_surface else (x - 128) * 3)))
    edge = ImageChops.multiply(weight, im.getchannel('A'))
    edge = edge.filter(ImageFilter.MaxFilter(2 * radius + 1)).filter(ImageFilter.GaussianBlur(radius * 0.32))
    layer = Image.new('RGBA', im.size, ink)
    layer.putalpha(edge)
    return Image.alpha_composite(layer, im)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--check', action='store_true')
    check = parser.parse_args().check
    if not check:
        OUT.mkdir(exist_ok=True)
    expected = set()
    marked = {(p, style) for p, style in variants() if style in ('dark-detail', 'light-detail', 'single-ink')}
    for path, style in sorted(marked):
        assert path.name not in expected, path.name
        expected.add(path.name)
        target = OUT / path.name
        result = contour(path, style)
        if check:
            with Image.open(target) as existing:
                assert existing.size == result.size
                assert not ImageChops.difference(existing.convert('RGBA'), result).getbbox(alpha_only=False), target
        else:
            result.save(target, lossless=True, exact=True)
    assert expected == {p.name for p in OUT.glob('*.webp')}
    print(f'{len(expected)} theme-specific transparent marks')


if __name__ == '__main__':
    main()
