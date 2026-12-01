package org.eclipse.elk.alg.layered.p4nodes.bk;

import java.io.*;
import java.util.*;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.options.*;
import org.eclipse.elk.graph.properties.IProperty;

class Compare {
    private static final List<IProperty<Double>> SPACING = List.of(
            LayeredOptions.SPACING_NODE_NODE, LayeredOptions.SPACING_EDGE_NODE, LayeredOptions.SPACING_EDGE_EDGE,
            LayeredOptions.SPACING_PORT_PORT, LayeredOptions.SPACING_LABEL_NODE, LayeredOptions.SPACING_LABEL_PORT_VERTICAL);
    private static Process worker;
    private static PrintWriter to;
    private static BufferedReader from;
    static String model;
    static long calls, nodes, nativeAssertions;
    static int models;
    static boolean dropPlacement;

    private static String wire(double d) {
        return Double.isFinite(d) ? Double.toString(d) : "\"" + d + "\"";
    }
    private static String request(LGraph graph) {
        var ports = new IdentityHashMap<LPort,Integer>();
        var edges = new IdentityHashMap<LEdge,Integer>();
        var edgeOrder = new ArrayList<LEdge>();
        for (Layer l : graph) for (LNode n : l) for (LPort p : n.getPorts()) {
            ports.put(p, ports.size());
            for (LEdge e : p.getOutgoingEdges()) {
                edges.put(e, edges.size());
                edgeOrder.add(e);
            }
        }
        var layers = new ArrayList<>();
        for (Layer l : graph) {
            var ns = new ArrayList<>();
            for (LNode n : l) {
                var ps = new ArrayList<>();
                for (LPort p : n.getPorts()) {
                    ps.add(List.of(wire(p.getPosition().y), wire(p.getAnchor().y),
                        p.getIncomingEdges().stream().map(edges::get).toList(),
                        p.getOutgoingEdges().stream().map(edges::get).toList()));
                }
                ns.add(List.of("\""+n.getType().name()+"\"", wire(n.getSize().y),
                    wire(n.getMargin().top), wire(n.getMargin().bottom), ps,
                    SPACING.stream().map(s -> wire(Spacings.getIndividualOrDefault(n, s))).toList()));
            }
            layers.add(ns);
        }
        var es = edgeOrder.stream().map(e -> List.of(ports.get(e.getSource()), ports.get(e.getTarget()),
                e.getProperty(LayeredOptions.PRIORITY_STRAIGHTNESS))).toList();
        return List.of(layers, es, SPACING.stream().map(s -> wire(graph.getProperty(s))).toList(),
                graph.getProperty(LayeredOptions.NODE_PLACEMENT_FAVOR_STRAIGHT_EDGES)).toString();
    }

    static void run(LGraph graph, Runnable original) {
        try {
            if (worker == null) {
                worker = new ProcessBuilder(System.getProperty("placement.worker"))
                        .redirectError(ProcessBuilder.Redirect.INHERIT).start();
                from = worker.inputReader();
                to = new PrintWriter(worker.getOutputStream(), true);
            }
            var savedAlign = graph.getProperty(LayeredOptions.NODE_PLACEMENT_BK_FIXED_ALIGNMENT);
            var savedStrategy = graph.getProperty(LayeredOptions.NODE_PLACEMENT_BK_EDGE_STRAIGHTENING);
            to.println(request(graph));
            for (var align : FixedAlignment.values()) for (var strategy : EdgeStraighteningStrategy.values()) {
                graph.setProperty(LayeredOptions.NODE_PLACEMENT_BK_FIXED_ALIGNMENT, align);
                graph.setProperty(LayeredOptions.NODE_PLACEMENT_BK_EDGE_STRAIGHTENING, strategy);
                original.run();
                to.println(align.name() + " " + strategy.name());
                String reply = from.readLine();
                if (reply == null) throw new EOFException("Incomplete native response");
                var values = reply.split(" ");
                int index = 0;
                for (Layer l : graph) for (LNode n : l) {
                    double y = Double.parseDouble(values[index++]);
                    if (y != n.getPosition().y) throw new AssertionError(model + " / " + align + " / " + strategy
                            + " layer " + l.id + " node " + n.id + ": Java " + n.getPosition().y + ", Dart " + y);
                    n.getPosition().y = dropPlacement ? 0 : y;
                }
                if (index != values.length) throw new AssertionError("Wrong number of coordinates");
                nodes += index;
                calls++;
                PlacementCases.testProperCoordinates(graph);
            }
            to.println("done");
            graph.setProperty(LayeredOptions.NODE_PLACEMENT_BK_FIXED_ALIGNMENT, savedAlign);
            graph.setProperty(LayeredOptions.NODE_PLACEMENT_BK_EDGE_STRAIGHTENING, savedStrategy);
            original.run();
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        }
    }

    static void close() throws Exception {
        if (worker != null) {
            to.close();
            if (worker.waitFor()!=0) throw new AssertionError("Native worker failed");
        }
    }
}
