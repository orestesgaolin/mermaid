package org.eclipse.elk.alg.layered.p5edges.orthogonal;

import java.util.*;

public class Cases {
    public static void main(String[] args) {
        Random inputs = new Random(794);
        for (int c = 0; c < 1024; c++) {
            int n = inputs.nextInt(36), seed = inputs.nextInt();
            boolean criticalOnly = (c % 2 == 0);
            List<HyperEdgeSegment> segments = new ArrayList<>();
            for (int i = 0; i < n; i++) segments.add(new HyperEdgeSegment(null));
            List<HyperEdgeSegmentDependency> edges = new ArrayList<>();
            List<List<Integer>> descriptions = new ArrayList<>();
            for (int i = 0; i < n * 3 && n > 1; i++) {
                int a = inputs.nextInt(n), b = inputs.nextInt(n);
                if (a == b) continue;
                // The second pass receives an acyclic subgraph of critical dependencies.
                boolean critical = inputs.nextInt(5) == 0 && (criticalOnly || a < b);
                int weight = critical ? -1 : inputs.nextInt(6);
                edges.add(critical ? HyperEdgeSegmentDependency.createAndAddCritical(segments.get(a), segments.get(b))
                        : HyperEdgeSegmentDependency.createAndAddRegular(segments.get(a), segments.get(b), weight));
                descriptions.add(List.of(a,b,weight));
            }
            System.out.println(List.of(n, seed, criticalOnly, descriptions));
            Random rng = new Random(seed);
            var result = HyperEdgeCycleDetector.detectCycles(segments, criticalOnly, rng);
            System.out.println(List.of(result.stream().map(edges::indexOf).toList(),
                    segments.stream().map(s -> List.of(s.mark, s.getInWeight(), s.getOutWeight(),
                            s.getCriticalInWeight(), s.getCriticalOutWeight())).toList(), rng.nextInt(1000000000)));
        }
    }
}
