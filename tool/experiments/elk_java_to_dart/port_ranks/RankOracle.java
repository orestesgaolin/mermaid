import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Random;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.options.PortType;
import org.eclipse.elk.alg.layered.p3order.*;
import org.eclipse.elk.alg.layered.p3order.counting.IInitializable;
import org.eclipse.elk.core.options.PortSide;

class RankOracle {
    private static final PortSide[] SIDES = {PortSide.NORTH, PortSide.EAST, PortSide.SOUTH, PortSide.WEST};
    public static void main(String[] args) {
        Random random = new Random(10493);
        for (int sample = 0; sample < 100; sample++) {
            // Each port descriptor encodes side (0..3) and direction mask (0..3).
            List<List<Integer>> layer = new ArrayList<>();
            for (int n = 0, count = 2 + random.nextInt(8); n < count; n++) {
                List<Integer> ports = new ArrayList<>();
                for (int p = 0, length = random.nextInt(13); p < length; p++) {
                    ports.add(random.nextInt(16));
                }
                layer.add(ports);
            }
            for (boolean relative : List.of(false, true)) {
                LGraph graph = new LGraph();
                List<LNode> nodes = new ArrayList<>();
                for (List<Integer> ports : layer) {
                    LNode node = new LNode(graph);
                    nodes.add(node);
                    for (int code : ports) {
                        LPort port = new LPort();
                        port.setNode(node);
                        port.setSide(SIDES[code / 4]);
                        if ((code & 1) != 0) new LEdge().setTarget(port);
                        if ((code & 2) != 0) new LEdge().setSource(port);
                    }
                }
                LNode[] row = nodes.toArray(LNode[]::new);
                AbstractBarycenterPortDistributor ranks = relative
                        ? new NodeRelativePortDistributor(1) : new LayerTotalPortDistributor(1);
                IInitializable.init(List.of(ranks), new LNode[][] {row});
                // Sentinel also checks unrelated and unconnected ports are preserved.
                Arrays.fill(ranks.getPortRanks(), -7.25f);
                for (PortType type : List.of(PortType.INPUT, PortType.OUTPUT)) {
                    ranks.calculatePortRanks(row, type);
                    List<Double> values = new ArrayList<>();
                    for (float f : ranks.getPortRanks()) values.add((double) f);
                    System.out.println("[" + layer + "," + relative + "," + (type == PortType.OUTPUT) + "," + values + "]");
                }
            }
        }
    }
}
