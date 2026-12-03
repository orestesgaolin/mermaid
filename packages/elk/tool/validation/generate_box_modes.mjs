import ELK from 'elkjs-0-12/lib/elk.bundled.js';
import {writeFileSync} from 'node:fs';

const elk = new ELK();
const cases = [];
for (const mode of ['SIMPLE', 'GROUP_INC', 'GROUP_DEC', 'GROUP_MIXED']) {
  for (const expand of [false, true]) {
    const input = {
      id: 'g',
      layoutOptions: {
        'elk.algorithm': 'box',
        'elk.box.packingMode': mode,
        'elk.expandNodes': expand,
        'elk.spacing.nodeNode': 7.2,
        'elk.padding': '[top=3,left=11,bottom=12,right=5]',
        'elk.nodeSize.minimum': '(160,90)',
        'elk.nodeSize.constraints': '[MINIMUM_SIZE]',
      },
      children: [[45,30],[11,8],[6,5],[70,55],[14,20],[9,9],[6,5],[120,50]]
        .map(([width,height],i) => ({id:'n'+i,width,height})),
    };
    const {width,height,children} = await elk.layout(structuredClone(input));
    cases.push({
      input, width, height,
      rectangles: children.map(n => [n.x,n.y,n.width,n.height]),
    });
  }
}
writeFileSync(new URL('../../test/fixtures/box_modes.json',import.meta.url),
    JSON.stringify(cases,null,2)+'\n');
