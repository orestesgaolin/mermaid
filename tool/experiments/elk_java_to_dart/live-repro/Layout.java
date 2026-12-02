import org.eclipse.elk.alg.layered.options.*;
import org.eclipse.elk.core.RecursiveGraphLayoutEngine;
import org.eclipse.elk.core.data.LayoutMetaDataService;
import org.eclipse.elk.core.options.CoreOptions;
import org.eclipse.elk.core.util.BasicProgressMonitor;
import org.eclipse.elk.graph.*;
import org.eclipse.elk.graph.util.ElkGraphUtil;
class Layout {
  public static void main(String[] args) {
    LayoutMetaDataService.getInstance().registerLayoutMetaDataProviders(
        new LayeredMetaDataProvider());
    ElkNode root = ElkGraphUtil.createGraph();
    root.setProperty(CoreOptions.ALGORITHM, "org.eclipse.elk.layered");
    root.setProperty(LayeredOptions.CROSSING_MINIMIZATION_FORCE_NODE_MODEL_ORDER, true);
    root.setProperty(
        LayeredOptions.CONSIDER_MODEL_ORDER_STRATEGY, OrderingStrategy.NODES_AND_EDGES);
    root.setProperty(LayeredOptions.CONSIDER_MODEL_ORDER_GROUP_MODEL_ORDER_CM_GROUP_ORDER_STRATEGY,
        GroupOrderStrategy.MODEL_ORDER);
    ElkNode[] nodes = new ElkNode[19];
    for (int i = 0; i < nodes.length; i++) {
      nodes[i] = ElkGraphUtil.createNode(root);
      nodes[i].setDimensions(40 + i, 20);
    }
    for (int i = 0; i < 5; i++) {
      ElkGraphUtil.createSimpleEdge(nodes[0], nodes[1 + i]);
      ElkGraphUtil.createSimpleEdge(nodes[1 + i], nodes[6 + 4 - i]);
      ElkGraphUtil.createSimpleEdge(nodes[1 + i], nodes[11 + (2 * i) % 5]);
      ElkGraphUtil.createSimpleEdge(nodes[6 + i], nodes[11 + (3 * i) % 5]);
      ElkGraphUtil.createSimpleEdge(nodes[11 + i], nodes[16 + i % 2]);
    }
    ElkGraphUtil.createSimpleEdge(nodes[16], nodes[18]);
    ElkGraphUtil.createSimpleEdge(nodes[17], nodes[18]);
    new RecursiveGraphLayoutEngine().layout(root, new BasicProgressMonitor());
    System.out.println("bounds " + root.getWidth() + " " + root.getHeight());
    for (ElkNode n : nodes)
      System.out.println(n.getX() + " " + n.getY() + " " + n.getWidth() + " " + n.getHeight());
    for (ElkEdge e : root.getContainedEdges()) {
      for (ElkEdgeSection s : e.getSections()) {
        System.out.print("section " + s.getStartX() + " " + s.getStartY());
        for (ElkBendPoint p : s.getBendPoints()) System.out.print(" " + p.getX() + " " + p.getY());
        System.out.println(" " + s.getEndX() + " " + s.getEndY());
      }
    }
  }
}
