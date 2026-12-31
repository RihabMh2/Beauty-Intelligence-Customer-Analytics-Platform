import json,sys,collections,re
d=sys.argv[1]
def load(f): return [json.loads(l) for l in open(f"{d}/{f}")]
rev=load("rev.jsonl"); meta=load("meta.jsonl"); obf=load("obf.jsonl")
print("REV keys",{k:type(v).__name__ for k,v in rev[0].items()})
print("REV ts sample",rev[0]["timestamp"], "helpful key", [k for k in rev[0] if 'help' in k])
print("REV asin!=parent", sum(r['asin']!=r['parent_asin'] for r in rev),"/",len(rev))
print("META keys",{k:type(v).__name__ for k,v in meta[0].items()})
print("META price types",collections.Counter(type(m.get('price')).__name__ for m in meta))
print("META store null",sum(not m.get('store') for m in meta))
dk=collections.Counter(k for m in meta for k in (m.get('details') or {}))
print("META details keys top",dk.most_common(25))
print("META main_category",collections.Counter(m.get('main_category') for m in meta).most_common(5))
print("META categories nonempty",sum(bool(m.get('categories')) for m in meta))
upc=[m['details'][k] for m in meta for k in (m.get('details') or {}) if re.search('upc|ean|gtin|barcode',k,re.I)]
print("META barcode-like details",len(upc),upc[:5])
print("OBF n keys",len(obf[0]))
fill=collections.Counter(k for o in obf for k,v in o.items() if v not in (None,"",[],{}))
for k in ["code","product_name","brands","brands_tags","categories_tags","ingredients_text","ingredients_tags","countries_tags","quantity","last_modified_t","created_t","labels_tags","image_url","nutriscore_grade","stores","purchase_places","origins"]:
    print(" OBF",k,fill.get(k,0),"/",len(obf))
print("OBF code samples",[o.get('code') for o in obf[:8]])
print("OBF code len dist",collections.Counter(len(str(o.get('code',''))) for o in obf).most_common(6))
# brand overlap
mb={ (m.get('store') or '').strip().lower() for m in meta}-{''}
ob=set()
for o in obf:
    for b in (o.get('brands') or '').split(','):
        b=b.strip().lower()
        if b: ob.add(b)
print("brand: amazon stores",len(mb),"obf brands",len(ob),"exact overlap",len(mb&ob),sorted(mb&ob)[:20])
