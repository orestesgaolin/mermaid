import '../api/options.dart';
import 'generated/greedy_cycle_breaker.dart';
import 'generated/ordered_cycle_breakers.dart';
import 'phase.dart';

const useGeneratedCycleStage = bool.fromEnvironment(
  'elk.experimental.cycleBreaking',
  defaultValue: true,
);

ILayoutProcessor generatedCycleStage(ElkCycleBreaking strategy) =>
    switch (strategy) {
      ElkCycleBreaking.greedy => GeneratedGreedyCycleBreaker(),
      ElkCycleBreaking.greedyModelOrder =>
        GeneratedGreedyModelOrderCycleBreaker(),
      ElkCycleBreaking.depthFirst => GeneratedDepthFirstCycleBreaker(),
      ElkCycleBreaking.modelOrder => GeneratedModelOrderCycleBreaker(),
      ElkCycleBreaking.interactive => GeneratedInteractiveCycleBreaker(),
    };
