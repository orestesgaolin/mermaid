package org.eclipse.elk.alg.layered.p3order;

import java.io.*;
import java.util.*;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.options.*;

public final class OfficialSortBridge {
    private static Process worker;
    private static BufferedWriter requests;
    private static BufferedReader replies;
    static long calls, moved;

    public static void sort(List<LNode> nodes, ModelOrderBarycenterHeuristic heuristic) {
        try {
            if (worker == null) {
                worker = new ProcessBuilder(System.getProperty("dart.sort")).redirectError(ProcessBuilder.Redirect.INHERIT).start();
                requests = worker.outputWriter();
                replies = worker.inputReader();
            }
            List<LNode> input = new ArrayList<>(nodes);
            List<String> encoded = new ArrayList<>();
            for (LNode node : input) {
                String index = node.hasProperty(InternalProperties.MODEL_ORDER)
                        ? node.getProperty(InternalProperties.MODEL_ORDER).toString() : "x";
                String constraint = node.hasProperty(LayeredOptions.LAYERING_LAYER_CONSTRAINT)
                        ? node.getProperty(LayeredOptions.LAYERING_LAYER_CONSTRAINT).toString() : "x";
                int group = node.getProperty(LayeredOptions.CONSIDER_MODEL_ORDER_GROUP_MODEL_ORDER_CROSSING_MINIMIZATION_ID);
                if (group != 0) throw new IllegalStateException("Unsupported model-order group: " + group);
                encoded.add(index + "," + Objects.toString(heuristic.stateOf(node).barycenter, "x") + "," + group + "," + constraint);
            }
            if (!nodes.isEmpty()) {
                var strategy = input.get(0).getGraph().getProperty(
                        LayeredOptions.CONSIDER_MODEL_ORDER_GROUP_MODEL_ORDER_CM_GROUP_ORDER_STRATEGY);
                requests.write("official|" + strategy + "|" + String.join(";", encoded));
                requests.newLine();
                requests.flush();
                String response = replies.readLine();
                if (response == null) throw new IOException("Dart sort process exited before responding");
                String[] ids = response.substring(1, response.length() - 1).split(",");
                if (ids.length != nodes.size()) throw new IOException("Invalid permutation: " + response);
                BitSet seen = new BitSet();
                boolean reordered = false;
                for (int i = 0; i < ids.length; i++) {
                    int id = Integer.parseInt(ids[i]);
                    if (id < 0 || id >= ids.length || seen.get(id)) throw new IOException("Invalid index in " + response);
                    seen.set(id);
                    int target = Boolean.getBoolean("reverse.sort.result") ? ids.length - i - 1 : i;
                    nodes.set(target, input.get(id));
                    reordered |= i != id;
                }
                calls++;
                if (reordered) moved++;
            }
            heuristic.clearTransitiveOrdering();
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        }
    }

    static void close() throws Exception {
        if (worker != null) {
            requests.close();
            if (worker.waitFor() != 0) throw new IOException("Dart sort process failed");
        }
    }
}
