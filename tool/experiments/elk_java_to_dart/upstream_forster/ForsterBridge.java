package org.eclipse.elk.alg.layered.p3order;

import java.io.*;
import java.util.*;
import org.eclipse.elk.alg.layered.graph.LNode;
import org.eclipse.elk.alg.layered.graph.LNode.NodeType;
import org.eclipse.elk.alg.layered.options.InternalProperties;
import org.eclipse.elk.alg.layered.p3order.BarycenterHeuristic.BarycenterState;

/** Compare each native call to the original Java method, then continue layout with the native result. */
public class ForsterBridge {
    public static long calls, constrained, moved, reused;
    private static Map<LNode, Integer> lastResolver;
    private static List<LNode> lastLayer;
    private static Process worker;
    private static PrintWriter input;
    private static BufferedReader output;

    private static void start() throws IOException {
        worker = new ProcessBuilder(System.getProperty("forster.worker")).redirectError(ProcessBuilder.Redirect.INHERIT).start();
        input = new PrintWriter(worker.getOutputStream(), true);
        output = worker.inputReader();
    }

    public static void close() throws Exception {
        if (worker != null) {
            input.close();
            if (worker.waitFor() != 0) throw new AssertionError("Native resolver exited with " + worker.exitValue());
        }
    }

    static void resolve(List<LNode> nodes, BarycenterState[][] states, boolean twoPass,
                        Map<LNode, Integer> initialPositions, Runnable stock) {
        if (System.getProperty("forster.worker") == null) {
            stock.run();
            return;
        }
        try {
            if (worker == null) start();
            var initial = new ArrayList<>(nodes);
            initial.sort(Comparator.comparing(initialPositions::get));
            // Use this call's initial node order as its wire IDs. Original IDs may be sparse.
            var index = new IdentityHashMap<LNode, Integer>();
            for (int i = 0; i < initial.size(); i++) index.put(initial.get(i), i);
            var positions = nodes.stream().map(index::get).toList();
            var rows = new StringJoiner(",", "[", "]");
            boolean hasConstraint = false;
            for (LNode node : initial) {
                LNode unit = node.getProperty(InternalProperties.IN_LAYER_LAYOUT_UNIT);
                var successors = node.getProperty(InternalProperties.IN_LAYER_SUCCESSOR_CONSTRAINTS);
                if (successors.stream().anyMatch(n -> !index.containsKey(n))
                        || unit != null && !index.containsKey(unit))
                    throw new AssertionError("Constraint refers outside this free layer");
                var state = states[node.getLayer().id][node.id];
                rows.add("[" + (node.getType() == NodeType.NORMAL) + "," + index.getOrDefault(unit, -1) + ","
                    + successors.stream().map(index::get).toList() + "," + state.barycenter + ","
                    + state.summedWeight + "," + state.degree + "]");
                hasConstraint |= !successors.isEmpty() || unit != null && unit != node;
            }
            boolean reuse = initialPositions == lastResolver && initial.equals(lastLayer);
            lastResolver = initialPositions;
            lastLayer = initial;
            if (reuse) reused++;
            input.println("{\"nodes\":" + rows + ",\"initial\":" + initial.stream().map(index::get).toList()
                    + ",\"reuse\":" + reuse + ",\"order\":" + positions + ",\"twoPass\":" + twoPass + "}");
            stock.run();
            String reply = output.readLine();
            if (reply == null) throw new EOFException("Native resolver returned no result");
            String[] fields = reply.substring(2, reply.length() - 2).split("\\],\\[", -1);
            if (fields.length != 2) throw new AssertionError("Unexpected native reply: " + reply);
            String[] order = fields[0].isEmpty() ? new String[0] : fields[0].split(",");
            String[] values = fields[1].isEmpty() ? new String[0] : fields[1].split(",");
            if (order.length != nodes.size() || values.length != initial.size())
                throw new AssertionError("Incomplete native output: " + reply);
            var nativeOrder = new ArrayList<LNode>();
            for (int i = 0; i < order.length; i++) {
                LNode node = initial.get(Integer.parseInt(order[i]));
                if (nodes.get(i) != node) throw new AssertionError("Native order differs from Java at " + i);
                nativeOrder.add(node);
                var original = initial.get(i);
                var state = states[original.getLayer().id][original.id];
                Double nativeValue = values[i].equals("null") ? null : Double.valueOf(values[i]);
                if (!Objects.equals(nativeValue, state.barycenter))
                    throw new AssertionError("Native barycenter " + nativeValue + " differs from Java " + state.barycenter);
                state.barycenter = nativeValue;
            }
            if (!positions.equals(nativeOrder.stream().map(index::get).toList())) moved++;
            nodes.clear();
            nodes.addAll(nativeOrder);
            calls++;
            if (hasConstraint) constrained++;
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        }
    }
}
