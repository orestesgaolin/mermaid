"""Generate VertiFlex node placement from the pinned ELK 0.12.2 release."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile

FILES = {
    'p1yplacement/NodeYPlacer.java': 'c14ad6ff3c00a7fdc3c5cfc596cde972a451e2ac36d7c43e1922766aa5332ed5',
    'p2relative/RelativeXPlacer.java': 'abf11b2ee89d5009d7fd7baae7c029cb35da5a6803fc944bd2e33e3dbf5ed693',
    'p3absolute/AbsoluteXPlacer.java': 'f069d4fc11bc58415c66a566a33294da9b380abcf07a0197532c926325905d49',
}
def source(java, start, end):
    text = re.sub(r'/\*.*?\*/|//[^\n]*', '', java, flags=re.S)
    return text[text.index(start):text.index(end,text.index(start))]

def dart(code):
    code = re.sub(r'\b(private|final|new)\s+', '',code)
    code = re.sub(r'\s*\.\s*', '.',code)
    code = code.replace('MINIMAL_Y', '(-100.0)').replace('Math.', 'math.')
    code = code.replace('(ElkNode) ', '').replace('ElkNode','_Node').replace('OutlineNode','_Outline')
    code = code.replace('ArrayList<>()','[]').replace('.size()', '.length').replace('.isEmpty()', '.isEmpty')
    code = re.sub(r'for \(_Node (\w+)\s*:\s*(\w+)\)',r'for (final \1 in \2)',code)
    code = re.sub(r'(\w+)\.getOutgoingEdges\(\)\.get\(i\)\.getTargets\(\)\.get\(0\)',r'\1.children[i]',code)
    code = code.replace('.getOutgoingEdges()', '.children')
    code = re.sub(r'\.get\(([^()]*)\)',r'[\1]',code)
    code = code.replace('children.set(i, a[i]);','children[i] = a[i];')
    code = code.replace('.subList(', '.sublist(').replace('Collections.reverse(a);','a = a.reversed.toList();')
    code = re.sub(r'Collections.sort\((\w+), NodeComparator\((\w+)\)\);',r'_sort(\1,\2);',code)
    code = code.replace('Double.compare(current.getY(), next.getY())','current.y.compareTo(next.y)')
    code = code.replace('Pair<Double, Double> widthLeftRight = Pair<>();','final widthLeftRight = [0.0,0.0];')
    code = code.replace('Pair<Double, Double> widthLeftRight','List<double> widthLeftRight')
    for idx,side in enumerate(['First','Second']):
        code = code.replace(f'widthLeftRight.get{side}()',f'widthLeftRight[{idx}]')
        code = re.sub(f'widthLeftRight.set{side}'+r'\(([^;]*)\);',rf'widthLeftRight[{idx}] = \1;',code)
    code = code.replace('.getProperty(VertiFlexOptions.CONSIDER_NODE_MODEL_ORDER)', '.considerOrder')
    code = code.replace('node.hasProperty(VertiFlexOptions.VERTICAL_CONSTRAINT)', 'node.constraint != null')
    code = code.replace('node.getProperty(VertiFlexOptions.VERTICAL_CONSTRAINT)', 'node.constraint!')
    code = code.replace('ElkMargin margins = graph.getProperty(CoreOptions.MARGINS);','final margins = graph.margins;').replace('.getProperty(CoreOptions.MARGINS)', '.margins')
    def prop(name):
        words=name.lower().split('_')
        return words[0]+''.join(w.title() for w in words[1:])
    code = re.sub(r'\.getProperty\(InternalProperties\.(\w+)\)',lambda m:'.'+prop(m[1]),code)
    code = re.sub(r'\.setProperty\(InternalProperties\.(\w+),\s*([^;]+)\);',lambda m:'.'+prop(m[1])+' = '+m[2]+';',code)
    for getter in ['Width','Height','X','Y','RelativeX','AbsoluteY','Next']:
        code = code.replace('.get'+getter+'()','.'+getter[0].lower()+getter[1:])
    for setter in ['X','Y','Next']:
        code = re.sub(r'\.set'+setter+r'\(([^;]*)\);',r'.'+setter.lower()+' = '+r'\1;',code)
    code = code.replace('.isLast()', '.isLast').replace('!.', '!.')
    code = code.replace('.next.', '.next!.').replace('.next.next', '.next!.next')
    # Nullable cursors represent the end of one contour while walking the other.
    for name in ['o1','o2','rightOutline','leftOutline']:
        code = code.replace('_Outline '+name+';', '_Outline? '+name+';')
    for name in ['o1','o2','lastL','lastB','aItterator','bItterator']:
        code = re.sub(r'\b'+name+r' = '+name+r'\.next;',name+' = '+name+'.next'+(';' if name in ['o1','o2'] else '!;'),code)
    # Java's loop guard forgets to advance i when desiredLeft is negative.
    # Advancing once per examined width keeps the split bounded.
    code=code.replace('while (desiredLeft < newLeftWidth && i < group.length)', 'while (desiredLeft < newLeftWidth && i < group.length - 1)').replace('newLeftWidth += group[i].width;', 'newLeftWidth += group[i].width; i++;')
    code=re.sub(r'(o[12] = o[12]\.next);(\s*x[12] \+=)',r'\1!;\2',code)
    code=code.replace('.next!.next.absoluteY','.next!.next!.absoluteY').replace('!graph.children.isEmpty','graph.children.isNotEmpty').replace('original.length == 0','original.isEmpty')
    code=code.replace('&& !o2.isLast', '&& o2 != null && !o2.isLast').replace('&& !o1.isLast','&& o1 != null && !o1.isLast')
    return code

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('upstream',type=Path)
    parser.add_argument('--check',action='store_true')
    parser.add_argument('--dart',default='dart')
    args=parser.parse_args()
    base=args.upstream/'plugins/org.eclipse.elk.alg.vertiflex/src/org/eclipse/elk/alg/vertiflex'
    files={}
    for path, digest in FILES.items():
        p=base/path
        if hashlib.sha256(p.read_bytes()).hexdigest()!=digest:
            raise SystemExit('Upstream source hash mismatch: '+str(p))
        files[p.stem]=p.read_text()
    chunks=[source(files['NodeYPlacer'],'private void setYLevels','@Override'),
        source(files['RelativeXPlacer'],'private double outlineDistance','@Override'),
        source(files['AbsoluteXPlacer'],'private double findMinimalX','@Override')]
    header="// Generated from Eclipse ELK cd287dc28 (VertiFlex), copyright Kiel University and others.\n// SPDX-License-Identifier: EPL-2.0\npart of 'vertiflex.dart';\n"
    driver='class _Placement { _Placement(this.layerDistance,this.spacingNodeNode,this.considerNodeModelOrder); final double layerDistance,spacingNodeNode; final bool considerNodeModelOrder; double get nodeNodeSpacing=>spacingNodeNode;'
    dest=Path(__file__).resolve().parents[4]/'packages/elk/lib/src/engine/vertiflex.g.dart'
    with tempfile.TemporaryDirectory() as tmp:
        stage=Path(tmp)/dest.name
        stage.write_text(header+driver+'\n'.join(dart(c) for c in chunks)+'}')
        subprocess.run([args.dart,'format','--language-version=3.10',str(stage)],check=True,stdout=subprocess.DEVNULL)
        if args.check:
            if stage.read_bytes()!=dest.read_bytes():raise SystemExit('Outdated '+str(dest))
        else:
            dest.write_bytes(stage.read_bytes())
if __name__=='__main__':main()
