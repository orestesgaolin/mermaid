"""Generate native shape, tree, compaction and layered phase geometry from Java ELK 0.12.2."""
import argparse
import copy
import json
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
DEST = HERE.parents[3] / 'packages/elk/test/fixtures/shape_and_compaction_jvm.json'


def graph(provider, options):
    nodes = []
    for i, (w, h) in enumerate([(62, 42), (44, 37), (72, 39), (38, 29), (41, 28)]):
        node = dict(id=f'n{i}', width=w, height=h, x=2*i, y=4*i,
                    layoutOptions={'elk.nodeLabels.placement':'[INSIDE,H_CENTER,V_CENTER]'},
                    labels=[dict(text=f'l{i}', x=w-6, y=5, width=17, height=8)],
                    ports=[dict(id=f'p{i}', width=4, height=5, x=w-4, y=h/2,
                                layoutOptions={'elk.port.side':'EAST'},
                                labels=[dict(text='pin',width=11,height=6)])])
        nodes.append(node)
    edges = [dict(id=f'e{i}',sources=[a],targets=[b])
             for i, (a,b) in enumerate([('p0','p1'),('n0','n2'),('n1','n3'),('n1','n4')])]
    edges[0]['labels'] = [dict(text='edge',x=7,y=3,width=23,height=9)]
    return dict(id='g',layoutOptions={'elk.algorithm':provider,**options},
                children=nodes,edges=edges)


