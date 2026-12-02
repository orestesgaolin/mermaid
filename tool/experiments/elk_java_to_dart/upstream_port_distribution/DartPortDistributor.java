package org.eclipse.elk.alg.layered.p3order;

import java.io.*;
import java.util.*;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.options.InternalProperties;
import org.eclipse.elk.alg.layered.options.LayeredOptions;

/** Keeps the native port distributor alive across a fixture's forward and backward sweeps. */
public final class DartPortDistributor {
    private static final Map<AbstractBarycenterPortDistributor, DartPortDistributor> sessions =
            new IdentityHashMap<>();
    private final Map<Integer, LPort> ports = new HashMap<>();
    private final Process child;
    private final BufferedWriter toDart;
    private final BufferedReader fromDart;

    private DartPortDistributor(AbstractBarycenterPortDistributor original, LNode[][] order) throws IOException {
        child = new ProcessBuilder(System.getProperty("elk.dart.exe"))
                .redirectError(ProcessBuilder.Redirect.INHERIT).start();
        Runtime.getRuntime().addShutdownHook(new Thread(child::destroy));
        toDart = child.outputWriter();
        fromDart = child.inputReader();
        var nodes = Arrays.stream(order).flatMap(Arrays::stream).toList();
        var topology = new ArrayList<>();
        var edges = new ArrayList<>();
        for (LNode[] layer : order) {
            var layerSpec = new ArrayList<>();
            for (LNode node : layer) {
                var portSpecs = new ArrayList<>();
                for (LPort port : node.getPorts()) {
                    if (ports.put(port.id, port) != null) {
                        throw new AssertionError("Duplicate upstream port ID: " + port.id);
                    }
                    var origin = port.getProperty(InternalProperties.ORIGIN);
                    var dummy = port.getProperty(InternalProperties.PORT_DUMMY);
                    portSpecs.add(List.of(port.id, port.getSide().ordinal(),
                            dummy == null ? -1 : nodes.indexOf(dummy),
                            origin instanceof LPort originPort ? originPort.id : -1));
                    for (LEdge edge : port.getOutgoingEdges()) {
                        edges.add(List.of(port.id, edge.getTarget().id));
                    }
                }
                layerSpec.add(List.of(node.id, node.getProperty(LayeredOptions.PORT_CONSTRAINTS).isOrderFixed(),
                        node.getNestedGraph() != null, node.getType() == LNode.NodeType.NORTH_SOUTH_PORT, portSpecs));
            }
            topology.add(layerSpec);
        }
        // Only numbers, booleans and lists occur, so List.toString emits valid JSON.
        send(List.of(original instanceof NodeRelativePortDistributor, topology, edges));
    }

    private void send(Object request) throws IOException {
        toDart.write(request.toString());
        toDart.newLine();
        toDart.flush();
    }

    public static boolean distribute(AbstractBarycenterPortDistributor original, LNode[][] order,
            int index, boolean forward) {
        try {
            var session = sessions.get(original);
            if (session == null) {
                session = new DartPortDistributor(original, order);
                sessions.put(original, session);
            }
            session.sweep(order, index, forward);
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        }
        String method = StackWalker.getInstance().walk(frames -> frames
                .filter(f -> f.getClassName().endsWith(".AbstractBarycenterPortDistributorTest"))
                .map(StackWalker.StackFrame::getMethodName)
                .filter(s -> !s.equals("distributePortsInCompleteGraph")).findFirst().orElseThrow());
        System.out.println("Dart port sweep: " + method);
        return false;
    }

    private void sweep(LNode[][] order, int index, boolean forward) throws IOException {
        send(List.of(index, forward));
        String response = fromDart.readLine();
        if (response == null) throw new EOFException("Native Dart distributor exited during a sweep");
        String[] result = response.split(",");
        if (result.length != ports.size()) throw new AssertionError("Wrong number of returned ports");
        int next = 0;
        var seen = new HashSet<LPort>();
        for (LNode[] layer : order) {
            for (LNode node : layer) {
                for (int p = 0; p < node.getPorts().size(); p++) {
                    var port = ports.get(Integer.parseInt(result[next++]));
                    if (port == null || port.getNode() != node || !seen.add(port)) {
                        throw new AssertionError("Invalid native port permutation");
                    }
                    node.getPorts().set(p, port);
                }
            }
        }
    }
}
