import ELK from 'elkjs-0-12/lib/elk.bundled.js';
import {writeFileSync} from 'node:fs';

const elk = new ELK();
const cases = [];
async function sample(name, algorithm, sizes, pairs, options={}, extras={}) {
  const input = {
    id:'root',layoutOptions:{'elk.algorithm':algorithm,...options},
    children:sizes.map(([width,height,x=0,y=0],i)=>({id:'n'+i,width,height,x,y})),
    edges:pairs.map(([u,v],i)=>({id:'e'+i,sources:['n'+u],targets:['n'+v]})),
  };
  Object.assign(input.edges[0]??{},extras);
  const {width,height,children,edges} = await elk.layout(structuredClone(input));
  cases.push({name,input,width,height,nodes:children.map(n=>[n.x,n.y]),
    labels:edges.map(e=>(e.labels??[]).map(l=>[l.x,l.y])),
    sections:edges.map(e=>(e.sections??[]).map(s=>[s.startPoint,...s.bendPoints??[],s.endPoint].map(p=>[p.x,p.y])))});
}
const chain=[[40,20],[40,20],[40,20]];
await sample('default force','force',chain,[[0,1],[1,2]]);
await sample('cycle with Eades springs','force',chain,[[0,1],[1,2],[2,0]],{'elk.force.model':'EADES','elk.randomSeed':'13'});
await sample('separate force components','force',[[30,30],[50,20],[25,25],[40,30]],[[0,1],[2,3]]);
await sample('stress refinement','stress',chain,[[0,1],[1,2]]);
await sample('weighted interactive stress','stress',[[20,15,12,16],[50,40,130,50],[30,35,170,70]],[[0,1],[1,2]],{'elk.interactive':true},{layoutOptions:{'elk.stress.desiredEdgeLength':45}});
await sample('force label repulsion','force',chain,[[0,1],[1,2]],{},
  {labels:[{text:'relation',width:24,height:12}]});
await sample('stress edge label','stress',chain,[[0,1],[1,2]],{},
  {labels:[{text:'relation',width:24,height:12}]});
await sample('force bend particles','force',chain,[[0,1],[1,2]],{},
  {layoutOptions:{'elk.force.repulsivePower':2}});
await sample('DisCo rectangles','disco',[[80,20],[20,70],[25,30]],[]);
await sample('DisCo routed component','disco',[[40,30,0,0],[40,30,60,80],[40,30,0,0]],[[0,1]],{},{
  sections:[{id:'s',startPoint:{x:40,y:15},bendPoints:[{x:80,y:15}],endPoint:{x:80,y:80}}]
});
await sample('DisCo diagonal stroke','disco',[[30,30,0,0],[30,30,110,110],[30,30],[20,10]],[[0,1]],{'elk.polyomino.fill':false},{
  sections:[{id:'s',startPoint:{x:30,y:30},endPoint:{x:110,y:110}}]
});
writeFileSync(new URL('../../test/fixtures/force_stress_disco.json',import.meta.url),JSON.stringify(cases,null,2)+'\n');