def inputs():
    for style in ['shared labels','parent endpoint','two boundaries']:
        for merge in ['true','false']:
            node=dict(id='child',width=52,height=34,ports=[dict(id='pin',width=4,height=6)])
            cluster=dict(id='cluster',children=[node],layoutOptions={'elk.layered.mergeHierarchyEdges':merge})
            edges=[dict(id='e'+k,sources=['pin'],targets=[k]) for k in ['a','b']]
            if style=='shared labels':
                for i,e in enumerate(edges):
                    e['labels']=[dict(text=f'T{i}',width=15+i*3,height=7+i,layoutOptions={'elk.edgeLabels.placement':'TAIL'})]
            if style=='parent endpoint':
                cluster['ports']=[dict(id='parentPort',width=5,height=9,layoutOptions={'elk.port.side':'EAST'})]
                edges.append(dict(id='memberParent',sources=['pin'],targets=['parentPort']))
            if style=='two boundaries':
                cluster['children']=[dict(id='middle',children=[node],layoutOptions={'elk.layered.mergeHierarchyEdges':merge})]
            g=dict(id='g',layoutOptions={'elk.algorithm':'layered','elk.hierarchyHandling':'INCLUDE_CHILDREN'},children=[
                   cluster,dict(id='a',width=41,height=21),dict(id='b',width=32,height=19)],edges=edges)
            yield dict(title=f'Hierarchy {style} merge={merge}',input=g)

    for explicit_port in [True,False]:
        for merge_ports in [True,False]:
            for merge_boundary in [True,False]:
                for incoming in [True,False]:
                    options = {'elk.algorithm':'layered','elk.hierarchyHandling':'INCLUDE_CHILDREN',
                               'elk.layered.mergeEdges':str(merge_ports).lower(),
                               'elk.layered.mergeHierarchyEdges':str(merge_boundary).lower()}
                    inside = dict(id='inside',width=43,height=25)
                    compound = dict(id='cluster',children=[inside])
                    endpoint = 'inside'
                    if explicit_port:
                        inside['ports']=[dict(id='pin',width=3,height=5)]
                        endpoint = 'pin'
                    children=[compound,dict(id='a',width=47,height=30),dict(id='b',width=33,height=19)]
                    edges=[]
                    for target in ['a','b']:
                        u,v=(target,endpoint) if incoming else (endpoint,target)
                        edges.append(dict(id='e'+target,sources=[u],targets=[v]))
                    for child_setting in ('true','false'):
                        t = copy.deepcopy(dict(id='g',layoutOptions=options,children=children,edges=edges))
                        t['children'][0]['layoutOptions'] = {'elk.layered.mergeHierarchyEdges':child_setting,
                                                              'elk.layered.mergeEdges':str(merge_ports).lower()}
                        yield dict(title=f'Child merge={child_setting} explicit={explicit_port} ports={merge_ports} hierarchy={merge_boundary} incoming={incoming}',input=t)
                    yield dict(title=f'Hierarchy merge explicit={explicit_port} ports={merge_ports} hierarchy={merge_boundary} incoming={incoming}',
                               input=dict(id='g',layoutOptions=options,children=children,edges=edges))

    for direction in ['RIGHT','DOWN','LEFT','UP']:
        for style in ['plain','decorated','fixed sides','asymmetric padding','free labels','fixed position','fixed ratio']:
            g = graph('layered',{'elk.direction':direction,'elk.layered.directionCongruency':'ROTATION'})
            if style=='plain':
                for n in g['children']:
                    n.pop('labels'); n.pop('ports'); n.pop('layoutOptions')
                g['edges'][0].update(sources=['n0'],targets=['n1'])
                g['edges'][0].pop('labels')
            if style=='fixed sides':
                for i,n in enumerate(g['children']):
                    n['layoutOptions']['elk.portConstraints']='FIXED_SIDE'
                    n['ports'][0]['layoutOptions']['elk.port.side']=['WEST','EAST','NORTH','SOUTH'][i%4]
            if style=='free labels':
                for n in g['children']:
                    n.pop('layoutOptions')
            if style in ('fixed position','fixed ratio'):
                for i,n in enumerate(g['children']):
                    n['layoutOptions']['elk.portConstraints']='FIXED_POS' if style=='fixed position' else 'FIXED_RATIO'
                    n['layoutOptions']['elk.portLabels.placement']='[]'
                    n['ports'][0]['layoutOptions']['elk.port.side']=['WEST','EAST','NORTH','SOUTH'][i%4]
                    n['ports'][0]['labels'][0].update(x=-9,y=-3)
            if style=='asymmetric padding':
                g['layoutOptions']['elk.padding']='[top=4,left=11,bottom=19,right=25]'
            yield dict(title=f'Rotation {direction} {style}',input=g)

    # GWT and JVM HashSet iteration orders break equal-cost MST ties differently.
    spore = json.loads((DEST.parent / 'spore_reference.json').read_text())
    for case in spore:
        if case['name'] in ('repeated growth','triangulated edges'):
            yield dict(title=f"SPOrE JVM tied edges {case['name']}",input=case['input'])
    for direction in ['RIGHT','DOWN','LEFT','UP']:
        for style in ['single','several','explicit ports','shared port']:
            options = {'elk.algorithm':'layered','elk.direction':direction}
            nodes = [dict(id='host',width=42,height=33),dict(id='next',width=38,height=28)]
            edges = [dict(id='main',sources=['host'],targets=['next'])]
            count = 1 if style=='single' else 4
            if style=='several':
                options.update({'elk.spacing.commentNode':'18','elk.spacing.commentComment':'7'})
                nodes[0]['labels'] = [dict(text='Host',x=0,y=0,width=20,height=8)]
            if style in ('explicit ports','shared port'):
                nodes[0]['layoutOptions'] = {'elk.portConstraints':'FIXED_SIDE'}
                nodes[0]['ports'] = [dict(id=f'p{i}',width=4,height=6,layoutOptions={'elk.port.side':'EAST'}) for i in range(count)]
            for i in range(count):
                nodes.append(dict(id=f'n{i}',width=65-i*7,height=11+i*3,layoutOptions={'elk.commentBox':'true'}))
                endpoint = 'p0' if style=='shared port' else f'p{i}' if style=='explicit ports' else 'host'
                source,target=(endpoint,f'n{i}') if i%2 else (f'n{i}',endpoint)
                edges.append(dict(id=f'e{i}',sources=[source],targets=[target]))
            yield dict(title=f'Comment boxes {direction} {style}',input=dict(id='g',layoutOptions=options,children=nodes,edges=edges))

    for provider in ['mrtree','vertiflex']:
        for sources, targets in [(['n0'], ['n1','n2']), (['n1','n2'], ['n3']), (['n0','n1'], ['n2','n3'])]:
            g = graph(provider,{})
            g['edges'] = [dict(id="branch",sources=sources,targets=targets)]
            yield dict(title=f'{provider} {" ".join(sources)} to {" ".join(targets)}',input=g)

    for strategy in ['INTERACTIVE','NONE','LAYER_SWEEP']:
        for variant in ['top left','prior bends','position hints','greedy off']:
            nodes=[dict(id=f'n{i}',x=x,y=y,width=w,height=h) for i,(x,y,w,h) in enumerate(
                   [(10,100,30,18),(120,80,40,26),(120,10,20,80),(120,30,37,22),(260,105,44,31),(260,80,57,39)])]
            options={'elk.algorithm':'layered','elk.layered.crossingMinimization.strategy':strategy}
            edges=[dict(id=f'e{i}',sources=[f'n{a}'],targets=[f'n{b}']) for i,(a,b) in enumerate(
                   [(0,1),(0,2),(0,3),(1,5),(2,4),(3,4),(0,5)])]
            if variant=='position hints':
                options['elk.layered.crossingMinimization.semiInteractive']='true'
                for i,y in [(1,5),(2,100),(3,35)]:
                    nodes[i]['layoutOptions']={'elk.position':f'(0,{y})'}
            elif variant=='top left':
                options['elk.layered.interactiveReferencePoint']='TOP_LEFT'
            elif variant=='prior bends':
                options['elk.layered.nodePlacement.strategy']='INTERACTIVE'
                edges[-1]['sections']=[dict(id='s',startPoint=dict(x=40,y=110),
                                       bendPoints=[dict(x=125,y=50)],endPoint=dict(x=260,y=100))]
            else:
                options['elk.layered.crossingMinimization.greedySwitch.type']='OFF'
            yield dict(title=f'CrossMin {strategy} {variant}',input=dict(id='g',layoutOptions=options,children=nodes,edges=edges))

    for mode in ['LEFT','RIGHT','LEFT_RIGHT_CONSTRAINT_LOCKING','LEFT_RIGHT_CONNECTION_LOCKING','EDGE_LENGTH','ALTERNATING']:
        for variant in ['wide','tall','explicit spacing','splines']:
            w,h=(28,39) if variant!='tall' else (24,80)
            nodes=[dict(id=f'n{i}',width=a,height=b) for i,(a,b) in enumerate([(w,h),(72,32),(40,25),(47,51),(33,29),(60,44)])]
            options={'elk.algorithm':'layered','elk.randomSeed':'7'}
            if mode=='ALTERNATING':
                options['elk.layered.layerUnzipping.strategy']=mode
                nodes[1]['layoutOptions']={'elk.layered.layerUnzipping.layerSplit':3}
            else:
                options['elk.layered.compaction.postCompaction.strategy']=mode
            if variant=='splines':
                options['elk.edgeRouting']='SPLINES'
            if variant=='explicit spacing':
                options.update({'elk.layered.spacing.nodeNodeBetweenLayers':31,'elk.spacing.nodeNode':25,
                                'elk.layered.spacing.edgeNodeBetweenLayers':13})
            edges=[dict(id=f'e{i}',sources=[f'n{a}'],targets=[f'n{b}']) for i,(a,b) in enumerate([(0,1),(0,2),(0,5),(1,3),(1,4)])]
            yield dict(title=f'Layered {mode} {variant}',input=dict(id='g',layoutOptions=options,children=nodes,edges=edges))
    for title, edges in [('disconnected',[(0,1),(1,2),(3,4)]),('port endpoints',[])]:
        g = graph('vertiflex', {})
        if edges:
            g['edges']=[dict(id=f'e{i}',sources=[f'n{a}'],targets=[f'n{b}']) for i,(a,b) in enumerate(edges)]
        else:
            g['edges']=g['edges'][:1]
        yield dict(title=f'VertiFlex {title}',input=g)
    for direction in ['DOWN','RIGHT','UP','LEFT']:
        for weight in ['FAN','DESCENDANTS','CONSTRAINT']:
            g = graph('mrtree', {'elk.direction':direction, 'elk.mrtree.weighting':weight,
                                 'elk.mrtree.compaction':'true'})
            g['children'][3]['layoutOptions']['elk.mrtree.positionConstraint'] = 1
            yield dict(title=f'MrTree {direction} {weight}',input=g)
    for mode in ['SIMPLE','GROUP_INC','GROUP_DEC','GROUP_MIXED']:
        for fixed in ['FIXED_SIDE','FIXED_POS']:
            g = graph('box', {'elk.box.packingMode':mode})
            g['children'][1]['layoutOptions'].update({'elk.nodeSize.constraints':'[PORTS,MINIMUM_SIZE]',
                                                      'elk.nodeSize.minimum':'(17,14)',
                                                      'elk.portConstraints':fixed})
            yield dict(title=f'Box {mode} {fixed}',input=g)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('work', type=Path)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    args.work.mkdir(exist_ok=True, parents=True)
    reference = args.work / 'tree-box-reference.json'
    source = args.work / 'tree-box-input.json'
    source.write_text(json.dumps(list(inputs())))
    subprocess.run([sys.executable,HERE/'run.py',args.work,'--reference-inputs',source,
                    '--reference-output',reference], check=True)

    def rect(shape):
        return [shape.get(key,0) for key in ('x','y','width','height')]

    results = []
    for title, record in json.loads(reference.read_text()).items():
        out = record['output']
        if any(n.get('children') for n in out.get('children', [])):
            sys.path.insert(0,str(HERE.parent/'public_layout'))
            from geometry import canonical
            results.append(dict(name=title,input=record['input'],publicGeometry=canonical(out)))
            continue
        def labels(shape):
            return [rect(l) for l in shape.get('labels',[])]
        nodes = {n['id']:[rect(n),labels(n),
                          {p['id']:[rect(p),labels(p)] for p in n.get('ports',[])}] for n in out['children']}
        edges = {e['id']:[labels(e),
                          [[[p['x'],p['y']] for p in [s['startPoint'],*s.get('bendPoints',[]),s['endPoint']]]
                           for s in e.get('sections',[])]] for e in out['edges']}
        junctions = {e['id']:[[p['x'],p['y']] for p in e.get('junctionPoints',[])] for e in out['edges']}
        results.append(dict(name=title,input=record['input'],geometry=dict(bounds=[out['width'],out['height']],
                            nodes=nodes,edges=edges,junctions=junctions)))
    text = '[\n'+',\n'.join(json.dumps(r,separators=(',',':')) for r in results)+'\n]\n'
    if args.check:
        if text != DEST.read_text():
            raise SystemExit('ELK shape and compaction reference geometry changed')
    else:
        DEST.write_text(text)


if __name__ == '__main__':
    main()
