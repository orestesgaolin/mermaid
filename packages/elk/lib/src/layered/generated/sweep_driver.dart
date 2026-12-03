/*******************************************************************************
 * Copyright (c) 2010, 2015 Kiel University and others.
 *
 * This program and the accompanying materials are made available under the
 * terms of the Eclipse Public License 2.0 which is available at
 * http://www.eclipse.org/legal/epl-2.0.

 * This Source Code may also be made available under the following Secondary
 * Licenses when the conditions for such availability set forth in the Eclipse
 * Public License v. 2.0 are satisfied: GPL-3.0 which is available at
 * https://www.gnu.org/licenses/gpl-3.0-standalone.html.
 *
 * SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
 *******************************************************************************/
// Generated from ELK 0.12.2 LayerSweepCrossingMinimizer.java.
import '../java_random.dart';

/// Controls retries for the barycenter minimizer with weighted or integral crossing counts.
class SweepDriver {
  SweepDriver({
    required this.random,
    required this.thoroughness,
    required this.useModelOrder,
    required this.count,
    required this.setFirstLayer,
    required this.sweep,
    required this.saveCurrent,
    required this.saveBest,
  });
  final JavaRandom random;
  final int thoroughness;
  final bool useModelOrder;
  final num Function() count;
  final bool Function(bool forward) setFirstLayer;
  final bool Function(bool forward, bool firstSweep) sweep;
  final void Function() saveCurrent, saveBest;
  bool firstTry = false;
  // Both ELK 0.12.2 properties have the id "firstTryWithInitialOrder".
  bool get secondTry => firstTry;
  set secondTry(bool value) => firstTry = value;

  void run() {
    num bestCrossings = double.infinity;
    if (useModelOrder) {
      firstTry = true;
    }
    int runCount = thoroughness;
    for (int i = 0; i < runCount; i++) {
      num crossings = runOnce();
      if (crossings < bestCrossings) {
        bestCrossings = crossings;
        saveBest();
        if (bestCrossings == 0) {
          break;
        }
      }
    }
  }

  num runOnce() {
    bool isForwardSweep = random.nextBoolean();

    num initialCrossings = count();
    if (initialCrossings == 0 && firstTry) {
      return 0;
    }

    if ((!firstTry && !secondTry) || !useModelOrder) {
      setFirstLayer(isForwardSweep);
    } else {
      isForwardSweep = firstTry;
    }
    sweep(isForwardSweep, true);
    if (secondTry) {
      secondTry = false;
    }
    if (firstTry) {
      firstTry = false;
      secondTry = true;
    }
    num crossingsInGraph = count();
    num oldNumberOfCrossings;
    do {
      saveCurrent();

      if (crossingsInGraph == 0) {
        return 0;
      }

      isForwardSweep = !isForwardSweep;
      oldNumberOfCrossings = crossingsInGraph;
      sweep(isForwardSweep, false);
      crossingsInGraph = count();
    } while (oldNumberOfCrossings > crossingsInGraph);

    return oldNumberOfCrossings;
  }

  void runNoCounter() {
    bool isForwardSweep = random.nextBoolean();
    bool improved = true;
    while (improved) {
      improved = false;
      improved = setFirstLayer(isForwardSweep);
      improved = sweep(isForwardSweep, false) || improved;
      isForwardSweep = !isForwardSweep;
    }
    saveCurrent();
  }
}
