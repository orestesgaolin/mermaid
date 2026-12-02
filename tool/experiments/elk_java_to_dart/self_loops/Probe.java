package comparison;

import java.io.*;
import java.util.*;
import java.util.concurrent.atomic.AtomicLong;
import com.google.gson.*;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.intermediate.loops.*;
import org.eclipse.elk.alg.layered.options.*;
import org.eclipse.elk.core.math.*;
import org.eclipse.elk.core.options.*;
import static org.eclipse.elk.alg.layered.options.LayeredOptions.*;
import static org.eclipse.elk.alg.layered.options.InternalProperties.*;

public final class Probe {
    private static final Gson JSON = new GsonBuilder().registerTypeAdapter(Double.class, (JsonSerializer<Double>)(value,type,c)->Double.isFinite(value)?new JsonPrimitive(value):new JsonPrimitive(value.toString())).create();
    private static final Map<LNode,Probe> live = new IdentityHashMap<>();
    private static int nextId;
    public static final int[] counts = new int[8];
    public static String fixture = "official-test";
    static Process worker;
    static PrintWriter sender;
    static BufferedReader receiver;
    private final LNode n;
    private final int key = nextId++;
    private final List<LPort> ports = new ArrayList<>();
    private final List<LEdge> edges = new ArrayList<>();
    private JsonElement input;
    private int phase;

