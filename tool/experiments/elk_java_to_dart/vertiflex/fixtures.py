"""Refresh compact geometry snapshots against the published Java ELK provider."""
import argparse
import json
from pathlib import Path
import random
import subprocess
import sys

def shape_cases():
    scenarios = [
        ('crowded outside port labels', {'elk.portLabels.placement':'[OUTSIDE,SPACE_EFFICIENT]'}, {}),
        ('crowded inside port labels', {'elk.portLabels.placement':'[INSIDE]'}, {}),
        ('edge end labels', {}, {'elk.spacing.labelNode':8}),
        ('sized inside port labels', {'elk.nodeSize.constraints':'[PORTS,NODE_LABELS,PORT_LABELS,MINIMUM_SIZE]','elk.portLabels.placement':'INSIDE','elk.nodeLabels.placement':'[INSIDE,H_LEFT,V_TOP]'}, {}),
        ('sized fixed ports', {'elk.nodeSize.constraints':'[PORTS]','elk.portConstraints':'FIXED_POS'}, {}),
        ('sized fixed ratios', {'elk.nodeSize.constraints':'[PORTS]','elk.portConstraints':'FIXED_RATIO'}, {}),
        ('surrounding port padding', {}, {'elk.spacing.portsSurrounding':'[left=4,right=8,top=3,bottom=7]'}),
        ('crowded sized ports', {'elk.nodeSize.constraints':'[PORTS,PORT_LABELS]'}, {}),
        ('distributed', {}, {}),
        ('centered ports', {'elk.portAlignment.default':'CENTER'}, {}),
        ('port order', {'elk.portConstraints':'FIXED_ORDER'}, {}),
        ('fixed port positions', {'elk.portConstraints':'FIXED_POS'}, {}),
        ('fixed port ratios', {'elk.portConstraints':'FIXED_RATIO'}, {}),
        ('outside labels', {'elk.nodeLabels.placement':'[OUTSIDE,H_CENTER,V_BOTTOM]'}, {}),
        ('inside labels', {'elk.nodeLabels.placement':'[INSIDE,H_RIGHT,V_BOTTOM]'}, {}),
        ('inside port labels', {'elk.portLabels.placement':'[INSIDE]'}, {}),
        ('explicit spacing', {'elk.nodeLabels.placement':'[OUTSIDE,H_RIGHT,V_TOP,H_PRIORITY]'},
            {'elk.spacing.labelLabel':3,'elk.spacing.labelNode':8,'elk.spacing.labelPortHorizontal':5}),
        ('port sizing', {'elk.nodeSize.constraints':'[PORTS,NODE_LABELS,PORT_LABELS,MINIMUM_SIZE]'}, {}),
        ('label sizing', {'elk.nodeSize.constraints':'[NODE_LABELS]','elk.nodeLabels.placement':'[INSIDE,H_LEFT,V_TOP]'}, {}),
        ('minimum sizing', {'elk.nodeSize.constraints':'[MINIMUM_SIZE]','elk.nodeSize.minimum':'(46,27)'}, {}),
        ('omitted micro layout', {}, {'elk.omitNodeMicroLayout':'true'}),
    ]
    for title, options, root in scenarios:
        ports = []
        for i, side in enumerate(['NORTH']*6 if title.startswith('crowded') else ['WEST','EAST','NORTH','SOUTH','NORTH']):
            ports.append(dict(id=f'p{i}', width=6, height=4, x=7*i, y=4*i,
                layoutOptions={'elk.port.side':side,'elk.port.borderOffset':2,'elk.port.index':5-i},
                labels=[dict(text=f'port {i}',width=21,height=9)]))
        node = dict(id='a',width=80,height=40,ports=ports,layoutOptions=options,
                    labels=[dict(text='first',width=32,height=12,x=3,y=7),dict(text='second',width=23,height=9)])
        edge = dict(id='e',sources=['a'],targets=['b'])
        if title == 'edge end labels':
            edge['labels']=[dict(text=k,width=71,height=12,layoutOptions={'elk.edgeLabels.placement':k})
                            for k in ['HEAD','TAIL']]
        yield dict(title=f'shapes {title}',input=dict(id='r',
            layoutOptions={'elk.algorithm':'vertiflex',**root},
            children=[node,dict(id='b',width=20,height=20)],
            edges=[edge]))

def shape_rect(shape):
    return [shape.get(key, 0) for key in ('x','y','width','height')]

def shape_output(node):
    return dict(rect=shape_rect(node), labels=[shape_rect(l) for l in node.get('labels',[])],
                ports=[dict(id=p['id'],rect=shape_rect(p),labels=[shape_rect(l) for l in p.get('labels',[])])
                       for p in node.get('ports',[])])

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
    cases.extend(shape_cases())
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
        if title.startswith('shapes '):
            cases[-1]['shapes']=[shape_output(n) for n in out['children']]
    data='[\n'+',\n'.join(json.dumps(c,separators=(',',':')) for c in cases)+'\n]\n'
    if args.check:
        if data!=destination.read_text():raise SystemExit('Outdated VertiFlex fixture')
    else:
        destination.write_text(data)

if __name__=='__main__':main()
