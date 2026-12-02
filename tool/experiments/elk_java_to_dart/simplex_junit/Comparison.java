package org.eclipse.elk.alg.common.networksimplex;

import java.io.*;
import java.util.*;

/** Cross-check all node layers before exposing native results to JUnit. */
public final class Comparison {
    private final List<NNode> nodes;
    private final String input;
    static int runs;

    public Comparison(NGraph graph) {
        nodes = new ArrayList<>(graph.nodes);
        Map<NNode, Integer> ids = new IdentityHashMap<>();
        for (int i = 0; i < nodes.size(); i++) ids.put(nodes.get(i), i);
        // Inserting an edge appends to both endpoint lists. Recover an insertion
        // order consistent with BOTH lists, including edges reversed by the test.
        Map<NEdge, List<NEdge>> following = new LinkedHashMap<>();
        Map<NEdge, Integer> preceding = new IdentityHashMap<>();
        for (NNode node : nodes) {
            for (NEdge e : node.getOutgoingEdges()) {
                following.put(e, new ArrayList<>());
                preceding.put(e, 0);
            }
        }
        for (NNode node : nodes) {
            for (List<NEdge> edges : List.of(node.getIncomingEdges(), node.getOutgoingEdges())) {
                for (int i = 1; i < edges.size(); i++) {
                    NEdge next = edges.get(i);
                    following.get(edges.get(i - 1)).add(next);
                    preceding.merge(next, 1, Integer::sum);
                }
            }
        }
        ArrayDeque<NEdge> ready = new ArrayDeque<>();
        for (NEdge edge : following.keySet()) if (preceding.get(edge) == 0) ready.add(edge);
        StringBuilder text = new StringBuilder().append(nodes.size()).append('\n');
        int sent = 0;
        while (!ready.isEmpty()) {
            NEdge e = ready.remove();
            text.append(ids.get(e.source)).append(' ').append(ids.get(e.target)).append(' ')
                .append(e.delta).append(' ').append(e.weight).append('\n');
            sent++;
            for (NEdge next : following.get(e)) {
                if (preceding.merge(next, -1, Integer::sum) == 0) ready.add(next);
            }
        }
        if (sent != following.size()) throw new IllegalStateException("Conflicting edge orders");
        input = text.toString();
    }

    public void verify() {
        try {
            Process worker = new ProcessBuilder(System.getProperty("elk.dart.exe"))
                    .redirectError(ProcessBuilder.Redirect.INHERIT).start();
            try (Writer out = worker.outputWriter()) { out.write(input); }
            String[] layers = new String(worker.getInputStream().readAllBytes(),
                    java.nio.charset.StandardCharsets.UTF_8).trim().split(" ");
            if (worker.waitFor() != 0 || layers.length != nodes.size())
                throw new AssertionError("Incomplete native node layers");
            for (int i = 0; i < layers.length; i++) {
                NNode node = nodes.get(i);
                int layer = Integer.parseInt(layers[i]);
                if (layer != node.layer) throw new AssertionError(
                        "Graph " + runs + " node " + i + ": Java=" + node.layer + " Dart=" + layer);
                node.layer = layer;
            }
            runs++;
            System.out.printf("Native graph %d matched %d Java node layers%n", runs, nodes.size());
        } catch (IOException | InterruptedException e) {
            throw new IllegalStateException(e);
        }
    }
}
