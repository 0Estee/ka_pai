"""Split the approved four-tile card sheets and validate them against the playable library."""
from pathlib import Path
import argparse, csv, hashlib, json
import numpy as np
from PIL import Image

root=Path(__file__).resolve().parents[1]
folder=root/'output/imagegen'
target=root/'godot/assets/card_art_redrawn'
manifest=list(csv.DictReader((root/'docs/card-art-redraw-manifest.csv').open(encoding='utf-8-sig')))
cards=json.loads((root/'godot/data/cards.json').read_text(encoding='utf-8-sig'))['cards']
live={c['id']:c['name'] for c in cards if not c.get('legacy')}
assert len(live)==252 and all(live.get(r['id'])==r['name'] for r in manifest if r['id'] in live)
queue=[r['id'] for r in manifest if r['id'] in live and r['id']!='K01']
assert len(queue)==len(set(queue))==251
# Portraits and landscapes reaching the edge are deliberate. Do not mirror any foreground.
overrides={
    "U397": (257, 230, 604),
    "U23": (253, 253, 504),
    "U31": (253, 253, 504),
    "U32": (253, 253, 504),
    "U387": (253, 253, 504),
}
def tile_crop(tile,cid):
    a=np.asarray(tile.convert('RGB'))
    h,w=a.shape[:2]
    ink=(a[:,:,0]<93)&(a[:,:,1]<73)&(a[:,:,2]<66)
    # Isolate the dark contour; disregard isolated speckles of paper grain.
    def bounds(v):
        idx=np.flatnonzero(v>4)
        return (int(idx[0]),int(idx[-1])+1) if len(idx)>20 else (0,len(v))
    l,r=bounds(ink.sum(0))
    t,b=bounds(ink.sum(1))
    cx=int(np.clip((l+r)//2,w//2-30,w//2+30))
    cy=int(np.clip((t+b)//2,h//2-30,h//2+30))
    side=max(w,h,round(max(r-l,b-t)/0.762))
    # With an open portrait at the base, extend the sky and sides only.
    if b>=h-4:
        side=max(510,round((r-l)/0.79),b-t+38)
        cy=h-side//2
    if l<4 or r>=w-4: side=min(side,550)
    if t<4 and b>=h-4: side=h
    cx,cy,side=overrides.get(cid,(cx,cy,side))
    side=2*(side//2)
    # Extend the outer background without reflecting limbs or creating a fake second horizon.
    rng=np.random.default_rng(sum(map(ord,cid)))
    def extend(a,origin,size):
        length,width=a.shape[:2]
        indices=np.arange(origin,origin+size)
        res=a[indices.clip(0,length-1)].copy()
        for edge in (0,length-1):
            ext=np.where(indices<0 if not edge else indices>=length)[0]
            if not len(ext): continue
            # Resample paper grain tangentially, staying on the same color plane.
            band=a[:6] if not edge else a[-6:]
            line=band.mean(axis=0)
            strips=rng.integers(0,len(band),size=(len(ext),width))
            cols=np.arange(width)
            candidates=(cols+rng.integers(-17,18,size=strips.shape)).clip(0,width-1)
            similar=np.abs(line[candidates]-line).max(axis=2)<24
            res[ext]=band[strips,np.where(similar,candidates,cols)]
        return res
    new=extend(a.swapaxes(0,1),cx-side//2,side).swapaxes(0,1)
    new=extend(new,cy-side//2,side)
    return Image.fromarray(new).resize((384,384),Image.Resampling.LANCZOS)

def split(rebuild=False):
    for i in range(1,64):
        path=folder/f'sheets/sheet-{i:02}.png'
        if not path.exists(): continue
        ids=queue[4*(i-1):4*i]
        if not rebuild and all((target/(cid+'.png')).exists() for cid in ids): continue
        with Image.open(path) as im:
            assert im.size==(1024,1024),path
            a=np.array(im.convert('RGB'),dtype=np.int16)
            def seam(arr):
                scores=np.abs(np.diff(arr[:,461:563],axis=1)).mean((0,2))
                return 462+int(scores.argmax())
            x,y=seam(a),seam(a.swapaxes(0,1))
            if abs(x-512)>4 or abs(y-512)>4: raise ValueError((path,x,y))
            for j,cid in enumerate(ids):
                box=(x+3 if j%2 else 2,y+3 if j>=2 else 2,1022 if j%2 else x-3,1022 if j>=2 else y-3)
                pic=tile_crop(im.crop(box),cid)
                pic.save(target/(cid+'.png'),compress_level=3)
    files={p.stem for p in target.glob('*.png')}
    print('present',len(files),'missing sheets',[i for i in range(1,64) if not set(queue[(i-1)*4:i*4]).issubset(files)])
    assert files<=set(live)
    if files==set(live):
        hashes=set()
        for cid in files:
            with Image.open(target/(cid+'.png')) as im:
                assert im.size==(384,384) and im.format=='PNG'
                hashes.add(hashlib.sha256(im.convert('RGB').tobytes()).digest())
        assert len(hashes)==len(live)
        print('unique pixel hashes',len(hashes))

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--rebuild',action='store_true')
    split(parser.parse_args().rebuild)
