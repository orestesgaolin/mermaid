package comparison;

import java.util.*;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.graph.LNode.NodeType;
import org.eclipse.elk.alg.layered.options.*;
import org.eclipse.elk.core.math.*;

import static org.eclipse.elk.alg.layered.options.InternalProperties.*;
import static org.eclipse.elk.alg.layered.options.LayeredOptions.*;

/** Preserve identities even when a processor disconnects a self-loop or removes a dummy. */
public final class Snapshot {
    private final List<LNode> nodes = new ArrayList<>();
    private final List<LPort> ports = new ArrayList<>();
    private final List<LEdge> edges = new ArrayList<>();
    private final LGraph graph;
    private final int phase;
    public Snapshot(LGraph graph, int phase) {
        this.graph = graph;
        this.phase = phase;
    }
    private static <T> void include(List<T> list, T item) {
        if (item != null && !list.contains(item)) list.add(item);
    }
    private static List<Double> point(KVector p) { return List.of(p.x, p.y); }
    private static List<List<Double>> chain(KVectorChain c) {
        return c == null ? List.of() : c.stream().map(Snapshot::point).toList();
    }
    public String record() {
        for (Layer l : graph) for (LNode n : l) include(nodes,n);
        for (LNode n : nodes) {
            for (LPort p : n.getPorts()) include(ports,p);
            if (n.getType() == NodeType.NORTH_SOUTH_PORT && n.getProperty(ORIGIN) instanceof LEdge e)
                include(edges,e);
        }
        for (LPort p : ports) for (LEdge e : p.getConnectedEdges()) include(edges,e);
        List<Object> layerRows = new ArrayList<>(), nodeRows = new ArrayList<>(),
                portRows = new ArrayList<>(), edgeRows = new ArrayList<>();
        for (Layer l : graph) layerRows.add(l.getNodes().stream().map(nodes::indexOf).toList());
        for (LNode n : nodes) {
            var associates = n.getProperty(BARYCENTER_ASSOCIATES);
            var origin = n.getType() == NodeType.NORTH_SOUTH_PORT ? n.getProperty(ORIGIN) : null;
            nodeRows.add(List.of(n.getType().ordinal(), n.getProperty(PORT_CONSTRAINTS).ordinal(),
                    n.getPorts().stream().map(ports::indexOf).toList(), nodes.indexOf(n.getProperty(IN_LAYER_LAYOUT_UNIT)),
                    n.getProperty(IN_LAYER_SUCCESSOR_CONSTRAINTS).stream().map(nodes::indexOf).toList(),
                    associates == null ? List.of() : associates.stream().map(nodes::indexOf).toList(),
                    nodes.indexOf(origin), edges.indexOf(origin), n.getProperty(CROSSING_HINT), point(n.getPosition())));
        }
        for (LPort p : ports) {
            portRows.add(List.of(nodes.indexOf(p.getNode()), p.getSide().ordinal(), p.id, point(p.getPosition()), point(p.getAnchor()),
                    p.getProperty(ALLOW_NON_FLOW_PORTS_TO_SWITCH_SIDES), nodes.indexOf(p.getProperty(PORT_DUMMY)),
                    ports.indexOf(p.getProperty(ORIGIN)), p.getIncomingEdges().stream().map(edges::indexOf).toList(),
                    p.getOutgoingEdges().stream().map(edges::indexOf).toList()));
        }
        for (LEdge e : edges) {
            edgeRows.add(List.of(ports.indexOf(e.getSource()), ports.indexOf(e.getTarget()),
                    chain(e.getBendPoints()), chain(e.getProperty(JUNCTION_POINTS))));
        }
        return List.of(phase,graph.getProperty(CONSIDER_MODEL_ORDER_STRATEGY) != OrderingStrategy.NONE,
                layerRows,nodeRows,portRows,edgeRows).toString().replace("NaN","\"NaN\"");
    }
}
