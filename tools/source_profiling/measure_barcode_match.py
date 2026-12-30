import json,sys,gzip,re
d=sys.argv[1]
def norm(c):
    c=re.sub(r'\D','',str(c))
    return c.lstrip('0') if c else None
obf=set();nobf=0
with gzip.open(f"{d}/obf.jsonl.gz","rt") as f:
    for l in f:
        try: o=json.loads(l)
        except: continue
        nobf+=1
        n=norm(o.get('code',''))
        if n: obf.add(n)
nm=nupc=hit=0;brand=0
with gzip.open(f"{d}/meta.jsonl.gz","rt") as f:
    for l in f:
        m=json.loads(l); nm+=1
        det=m.get('details') or {}
        if det.get('Brand') or m.get('store'): brand+=1
        u=det.get('UPC')
        if not u: continue
        nupc+=1
        if any(norm(x) in obf for x in re.split(r'[\s,]+',str(u)) if norm(x)): hit+=1
print(f"OBF products={nobf} distinct codes={len(obf)}")
print(f"Amazon All_Beauty meta items={nm} with UPC={nupc} ({nupc/nm:.1%}) matched to OBF={hit} ({hit/nm:.2%} of items, {hit/max(nupc,1):.2%} of UPC items); with brand/store={brand/nm:.1%}")
