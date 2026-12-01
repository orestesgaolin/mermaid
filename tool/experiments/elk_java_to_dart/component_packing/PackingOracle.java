package org.eclipse.elk.alg.layered.components;

import java.nio.ByteBuffer;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.EnumSet;
import java.util.Set;

import org.eclipse.elk.alg.layered.graph.LGraph;
import org.eclipse.elk.alg.layered.options.InternalProperties;
import org.eclipse.elk.core.options.PortSide;

public final class PackingOracle {
    private static final PortSide[] SIDES = {
        PortSide.NORTH, PortSide.EAST, PortSide.SOUTH, PortSide.WEST
    };
    private static final ByteBuffer RESULTS = loadResults();

    private static ByteBuffer loadResults() {
        try {
            return ByteBuffer.wrap(Files.readAllBytes(Path.of(System.getProperty("packing.results"))));
        } catch (java.io.IOException error) {
            throw new java.io.UncheckedIOException(error);
        }
    }

    private static int sides(Set<PortSide> set) {
        int mask = 0;
        for (int i = 0; i < SIDES.length; i++) {
            if (set.contains(SIDES[i])) mask |= 1 << i;
        }
        return mask;
    }

    public static boolean dartCanAdd(ComponentGroup group, LGraph candidate) {
        int present = 0;
        for (Set<PortSide> set : group.components.keySet()) {
            present |= 1 << sides(set);
        }
        int bit = sides(candidate.getProperty(InternalProperties.EXT_PORT_CONNECTIONS));
        return (RESULTS.getShort(2 * present) & (1 << bit)) != 0;
    }

    public static void main(String[] args) {
        LGraph[] graphs = new LGraph[16];
        for (int mask = 0; mask < graphs.length; mask++) {
            var graph = new LGraph();
            var set = EnumSet.noneOf(PortSide.class);
            for (int i = 0; i < SIDES.length; i++) {
                if ((mask & (1 << i)) != 0) set.add(SIDES[i]);
            }
            graph.setProperty(InternalProperties.EXT_PORT_CONNECTIONS, set);
            graphs[mask] = graph;
        }
        for (int present = 0; present < 1 << 16; present++) {
            var group = new ComponentGroup();
            for (int i = 0; i < graphs.length; i++) {
                if ((present & (1 << i)) != 0) {
                    var existing = graphs[i];
                    group.components.put(existing.getProperty(InternalProperties.EXT_PORT_CONNECTIONS), existing);
                }
            }
            for (var candidate : graphs) {
                if (group.canAdd(candidate) != dartCanAdd(group, candidate)) {
                    throw new AssertionError("Group " + present + ", candidate " + candidate);
                }
            }
        }
        System.out.println("All 1,048,576 Dart group decisions match Java.");
    }
}
