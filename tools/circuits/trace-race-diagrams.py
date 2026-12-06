"""Extract the centre between paired edges of a closed course. Save review sheets beside the output."""
from pathlib import Path
import argparse,json,math
import cv2
import numpy as np
from PIL import Image,ImageDraw

def trace(image):
    height,width=image.shape[:2]
    gray=cv2.cvtColor(image,cv2.COLOR_BGR2GRAY)
    hsv=cv2.cvtColor(image,cv2.COLOR_BGR2HSV)
    masks=[gray<n for n in (65,110,160)]
    masks += [((hsv[:,:,0].astype(int)-h+90)%180-90).__abs__()<12 for h in (0,24,55,93,115,155)]
    candidates=[]
    for idx,pixels in enumerate(masks):
        if idx>=3:pixels &= hsv[:,:,1]>95
        mask=pixels.astype('uint8')*255
        for size in (1,3,6):
            ink=cv2.morphologyEx(mask,cv2.MORPH_CLOSE,np.ones((size,size),np.uint8)) if size>1 else mask
            contours,hierarchy=cv2.findContours(ink,cv2.RETR_TREE,cv2.CHAIN_APPROX_NONE)
            if hierarchy is None:continue
            for j,c in enumerate(contours):
                inner=hierarchy[0][j][2]
                if inner<0:continue
                largest=contours[inner]
                while inner>=0:
                    if cv2.contourArea(contours[inner])>cv2.contourArea(largest):largest=contours[inner]
                    inner=hierarchy[0][inner][0]
                x,y,w,h=cv2.boundingRect(c)
                area=cv2.contourArea(c);inside=cv2.contourArea(largest)
                if w<width*.25 or h<height*.19 or w*h<width*height*.12 or not area:continue
                if x<2 and y<2 and x+w>=width-2 and y+h>=height-2:continue
                ratio=inside/area
                if not .48<ratio<.988 or area>w*h*.96:continue
                perimeter=cv2.arcLength(largest,True)
                if perimeter<max(w,h)*1.8:continue
                score=math.sqrt(w*h/(width*height))*ratio*(.99 if size>1 else 1)
                candidates.append((score,largest,c))
    if not candidates:return None
    _,inner,outer=max(candidates,key=lambda row:row[0])
    points=cv2.approxPolyDP(inner,.85,True).reshape(-1,2).astype(float)
    outer=outer.reshape(-1,2).astype(float)
    for n,p in enumerate(points):
        nearest=outer[((outer-p)**2).sum(axis=1).argmin()]
        if np.linalg.norm(nearest-p)<min(height,width)*.06:points[n]=(p+nearest)/2
    return points

def path_data(pts):
    lower=pts.min(axis=0); upper=pts.max(axis=0)
    pt=(pts-(upper+lower)/2)*(464/max(upper-lower))+250
    return 'M'+'L'.join(f'{x:.1f} {y:.1f}' for x,y in pt)+'Z'

def main():
    ap=argparse.ArgumentParser();ap.add_argument('root',type=Path);args=ap.parse_args()
    root=args.root
    names={v['file']:n for n,v in json.loads((root/'files/files.json').read_text('utf8')).items()}
    imgs={};cards=[];labels=[]
    for name,title in sorted(names.items(),key=lambda item:item[1].casefold()):
        p=root/'raster'/(name+'.png')
        if not p.exists():continue
        bgr=cv2.imread(str(p))
        if bgr is None:continue
        pts=trace(bgr)
        if pts is not None:imgs[name]=path_data(pts)
        scaled=Image.fromarray(cv2.cvtColor(bgr,cv2.COLOR_BGR2RGB));scaled.thumbnail((112,82))
        tile=Image.new('RGB',(216,106),'white');tile.paste(scaled,(0,0));draw=ImageDraw.Draw(tile)
        if pts is not None:
            factor=min(96/(np.ptp(pts[:,0]) or 1),78/(np.ptp(pts[:,1]) or 1))
            points=[(120+(x-pts[:,0].min())*factor,3+(y-pts[:,1].min())*factor) for x,y in pts]
            draw.line(points+points[:1],fill='#7f2442',width=2)
        draw.text((2,84),str(len(cards)+1)+' '+title[:27],fill='black')
        cards.append(tile);labels.append(name)
    for i in range(0,len(cards),32):
        sheet=Image.new('RGB',(864,math.ceil(len(cards[i:i+32])/4)*106),'#eee')
        for n,tile in enumerate(cards[i:i+32]):sheet.paste(tile,(n%4*216,n//4*106))
        sheet.save(root/f'review-{i//32+1}.jpg',quality=87)
    (root/'traces.json').write_text(json.dumps(imgs),'utf8')
    (root/'review-order.json').write_text(json.dumps(labels),'utf8')
    print('Closed track candidates',len(imgs),'of',len(cards))
if __name__=='__main__':main()
