package comparison;

import java.lang.reflect.Field;
import java.util.*;
import java.util.concurrent.atomic.AtomicLong;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.options.*;
import org.eclipse.elk.core.options.*;

public class Phase {
    final List<LGraph> graphs = new ArrayList<>();
    final List<LNode> nodes = new ArrayList<>();
    final List<LPort> ports = new ArrayList<>();
    final List<LEdge> edges = new ArrayList<>();
    final LGraph graph;
    static String name(Enum<?> value) { return "\"" + value.name() + "\""; }
    public static long seed(Random r) {
        try {
            Field f = Random.class.getDeclaredField("seed");
            f.setAccessible(true);
            return ((AtomicLong) f.get(r)).get() ^ 0x5DEECE66DL;
        } catch (ReflectiveOperationException e) { throw new RuntimeException(e); }
    }

    Phase(LGraph graph) {
        this.graph = graph;
        graphs.add(graph);
        for (int i=0;i<graphs.size();i++) for (Layer l : graphs.get(i)) for (LNode n : l) {
            if(n.getNestedGraph()!=null) graphs.add(n.getNestedGraph());
            nodes.add(n);
            for (LPort p : n.getPorts()) {
                ports.add(p);
                edges.addAll(p.getOutgoingEdges());
            }
        }
    }
    static Object mockField(Random r, String field) {
        try {
            var f=r.getClass().getDeclaredField(field); f.setAccessible(true);return f.get(r);
        } catch (ReflectiveOperationException e) { throw new RuntimeException(e); }
    }
    static List<?> rng(Random r) {
        if(r.getClass() == Random.class) return List.of(seed(r));
        return List.of(seed(r), ((Number)mockField(r,"current")).doubleValue(),mockField(r,"changeBy"),mockField(r,"nextBoolean"));
    }
    List<?> state(List<org.eclipse.elk.alg.layered.p3order.GraphInfoHolder> info) {
        return List.of(graphs.stream().map(g -> g.getLayers().stream().map(l -> l.getNodes().stream().map(nodes::indexOf).toList()).toList()).toList(),
                nodes.stream().map(n -> n.getPorts().stream().map(ports::indexOf).toList()).toList(),
                ports.stream().map(p -> name(p.getSide())).toList(),
                nodes.stream().map(n -> name(n.getProperty(LayeredOptions.PORT_CONSTRAINTS))).toList(),
                rng(graph.getProperty(InternalProperties.RANDOM)), info == null || info.get(0).lGraph() != graph ? List.of() : info.stream().map(h -> h.dontSweepInto()).toList());
    }

    public static Phase before(LGraph graph) {
        Phase snap = new Phase(graph);
        List<Object> nodes = new ArrayList<>(), ports = new ArrayList<>(), edges = new ArrayList<>();
        for (LNode n : snap.nodes) {
            List<LNode> assoc = n.getProperty(InternalProperties.BARYCENTER_ASSOCIATES);
            nodes.add(Arrays.asList(n.getLayer().getIndex(), name(n.getType()),
                    name(n.getProperty(LayeredOptions.PORT_CONSTRAINTS)),
                    n.hasProperty(InternalProperties.MODEL_ORDER) ? n.getProperty(InternalProperties.MODEL_ORDER) : null,
                    snap.nodes.indexOf(n.getProperty(InternalProperties.IN_LAYER_LAYOUT_UNIT)),
                    n.getProperty(InternalProperties.IN_LAYER_SUCCESSOR_CONSTRAINTS).stream().map(snap.nodes::indexOf).toList(),
                    assoc == null ? List.of() : assoc.stream().map(snap.nodes::indexOf).toList(),
                    snap.graphs.indexOf(n.getNestedGraph()),snap.graphs.indexOf(n.getGraph()),snap.ports.indexOf(n.getProperty(InternalProperties.ORIGIN)),name(n.getProperty(LayeredOptions.LAYERING_LAYER_CONSTRAINT)),snap.ports.indexOf(n.getProperty(InternalProperties.LONG_EDGE_TARGET))));
        }
        for (LPort p : snap.ports)
            ports.add(Arrays.asList(snap.nodes.indexOf(p.getNode()), name(p.getSide()),
                    snap.ports.indexOf(p.getProperty(InternalProperties.ORIGIN)), snap.nodes.indexOf(p.getProperty(InternalProperties.PORT_DUMMY)),
                    p.getIncomingEdges().stream().map(snap.edges::indexOf).toList(),p.getProperty(InternalProperties.INSIDE_CONNECTIONS),
                q(p.getPosition().x),q(p.getPosition().y),p.getProperty(LayeredOptions.PORT_INDEX),
                q(p.getSize().y),q(p.getAnchor().y),p.isExplicitlySuppliedPortAnchor(),p.getProperty(InternalProperties.MODEL_ORDER)));
        for (LEdge e : snap.edges) edges.add(Arrays.asList(snap.ports.indexOf(e.getSource()), snap.ports.indexOf(e.getTarget()),e.getProperty(InternalProperties.MODEL_ORDER),e.getProperty(InternalProperties.REVERSED)));
        var rng = rng(graph.getProperty(InternalProperties.RANDOM));
        if (System.getProperty("sweep.fixtures") != null) {
            String test = Arrays.stream(Thread.currentThread().getStackTrace())
                .filter(f -> f.getClassName().endsWith(".LayerSweepCrossingMinimizerTest") || f.getClassName().endsWith(".GreedySwitchProcessorTest"))
                .map(StackTraceElement::getMethodName).filter(n -> !n.equals("setUpAndMinimizeCrossings") && !n.equals("startGreedySwitcherWithCurrentType")).findFirst().orElseThrow();
            System.out.println("SWEEP " + test);
        } else System.out.println(Models.currentCase);
        System.out.println(List.of(snap.graphs.stream().map(g -> Arrays.asList(g.getLayers().size(),g.getProperty(LayeredOptions.THOROUGHNESS),
            name(g.getProperty(LayeredOptions.CONSIDER_MODEL_ORDER_STRATEGY)),g.getProperty(LayeredOptions.CROSSING_MINIMIZATION_FORCE_NODE_MODEL_ORDER),
            g.getProperty(InternalProperties.IN_LAYER_SUCCESSOR_CONSTRAINTS_BETWEEN_NON_DUMMIES),g.getProperty(LayeredOptions.CROSSING_MINIMIZATION_HIERARCHICAL_SWEEPINESS),
            g.getProperty(LayeredOptions.HIERARCHY_HANDLING) == HierarchyHandling.INCLUDE_CHILDREN,
            g.getProperty(InternalProperties.FIRST_TRY_WITH_INITIAL_ORDER), g.getProperty(InternalProperties.RANDOM) == graph.getProperty(InternalProperties.RANDOM) ? null : rng(g.getProperty(InternalProperties.RANDOM)))).toList(),nodes,ports,edges,rng));
        return snap;
    }
    static String q(double d){return "\"" + Double.toString(d) + "\"";}
    public void finish(List<org.eclipse.elk.alg.layered.p3order.GraphInfoHolder> info){System.out.println(state(info));}
}
