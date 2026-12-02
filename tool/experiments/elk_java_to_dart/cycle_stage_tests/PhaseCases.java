import java.util.ArrayList;
import java.util.List;
import java.util.Random;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.options.*;
import org.eclipse.elk.alg.layered.p1cycles.*;
import org.eclipse.elk.core.alg.ILayoutProcessor;
import org.eclipse.elk.core.math.KVector;
import org.eclipse.elk.core.options.*;
import org.eclipse.elk.core.util.BasicProgressMonitor;

/** Run the published, unmodified Java processors on seeded intermediate graphs. */
public class PhaseCases {
    private static final List<String> MODES = List.of(
            "greedy", "depthFirst", "interactive", "modelOrder", "greedyModelOrder");

    private static ILayoutProcessor<LGraph> processor(String mode) {
        return switch (mode) {
            case "greedy" -> new GreedyCycleBreaker();
            case "depthFirst" -> new DepthFirstCycleBreaker();
            case "interactive" -> new InteractiveCycleBreaker();
            case "modelOrder" -> new ModelOrderCycleBreaker();
            case "greedyModelOrder" -> new GreedyModelOrderCycleBreaker();
            default -> throw new IllegalArgumentException(mode);
        };
    }

    private static LGraph graph(int sample) {
        Random random = new Random(11_719L + sample);
        LGraph graph = new LGraph();
        int n = sample == 0 ? 4 : sample == 1 ? 0 : sample == 2 ? 1 : 2 + random.nextInt(14);
        boolean ordinary = sample < 32;
        graph.setProperty(InternalProperties.MAX_MODEL_ORDER_NODES, sample == 126 ? Integer.MAX_VALUE : n + 4);
        graph.setProperty(InternalProperties.CB_NUM_MODEL_ORDER_GROUPS, sample == 126 ? Integer.MAX_VALUE : 4);
        graph.setProperty(InternalProperties.CYCLIC, sample % 13 == 4);
        graph.setProperty(LayeredOptions.INTERACTIVE_REFERENCE_POINT, sample % 2 == 0
                ? InteractiveReferencePoint.CENTER : InteractiveReferencePoint.TOP_LEFT);
        graph.setProperty(LayeredOptions.CONSIDER_MODEL_ORDER_GROUP_MODEL_ORDER_CB_GROUP_ORDER_STRATEGY,
                !ordinary && sample % 2 == 0 ? GroupOrderStrategy.ENFORCED : GroupOrderStrategy.MODEL_ORDER);
        List<LNode> nodes = graph.getLayerlessNodes();
        for (int i = 0; i < n; i++) {
            LNode node = new LNode(graph);
            nodes.add(node);
            node.id = random.nextInt(60) - 30;
            node.getPosition().set(random.nextInt(4) * 5, random.nextInt(20));
            node.getSize().set(random.nextInt(12) * 2 + 1, random.nextInt(8) * 2 + 1);
            if (ordinary || (sample % 7 != 0 && random.nextBoolean())) {
                node.setProperty(InternalProperties.MODEL_ORDER, ordinary ? i : random.nextInt(n + 4));
            }
            if (!ordinary) {
                node.setProperty(LayeredOptions.LAYERING_LAYER_CONSTRAINT,
                        LayerConstraint.values()[random.nextInt(LayerConstraint.values().length)]);
            }
            int group = random.nextInt(4);
            node.setProperty(LayeredOptions.CONSIDER_MODEL_ORDER_GROUP_MODEL_ORDER_CYCLE_BREAKING_ID,
                    sample == 126 ? Integer.MAX_VALUE - group : group);
            if (sample == 126) {
                node.setProperty(InternalProperties.MODEL_ORDER, i % 2 == 0 ? Integer.MAX_VALUE : Integer.MIN_VALUE);
            }
            int portCount = 1 + random.nextInt(3);
            for (int j = 0; j < portCount; j++) {
                LPort port = new LPort();
                port.setNode(node);
                port.setSide(PortSide.values()[random.nextInt(PortSide.values().length)]);
                port.getPosition().set(random.nextInt(5), random.nextInt(5));
                if (!ordinary && j == 0 && i % 3 == 0) port.setProperty(InternalProperties.INPUT_COLLECT, true);
                if (!ordinary && j == portCount - 1 && i % 3 == 1) port.setProperty(InternalProperties.OUTPUT_COLLECT, true);
            }
        }
        int count = sample == 0 ? 4 : n < 2 ? 0 : random.nextInt(n * 4);
        int[] starts = {0, 1, 2, 3}, targets = {1, 2, 3, 1};
        for (int i = 0; i < count; i++) {
            int s = sample == 0 ? starts[i] : random.nextInt(n);
            int t = sample == 0 ? targets[i] : random.nextInt(n);
            if (ordinary && s == t) t = (t + 1) % n;
            var sp = nodes.get(s).getPorts();
            var tp = nodes.get(t).getPorts();
            LEdge edge = new LEdge();
            edge.setSource(sp.get(random.nextInt(sp.size())));
            edge.setTarget(tp.get(random.nextInt(tp.size())));
            int priority = random.nextInt(10) - 3;
            if (sample == 127) {
                priority = switch (i % 3) {
                    case 0 -> Integer.MAX_VALUE;
                    case 1 -> Integer.MAX_VALUE - 1;
                    default -> Integer.MIN_VALUE;
                };
            }
            edge.setProperty(LayeredOptions.PRIORITY_DIRECTION, priority);
            edge.setProperty(InternalProperties.REVERSED, !ordinary && random.nextInt(6) == 0);
            for (int j = 0, m = random.nextInt(4); j < m; j++) {
                LLabel label = new LLabel();
                label.setProperty(LayeredOptions.EDGE_LABELS_PLACEMENT, EdgeLabelPlacement.values()[j]);
                edge.getLabels().add(label);
                edge.getBendPoints().add(new KVector(i * 4 + j, 11 - j));
            }
        }
        return graph;
    }

    public static void main(String[] args) {
        for (String mode : MODES) {
            for (int sample = 0; sample < 128; sample++) {
                LGraph graph = graph(sample);
                int seed = sample == 0 ? 1 : sample * 97 - 4000;
                Random rng = new Random(seed);
                graph.setProperty(InternalProperties.RANDOM, rng);
                StageSnapshot snapshot = new StageSnapshot(graph);
                String input = snapshot.input(mode, seed);
                processor(mode).process(graph, new BasicProgressMonitor());
                System.out.println("[" + input + "," + snapshot.output(rng.nextInt(1000000000)) + "]");
            }
        }
    }
}
