import ELK from 'elkjs-0-12/lib/elk.bundled.js';
import {writeFileSync} from 'node:fs';

const elk = new ELK();
const nodes = [
  [76,47,153,145],[23,54,20,84],[22,51,81,62],[78,21,111,154],
  [52,24,151,50],[65,49,79,7],[59,24,110,30],[83,46,140,38],
  [32,29,170,135],[69,46,11,1],[83,40,56,110],
];
const cases = [];
for (const [name,algorithm,options] of [
  ['repeated growth','sporeOverlap',{}],
  ['one pass','sporeOverlap',{'elk.overlapRemoval.maxIterations':1}],
  ['zero passes','sporeOverlap',{'elk.overlapRemoval.maxIterations':0}],
  ['triangulated edges','sporeOverlap',{'elk.overlapRemoval.runScanline':false}],
  ['postorder compaction','sporeCompaction',{}],
  ['horizontal and vertical translations','sporeCompaction',{'elk.compaction.orthogonal':true}],
  ['fixed root','sporeCompaction',{'elk.processingOrder.rootSelection':'FIXED','elk.processingOrder.preferredRoot':'n3'}],
  ['root distance','sporeCompaction',{'elk.processingOrder.spanningTreeCostFunction':'MINIMUM_ROOT_DISTANCE'}],
  ['maximum center distance','sporeCompaction',{'elk.processingOrder.treeConstruction':'MAXIMUM_SPANNING_TREE','elk.processingOrder.spanningTreeCostFunction':'CENTER_DISTANCE'}],
]) {
  const input={id:'r',layoutOptions:{'elk.algorithm':algorithm,...options},children:
    nodes.map(([width,height,x,y],i)=>({id:'n'+i,width,height,x,y})),edges:[]};
  const {width,height,children} = await elk.layout(structuredClone(input));
  cases.push({name,input,width,height,positions:children.map(n=>[n.x,n.y])});
}
writeFileSync(new URL('../../test/fixtures/spore_reference.json',import.meta.url),
  '[\n'+cases.map(c=>JSON.stringify(c)).join(',\n')+'\n]\n');
