import '../api/options.dart';
import 'generated/greedy_cycle_breaker.dart';
import 'generated/ordered_cycle_breakers.dart';
import 'phase.dart';
import 'model_order_cycle_breakers.dart';

ILayoutProcessor generatedCycleStage(ElkCycleBreaking strategy) =>
    switch (strategy) {
      ElkCycleBreaking.bfsNodeOrder => const NodeOrderCycleBreaker(
        depthFirst: false,
      ),
      ElkCycleBreaking.dfsNodeOrder => const NodeOrderCycleBreaker(
        depthFirst: true,
      ),
      ElkCycleBreaking.sccConnectivity => const StrongComponentCycleBreaker(
        preferNodeType: false,
      ),
      ElkCycleBreaking.sccNodeType => const StrongComponentCycleBreaker(
        preferNodeType: true,
      ),
      ElkCycleBreaking.greedy => GeneratedGreedyCycleBreaker(),
      ElkCycleBreaking.greedyModelOrder =>
        GeneratedGreedyModelOrderCycleBreaker(),
      ElkCycleBreaking.depthFirst => GeneratedDepthFirstCycleBreaker(),
      ElkCycleBreaking.modelOrder => GeneratedModelOrderCycleBreaker(),
      ElkCycleBreaking.interactive => GeneratedInteractiveCycleBreaker(),
    };
