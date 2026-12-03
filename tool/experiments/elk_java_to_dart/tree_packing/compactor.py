"""Translate ELK's rectangular block, strip and compaction methods to Dart."""
import re
import hashlib

# Pinned independently of the Java-to-Dart adapter so drift fails regeneration.
SHA = {
    'util/BlockRow': '527c1889d155db662a0f4a452a4f1154d10fc540edd8bc5bc38663c6e27f5356',
    'util/Block': '7ff7968ad86614e406052a4519e3feae6cdac95b4a113399b905ef08a6fd7515',
    'util/RectRow': 'cf0788641fc7f36b8dbb03f41766fbfc7dcee896e0ea8fb0cbf609d1568d0138',
    'util/BlockStack': '477b1480257103c4d770ca3d8e65e201b3833649e320b8df5d15a3fead4510b4',
    'p2packing/InitialPlacement': 'c41314d4d82c6e472c66e6091b9d3e85b383d12578676e3ba0ee423f979fdddd',
    'p2packing/Compaction': '6b9ca40736ede42c3a4c6940f08e1d06ac6d2d9d207f7ed8b804e55f1ce84bae',
}

def compact_sources(upstream):
    directory=upstream/'plugins/org.eclipse.elk.alg.rectpacking/src/org/eclipse/elk/alg/rectpacking'
    chunks=[]
    for stem,digest in SHA.items():
        path=directory/(stem+'.java')
        if hashlib.sha256(path.read_bytes()).hexdigest()!=digest:
            raise SystemExit('Upstream source hash mismatch: '+str(path))
        code=path.read_text()
        code=re.sub(r'/\*.*?\*/|//[^\n]*','',code,flags=re.S)
        code=code[code.index('public '):]
        code=re.sub(r'\n\s*\n','\n',code)
        # Omit unused routines and Java's nested-content translation. The hierarchy
        # driver supplies already laid-out children as leaves at this level.
        code=re.sub(r'            double (?:old|new)(?:Width|Height) = rect.get(?:Width|Height)\(\);\n','',code)
        code=re.sub(r'            ElkUtil.translate\(rect,.*?;','',code)
        for method in ['calculateBlockStacks','getPotentialAdditionalWidthToGetLastBlock','setPotentialAdditionalWidthToGetLastBlock','getSmallestRectWidth','setSmallestRectWidth']:
            code=drop_method(code,method)
        code=code.replace('    private double potentialAdditionalWidthToGetLastBlock = 0;','')
        code=re.sub(r'\b(public|protected|private|final|new)\s+','',code)
        code=code.replace('class InitialPlacement','class _InitialPlacement').replace('InitialPlacement()', '_InitialPlacement()')
        code=code.replace('rect.getParent().getProperty(RectPackingOptions.PACKING_COMPACTION_ROW_HEIGHT_REEVALUATION)','rect.reevaluate')
        code=code.replace('.getProperty(RectPackingOptions.IN_NEW_ROW)','.inNewRow')
        code=code.replace('Math.', 'math.').replace('(double) ', '').replace('boolean','bool')
        code=code.replace('Double.POSITIVE_INFINITY','double.infinity').replace('Double.NEGATIVE_INFINITY','double.negativeInfinity').replace('Double.MIN_VALUE','double.minPositive')
        code=re.sub(r'\b(ArrayList|LinkedList)<([^>]*)>\(\)',r'<\2>[]',code).replace('<>[]','[]')
        code=code.replace('.isEmpty()', '.isEmpty').replace('.size()', '.length')
        code=re.sub(r'for \((\w+) (\w+) : ([^)]*\(\)|[^)]+)\)',r'for (final \2 in \3)', code)
        code=code.replace('rects.remove(rect)', 'rects.remove(rect)').replace('rows.remove(nextRowIndex)','rows.removeAt(nextRowIndex)')
        code=code.replace('rows.removeAll(rowsToDelete)', 'rows.removeWhere(rowsToDelete.contains)')
        code=code.replace('Pair<Boolean, Boolean> compact(', '(bool, bool) compact(').replace('Pair<Boolean, Boolean>(somethingWasChanged, compactRowAgain)', '(somethingWasChanged, compactRowAgain)')
        code=code.replace('somethingWasChanged |= absorbBlocks(row, block, nextBlock, boundingWidth, nodeNodeSpacing);','somethingWasChanged = absorbBlocks(row, block, nextBlock, boundingWidth, nodeNodeSpacing) || somethingWasChanged;')
        code=code.replace('!nextBlock.getParentRow().equals(row)','nextBlock.getParentRow() != row')
        code=code.replace('System.err.println("There should not be an empty block. Empty blocks are directly removed.");','')
        code=code.replace('Block nextBlock = null;', 'Block? nextBlock;').replace('static Block getNextBlock','static Block? getNextBlock')
        code=code.replace('BlockStack currentStack = null;', 'BlockStack? currentStack;')
        code=code.replace('getLastRow().getWidth()', 'getLastRow().getWidth()')
        # Java overloads map to named Dart methods.
        code=code.replace('ElkRectangle placeRectsIn(', 'ElkRectangle packRows(')
        code=re.sub(r'placeRectsIn\((width, (?:true|false|placeRects))\)',r'packRows(\1)',code)
        code=code.replace('bool placeRectsIn(double width, double height, bool placeRects)', 'bool fits(double width, double height, bool placeRects)')
        code=re.sub(r'placeRectsIn\(([^,;]+), height, (false|true)\)',r'fits(\1, height, \2)',code)
        code=code.replace('bool placeRectsIn(double width, double height)', 'bool placeInBounds(double width, double height)')
        # Primitive fields in Java initialize to zero. Object fields are assigned
        # in constructors, before the owning block is placed.
        code=re.sub(r'^(    )(double|bool) (\w+);$',lambda m:'    '+m[2]+' '+m[3]+' = '+('0' if m[2]=='double' else 'false')+';',code,flags=re.M)
        code=re.sub(r'^    (RectRow|BlockStack|List<Block>) (\w+);$',r'    late \1 \2;',code,flags=re.M)
        code=code.replace('ElkRectangle(x, y, currentWidth, currentHeight)','(width: currentWidth, height: currentHeight)').replace('ElkRectangle','({double width, double height})')
        code=code.replace('InitialPlacement.', '_InitialPlacement.').replace('ElkNode','_PackingRect')
        for cls in ['Block','BlockRow','BlockStack','RectRow','Compaction']:
            code=re.sub(r'\b'+cls+r'\b','_'+cls,code)
        # Translate List.get(index) including nested index expressions.
        while '.get(' in code:
            a=code.index('.get(')
            b=end_of_block(code,a+4,'(',')')
            code=code[:a]+'['+code[a+5:b]+']'+code[b+1:]
        chunks.append(code)
    return '\n'.join(chunks)

def end_of_block(code,start,opening,closing):
    depth=0
    for pos in range(start,len(code)):
        depth+=int(code[pos]==opening)-int(code[pos]==closing)
        if depth==0: return pos
    raise ValueError('Unclosed '+opening)

def drop_method(code,name):
    match=re.search(r'^    (?:public|private|protected) [\w<>]+ '+name+r'\([^)]*\)\s*\{',code,flags=re.M)
    if not match: return code
    return code[:match.start()]+code[end_of_block(code,match.end()-1,'{','}')+1:]
