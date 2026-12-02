package comparison;

import java.util.*;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.core.math.*;
import static org.eclipse.elk.alg.layered.options.InternalProperties.*;
import static org.eclipse.elk.alg.layered.options.LayeredOptions.*;

public class Snapshot {
    static Object xy(KVector p) { return List.of(p.x,p.y); }
    static Object points(KVectorChain ps) { return ps==null ? null : ps.stream().map(Snapshot::xy).toList(); }
    public static Object state(LGraph graph, int stage) {
        List<LNode> nodes = new ArrayList<>();
        List<LPort> ports = new ArrayList<>();
        List<LEdge> edges = new ArrayList<>();
        for(Layer l:graph) for (LNode n:l) {
            nodes.add(n);
            for (LPort p:n.getPorts()) {ports.add(p); edges.addAll(p.getOutgoingEdges());}
        }
        var ns = nodes.stream().map(n -> List.of(n.getType().ordinal(), xy(n.getPosition()),xy(n.getSize()),
                n.getProperty(PORT_CONSTRAINTS).ordinal(), ports.indexOf(n.getProperty(LONG_EDGE_SOURCE)),
                ports.indexOf(n.getProperty(LONG_EDGE_TARGET)),n.getProperty(LONG_EDGE_HAS_LABEL_DUMMIES),
                n.getPorts().size())).toList();
        var ps = ports.stream().map(p -> List.of(p.getSide().ordinal(),xy(p.getPosition()),xy(p.getAnchor()),
                p.getIncomingEdges().stream().map(edges::indexOf).toList(),p.getOutgoingEdges().stream().map(edges::indexOf).toList())).toList();
        var es = edges.stream().map(e -> Arrays.asList(ports.indexOf(e.getSource()),ports.indexOf(e.getTarget()),
                e.getProperty(EDGE_THICKNESS),points(e.getBendPoints()),e.hasProperty(JUNCTION_POINTS) ? points(e.getProperty(JUNCTION_POINTS)) : null,
                e.getLabels().stream().map(l -> List.of(l.getProperty(EDGE_LABELS_PLACEMENT).ordinal(),
                    l.getSize().x,l.getSize().y)).toList())).toList();
        return List.of(stage,graph.getProperty(UNNECESSARY_BENDPOINTS),graph.getLayers().stream().map(l->l.getNodes().size()).toList(),ns,ps,es).toString().replace("NaN","\"NaN\"");
    }
}
