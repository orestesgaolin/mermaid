package comparison;

import java.util.*;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.options.*;
import org.eclipse.elk.core.math.*;
import org.eclipse.elk.core.options.*;
import org.eclipse.elk.core.util.BasicProgressMonitor;
import org.eclipse.elk.alg.layered.intermediate.*;

public class Snapshot {
    static final List<PortSide> SIDES = List.of(PortSide.UNDEFINED, PortSide.NORTH, PortSide.EAST, PortSide.SOUTH, PortSide.WEST);
    static final List<Alignment> ALIGN = List.of(Alignment.AUTOMATIC, Alignment.LEFT, Alignment.RIGHT, Alignment.CENTER, Alignment.TOP, Alignment.BOTTOM);
    public static Object state(LGraph graph, int stage) {
        List<Object> layers = new ArrayList<>();
        for (Layer layer : graph.getLayers()) {
            List<Object> nodes = new ArrayList<>();
            for (LNode n : layer.getNodes()) {
                var anchor = n.getProperty(LayeredOptions.PORT_ANCHOR);
                nodes.add(List.of(n.getType()==LNode.NodeType.EXTERNAL_PORT,
                        SIDES.indexOf(n.getProperty(InternalProperties.EXT_PORT_SIDE)), ALIGN.indexOf(n.getProperty(LayeredOptions.ALIGNMENT)),
                        n.getPosition().y,n.getSize().x,n.getProperty(InternalProperties.PORT_RATIO_OR_POSITION),
                        anchor == null ? 0 : anchor.y,
                        n.getPorts().stream().map(p -> List.of(SIDES.indexOf(p.getSide()),p.getPosition().x)).toList()));
            }
            layers.add(nodes);
        }
        var pad=graph.getPadding();
        return List.of(stage,graph.getProperty(LayeredOptions.PORT_CONSTRAINTS).ordinal(),graph.getSize().y,
                pad.top,pad.bottom,graph.getOffset().y,graph.getProperty(LayeredOptions.SPACING_EDGE_EDGE_BETWEEN_LAYERS),layers);
    }
    public static void main(String[] args) {
        var random = new Random(745);
        for(int i=0;i<256;i++) {
            LGraph g=new LGraph();
            g.setProperty(LayeredOptions.PORT_CONSTRAINTS,PortConstraints.values()[i % PortConstraints.values().length]);
            g.setProperty(LayeredOptions.SPACING_EDGE_EDGE_BETWEEN_LAYERS,1.0+random.nextInt(20));
            g.getPadding().top=4.5; g.getPadding().bottom=3.0; g.getOffset().y=-2.25; g.getSize().y=100;
            for(int j=0;j<i%5;j++) {
                var layer=new Layer(g);g.getLayers().add(layer);
                for(int k=0;k<12;k++) {
                    var n=new LNode(g); n.setLayer(layer);
                    if(k%5!=0) n.setType(LNode.NodeType.EXTERNAL_PORT);
                    n.setProperty(InternalProperties.EXT_PORT_SIDE,SIDES.get(1+random.nextInt(4)));
                    n.setProperty(InternalProperties.PORT_RATIO_OR_POSITION,random.nextDouble());
                    n.setProperty(LayeredOptions.PORT_ANCHOR,new KVector(3,5));
                    n.getPosition().y=23; n.getSize().x=8;
                    for(var side : SIDES.subList(1,5)) {var p=new LPort();p.setNode(n);p.setSide(side);p.getPosition().x=31;}
                }
            }
            for(int phase=0;phase<=1;phase++) {
                System.out.println("seed-"+i);System.out.println(state(g,phase));
                if(phase==0)new HierarchicalPortDummySizeProcessor().process(g,new BasicProgressMonitor());
                else new HierarchicalPortPositionProcessor().process(g,new BasicProgressMonitor());
                System.out.println(state(g,phase));
            }
        }
    }
}
