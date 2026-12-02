package comparison;

import java.util.Random;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.intermediate.*;
import org.eclipse.elk.alg.layered.options.*;
import org.eclipse.elk.core.options.*;
import org.eclipse.elk.core.util.BasicProgressMonitor;

/** Run the published processors on mixed-degree ports and both special self-loop cases. */
public class SeededNorthSouth {
    private static LPort port(LNode node, PortSide side) {
        LPort p = new LPort();
        p.setSide(side); p.setNode(node); return p;
    }
    private static void edge(LPort source,LPort target) {
        LEdge e=new LEdge(); e.setSource(source); e.setTarget(target);
    }
    public static void run(int seed) {
        var random = new Random(seed);
        var g = new LGraph();
        Layer l = new Layer(g); g.getLayers().add(l);
        LNode hub=new LNode(g), neighbor=new LNode(g);
        hub.setLayer(l); neighbor.setLayer(l);
        var types=PortConstraints.values();
        hub.setProperty(LayeredOptions.PORT_CONSTRAINTS,types[2+seed%(types.length-2)]);
        if ((seed&1) != 0) g.setProperty(LayeredOptions.CONSIDER_MODEL_ORDER_STRATEGY, OrderingStrategy.NODES_AND_EDGES);
        var north = port(hub, PortSide.NORTH);
        var north2 = port(hub, PortSide.NORTH);
        var south = port(hub, PortSide.SOUTH);
        var south2 = port(hub, PortSide.SOUTH);
        var outside = port(neighbor,PortSide.EAST);
        // Both north and south include unconnected ports; leave their ordering observable.
        port(hub,PortSide.NORTH); port(hub,PortSide.SOUTH);
        edge(north,north2); edge(south2,south); edge(north2,south2);
        // Input-only, output-only, and mixed ports, including parallel edges.
        edge(north,outside); edge(outside,north); edge(outside,north);
        edge(outside,south); edge(south2,outside);
        for(LPort p:hub.getPorts()) {
            p.setProperty(LayeredOptions.ALLOW_NON_FLOW_PORTS_TO_SWITCH_SIDES,random.nextBoolean());
            p.getAnchor().set(random.nextInt(20),random.nextInt(10));
            p.getPosition().set(random.nextInt(100),random.nextInt(40));
        }
        new NorthSouthPortPreprocessor().process(g,new BasicProgressMonitor());
        for(LNode n:l) n.getPosition().set(random.nextInt(300),random.nextInt(200));
        new NorthSouthPortPostprocessor().process(g,new BasicProgressMonitor());
    }
}
