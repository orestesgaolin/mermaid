import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.List;
import java.util.Random;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.p3order.counting.CrossingsCounter;
import org.eclipse.elk.core.options.PortSide;

/** Stock ELK supplies the public counter, the port positions, and each expected result. */
class CrossingCountCorpus {
    private final LGraph graph = new LGraph();
    private final List<LPort> ports = new ArrayList<>();
    private final List<List<Integer>> edges = new ArrayList<>();
    private final List<Layer> layers = new ArrayList<>();

    private void layer(PortSide side, int... portsPerNode) {
        Layer layer = new Layer(graph);
        layers.add(layer);
        graph.getLayers().add(layer);
        for (int count : portsPerNode) {
            LNode node = new LNode(graph);
            node.id = layer.getNodes().size();  // Upstream uses layer-local node IDs.
            node.setLayer(layer);
            for (int i = 0; i < count; i++) {
                LPort port = new LPort();
                port.id = ports.size();
                port.setNode(node);
                port.setSide(side);
                ports.add(port);
            }
        }
    }

    private void edge(int source, int target) {
        LEdge edge = new LEdge();
        edge.setSource(ports.get(source));
        edge.setTarget(ports.get(target));
        edges.add(List.of(source, target));
    }

    private void measure(int side) {
        int[] positions = new int[ports.size()];
        Arrays.fill(positions, -1);
        CrossingsCounter counter = new CrossingsCounter(positions);
        LNode[] left = layers.get(0).getNodes().toArray(LNode[]::new);
        LNode[] right = layers.get(1).getNodes().toArray(LNode[]::new);
        int expected = side < 0 ? counter.countCrossingsBetweenLayers(left, right)
                : side == 0 ? counter.countInLayerCrossingsOnSide(left, PortSide.EAST)
                : counter.countInLayerCrossingsOnSide(right, PortSide.WEST);
        List<Integer> selected = new ArrayList<>();
        List<List<Integer>> descriptors = new ArrayList<>();
        for (LPort port : ports) {
            LNode node = port.getNode();
            int layer = layers.indexOf(node.getLayer());
            int nodeIndex = node.id + (layer == 0 ? 0 : left.length);
            descriptors.add(List.of(positions[port.id], nodeIndex, layer));
            if (positions[port.id] >= 0) selected.add(port.id);
        }
        selected.sort(Comparator.comparingInt(id -> positions[id]));
        // These lists contain only booleans and integers, so their text is valid JSON.
        System.out.println(List.of(expected, List.of(side >= 0, selected.size(), selected, descriptors, edges)));
    }

    private void measureAll() {
        for (int side = -1; side < 2; side++) measure(side);
    }

    public static void main(String[] args) {
        // Two interleaved pairs on one node, with one edge duplicated, plus a port self-loop.
        CrossingCountCorpus known = new CrossingCountCorpus();
        known.layer(PortSide.EAST, 4);
        known.layer(PortSide.WEST, 0);
        known.edge(0, 2);
        known.edge(0, 2);
        known.edge(1, 3);
        known.edge(3, 3);
        known.measureAll();

        // 46341 squared exceeds a signed Java int. Build the input at run time.
        CrossingCountCorpus overflow = new CrossingCountCorpus();
        overflow.layer(PortSide.EAST, 4);
        overflow.layer(PortSide.WEST, 0);
        for (int i = 0; i < 46341; i++) {
            overflow.edge(0, 2);
            overflow.edge(1, 3);
        }
        overflow.measureAll();

        Random random = new Random(40621);
        for (int sample = 0; sample < 256; sample++) {
            CrossingCountCorpus corpus = new CrossingCountCorpus();
            for (PortSide side : List.of(PortSide.EAST, PortSide.WEST)) {
                int[] counts = new int[1 + random.nextInt(6)];
                Arrays.setAll(counts, n -> random.nextInt(5));
                corpus.layer(side, counts);
            }
            int portCount = corpus.ports.size();
            int edgeCount = random.nextInt(3 * portCount + 1);
            for (int i = 0; i < edgeCount; i++) {
                if (i > 0 && random.nextInt(6) == 0) {
                    List<Integer> duplicate = corpus.edges.get(random.nextInt(i));
                    corpus.edge(duplicate.get(0), duplicate.get(1));
                } else {
                    corpus.edge(random.nextInt(portCount), random.nextInt(portCount));
                }
            }
            corpus.measureAll();
        }
    }
}
