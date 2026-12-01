"""Compare complete P3 node order, port order, side, constraints and next RNG state."""
from collections import Counter
import os
import gzip
import json
from pathlib import Path
import shutil
import subprocess
import sys

release=Path(sys.argv[1]).resolve()
here=Path(__file__).resolve().parent
work=release/'sweep'
shutil.copytree(here.parents[3]/"packages/elk/lib",work/'lib',dirs_exist_ok=True)
shutil.copyfile(here/'bridge.dart.in',work/'bridge.dart')
exe=work/'bridge'
subprocess.run(['dart','compile','exe',work/'bridge.dart','-o',exe],check=True)
counts=Counter()
corpus = sys.argv[2] if len(sys.argv)>2 else "pairs"
with subprocess.Popen([exe],env={**os.environ,"SWEEP_MODEL_ORDER":str(corpus=="sort").lower(),"SWEEP_ONE_SIDED":str("greedy-one" in corpus).lower(),"SWEEP_GREEDY":str(corpus.startswith("greedy")).lower()},stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True) as dart, gzip.open(work/(corpus+'.gz'),'rt') as pairs, (work/(corpus+'-mismatches.ndjson')).open('w') as err:
    for label in pairs:
        request=next(pairs); reference=json.loads(next(pairs))
        dart.stdin.write(request);dart.stdin.flush()
        result=json.loads(dart.stdout.readline())
        counts['calls']+=1
        if result==reference: counts['match']+=1
        else:
            fields=tuple(i for i in range(len(reference)) if isinstance(result,dict) or result[i]!=reference[i])
            counts[str(fields)]+=1
            err.write(json.dumps([label.strip(), json.loads(request),reference,result])+'\n')
    dart.stdin.close()
    if dart.wait(): raise ValueError('native worker failed')
print(counts)
if counts['match'] != counts['calls'] or not counts['calls']: raise AssertionError('complete P3 state differs')
