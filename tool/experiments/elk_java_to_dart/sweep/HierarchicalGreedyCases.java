package comparison;

import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.intermediate.greedyswitch.TestGraphCreator;
import org.eclipse.elk.alg.layered.p3order.LayerSweepCrossingMinimizer;
import org.eclipse.elk.alg.layered.p3order.LayerSweepCrossingMinimizer.CrossMinType;
import org.eclipse.elk.alg.test.PlainJavaInitialization;
import org.eclipse.elk.core.options.PortSide;
import org.eclipse.elk.core.util.BasicProgressMonitor;

/** Crossed boundary edges between compounds with three freely ordered ports. */
public final class HierarchicalGreedyCases extends TestGraphCreator {
    private static final int[][] ORDERS = {
        {0, 1, 2}, {0, 2, 1}, {1, 0, 2}, {1, 2, 0}, {2, 0, 1}, {2, 1, 0}
    };

    private void run(int outerOrder, int innerOrder, boolean forward) {
        LNode left = addNodeToLayer(makeLayer(graph));
        LNode right = addNodeToLayer(makeLayer(graph));
        LPort[] east = addPortsOnSide(3, left, PortSide.EAST);
        LPort[] west = addPortsOnSide(3, right, PortSide.WEST);
        LGraph leftGraph = nestedGraph(left);
        LNode[] sources = addNodesToLayer(3, makeLayer(leftGraph));
        LNode[] exits = addExternalPortDummiesToLayer(makeLayer(leftGraph), east);
        LGraph rightGraph = nestedGraph(right);
        LNode[] entries = addExternalPortDummiesToLayer(makeLayer(rightGraph), west);
        LNode[] targets = addNodesToLayer(3, makeLayer(rightGraph));
        for (int i = 0; i < 3; i++) {
            addEdgeBetweenPorts(east[i], west[ORDERS[outerOrder][i]]);
            eastWestEdgeFromTo(sources[i], exits[i]);
            eastWestEdgeFromTo(entries[i], targets[ORDERS[innerOrder][i]]);
        }
        getRandom().setNextBoolean(forward);
        Models.currentCase = "compound " + outerOrder + "/" + innerOrder + "/" + forward;
        new LayerSweepCrossingMinimizer(CrossMinType.TWO_SIDED_GREEDY_SWITCH)
                .process(graph, new BasicProgressMonitor());
    }

    public static void main(String[] args) {
        PlainJavaInitialization.initializePlainJavaLayout();
        for (int outer = 0; outer < ORDERS.length; outer++)
            for (int inner = 0; inner < ORDERS.length; inner++)
                for (boolean forward : new boolean[]{true, false})
                    new HierarchicalGreedyCases().run(outer, inner, forward);
    }
}
