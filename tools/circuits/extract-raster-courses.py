"""Separate the published racing-line ink from labels, basemaps and direction keys."""
import argparse
import json
from pathlib import Path
from importlib import import_module

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageOps

normalized_line = import_module('render-regional-library').normalized_line


def route_mask(rgb, selector):
    hsv = cv2.cvtColor(rgb, cv2.COLOR_RGB2HSV)
    gray = cv2.cvtColor(rgb, cv2.COLOR_RGB2GRAY)
    hue, sat, value = cv2.split(hsv)
    filters = [gray<70, gray<120, (gray<180)&(sat<100), (hue>75)&(hue<115)&(sat>75),
               (hue<12)&(sat>90), (hue>105)&(hue<150)&(sat>50), (gray<210)&(sat<60),
               (sat>65)&(value>40)]
    ink = cv2.morphologyEx(filters[selector].astype('uint8'), cv2.MORPH_CLOSE, np.ones((3,3),np.uint8))
    count,labels,stats,_ = cv2.connectedComponentsWithStats(ink)
    if count<2: raise ValueError('No circuit ink')
    largest = 1+stats[1:,cv2.CC_STAT_AREA].argmax()
    return np.uint8(labels==largest)*255


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('cache',type=Path)
    folder = ap.parse_args().cache
    recipes = json.loads(Path(__file__).with_name('reviewed-raster-inks.json').read_text('utf8'))
    library = {}
    cards = []
    for file, (selector, _) in recipes.items():
        original = Image.open(folder/'raster'/(file+'.png')).convert('RGB')
        ink = route_mask(np.asarray(original),selector)
        contours,parents = cv2.findContours(ink,cv2.RETR_CCOMP,cv2.CHAIN_APPROX_NONE)
        ext = max((i for i,p in enumerate(parents[0]) if p[3]==-1),key=lambda i:cv2.contourArea(contours[i]))
        children = [i for i,p in enumerate(parents[0]) if p[3]==ext]
        children.sort(key=lambda i:-cv2.contourArea(contours[i]))
        outer_area = cv2.contourArea(contours[ext])
        selected = [ext]+[i for i in children[:3] if cv2.contourArea(contours[i])>outer_area*.09]
        library[file] = []
        card = Image.new('RGB',(650,84),'white')
        original.thumbnail((120,58));card.paste(original)
        d=ImageDraw.Draw(card)
        d.text((3,62),str(len(cards)+1)+' '+file[:8],fill='black')
        for j,idx in enumerate(selected):
            points = cv2.approxPolyDP(contours[idx],.58,True).reshape(-1,2)
            if len(points)<4: continue
            library[file].append(normalized_line(points))
            contour=Image.new('L',(ink.shape[1],ink.shape[0]))
            pen=ImageDraw.Draw(contour);xy=[tuple(p) for p in points.tolist()]
            pen.line(xy+[xy[0]],fill=255,width=3)
            contour=contour.crop(contour.getbbox());contour.thumbnail((114,58))
            card.paste(ImageOps.colorize(contour,'white','#8A2537'),(128+125*j,0))
            d.text((130+125*j,62),str(j),fill='black')
        cards.append(card)
    for i in range(0,len(cards),16):
        sheet=Image.new('RGB',(650,84*len(cards[i:i+16])),'white')
        for j,card in enumerate(cards[i:i+16]): sheet.paste(card,(0,j*84))
        sheet.save(folder/f'ink-{i//16}.jpg',quality=90)
    (folder/'ink-courses.json').write_text(json.dumps(library),'utf8')


if __name__=='__main__':
    main()
