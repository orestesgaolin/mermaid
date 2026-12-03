"""Refresh compact geometry snapshots against the published Java ELK provider."""
import argparse
import json
from pathlib import Path
import random
import subprocess
import sys

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output',type=Path,help='JVM compiler and oracle working directory')
    parser.add_argument('--check',action='store_true')
    args=parser.parse_args()
    work=args.output.resolve()
    work.mkdir(parents=True,exist_ok=True)
    here=Path(__file__).resolve().parent
    destination=here.parents[3]/'packages/elk/test/fixtures/vertiflex_reference.json'
    cases=[]
    rng=random.Random(38491)
    for i in range(24):
        count=4+i%9
        constrained=i%3!=0
        strategy='STRAIGHT' if i%2==0 else 'BEND'
        nodes=[]
        edges=[]
        minimums=[]
        for index in range(count):
            parent=rng.randrange(index) if index else None
            minimum=minimums[parent]+nodes[parent]['height']+35 if index else 0
            y=minimum+rng.randrange(50) if constrained else minimum
            options={'elk.vertiflex.verticalConstraint':y} if constrained else {}
            nodes.append(dict(id=f'n{index}',width=rng.randrange(22,70),height=rng.randrange(16,54),layoutOptions=options))
            minimums.append(y)
            if index:
                edges.append(dict(id=f'e{index}',sources=[f'n{parent}'],targets=[f'n{index}']))
        layout={'elk.algorithm':'vertiflex','elk.vertiflex.layoutStrategy':strategy}
        if i%4==0:layout['elk.vertiflex.considerNodeModelOrder']=False
        if i%5==0:layout['elk.vertiflex.layerDistance']=30
        if i%7==0:layout['elk.padding']='[top=12,left=8,right=19,bottom=11]'
        cases.append(dict(title=f'{strategy} tree {i}',input=dict(id='r',layoutOptions=layout,children=nodes,edges=edges)))
    inputs=work/'vertiflex-inputs.json'
    outputs=work/'vertiflex-oracle.json'
    inputs.write_text(json.dumps(cases))
    subprocess.run([sys.executable,here.parent/'provider_layout/run.py',work,'--reference-inputs',inputs,'--reference-output',outputs],check=True)
    cases=[]
    for title,case in json.loads(outputs.read_text()).items():
        out=case['output']
        cases.append(dict(name=title,input=case['input'],width=out['width'],height=out['height'],
            positions=[[c['x'],c['y']] for c in out['children']],routes=[
                [[p['x'],p['y']]for p in [s['startPoint'],*s.get('bendPoints',[]),s['endPoint']]]
                for edge in out['edges'] for s in edge['sections']]))
    data='[\n'+',\n'.join(json.dumps(c,separators=(',',':')) for c in cases)+'\n]\n'
    if args.check:
        if data!=destination.read_text():raise SystemExit('Outdated VertiFlex fixture')
    else:
        destination.write_text(data)

if __name__=='__main__':main()
