import java.util.ArrayList;
import java.util.Arrays;
import java.util.IdentityHashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.options.*;

/** Preserve original object identity across a complete cycle-breaking phase. */
public final class StageSnapshot {
    private final LGraph graph;
    private final Map<LNode,Integer> nodeIds = new IdentityHashMap<>();
    private final Map<LPort,Integer> portIds = new IdentityHashMap<>();
    private final Map<LEdge,Integer> edgeIds = new IdentityHashMap<>();
    private final List<LEdge> edges = new ArrayList<>();

    public StageSnapshot(LGraph graph) {
        this.graph = graph;
        for (LNode node : graph.getLayerlessNodes()) {
            nodeIds.put(node, nodeIds.size());
            for (LPort port : node.getPorts()) portIds.put(port, portIds.size());
            for (LEdge edge : node.getOutgoingEdges()) {
                edgeIds.put(edge, edges.size());
                edges.add(edge);
            }
        }
    }

    private static String dart(Enum<?> value) {
        String[] parts = value.name().toLowerCase(Locale.ROOT).split("_");
        StringBuilder s = new StringBuilder(parts[0]);
        for (int i = 1; i < parts.length; i++) {
            s.append(Character.toUpperCase(parts[i].charAt(0))).append(parts[i].substring(1));
        }
        return s.toString();
    }

    // Only numeric values, booleans, enum names, and the fixed field names below
    // enter this JSON stream. Names and user-provided strings are never encoded.
    private static String json(Object value) {
        if (value instanceof Double d && !Double.isFinite(d)) return "\"" + d + "\"";
        if (value instanceof String s) return "\"" + s + "\"";
        if (value instanceof Map<?,?> m) {
            return "{" + String.join(",", m.entrySet().stream()
                    .map(e -> json(e.getKey()) + ":" + json(e.getValue())).toList()) + "}";
        }
        if (value instanceof List<?> list) {
            return "[" + String.join(",", list.stream().map(StageSnapshot::json).toList()) + "]";
        }
        return String.valueOf(value);
    }

    private List<Integer> ids(List<LEdge> elements) {
        return elements.stream().map(edgeIds::get).toList();
    }

    private List<Object> port(LPort p) {
        return new ArrayList<>(List.of(nodeIds.get(p.getNode()), dart(p.getSide()),
                p.getProperty(InternalProperties.INPUT_COLLECT), p.getProperty(InternalProperties.OUTPUT_COLLECT),
                p.getPosition().x, p.getPosition().y));
    }

    private List<Object> edge(LEdge e, boolean input) {
        List<Object> record = new ArrayList<>();
        record.add(portIds.get(e.getSource()));
        record.add(portIds.get(e.getTarget()));
        if (input) record.add(e.getProperty(LayeredOptions.PRIORITY_DIRECTION));
        record.add(e.getProperty(InternalProperties.REVERSED));
        record.add(e.getLabels().stream().map(l -> dart(l.getProperty(LayeredOptions.EDGE_LABELS_PLACEMENT))).toList());
        record.add(e.getBendPoints().stream().map(b -> List.of(b.x, b.y)).toList());
        return record;
    }

    private static int zero(Integer x) { return x == null ? 0 : x; }

    public String input(String strategy, long seed) {
        Map<String,Object> input = new LinkedHashMap<>();
        input.put("strategy", strategy);
        input.put("seed", seed);
        input.put("cyclic", graph.getProperty(InternalProperties.CYCLIC));
        input.put("maxOrder", zero(graph.getProperty(InternalProperties.MAX_MODEL_ORDER_NODES)));
        input.put("groups", zero(graph.getProperty(InternalProperties.CB_NUM_MODEL_ORDER_GROUPS)));
        input.put("enforceGroups", graph.getProperty(LayeredOptions.CONSIDER_MODEL_ORDER_GROUP_MODEL_ORDER_CB_GROUP_ORDER_STRATEGY)
                == GroupOrderStrategy.ENFORCED);
        input.put("topLeft", graph.getProperty(LayeredOptions.INTERACTIVE_REFERENCE_POINT).name().equals("TOP_LEFT"));
        List<Object> nodes = new ArrayList<>(), ports = new ArrayList<>(), adjacency = new ArrayList<>();
        for (LNode n : graph.getLayerlessNodes()) {
            nodes.add(Arrays.asList(n.id, n.getPosition().x, n.getPosition().y, n.getSize().x, n.getSize().y,
                    n.hasProperty(InternalProperties.MODEL_ORDER) ? n.getProperty(InternalProperties.MODEL_ORDER) : null,
                    dart(n.getProperty(LayeredOptions.LAYERING_LAYER_CONSTRAINT)),
                    n.getProperty(LayeredOptions.CONSIDER_MODEL_ORDER_GROUP_MODEL_ORDER_CYCLE_BREAKING_ID)));
            for (LPort p : n.getPorts()) {
                ports.add(port(p));
                adjacency.add(List.of(ids(p.getIncomingEdges()), ids(p.getOutgoingEdges())));
            }
        }
        input.put("nodes", nodes);
        input.put("ports", ports);
        input.put("edges", edges.stream().map(e -> edge(e, true)).toList());
        input.put("adj", adjacency);
        return json(input);
    }

    public String output(int nextRandom) {
        Map<String,Object> out = new LinkedHashMap<>();
        out.put("cyclic", graph.getProperty(InternalProperties.CYCLIC));
        out.put("nextRandom", nextRandom);
        List<Object> nodes = new ArrayList<>(), ports = new ArrayList<>();
        for (LNode n : graph.getLayerlessNodes()) {
            for (LPort p : n.getPorts()) portIds.computeIfAbsent(p, unused -> portIds.size());
            nodes.add(List.of(nodeIds.get(n), n.id, n.getPorts().stream().map(portIds::get).toList()));
        }
        for (int i = 0; i < portIds.size(); i++) ports.add(null);
        for (var entry : portIds.entrySet()) {
            LPort p = entry.getKey();
            List<Object> data = port(p);
            data.add(ids(p.getIncomingEdges()));
            data.add(ids(p.getOutgoingEdges()));
            ports.set(entry.getValue(), data);
        }
        out.put("nodes", nodes);
        out.put("ports", ports);
        out.put("edges", edges.stream().map(e -> edge(e, false)).toList());
        return json(out);
    }
}
