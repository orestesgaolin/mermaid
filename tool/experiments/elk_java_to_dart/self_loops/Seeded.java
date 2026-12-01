package comparison;

import java.util.*;
import org.eclipse.elk.alg.layered.options.*;
import org.eclipse.elk.core.*;
import org.eclipse.elk.core.options.*;
import org.eclipse.elk.core.util.*;
import org.eclipse.elk.graph.*;
import org.eclipse.elk.graph.util.ElkGraphUtil;

final class Seeded {
    static void run(int seed) {
        Random random=new Random(seed);
        ElkNode graph=ElkGraphUtil.createGraph();
        graph.setProperty(CoreOptions.ALGORITHM,LayeredOptions.ALGORITHM_ID);
        graph.setProperty(CoreOptions.EDGE_ROUTING,EdgeRouting.ORTHOGONAL);
        graph.setProperty(CoreOptions.DIRECTION,new Direction[]{Direction.RIGHT,Direction.DOWN,Direction.LEFT,Direction.UP}[seed%4]);
        graph.setProperty(LayeredOptions.RANDOM_SEED,seed+1);
        graph.setProperty(LayeredOptions.SPACING_NODE_SELF_LOOP,3.0+seed%11);
        ElkNode node=ElkGraphUtil.createNode(graph);node.setDimensions(65,40);
        ElkNode neighbor=ElkGraphUtil.createNode(graph);neighbor.setDimensions(45,34);
        PortConstraints[] constraints={PortConstraints.FREE,PortConstraints.FIXED_SIDE,PortConstraints.FIXED_ORDER,PortConstraints.FIXED_POS};
        node.setProperty(CoreOptions.PORT_CONSTRAINTS,constraints[(seed/4)%constraints.length]);
        node.setProperty(LayeredOptions.EDGE_ROUTING_SELF_LOOP_ORDERING,SelfLoopOrderingStrategy.values()[(seed/16)%3]);
        node.setProperty(LayeredOptions.EDGE_ROUTING_SELF_LOOP_DISTRIBUTION,SelfLoopDistributionStrategy.values()[(seed/48)%3]);
        List<ElkPort> ports=new ArrayList<>();
        int count=6+random.nextInt(10);
        for(int i=0;i<count;i++){
            ElkPort p=ElkGraphUtil.createPort(node);ports.add(p);
            p.setProperty(CoreOptions.PORT_SIDE,PortSide.values()[1+random.nextInt(4)]);
            p.setDimensions(random.nextInt(5),random.nextInt(5));
            p.setLocation(random.nextInt(35),random.nextInt(22));
        }
        // Separate simple loops, opposing/corner loops and larger shared-port loops.
        int edgeCount=1+random.nextInt(count);
        for(int i=0;i<edgeCount;i++){
            ElkPort src=ports.get(random.nextInt(count));ElkPort dst=ports.get(random.nextInt(count));
            ElkEdge e=ElkGraphUtil.createSimpleEdge(src,dst);
            for(int j=0;j<random.nextInt(3);j++){
                ElkLabel l=ElkGraphUtil.createLabel("loop",e);l.setDimensions(6+random.nextInt(22),3+random.nextInt(8));
                l.setProperty(CoreOptions.EDGE_LABELS_INLINE,random.nextBoolean());
            }
        }
        ElkGraphUtil.createSimpleEdge(ports.get(random.nextInt(count)),neighbor);
        new RecursiveGraphLayoutEngine().layout(graph,new BasicProgressMonitor());
    }
}
