package comparison;

import static org.eclipse.elk.alg.layered.options.InternalProperties.*;
import static org.eclipse.elk.alg.layered.options.LayeredOptions.*;
import java.util.*;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.options.*;
import org.eclipse.elk.core.math.*;
import org.eclipse.elk.core.options.*;
import org.eclipse.elk.graph.*;
import org.eclipse.elk.graph.text.ElkGraphStandaloneSetup;
import org.eclipse.elk.core.*;
import org.eclipse.elk.core.data.LayoutMetaDataService;
import org.eclipse.elk.core.util.*;
import org.eclipse.emf.common.util.URI;
import org.eclipse.xtext.resource.XtextResourceSet;

public final class HierarchyState {
    final LGraph g;
    final int phase;
    final List<LNode> nodes=new ArrayList<>();
    final List<LPort> ports=new ArrayList<>();
    final List<LEdge> edges=new ArrayList<>();
    final List<Object> origins=new ArrayList<>();
    HierarchyState(LGraph graph,int stage){g=graph;phase=stage;}
    static <T> int register(List<T> list,T value){
        if(value==null)return -1;
        int idx=list.indexOf(value);
        if(idx<0){idx=list.size();list.add(value);}
        return idx;
    }
    static List<Double> xy(KVector p){return p==null?null:List.of(p.x,p.y);}
    static List<Double> box(LShape shape){return List.of(shape.getPosition().x,shape.getPosition().y,shape.getSize().x,shape.getSize().y);}
    static List<Double> insets(org.eclipse.elk.core.math.ElkMargin s){return List.of(s.top,s.right,s.bottom,s.left);}
    static List<Double> insets(org.eclipse.elk.core.math.ElkPadding s){return List.of(s.top,s.right,s.bottom,s.left);}
    static String en(Enum<?> value){return "\""+value.name()+"\"";}
    public List<?> state(){
        for(Layer l:g)for(LNode n:l)register(nodes,n);
        var replaced=g.getProperty(EXT_PORT_REPLACED_DUMMIES);
        if(replaced!=null)for(LNode n:replaced)register(nodes,n);
        for(int i=0;i<nodes.size();i++){
            LNode n=nodes.get(i);
            register(nodes,n.getProperty(EXT_PORT_REPLACED_DUMMY));
            for(LPort p:n.getPorts())register(ports,p);
        }
        for(LPort p:ports)for(LEdge e:p.getOutgoingEdges())register(edges,e);
        var ns=new ArrayList<Object>();
        for(LNode n:nodes){
            var origin=n.getType()==LNode.NodeType.EXTERNAL_PORT?n.getProperty(ORIGIN):null;
            ns.add(Arrays.asList(en(n.getType()),box(n),insets(n.getMargin()),en(n.getProperty(EXT_PORT_SIDE)),xy(n.getProperty(EXT_PORT_SIZE)),
                n.getProperty(PORT_RATIO_OR_POSITION),xy(n.getProperty(PORT_ANCHOR)),en(n.getProperty(PORT_CONSTRAINTS)),List.of(Alignment.AUTOMATIC,Alignment.LEFT,Alignment.RIGHT,Alignment.CENTER,Alignment.TOP,Alignment.BOTTOM).indexOf(n.getProperty(ALIGNMENT)),
                register(origins,origin),nodes.indexOf(n.getProperty(EXT_PORT_REPLACED_DUMMY)),n.getProperty(IN_LAYER_SUCCESSOR_CONSTRAINTS).stream().map(nodes::indexOf).toList(),
                n.getPorts().stream().map(ports::indexOf).toList(),n.getProperty(SPACING_LABEL_PORT_HORIZONTAL),n.getProperty(SPACING_LABEL_PORT_VERTICAL),n.getProperty(SPACING_LABEL_LABEL)));
        }
        var ps=ports.stream().map(p->List.of(nodes.indexOf(p.getNode()),en(p.getSide()),box(p),xy(p.getAnchor()),
                       p.getLabels().stream().map(HierarchyState::box).toList(),
                       p.getIncomingEdges().stream().map(edges::indexOf).toList(),p.getOutgoingEdges().stream().map(edges::indexOf).toList())).toList();
        var es=edges.stream().map(e->List.of(ports.indexOf(e.getSource()),ports.indexOf(e.getTarget()),e.getBendPoints().stream().map(HierarchyState::xy).toList())).toList();
        return Arrays.asList(phase,xy(g.getSize()),xy(g.getOffset()),insets(g.getPadding()),en(g.getProperty(PORT_CONSTRAINTS)),
            List.of(g.getProperty(SPACING_NODE_NODE),g.getProperty(SPACING_EDGE_EDGE),g.getProperty(SPACING_PORT_PORT)),
            List.of(g.getProperty(NODE_SIZE_CONSTRAINTS).contains(SizeConstraint.PORT_LABELS),g.getProperty(PORT_LABELS_PLACEMENT).contains(PortLabelPlacement.INSIDE),g.getProperty(PORT_LABELS_PLACEMENT).contains(PortLabelPlacement.OUTSIDE)),
            comparison.Phase.seed(g.getProperty(RANDOM)),
            g.getLayers().stream().map(l->l.getNodes().stream().map(nodes::indexOf).toList()).toList(),ns,ps,es,
            g.hasProperty(EXT_PORT_REPLACED_DUMMIES)?replaced.stream().map(nodes::indexOf).toList():null);
    }
    public static HierarchyState before(LGraph graph,int phase){
        var s=new HierarchyState(graph,phase);System.out.println(Models.currentCase);System.out.println(s.state());return s;
    }
    public static void main(String[] args){
        var injector=new ElkGraphStandaloneSetup().createInjectorAndDoEMFRegistration();
        LayoutMetaDataService.getInstance().registerLayoutMetaDataProviders(new LayeredMetaDataProvider());
        for(String file:args){
            Models.currentCase=file;
            var set=injector.getInstance(XtextResourceSet.class);
            var resource=set.getResource(URI.createFileURI(file),true);
            org.eclipse.emf.ecore.util.EcoreUtil.resolveAll(resource);
            if(!resource.getErrors().isEmpty())throw new AssertionError(resource.getErrors());
            ElkNode graph=(ElkNode)resource.getContents().get(0);
            var config=new LayoutConfigurator();config.configure(ElkNode.class).setProperty(CoreOptions.ALGORITHM,LayeredOptions.ALGORITHM_ID);
            ElkUtil.applyVisitors(graph,config);
            new RecursiveGraphLayoutEngine().layout(graph,new BasicProgressMonitor());
        }
    }
}
