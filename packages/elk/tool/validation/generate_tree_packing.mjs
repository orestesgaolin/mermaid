import ELK from 'elkjs-0-12/lib/elk.bundled.js';
import {writeFileSync} from 'node:fs';

const elk = new ELK();
const trees = [];
for (const algorithm of ['radial','mrtree']) {
  for (const direction of algorithm === 'radial' ? ['DOWN'] : ['DOWN','RIGHT','LEFT','UP']) {
    const input = {
      id:'g', layoutOptions:{'elk.algorithm':algorithm, 'elk.direction':direction},
      children:['a','b','c','d','e','f','g1'].map(id=>({id,width:40,height:30})),
      edges:['ab','ac','bd','be','cf','cg1'].map(id=>({id,sources:[id[0]],targets:[id.slice(1)]})),
    };
    const {width,height,children,edges} = await elk.layout(structuredClone(input));
    trees.push({input,width,height,nodes:children.map(n=>[n.x,n.y]),edges:edges.map(e=>{
      const s=e.sections[0];
      return [s.startPoint,...s.bendPoints??[],s.endPoint].map(p=>[p.x,p.y]);
    })});
  }
}

const packing = [];
let seed = 123456;
function dimension() {
  seed = (Math.imul(seed,1664525) + 1013904223) >>> 0;
  return Math.floor(10 + (seed >>> 8) * 90 / 2**24);
}
for (let i=0;i<60;i++) {
  const sizes = Array.from({length:3+i%9},()=>[dimension(),dimension()]);
  const {width,height,children} = await elk.layout({
    id:'r',layoutOptions:{'elk.algorithm':'rectpacking'},
    children:sizes.map(([width,height],index)=>({id:String(index),width,height})),
  });
  packing.push({sizes,width,height,nodes:children.map(n=>[n.x,n.y])});
}
for(const [file,cases] of [['tree_layout_reference',trees],['rectpacking_reference',packing]]) {
  writeFileSync(new URL('../../test/fixtures/'+file+'.json',import.meta.url),
    '[\n'+cases.map(c=>JSON.stringify(c)).join(',\n')+'\n]\n');
}
