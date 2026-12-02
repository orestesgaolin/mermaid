package comparison;

import com.google.gson.*;
import org.eclipse.elk.alg.common.nodespacing.cellsystem.LabelCell;
import java.util.*;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.graph.LNode.NodeType;
import org.eclipse.elk.core.math.*;
import org.eclipse.elk.core.options.*;
import static org.eclipse.elk.alg.layered.options.LayeredOptions.*;
import static org.eclipse.elk.alg.layered.options.InternalProperties.*;
import org.eclipse.elk.alg.layered.intermediate.LabelDummySwitcher;

public final class State {
    private final LGraph g;
    private final List<LNode> nodes=new ArrayList<>();
    private final List<LPort> ports=new ArrayList<>();
    private final List<LEdge> edges=new ArrayList<>();
    private final List<LLabel> labels=new ArrayList<>();
    State(LGraph g){this.g=g;}
    private static <T> void include(List<T> a,T e){if(e!=null && !a.contains(e))a.add(e);}
    private static <T> void append(List<T> a,Iterable<T> group){if(group!=null)for(var e:group)include(a,e);}
    private static <T> List<Integer> ids(List<T> a,Iterable<T> data){var r=new ArrayList<Integer>();if(data!=null)for(var x:data)r.add(a.indexOf(x));return r;}
    private static List<Double> xy(KVector p){return List.of(p.x,p.y);}
    private static List<List<Double>> chain(KVectorChain c){return c==null?List.of():c.stream().map(State::xy).toList();}
    void collect(){
        append(nodes,g.getLayerlessNodes());
        for(var l:g)append(nodes,l.getNodes());
        for(int i=0;i<nodes.size();i++){
            var n=nodes.get(i);append(ports,n.getPorts());
            append(labels,n.getProperty(REPRESENTED_LABELS));
            if(n.getType()==NodeType.LABEL && n.getProperty(ORIGIN) instanceof LEdge edge)include(edges,edge);
            for(var p:n.getPorts()){
                append(edges,p.getIncomingEdges());append(edges,p.getOutgoingEdges());
                include(nodes,p.getProperty(PORT_DUMMY));
            }
        }
        for(var e:edges)append(labels,e.getLabels());
    }
    int adapterId(org.eclipse.elk.core.util.adapters.GraphAdapters.LabelAdapter<?> adapter){
        for(int i=0;i<labels.size();i++)if(labels.get(i).getPosition()==adapter.getPosition())return i;
        throw new AssertionError("Missing label adapter");
    }
    List<Object> cells(LNode n){
        var result=new ArrayList<Object>();
        Map<LPort,LabelCell> cells=n.getProperty(END_LABELS);
        if(cells!=null)for(var p:n.getPorts()){
            var c=cells.get(p);if(c==null)continue;var r=c.getCellRectangle();
            result.add(List.of(ports.indexOf(p),List.of(r.x,r.y,r.width,r.height),c.getHorizontalAlignment().name(),c.getVerticalAlignment().name(),c.getLabels().stream().map(this::adapterId).toList()));
        }
        return result;
    }
    List<Object> settings(){return List.of(g.getProperty(DIRECTION).name(),g.getProperty(SPACING_EDGE_LABEL),g.getProperty(SPACING_LABEL_LABEL),g.getProperty(SPACING_EDGE_NODE_BETWEEN_LAYERS),g.getProperty(SPACING_NODE_NODE_BETWEEN_LAYERS),g.getProperty(EDGE_LABELS_CENTER_LABEL_PLACEMENT_STRATEGY).name(),g.getProperty(EDGE_LABELS_SIDE_SELECTION).name());}
    List<Object> record(){
        collect();var ns=new ArrayList<>();var ps=new ArrayList<>();var es=new ArrayList<>();var ls=new ArrayList<>();var layers=new ArrayList<>();
        for(var layer:g)layers.add(List.of(layer.id,xy(layer.getSize()),ids(nodes,layer.getNodes())));
        for(var n:nodes){
            var origin=n.getType()==NodeType.LABEL?n.getProperty(ORIGIN):null;
            ns.add(List.of(n.getType().name(),n.id,xy(n.getPosition()),xy(n.getSize()),ids(ports,n.getPorts()),n.getProperty(PORT_CONSTRAINTS).ordinal(),ports.indexOf(n.getProperty(LONG_EDGE_SOURCE)),ports.indexOf(n.getProperty(LONG_EDGE_TARGET)),n.getProperty(LONG_EDGE_BEFORE_LABEL_DUMMY),n.getProperty(LONG_EDGE_HAS_LABEL_DUMMIES),edges.indexOf(origin),ids(labels,n.getProperty(REPRESENTED_LABELS)),n.getProperty(LABEL_SIDE).name(),n.getProperty(ALIGNMENT).name(),List.of(n.getMargin().top,n.getMargin().right,n.getMargin().bottom,n.getMargin().left),cells(n)));
        }
        for(var p:ports){
            var original=p.getProperty(ORIGIN);
            ps.add(List.of(nodes.indexOf(p.getNode()),p.id,p.getSide().ordinal(),xy(p.getPosition()),xy(p.getSize()),xy(p.getAnchor()),ids(edges,p.getIncomingEdges()),ids(edges,p.getOutgoingEdges()),nodes.indexOf(p.getProperty(PORT_DUMMY)),ports.indexOf(original),p.hasProperty(MAX_EDGE_THICKNESS)?p.getProperty(MAX_EDGE_THICKNESS):-1.0));
        }
        for(var e:edges)es.add(List.of(ports.indexOf(e.getSource()),ports.indexOf(e.getTarget()),e.getProperty(REVERSED),ids(labels,e.getLabels()),e.getProperty(EDGE_THICKNESS),chain(e.getBendPoints()),chain(e.getProperty(JUNCTION_POINTS))));
        for(var l:labels)ls.add(List.of(xy(l.getPosition()),xy(l.getSize()),l.getProperty(EDGE_LABELS_PLACEMENT).name(),l.getProperty(EDGE_LABELS_INLINE),l.getProperty(LABEL_SIDE).name(),l.hasProperty(EDGE_LABELS_CENTER_LABEL_PLACEMENT_STRATEGY)?l.getProperty(EDGE_LABELS_CENTER_LABEL_PLACEMENT_STRATEGY).name():"",l.getProperty(LabelDummySwitcher.INCLUDE_LABEL),edges.indexOf(l.getProperty(END_LABEL_EDGE))));
        return List.of(ids(nodes,g.getLayerlessNodes()),layers,ns,ps,es,ls);
    }
    void applyAssertions(int stage,JsonArray state,LabelCases tests) {
        if(stage==2) {
            var rows=state.get(5).getAsJsonArray();
            for(int i=0;i<rows.size();i++)labels.get(i).setProperty(LABEL_SIDE,LabelSide.valueOf(rows.get(i).getAsJsonArray().get(4).getAsString()));
            tests.checkSides(g);
        } else if(stage==3) {
            var nativeLayers=state.get(1).getAsJsonArray();
            for(int j=0;j<nativeLayers.size();j++){
                var l=g.getLayers().get(j); l.getNodes().clear();
                for(var id:nativeLayers.get(j).getAsJsonArray().get(2).getAsJsonArray())l.getNodes().add(nodes.get(id.getAsInt()));
            }
            tests.checkRemoval(g);
        } else if(stage==5 && Probe.fixture.contains("labels_ordering")) {
            for(int i=0;i<nodes.size();i++){
                var node=nodes.get(i);
                for(var entry:state.get(2).getAsJsonArray().get(i).getAsJsonArray().get(15).getAsJsonArray()){
                    var cell=entry.getAsJsonArray();var port=ports.get(cell.get(0).getAsInt());
                    var adapters=node.getProperty(END_LABELS).get(port).getLabels();
                    adapters.clear();
                    for(var index:cell.get(4).getAsJsonArray())adapters.add(LGraphAdapters.adapt(labels.get(index.getAsInt())));
                }
            }
            tests.testCorrectOrder(g);
        }
    }
}
