package org.eclipse.elk.alg.layered.p3order;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;
import java.util.Random;
import org.eclipse.elk.alg.layered.graph.Layer;
import org.eclipse.elk.alg.layered.graph.LGraph;
import org.eclipse.elk.alg.layered.graph.LNode;
import org.eclipse.elk.alg.layered.options.InternalProperties;
import org.eclipse.elk.alg.layered.p3order.counting.IInitializable;

/** Differential cases supplement the upstream models with near-equal and repeated barycenters. */
public class SeededCases {
    public static void main(String[] args) throws Exception {
        for (int seed = 0; seed < 256; seed++) {
            run(seed);
        }
        ForsterBridge.close();
        if (ForsterBridge.calls != 1024 || ForsterBridge.moved == 0 || ForsterBridge.reused != 768) {
            throw new AssertionError("Incomplete seeded resolver execution");
        }
        System.out.printf("%d seeded calls matched Java, including %d reordered layers and %d repeat calls on a live Dart resolver%n",
                ForsterBridge.calls, ForsterBridge.moved, ForsterBridge.reused);
    }

    private static void run(int seed) {
        Random random = new Random(seed);
        LGraph graph = new LGraph();
        Layer layer = new Layer(graph);
        graph.getLayers().add(layer);
        layer.id = 0;
        graph.setProperty(InternalProperties.IN_LAYER_SUCCESSOR_CONSTRAINTS_BETWEEN_NON_DUMMIES, seed % 2 == 0);
        List<LNode> nodes = new ArrayList<>();
        int count = 4 + random.nextInt(45);
        for (int i = 0; i < count; i++) {
            LNode node = new LNode(graph);
            node.setLayer(layer);
            node.id = i;
            nodes.add(node);
            if (seed % 3 == 0) {
                LNode unit = nodes.get(i - i % 3);
                node.setProperty(InternalProperties.IN_LAYER_LAYOUT_UNIT, unit);
                if (node != unit) node.setType(LNode.NodeType.NORTH_SOUTH_PORT);
            }
        }
        // The numeric node order is a valid solution to the initial constraints.
        for (int i = 0; i < count; i++) {
            List<LNode> successors = new ArrayList<>();
            for (int j = i + 1; j < count; j++) {
                if (random.nextInt(8) == 0) successors.add(nodes.get(j));
            }
            nodes.get(i).setProperty(InternalProperties.IN_LAYER_SUCCESSOR_CONSTRAINTS, successors);
        }
        Collections.shuffle(nodes, random);
        LNode[][] initial = {nodes.toArray(new LNode[0])};
        ForsterConstraintResolver resolver = new ForsterConstraintResolver(initial);
        IInitializable.init(List.of(resolver), initial);
        var states = resolver.getBarycenterStates()[0];
        for (int sweep = 0; sweep < 4; sweep++) {
            for (LNode node : nodes) {
                var state = states[node.id];
                int bin = random.nextInt(9) - 4;
                state.barycenter = switch (sweep) {
                    case 0 -> (double) bin;
                    case 1 -> bin + random.nextDouble() * 1e-10;
                    case 2 -> 0.0;
                    default -> random.nextDouble() * 25;
                };
                state.degree = random.nextInt(9);
                state.summedWeight = state.degree * state.barycenter;
            }
            Collections.shuffle(nodes, random);
            nodes.sort(Comparator.comparing(n -> states[n.id].barycenter));
            resolver.processConstraints(nodes);
        }
    }
}
