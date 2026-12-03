"""Generate ELK 0.12.2 spline channel dependency ranking."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('upstream', type=Path)
    parser.add_argument('--dart', default='dart')
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    source = args.upstream / 'plugins/org.eclipse.elk.alg.layered/src/org/eclipse/elk/alg/layered/p5edges/splines/SplineEdgeRouter.java'
    if hashlib.sha256(source.read_bytes()).hexdigest() != 'a5668af52570acd3f4bf77cdd000219470ad9e4215d670467a8de42a3543c456':
        raise ValueError('ELK spline source hash mismatch')
    code = source.read_text()
    code = code[code.index('    private void createDependency('):code.index('    static boolean isStraight(')]
    code = re.sub(r'/\*.*?\*/|//[^\n]*', '', code, flags=re.S)
    code = re.sub(r'\b(private |static |final |new )', '', code)
    for old,new in {
        'SplinesMath.isBetween': '_between', '.getAbsoluteAnchor()':'.absoluteAnchor',
        'SplineSegment':'_SplineSegment', 'Dependency':'_SplineDependency','Random random':'JavaRandom random',
        'Integer.MIN_VALUE':'-0x80000000', 'Math.':'math.', 'LinkedList<':'List<',
        'Lists.newLinkedList()':'[]','Lists.newArrayList()':'[]','Sets.newLinkedHashSet(edges)':'edges.toSet()',
        '.size()':'.length','.isEmpty()':'.isEmpty','.removeFirst()':'.removeAt(0)',
        '.remove(0)':'.removeAt(0)','maxEdges.get(random.nextInt(maxEdges.length))':'maxEdges[random.nextInt(maxEdges.length)]',
        'ListIterator<_SplineDependency> depIter = source.outgoing.listIterator();':'',
        'while (depIter.hasNext()) {':'for (final dependency in List.of(source.outgoing)) {',
        '_SplineDependency dependency = depIter.next();':'','depIter.remove();':'source.outgoing.remove(dependency);',
    }.items():
        code = code.replace(old,new)
    code=re.sub(r'for \((\w+) (\w+) : ([^)]+)\)',r'for (final \2 in \3)',code)
    code=re.sub(r'!([\w.]+)\.isEmpty',r'\1.isNotEmpty',code)
    for name in ['breakCycles','create_SplineDependency','updateNeighbors','topologicalNumbering']:
        code=code.replace(name+'(', '_'+name.replace('_SplineDependency','Dependency')+'(')
    code = '// Copyright (c) Kiel University and others. SPDX-License-Identifier: EPL-2.0\n// Generated from ELK SplineEdgeRouter 0.12.2.\npart of \'../p5_orthogonal_routing.dart\';\n'+code
    target=Path(__file__).resolve().parents[4]/'packages/elk/lib/src/layered/generated/spline_ranking.dart'
    with tempfile.TemporaryDirectory() as tmp:
        staged=Path(tmp)/target.name
        staged.write_text(code)
        subprocess.run([args.dart,'format','--language-version=3.10',str(staged)],check=True,stdout=subprocess.DEVNULL)
        if args.check:
            if staged.read_bytes()!=target.read_bytes(): raise ValueError('Outdated spline ranking')
        else:
            target.write_bytes(staged.read_bytes())

if __name__ == '__main__':
    main()
