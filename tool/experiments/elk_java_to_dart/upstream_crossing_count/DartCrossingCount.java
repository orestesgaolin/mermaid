package org.eclipse.elk.alg.layered.p3order.counting;

import java.io.*;
import java.util.*;

import org.eclipse.elk.alg.layered.graph.*;

// Java owns port ordering and position initialization. Send the actual inputs to
// the two counting kernels, preserving identity, parallel edges and self loops.
public final class DartCrossingCount {
    private static <T> int id(Map<T, Integer> ids, T value) {
        return ids.computeIfAbsent(value, key -> ids.size());
    }

    static int count(Iterable<LPort> ports, int[] positions, BinaryIndexedTree tree, boolean inLayer) {
        try {
            var capacity = BinaryIndexedTree.class.getDeclaredField("maxNum");
            capacity.setAccessible(true);

            Map<LPort, Integer> portIds = new IdentityHashMap<>();
            Map<LNode, Integer> nodes = new IdentityHashMap<>();
            Map<Layer, Integer> layers = new IdentityHashMap<>();
            List<Integer> selected = new ArrayList<>();
            Set<LEdge> edges = new LinkedHashSet<>();
            for (LPort port : ports) {
                selected.add(id(portIds, port));
                for (LEdge edge : port.getConnectedEdges()) edges.add(edge);
            }
            List<List<Integer>> edgeSpecs = new ArrayList<>();
            for (LEdge edge : edges) {
                edgeSpecs.add(List.of(id(portIds, edge.getSource()), id(portIds, edge.getTarget())));
            }
            List<List<Integer>> portSpecs = new ArrayList<>(Collections.nCopies(portIds.size(), null));
            for (var entry : portIds.entrySet()) {
                LPort port = entry.getKey();
                LNode node = port.getNode();
                portSpecs.set(entry.getValue(), List.of(positions[port.id], id(nodes, node), id(layers, node.getLayer())));
            }
            List<Integer> treeEntries = new ArrayList<>();
            for (int i = 0; i < capacity.getInt(tree); i++) {
                for (int n = tree.rank(i + 1) - tree.rank(i); n > 0; n--) treeEntries.add(i);
            }
            var input = List.of(inLayer, capacity.getInt(tree), selected, portSpecs, edgeSpecs, treeEntries);
            Process worker = new ProcessBuilder(System.getProperty("elk.dart.exe")).redirectError(ProcessBuilder.Redirect.INHERIT).start();
            try (var writer = worker.outputWriter(java.nio.charset.StandardCharsets.UTF_8)) {
                writer.write(input.toString());
                writer.newLine();
            }
            String output = new String(worker.getInputStream().readAllBytes(), java.nio.charset.StandardCharsets.UTF_8).trim();
            if (worker.waitFor() != 0) throw new IllegalStateException("Dart process failed");
            String test = StackWalker.getInstance(StackWalker.Option.RETAIN_CLASS_REFERENCE).walk(frames -> frames
                    .filter(frame -> frame.getClassName().endsWith("Test"))
                    .filter(frame -> Arrays.stream(frame.getDeclaringClass().getMethods()).anyMatch(method ->
                            method.getName().equals(frame.getMethodName()) && method.isAnnotationPresent(org.junit.Test.class)))
                    .findFirst().orElseThrow().getMethodName());
            System.out.printf("Dart count %s %s%n", test, inLayer ? "inLayer" : "between");
            String[] fields = output.split(";", -1);
            if (fields.length != 2) throw new IllegalStateException("Invalid Dart response: " + output);
            tree.clear();
            if (!fields[1].isEmpty()) {
                for (String index : fields[1].split(",")) tree.add(Integer.parseInt(index));
            }
            return Integer.parseInt(fields[0]);
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }
}
