import ELK from 'elkjs-0-12/lib/elk.bundled.js';
import {writeFileSync} from 'node:fs';

const elk = new ELK();
const cases = [];
for (const [name, pairs, direction = 'DOWN'] of [
  ['multiple parents', [[0,1],[0,2],[1,3],[2,3]]],
  ['multiple roots', [[0,2],[1,2]]],
  ...['DOWN','LEFT','RIGHT','UP'].map(direction =>
    ['cycle '+direction, [[0,1],[1,2],[2,0]], direction]),
  ['independent components', [[0,1],[2,3]]],
  ['self and parallel edges', [[0,1],[0,1],[1,1]]],
  ['long forward edge', [[0,1],[1,2],[2,3],[0,3]]],
  ['radial crowding', Array.from({length:15}, (_,i)=>[0,i+1])],
]) {
  const size=Math.max(...pairs.flat())+1;
  const input={id:'g',layoutOptions:{'elk.algorithm':name==='radial crowding'?'radial':'mrtree','elk.direction':direction},
    children:Array.from({length:size},(_,i)=>({id:'n'+i,width:40,height:30})),
    edges:pairs.map(([u,v],i)=>({id:'e'+i,sources:['n'+u],targets:['n'+v]}))};
  await capture(name, input);
}

// Mixed sizes expose level and component bounds. Duplicate, backward and
// same-level edges exercise route reinsertion and shared gaps between nodes.
for (const algorithm of ['mrtree', 'radial']) {
  let seed = 2913;
  const randomInt = (bound) => {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return seed % bound;
  };
  for (let i = 0; i < 30; i++) {
    const size = 3 + randomInt(algorithm === 'radial' ? 20 : 9);
    const children = Array.from({length:size}, (_,j) => ({
      id: 'n'+j, width: 10+randomInt(80), height: 10+randomInt(80),
    }));
    const pairs = algorithm === 'radial'
        ? Array.from({length:size-1}, (_,j)=>[randomInt(j+1),j+1])
        : Array.from({length:size+2}, ()=>[randomInt(size),randomInt(size)]);
    const edges = pairs.map(([u,v],j)=>({id:'e'+j,sources:['n'+u],targets:['n'+v]}));
    await capture('mixed sizes '+i, {
      id:'g', layoutOptions:{'elk.algorithm':algorithm}, children, edges,
    });
  }
}

async function capture(name,input) {
  const {width,height,children,edges}=await elk.layout(structuredClone(input));
  cases.push({name,input,width,height,nodes:children.map(n=>[n.x,n.y]),edges:edges.map(e=>{
    const s=e.sections?.[0];
    return s?[s.startPoint,...s.bendPoints??[],s.endPoint].map(p=>[p.x,p.y]):[];
  })});
}
writeFileSync(new URL('../../test/fixtures/mrtree_graphs.json',import.meta.url),
  '[\n'+cases.map(c=>JSON.stringify(c)).join(',\n')+'\n]\n');
