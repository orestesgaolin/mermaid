import java.util.ArrayList;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Map;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.options.*;

/** Serialize object references by stable list index across one P2 call. */
public final class StageSnapshot {
    private final LGraph graph;
    private final List<LNode> nodes;
    private final List<LPort> ports = new ArrayList<>();
    private final List<LEdge> edges = new ArrayList<>();
    private final Map<LNode,Integer> nodeIndices = new IdentityHashMap<>();
    private final Map<LPort,Integer> portIndices = new IdentityHashMap<>();
    private final Map<LEdge,Integer> edgeIndices = new IdentityHashMap<>();

    public StageSnapshot(LGraph graph) {
        this.graph = graph;
        if (!graph.getLayers().isEmpty()) throw new IllegalArgumentException("Expected a pre-P2 graph");
        nodes = new ArrayList<>(graph.getLayerlessNodes());
        for (LNode node : nodes) {
            nodeIndices.put(node, nodeIndices.size());
            for (LPort port : node.getPorts()) {
                portIndices.put(port, ports.size());
                ports.add(port);
                for (LEdge edge : port.getOutgoingEdges()) {
                    edgeIndices.put(edge, edges.size());
                    edges.add(edge);
                }
            }
        }
    }

    private static <T> List<Integer> ids(List<T> values, Map<T,Integer> indices) {
        return values.stream().map(indices::get).toList();
    }

    private List<?> portData() {
        return ports.stream().map(p -> List.of(nodeIndices.get(p.getNode()), p.id,
                ids(p.getIncomingEdges(), edgeIndices), ids(p.getOutgoingEdges(), edgeIndices))).toList();
    }

    private List<?> edgeData() {
        return edges.stream().map(e -> List.of(portIndices.get(e.getSource()), portIndices.get(e.getTarget()),
                e.id, e.getProperty(LayeredOptions.PRIORITY_SHORTNESS),
                e.getProperty(InternalProperties.REVERSED))).toList();
    }

    public String input() {
        // List.toString() emits JSON for nested lists containing just numbers and booleans.
        return "{\"thoroughness\":" + graph.getProperty(LayeredOptions.THOROUGHNESS)
                + ",\"nodeIds\":" + nodes.stream().map(n -> n.id).toList()
                + ",\"ports\":" + portData() + ",\"edges\":" + edgeData() + "}";
    }

    public String output() {
        List<Layer> layers = graph.getLayers();
        return "{\"layers\":" + layers.stream().map(l -> ids(l.getNodes(), nodeIndices)).toList()
                + ",\"layerless\":" + ids(graph.getLayerlessNodes(), nodeIndices)
                + ",\"nodeIds\":" + nodes.stream().map(n -> n.id).toList()
                + ",\"nodeLayers\":" + nodes.stream().map(n -> layers.indexOf(n.getLayer())).toList()
                + ",\"nodePorts\":" + nodes.stream().map(n -> ids(n.getPorts(), portIndices)).toList()
                + ",\"ports\":" + portData() + ",\"edges\":" + edgeData() + "}";
    }
}