    private Probe(LNode n) {
        this.n=n;
        ports.addAll(n.getPorts());
        for (LEdge e:n.getOutgoingEdges()) if (e.isSelfLoop()) edges.add(e);
    }
    private static List<Double> point(KVector p){return List.of(p.x,p.y);}
    private static long seed(Random r) throws Exception {
        if (r==null) return 1;
        var field=Random.class.getDeclaredField("seed");field.setAccessible(true);
        return ((AtomicLong)field.get(r)).get() ^ 0x5deece66dL;
    }
    private static List<Object> labels(LEdge e) {
        List<Object> rows=new ArrayList<>();
        for(LLabel l:e.getLabels())rows.add(List.of(point(l.getSize()),point(l.getPosition()),l.getProperty(EDGE_LABELS_INLINE)));
        return rows;
    }
    private List<Object> state() {
        for(LPort p:n.getPorts())if(!ports.contains(p))ports.add(p);
        var order=n.getPorts().stream().map(ports::indexOf).toList();
        var margin=n.getMargin();
        List<Object> pRows=new ArrayList<>(),eRows=new ArrayList<>(),loops=new ArrayList<>();
        for(LPort p:ports){
            List<Integer> dummySides=new ArrayList<>();
            LNode dummy=p.getProperty(PORT_DUMMY);
            if(dummy!=null)for(var d:dummy.getPorts())if(d.getProperty(ORIGIN)==p && d.getConnectedEdges().iterator().hasNext())dummySides.add(d.getSide().ordinal());
            pRows.add(List.of(p.getSide().ordinal(),p.id,point(p.getPosition()),point(p.getAnchor()),p.getIncomingEdges().stream().filter(e->!edges.contains(e)).count(),p.getOutgoingEdges().stream().filter(e->!edges.contains(e)).count(),dummySides,point(p.getSize()),p.isExplicitlySuppliedPortAnchor()));
        }
        for(LEdge e:edges)eRows.add(List.of(ports.indexOf(e.getSource()),ports.indexOf(e.getTarget()),e.getBendPoints().stream().map(Probe::point).toList(),labels(e)));
        SelfLoopHolder h=n.getProperty(SELF_LOOP_HOLDER);
        if(h!=null)for(SelfHyperLoop loop:h.getSLHyperLoops()){
            var label=loop.getSLLabels();
            var left=loop.getLeftmostPort();var right=loop.getRightmostPort();
            loops.add(List.of(loop.getSLPorts().stream().map(p->ports.indexOf(p.getLPort())).toList(),loop.getSLEdges().stream().map(e->edges.indexOf(e.getLEdge())).sorted().toList(),loop.getSelfLoopType()==null?-1:loop.getSelfLoopType().ordinal(),left==null?-1:ports.indexOf(left.getLPort()),right==null?-1:ports.indexOf(right.getLPort()),loop.getOccupiedPortSides().stream().map(Enum::ordinal).sorted().toList(),Arrays.stream(PortSide.values()).map(loop::getRoutingSlot).toList(),label==null?List.of():List.of(point(label.getPosition()),point(label.getSize()),label.getSide()==null?-1:label.getSide().ordinal(),label.getAlignment()==null?-1:label.getAlignment().ordinal())));
        }
        return List.of(order,point(n.getPosition()),point(n.getSize()),List.of(margin.top,margin.right,margin.bottom,margin.left),pRows,eRows,loops);
    }
    public static void before(LNode n,int phase) {
        try {
            if(worker==null){
                worker=new ProcessBuilder(System.getProperty("selfloop.worker")).redirectError(ProcessBuilder.Redirect.INHERIT).start();
                sender=new PrintWriter(worker.getOutputStream(),true);
                receiver=new BufferedReader(new InputStreamReader(worker.getInputStream()));
            }
            if(phase==0 || phase==4)live.put(n,new Probe(n));
            Probe p=live.get(n); p.phase=phase;
            var nested=n.getNestedGraph();
            var original=n.getProperty(ORIGINAL_PORT_CONSTRAINTS);
            var settings=List.of((phase==0 || phase==4?n.getProperty(PORT_CONSTRAINTS):original==null?PortConstraints.UNDEFINED:original).ordinal(),
                n.getProperty(EDGE_ROUTING_SELF_LOOP_DISTRIBUTION).name(),n.getProperty(EDGE_ROUTING_SELF_LOOP_ORDERING).name(),
                LGraphUtil.getIndividualOrInherited(n,SPACING_NODE_SELF_LOOP),LGraphUtil.getIndividualOrInherited(n,SPACING_EDGE_EDGE),
                LGraphUtil.getIndividualOrInherited(n,SPACING_EDGE_LABEL),LGraphUtil.getIndividualOrInherited(n,SPACING_LABEL_LABEL),
                n.getGraph().getProperty(DIRECTION).isVertical(),nested!=null && nested.getProperty(GRAPH_PROPERTIES).contains(GraphProperties.EXTERNAL_PORTS),
                seed(n.getGraph().getProperty(RANDOM)));
            p.input=JSON.toJsonTree(List.of(p.key,phase,settings,p.state()));
            sender.println(p.input);
        }catch(Exception e){throw new RuntimeException(e);}
    }
    public static SelfLoopHolder holder(LNode n) {
        if(!SelfLoopHolder.needsSelfLoopProcessing(n))return SelfLoopHolder.install(n);
        before(n,4);var holder=SelfLoopHolder.install(n);after(n);return holder;
    }
    public static void restore(SelfLoopHolder h,org.eclipse.elk.core.util.IElkProgressMonitor m) {
        before(h.getLNode(),5);new org.eclipse.elk.alg.layered.intermediate.loops.ordering.PortRestorer().restorePorts(h,m);after(h.getLNode());
    }
    public static void direct(SelfLoopHolder h) {
        before(h.getLNode(),6);new org.eclipse.elk.alg.layered.intermediate.loops.routing.RoutingDirector().determineLoopRoutes(h);after(h.getLNode());
    }
    public static void place(SelfLoopHolder h,org.eclipse.elk.core.labels.ILabelManager lm,org.eclipse.elk.core.util.IElkProgressMonitor m) {
        before(h.getLNode(),7);new org.eclipse.elk.alg.layered.intermediate.loops.routing.LabelPlacer().placeLabels(h,lm,m);after(h.getLNode());
    }
    public static int matchedBoundsFailures;
    public static void checkBoundsFailure(LNode n) {
        try {
            var response=JsonParser.parseString(receiver.readLine());
            if(!response.isJsonObject() || !response.getAsJsonObject().has("rangeError"))
                throw new AssertionError("Java rejected "+fixture+", native returned "+response);
            matchedBoundsFailures++;
            live.remove(n);
        }catch(IOException e){throw new RuntimeException(e);}
    }
    public static void after(LNode n) {
        try {
            Probe p=live.get(n);
            var actual=JsonParser.parseString(receiver.readLine());
            var expected=JSON.toJsonTree(p.state());
            if(!actual.equals(expected)){
                var fail=new JsonObject();fail.add("input",p.input);fail.add("expected",expected);fail.add("actual",actual);
                java.nio.file.Files.writeString(java.nio.file.Path.of(System.getProperty("selfloop.mismatch")),new GsonBuilder().setPrettyPrinting().create().toJson(fail));
                throw new AssertionError((Models.currentCase==null?fixture:Models.currentCase)+" phase="+p.phase+" node "+p.key);
            }
            counts[p.phase]++;
            if(p.phase==0 || p.phase==5){
                // Feed the native port membership and edge endpoints to the original JUnit assertions.
                var rows=actual.getAsJsonArray();
                var order=rows.get(0).getAsJsonArray();
                n.getPorts().clear();
                for(var id:order)n.getPorts().add(p.ports.get(id.getAsInt()));
                var es=rows.get(5).getAsJsonArray();
                for(int i=0;i<es.size();i++){
                    var row=es.get(i).getAsJsonArray();
                    int source=row.get(0).getAsInt(),target=row.get(1).getAsInt();
                    p.edges.get(i).setSource(source<0?null:p.ports.get(source));
                    p.edges.get(i).setTarget(target<0?null:p.ports.get(target));
                }
            }
            if(p.phase==3)live.remove(n);
        }catch(Exception e){throw new RuntimeException(e);}
    }
}
