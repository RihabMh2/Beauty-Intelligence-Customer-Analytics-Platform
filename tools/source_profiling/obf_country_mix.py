import json,sys,gzip,collections
d=sys.argv[1]
c=collections.Counter(); n=0
with gzip.open(f"{d}/obf.jsonl.gz","rt") as f:
    for l in f:
        try:o=json.loads(l)
        except: continue
        n+=1
        for t in (o.get('countries_tags') or [])[:1]: c[t]+=1
print(n, c.most_common(5))
