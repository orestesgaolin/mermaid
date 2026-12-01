package comparison;

import java.lang.reflect.Field;
import java.util.Random;
import java.util.concurrent.atomic.AtomicLong;
import org.eclipse.elk.alg.layered.graph.LGraph;
import org.eclipse.elk.alg.layered.options.InternalProperties;

/** Observe stock Java P1 without changing its random stream or graph. */
public final class Capture {
    static String model;
    static String strategy;
    private static final Field SEED;
    static {
        try {
            SEED = Random.class.getDeclaredField("seed");
            SEED.setAccessible(true);
        } catch (ReflectiveOperationException e) {
            throw new ExceptionInInitializerError(e);
        }
    }

    private static long equivalentSeed(LGraph graph) {
        try {
            Random random = graph.getProperty(InternalProperties.RANDOM);
            if (random.getClass() != Random.class) throw new IllegalStateException("Unknown RNG");
            return ((AtomicLong) SEED.get(random)).get() ^ 0x5DEECE66DL;
        } catch (IllegalAccessException e) {
            throw new IllegalStateException(e);
        }
    }

    public static StageSnapshot before(LGraph graph) {
        StageSnapshot snapshot = new StageSnapshot(graph);
        System.out.println(model);
        System.out.println(snapshot.input(strategy, equivalentSeed(graph)));
        return snapshot;
    }

    public static void after(StageSnapshot snapshot, LGraph graph) {
        Random copy = new Random(equivalentSeed(graph));
        System.out.println(snapshot.output(copy.nextInt(1000000000)));
    }
}
