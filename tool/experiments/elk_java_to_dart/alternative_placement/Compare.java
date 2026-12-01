package org.eclipse.elk.alg.layered.p4nodes;

import java.io.*;
import java.util.*;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.options.*;
import org.eclipse.elk.core.math.ElkMargin;
import org.eclipse.elk.core.options.NodeLabelPlacement;
import org.eclipse.elk.graph.properties.IProperty;

final class Compare {
    private static final List<IProperty<Double>> spacing = List.of(LayeredOptions.SPACING_NODE_NODE,
        LayeredOptions.SPACING_EDGE_NODE,LayeredOptions.SPACING_EDGE_EDGE,LayeredOptions.SPACING_PORT_PORT,
        LayeredOptions.SPACING_LABEL_NODE,LayeredOptions.SPACING_LABEL_PORT_VERTICAL);
    static boolean dropPlacement;
    static String model;
    static int models;
    static long calls, nodes, nativeAssertions;
    private static Process worker;
    private static PrintWriter to;
    private static BufferedReader from;

    static String wire(double v) { return Double.isFinite(v) ? Double.toString(v) : "\"" + v + "\""; }
    static List<Double> margins(ElkMargin m) { return m==null ? List.of() : List.of(m.top,m.bottom); }
    private static String request(LGraph g) {
        List<LNode> ns = new ArrayList<>();
        List<LEdge> es = new ArrayList<>();
        List<LPort> ps = new ArrayList<>();
        for(Layer l:g) for(LNode n:l) {
            ns.add(n); ps.addAll(n.getPorts());
            for(LEdge e:n.getOutgoingEdges()) es.add(e);
        }
        List<Object> layers=new ArrayList<>();
        for(Layer l:g) {
            List<Object> rows=new ArrayList<>();
            for(LNode n:l) {
                List<Object> ports=new ArrayList<>();
                for(LPort p:n.getPorts()) {
                    ports.add(List.of(p.getSide().ordinal(),wire(p.getSize().y),wire(p.getAnchor().y),wire(p.getPosition().y),
                        p.getIncomingEdges().stream().map(es::indexOf).toList(),p.getOutgoingEdges().stream().map(es::indexOf).toList(),
                        ns.indexOf(p.getProperty(InternalProperties.PORT_DUMMY))));
                }
                var labelPlace=n.getProperty(LayeredOptions.NODE_LABELS_PLACEMENT);
                rows.add(List.of(n.id,n.getType().ordinal(),wire(n.getSize().y),wire(n.getPosition().y),
                    wire(n.getMargin().top),wire(n.getMargin().bottom),ports,
                    spacing.stream().map(s->wire(Spacings.getIndividualOrDefault(n,s))).toList(),
                    n.getProperty(LayeredOptions.PORT_CONSTRAINTS).ordinal(),NodeFlexibility.getNodeFlexibility(n).ordinal(),
                    n.getLabels().stream().map(label->wire(label.getPosition().y)).toList(),
                    labelPlace.contains(NodeLabelPlacement.V_BOTTOM)?2:labelPlace.contains(NodeLabelPlacement.V_CENTER)?1:0,
                    margins(n.getProperty(LayeredOptions.SPACING_PORTS_SURROUNDING)),
                    margins(Spacings.getIndividualOrDefault(n,LayeredOptions.SPACING_PORTS_SURROUNDING))));
            }
            layers.add(List.of(wire(l.getSize().y),rows));
        }
        var edges=es.stream().map(e->List.of(ps.indexOf(e.getSource()),ps.indexOf(e.getTarget()),
            e.id,e.getProperty(LayeredOptions.PRIORITY_STRAIGHTNESS))).toList();
        return List.of("\""+g.getProperty(LayeredOptions.NODE_PLACEMENT_STRATEGY)+"\"",layers,edges,
            spacing.stream().map(s->wire(g.getProperty(s))).toList(),g.getProperty(LayeredOptions.THOROUGHNESS),
            g.getProperty(LayeredOptions.NODE_PLACEMENT_FAVOR_STRAIGHT_EDGES),
            g.getProperty(LayeredOptions.NODE_PLACEMENT_LINEAR_SEGMENTS_DEFLECTION_DAMPENING),
            margins(g.getProperty(LayeredOptions.SPACING_PORTS_SURROUNDING))).toString();
    }
    private static double read(Iterator<String> it,double expected,String field) {
        double value=Double.parseDouble(it.next());
        if (Double.compare(expected,value)!=0 && value!=expected)
            throw new AssertionError(model+" "+field+": Java "+expected+", native "+value);
        return value;
    }
    static void run(LGraph graph,Runnable original) {
        try {
            if(worker==null) {
                worker=new ProcessBuilder(System.getProperty("placement.worker")).redirectError(ProcessBuilder.Redirect.INHERIT).start();
                from=worker.inputReader(); to=new PrintWriter(worker.getOutputStream(),true);
            }
            to.println(request(graph));
            original.run();
            String reply=from.readLine();
            if(reply==null)throw new EOFException(model);
            var it=Arrays.asList(reply.split(" ")).iterator();
            for(Layer l:graph) {
                read(it,l.getSize().y,"layer height");
                for(LNode n:l) {
                    read(it,n.id,"node id");
                    double y=read(it,n.getPosition().y,"node y");
                    n.getPosition().y=dropPlacement?0:y;
                    read(it,n.getSize().y,"node height");
                    for(LPort p:n.getPorts()) {
                        read(it,p.getPosition().y,"port y"); read(it,p.getAnchor().y,"anchor y");
                    }
                    for(LLabel label:n.getLabels())read(it,label.getPosition().y,"label y");
                    for(LEdge e:n.getOutgoingEdges())read(it,e.id,"edge id");
                    nodes++;
                }
            }
            if(it.hasNext())throw new AssertionError("Extra result");
            PlacementCases.testProperCoordinates(graph);
            calls++;
        } catch(IOException e) { throw new UncheckedIOException(e); }
    }
    static void close() throws Exception { if(worker!=null) {to.close(); if(worker.waitFor()!=0) throw new AssertionError("Worker failed");} }
}
