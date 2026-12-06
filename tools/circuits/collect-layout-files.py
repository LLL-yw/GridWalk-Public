"""Fetch the Commons originals and attribution for diagrams named in dated race reports."""
import argparse
import concurrent.futures
import hashlib
import json
import time
from pathlib import Path
from bs4 import BeautifulSoup
import requests


def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('cache',type=Path); ap.add_argument('--proxy')
    args=ap.parse_args();base=args.cache/'files';base.mkdir(exist_ok=True)
    names={n for f in args.cache.glob('*.race.json') for b in json.loads(f.read_text('utf8')) for n in b['files']}
    if (args.cache/'matches.json').exists():
        names.update(v['file'] for v in json.loads((args.cache/'matches.json').read_text('utf8')).values())
    state=base/'files.json'
    known=json.loads(state.read_text('utf8')) if state.exists() else {}
    names=sorted(names-known.keys())
    proxies={'https':args.proxy} if args.proxy else None
    def get(url,**kwargs):
        for attempt in range(3):
            res=requests.get(url,proxies=proxies,timeout=(10,45),headers={'User-Agent':'GridWalk circuit archive/1.0 (https://github.com/LLL-yw/HarF1)'},**kwargs)
            if res.status_code not in (429,503):
                res.raise_for_status(); return res
            time.sleep(10)
        raise ValueError('Rate limited')
    def clean(s): return ' '.join(BeautifulSoup(s,'html.parser').stripped_strings)
    def download(page):
        info=page['imageinfo'][0]; meta=info.get('extmetadata',{})
        title=page['title'][5:].replace('_',' ')
        name=hashlib.sha256(title.encode()).hexdigest()[:16]+Path(title).suffix.lower()
        target=base/name
        if not target.exists():
            raw=get(info['url']).content
            if not 40<len(raw)<20_000_000: raise ValueError('Invalid diagram size')
            target.write_bytes(raw)
        return title,{'file':name,'title':title,'url':info['descriptionurl'],
                      'artist':clean(meta.get('Artist',{}).get('value','')),
                      'license':clean(meta.get('LicenseShortName',{}).get('value','')),
                      'licenseUrl':meta.get('LicenseUrl',{}).get('value','')}
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        for start in range(0,len(names),25):
            group=names[start:start+25]
            try:
                reply=get('https://commons.wikimedia.org/w/api.php',params={'action':'query','titles':'|'.join('File:'+n for n in group),'prop':'imageinfo','iiprop':'url|extmetadata','format':'json','redirects':1}).json()['query']
                rename={v['from'][5:]:v['to'][5:] for v in reply.get('redirects',[])+reply.get('normalized',[])}
                jobs=[pool.submit(download,p) for p in reply['pages'].values() if 'imageinfo' in p]
                for job in jobs:
                    try:
                        title,entry=job.result(); known[title]=entry
                    except Exception as e: print(str(e)[:160],flush=True)
                for src,dst in rename.items():
                    if dst in known: known[src]=known[dst]
                state.write_text(json.dumps(known,ensure_ascii=False,indent=1),'utf8')
            except Exception as e: print(str(e)[:160],flush=True)
    print('Originals with metadata:',len(known))

if __name__=='__main__': main()
