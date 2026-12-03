"""Generate native Dart routines from the ELK cd287dc28 checkout.

Usage: python3 generate.py /path/to/elk [--check] [--dart /path/to/dart]
"""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import sys
sys.dont_write_bytecode = True
from compactor import compact_sources

FILES = {
    'mrtree/p3place/NodePlacer': '5fcdcf5265da2b80c9eb6cf6a0b5ae3844fb81bc4aa54cfc3b93ebad18a1d5dc',
    'radial/p1position/EadesRadial': '8fae7fa14b69c6327aaeefe2b432aafc540106bc1bcc11896f63e36b63df9ff2',
    'rectpacking/p1widthapproximation/Calculations': '94b91f715220682ba9c5d6d1f0490c511cc8b608fb1c019ddbb3f414bf5ec183',
    'rectpacking/util/DrawingUtil': 'b99857a16efc413bbb3d45a6899ee44d6d3d6e34e90104ce49b548abbac71f64',
}
HEADER = '// Generated from Eclipse ELK cd287dc28. Do not edit.\n// SPDX-License-Identifier: EPL-2.0\n'

def body(source, name):
    """Extract the statements in the Java method, excluding comments."""
    text = re.sub(r'/\*.*?\*/|//[^\n]*', '', source, flags=re.S)
    opening = re.search(r'(?:void|double) ' + name + r'\([^)]*\)\s*\{', text).end()
    depth = 1
    for pos in range(opening, len(text)):
        depth += int(text[pos] == '{') - int(text[pos] == '}')
        if depth == 0:
            return re.sub(r'\n\s*\n', '\n', text[opening:pos]).strip()
    raise ValueError(name)

def first_walk(java):
    code = body(java, 'firstWalk')
    code = re.sub(r'(\w+)\s*\.getProperty\(InternalProperties\.(\w+)\)', lambda m: m[1]+'.'+{'PRELIM':'prelim','LEFTSIBLING':'leftSibling'}[m[2]], code)
    code = re.sub(r'cN.setProperty\(InternalProperties\.(\w+), ([^;]+)\);',lambda m:'cN.'+m[1].lower()+' = '+m[2]+';',code)
    code = code.replace('TNode lS', 'final lS').replace('TNode lM','final lM').replace('TNode rM','final rM')
    code = code.replace('Iterables.getFirst(cN.getChildren(), null)', 'cN.children.first').replace('Iterables.getLast(cN.getChildren(), null)', 'cN.children.last')
    code = code.replace('cN.isLeaf()', 'cN.children.isEmpty').replace('TNode child : cN.getChildren()', 'final child in cN.children')
    code = code.replace('apportion(cN, level)', 'apportion(cN)').replace('firstWalk(child, level + 1)', '_firstWalk(child, spacing, meanNodeWidth, apportion)')
    return 'void _firstWalk(_Vertex cN,double spacing,double Function(_Vertex,_Vertex) meanNodeWidth,void Function(_Vertex) apportion){'+code.replace('0d','0').replace('2f','2')+'}\n'

def radial(java):
    code = body(java, 'positionNodes').replace('Math.', 'math.')
    code = code.replace('RadialUtil.centerNodesOnRadi(node, xPos, yPos);', 'node.origin=ElkPoint(xPos-node.node.width/2,yPos-node.node.height/2);')
    code = re.sub(r'annulusWedgeCriteria.calculateWedgeSpace\((\w+)\)',r'\1.wedge',code)
    code = re.sub(r'List<ElkNode> successors = .*?;\s*if \(sorter != null\) \{.*?\}', 'final successors = ordering.successors(node, initialize: true);',code,flags=re.S)
    code = code.replace('ElkNode child : successors','final child in successors').replace('positionNodes(child,','_positionNodes(child,ordering,radius,')
    # Upstream gives zero-size subtrees zero angular weight. Split equally
    # when all weights are zero so graph coordinates stay finite.
    code = code.replace('alpha + s * numberOfChildLeafs', 'alpha + step').replace('alpha += s * numberOfChildLeafs','alpha += step')
    code = code.replace('double numberOfChildLeafs = child.wedge;', 'double numberOfChildLeafs=child.wedge; final step = numberOfLeafs == 0 ? (maxAlpha-minAlpha)/successors.length : s*numberOfChildLeafs;')
    return 'void _positionNodes(_Vertex node,_RadialOrder ordering,double radius,double currentRadius,double minAlpha,double maxAlpha,double optimalOffset){'+code+'}\n'

def packing(java, util):
    code = 'double _scaleMeasure(double width,double height,double dar){'+body(util,'computeScaleMeasure')+'}\n'
    for name in ['calculateAreaLPR','calculateAreaLPB']:
        method = body(java,name)
        for getter, prop in [('getX','prev.x'),('getY','prev.y'),('getWidth','last.width'),('getHeight','last.height')]:
            method=method.replace('lastPlaced.'+getter+'()',prop)
        method = method.replace('toPlace.getWidth()', 'node.width').replace('toPlace.getHeight()', 'node.height')
        method = re.sub(r'lp[rb]Opt.getNext([XY])coordinate\(\)',lambda m:'origin.'+m[1].lower(),method)
        code += 'double _'+name+'(ElkPoint prev, ElkNode last, ElkNode node, ElkPoint origin){'+method+'}\n'
    return code.replace('Math.', 'math.').replace('1d /','1 /')

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('upstream',type=Path)
    parser.add_argument('--check',action='store_true')
    parser.add_argument('--dart',default='dart')
    args=parser.parse_args()
    sources={}
    for path, digest in FILES.items():
        provider = path.split('/')[0]
        file = args.upstream/'plugins'/('org.eclipse.elk.alg.'+provider)/'src/org/eclipse/elk/alg'/(path+'.java')
        if hashlib.sha256(file.read_bytes()).hexdigest()!=digest:
            raise SystemExit('Upstream source hash mismatch: '+str(file))
        sources[file.stem]=file.read_text()
    out = Path(__file__).resolve().parents[4]/'packages/elk/lib/src/engine'
    for owner, routines in [('tree_layouts', first_walk(sources['NodePlacer'])+radial(sources['EadesRadial'])),('rectpacking',packing(sources['Calculations'],sources['DrawingUtil'])+compact_sources(args.upstream))]:
        dest=out/(owner+'.g.dart')
        with tempfile.TemporaryDirectory() as tmp:
            stage=Path(tmp)/dest.name
            # Keep Java member qualifications and explicit constructors readable
            # against the pinned source while retaining all correctness diagnostics.
            style = '// ignore_for_file: unnecessary_this, prefer_initializing_formals, prefer_is_empty, prefer_is_not_empty, empty_constructor_bodies\n' if owner == 'rectpacking' else ''
            stage.write_text(HEADER+style+"part of '"+owner+".dart';\n"+routines)
            subprocess.run([args.dart,'format','--language-version=3.10',str(stage)],check=True,stdout=subprocess.DEVNULL)
            if args.check:
                if not dest.exists() or stage.read_bytes()!=dest.read_bytes():
                    raise SystemExit('Outdated generated source: '+str(dest))
            else:
                dest.write_bytes(stage.read_bytes())

if __name__ == '__main__':
    main()
