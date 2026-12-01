import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Random;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.options.*;
import org.eclipse.elk.alg.layered.p2layers.NetworkSimplexLayerer;
import org.eclipse.elk.core.util.BasicProgressMonitor;

public class PhaseCases {
    private static void connect(LPort source, LPort target, Random r) {
        LEdge e = new LEdge();
        e.id = r.nextInt();
        e.setSource(source);
        e.setTarget(target);
        int[] priorities = {Integer.MIN_VALUE, -2, 0, 1, 2, 7, 31, 1024, Integer.MAX_VALUE};
        e.setProperty(LayeredOptions.PRIORITY_SHORTNESS, priorities[r.nextInt(priorities.length)]);
        e.setProperty(InternalProperties.REVERSED, r.nextBoolean());
    }

    private static LPort port(LNode n, Random r) {
        return n.getPorts().get(r.nextInt(n.getPorts().size()));
    }

    public static void main(String[] args) {
        Random r = new Random(94031);
        NetworkSimplexLayerer layerer = new NetworkSimplexLayerer();
        int[] thoroughness = {7, 0, 1, 2, 5, 15, 50, Integer.MAX_VALUE};
        for (int sample = 0; sample < 512; sample++) {
            LGraph g = new LGraph();
            g.setProperty(LayeredOptions.THOROUGHNESS, thoroughness[sample % thoroughness.length]);
            int n = sample == 0 ? 4 : sample == 1 ? 0 : sample == 2 ? 1 : 2 + r.nextInt(34);
            int partitions = sample == 0 ? 1 : 1 + r.nextInt(4);
            List<LNode> nodes = new ArrayList<>();
            for (int i = 0; i < n; i++) {
                LNode node = new LNode(g);
                node.id = r.nextInt();
                nodes.add(node);
                int p = 1 + r.nextInt(3);
                for (int k = 0; k < p; k++) {
                    LPort port = new LPort();
                    port.id = r.nextInt();
                    port.setNode(node);
                }
            }
            // Insertion order differs from topological order, independently of
            // the port order and adjacency order seen by the stage.
            g.getLayerlessNodes().addAll(nodes);
            Collections.shuffle(g.getLayerlessNodes(), r);
            if (sample == 0) {
                for (int[] e : new int[][] {{0,1},{0,2},{1,3},{2,3}}) {
                    connect(port(nodes.get(e[0]),r), port(nodes.get(e[1]),r), r);
                }
            } else {
                int count = n == 0 ? 0 : r.nextInt(6 * n + 1);
                for (int j = 0; j < count; j++) {
                    int a = r.nextInt(n), b = r.nextInt(n);
                    if (a == b || a % partitions != b % partitions) continue;
                    LPort src = port(nodes.get(Math.min(a,b)),r);
                    LPort tgt = port(nodes.get(Math.max(a,b)),r);
                    connect(src,tgt,r);
                    if (r.nextInt(7) == 0) connect(src,tgt,r);
                }
                // The normal P1/P2 boundary detaches loops. Also check the
                // explicit self-loop branch on additional intermediate inputs.
                if (sample >= 448) {
                    LNode node = nodes.get(r.nextInt(n));
                    connect(port(node,r),port(node,r),r);
                }
            }
            StageSnapshot snapshot = new StageSnapshot(g);
            String input = snapshot.input();
            layerer.process(g, new BasicProgressMonitor());
            System.out.println("[" + input + "," + snapshot.output() + "]");
        }
    }
}
