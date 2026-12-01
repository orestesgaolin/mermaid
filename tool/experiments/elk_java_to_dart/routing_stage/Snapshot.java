package comparison;

import java.lang.reflect.Field;
import java.util.*;
import java.util.concurrent.atomic.AtomicLong;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.options.*;
import org.eclipse.elk.core.math.*;

public final class Snapshot {
    final LGraph graph;
    final List<LNode> nodes = new ArrayList<>();
    final List<LPort> ports = new ArrayList<>();
    final List<LEdge> edges = new ArrayList<>();
    final Map<LPort,Integer> portIds = new IdentityHashMap<>();
    final Map<LEdge,Integer> edgeIds = new IdentityHashMap<>();
    static final List<String> sides = List.of("UNDEFINED","NORTH","EAST","SOUTH","WEST");
    static final List<String> alignments = List.of("AUTOMATIC","LEFT","RIGHT","CENTER","TOP","BOTTOM");

    public Snapshot(LGraph graph) {
        this.graph = graph;
        for (Layer layer : graph.getLayers()) nodes.addAll(layer.getNodes());
        for (LNode node : nodes) for (LPort port : node.getPorts()) {
            portIds.put(port, ports.size()); ports.add(port);
            for (LEdge e : port.getOutgoingEdges()) {edgeIds.put(e,edges.size()); edges.add(e);}
        }
    }

    long seed() {
        try {
            Field f = Random.class.getDeclaredField("seed"); f.setAccessible(true);
            return ((AtomicLong)f.get(graph.getProperty(InternalProperties.RANDOM))).get() ^ 0x5deece66dL;
        } catch (ReflectiveOperationException e) { throw new RuntimeException(e); }
    }

    static Object num(double x) {return Double.isFinite(x) ? x : "\"" + x + "\"";}
    static List<Object> xy(KVector p) {return List.of(num(p.x),num(p.y));}
    static Object points(KVectorChain ps) {
        return ps == null ? null : ps.stream().map(Snapshot::xy).toList();
    }

    public Object input() {
        var ls = graph.getLayers().stream().map(l -> List.of(xy(l.getSize()),l.getNodes().size())).toList();
        var ns = nodes.stream().map(n -> List.of(xy(n.getPosition()),xy(n.getSize()),n.getMargin().left,
                n.getMargin().right,n.getType() == LNode.NodeType.EXTERNAL_PORT,
                sides.indexOf(String.valueOf(n.getProperty(InternalProperties.EXT_PORT_SIDE))),
                alignments.indexOf(n.getProperty(LayeredOptions.ALIGNMENT).name()),n.getPorts().size())).toList();
        var ps = ports.stream().map(p -> List.of(xy(p.getPosition()),xy(p.getAnchor()),sides.indexOf(p.getSide().name()),
                p.getIncomingEdges().stream().map(edgeIds::get).toList(),
                p.getOutgoingEdges().stream().map(edgeIds::get).toList())).toList();
        var es = edges.stream().map(e -> Arrays.asList(portIds.get(e.getSource()),portIds.get(e.getTarget()),
                points(e.getBendPoints()),points(e.getProperty(LayeredOptions.JUNCTION_POINTS)))).toList();
        return List.of(seed(),graph.getProperty(LayeredOptions.SPACING_NODE_NODE_BETWEEN_LAYERS),
                graph.getProperty(LayeredOptions.SPACING_EDGE_EDGE_BETWEEN_LAYERS),
                graph.getProperty(LayeredOptions.SPACING_EDGE_NODE_BETWEEN_LAYERS),ls,ns,ps,es,xy(graph.getSize()));
    }

    public Object output() {
        return List.of(new Random(seed()).nextInt(1000000000),xy(graph.getSize()),
                nodes.stream().map(n -> xy(n.getPosition())).toList(),
                edges.stream().map(e -> Arrays.asList(points(e.getBendPoints()),
                        points(e.getProperty(LayeredOptions.JUNCTION_POINTS)))).toList());
    }
}
