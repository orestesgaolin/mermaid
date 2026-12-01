package org.eclipse.elk.alg.layered.p3order;

import java.io.*;
import java.util.*;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.options.InternalProperties;

/** RPC adapter used only by the upstream JUnit integration test. */
public final class DartBarycenter {
    private static String request(List<LNode> free, float[] ranks, boolean preOrdered, boolean forward, boolean randomize) {
        List<LNode> nodes = new ArrayList<>();
        for (Layer layer : free.get(0).getGraph().getLayers()) nodes.addAll(layer.getNodes());
        List<Object> topology = new ArrayList<>();
        for (LNode node : nodes) {
            List<LNode> associates = node.getProperty(InternalProperties.BARYCENTER_ASSOCIATES);
            topology.add(List.of(node.getLayer().id, node.id,
                    node.getPorts().stream().map(p -> p.id).toList(),
                    associates == null ? List.of() : associates.stream().map(nodes::indexOf).toList()));
        }
        // Iterate in the order used by the Java heuristic. Preserve parallel edges
        // and each free port's actual incoming (forward) or outgoing (backward) order.
        List<Object> edges = new ArrayList<>();
        for (LNode node : free) {
            for (LPort port : node.getPorts()) {
                Iterable<LPort> neighbors = forward ? port.getPredecessorPorts() : port.getSuccessorPorts();
                for (LPort neighbor : neighbors) {
                    edges.add(forward ? List.of(neighbor.id, port.id) : List.of(port.id, neighbor.id));
                }
            }
        }
        List<Double> rankValues = new ArrayList<>();
        for (float rank : ranks) rankValues.add((double) rank);
        return List.of(topology, edges, free.stream().map(nodes::indexOf).toList(),
                rankValues, preOrdered, forward, randomize).toString();
    }

    static void run(BarycenterHeuristic heuristic, List<LNode> free, boolean preOrdered, boolean forward, boolean randomize) {
        try {
            Process child = new ProcessBuilder(System.getProperty("elk.dart.exe"))
                    .redirectError(ProcessBuilder.Redirect.INHERIT).start();
            try (var from = child.inputReader(); var to = child.outputWriter()) {
                to.write(request(free, heuristic.portRanks, preOrdered, forward, randomize));
                to.newLine();
                to.flush();
                int states = 0;
                for (String line; (line = from.readLine()) != null;) {
                    if (line.equals("nextFloat") || line.equals("nextDouble")) {
                        // The original test controls this mock across successive layout operations.
                        double draw = line.equals("nextDouble") ? heuristic.random.nextDouble() : heuristic.random.nextFloat();
                        to.write(Double.toString(draw));
                        to.newLine();
                        to.flush();
                    } else {
                        String[] row = line.split(" ");
                        var state = heuristic.stateOf(free.get(states++));
                        state.barycenter = Double.valueOf(row[0]);
                        state.summedWeight = Double.parseDouble(row[1]);
                        state.degree = Integer.parseInt(row[2]);
                        if (!randomize) state.visited = Boolean.parseBoolean(row[3]);
                    }
                }
                if (child.waitFor() != 0 || states != free.size()) {
                    throw new AssertionError("Incomplete native Dart response");
                }
            } finally {
                child.destroyForcibly();
            }
            String test = Arrays.stream(Thread.currentThread().getStackTrace())
                    .filter(f -> f.getClassName().endsWith(".BarycenterHeuristicTest"))
                    .map(StackTraceElement::getMethodName)
                    .filter(n -> !n.equals("minimizeCrossings")).findFirst().orElseThrow();
            System.out.println("Native barycenter " + (randomize ? "randomize " : "calculate ") + test);
        } catch (IOException | InterruptedException error) {
            throw new AssertionError(error);
        }
    }
}
