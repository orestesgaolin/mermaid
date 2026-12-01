import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;
import java.util.Random;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.options.InternalProperties;
import org.eclipse.elk.alg.layered.p3order.BarycenterHeuristic;

/** Capture intermediate results from the published ELK 0.12.2 class. */
public class BarycenterOracle extends BarycenterHeuristic {
    private static final int FIXED = 3;
    private static final int FREE = 7;

    private BarycenterOracle(long seed) {
        super(null, new Random(seed), null, null);
        barycenterState = new BarycenterState[2][];
        portRanks = new float[(FIXED + FREE) * 2];
    }

    private List<LNode> makeLayer(LGraph graph, int layerId, int count, List<LPort> ports) {
        Layer layer = new Layer(graph);
        layer.id = layerId;
        graph.getLayers().add(layer);
        barycenterState[layerId] = new BarycenterState[count];
        for (int i = 0; i < count; i++) {
            LNode node = new LNode(graph);
            node.id = i;
            node.setLayer(layer);
            barycenterState[layerId][i] = new BarycenterState(node);
            for (int j = 0; j < 2; j++) {
                LPort port = new LPort();
                port.id = ports.size();
                port.setNode(node);
                ports.add(port);
            }
        }
        return layer.getNodes();
    }

    private List<String> snapshot(List<LNode> nodes) {
        List<String> results = new ArrayList<>();
        for (LNode node : nodes) {
            var s = stateOf(node);
            results.add("[" + s.barycenter + "," + s.summedWeight + "," + s.degree + "," + s.visited + "]");
        }
        return results;
    }

    private void emit(boolean connected, boolean forward, boolean preOrdered, int seed) {
        LGraph graph = new LGraph();
        List<LPort> ports = new ArrayList<>();
        List<LNode> fixed = makeLayer(graph, 0, FIXED, ports);
        List<LNode> free = makeLayer(graph, 1, FREE, ports);
        List<Double> ranks = new ArrayList<>();
        for (int i = 0; i < ports.size(); i++) {
            double rank = (i + 1) / 3.0;
            ranks.add(rank);
            portRanks[i] = (float) rank;
        }
        // Free node IDs 0/3/6 have no neighbors. Unknowns surround and separate known runs.
        int[][] edges = connected ? new int[][] {
            {0, 8}, {0, 8}, {3, 9}, {4, 10}, {8, 10}, {10, 10}, {10, 14}, {14, 16}
        } : new int[0][];
        for (int[] pair : edges) {
            LEdge edge = new LEdge();
            edge.setSource(ports.get(pair[forward ? 0 : 1]));
            edge.setTarget(ports.get(pair[forward ? 1 : 0]));
        }
        if (connected) {
            // The first associate is in the free layer; the second belongs to the fixed layer.
            free.get(5).setProperty(InternalProperties.BARYCENTER_ASSOCIATES, List.of(free.get(1), fixed.get(0)));
        }
        // Visit consumers before dependencies to exercise recursion and its visited cache.
        List<Integer> order = List.of(6, 5, 1, 0, 4, 2, 3);
        List<LNode> sweep = order.stream().map(free::get).toList();
        calculateBarycenters(sweep, forward);
        List<String> calculated = snapshot(free);
        fillInUnknownBarycenters(sweep, preOrdered);
        System.out.printf(Locale.ROOT,
            "{\"seed\":%d,\"connected\":%s,\"forward\":%s,\"preOrdered\":%s,\"fixedCount\":%d,\"freeCount\":%d,"
            + "\"order\":%s,\"ranks\":%s,\"edges\":%s,\"calculated\":%s,\"filled\":%s,\"nextDouble\":%s}",
            seed, connected, forward, preOrdered, FIXED, FREE, order, ranks, Arrays.deepToString(edges),
            calculated, snapshot(free), random.nextDouble());
    }

    public static void main(String[] args) {
        System.out.println("[");
        boolean first = true;
        for (int seed : new int[] {1, -907}) {
            for (boolean connected : new boolean[] {false, true}) {
                for (boolean forward : new boolean[] {false, true}) {
                    for (boolean preOrdered : new boolean[] {false, true}) {
                        if (!first) System.out.println(",");
                        first = false;
                        new BarycenterOracle(seed).emit(connected, forward, preOrdered, seed);
                    }
                }
            }
        }
        System.out.println("\n]");
    }
}
