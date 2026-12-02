/*******************************************************************************
 * Copyright (c) 2012, 2015 Kiel University and others.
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
// Generated from the ELK Layered 0.12.2 connected component placers.
import 'dart:math' as math;
import 'dart:typed_data';

import '../lgraph.dart';

class ComponentBox {
  ComponentBox(
    this.graph,
    this.size,
    this.sides,
    this.priority,
    this.inputOrder,
  );
  final LGraph graph;
  final KVector size;
  final int sides, priority, inputOrder;
  final offset = KVector();
}

const _incompatible = <int, Set<int>>{
  0: {15},
  8: {15, 13},
  2: {7, 15},
  1: {15, 11},
  4: {14, 15},
  5: {10, 15, 11, 14},
  10: {5, 13, 7, 15},
  9: {9, 11, 13},
  3: {3, 11, 7},
  12: {12, 14, 13},
  6: {6, 14, 7},
  11: {1, 5, 9, 3, 15, 11, 13, 7},
  14: {4, 5, 12, 6, 14, 13, 7, 15},
  13: {8, 10, 9, 12, 11, 14, 13, 15},
  7: {2, 10, 3, 6, 11, 14, 7, 15},
  15: {0, 8, 2, 1, 4, 5, 10, 11, 14, 13, 7, 15},
};

class ComponentPacking {
  ComponentPacking(this.aspectRatio);
  final double aspectRatio;
  final _single = Float32List(1);
  double f32(double n) => (_single..[0] = n)[0];
  void offsetGraph(ComponentBox c, double x, double y) {
    c.offset
      ..x += x
      ..y += y;
  }

  void offsetGraphs(Iterable<ComponentBox> cs, double x, double y) {
    for (final c in cs) {
      offsetGraph(c, x, y);
    }
  }

  bool canAdd(Map<int, List<ComponentBox>> group, ComponentBox component) {
    final candidateSides = component.sides;
    final constraints = _incompatible[candidateSides] ?? const <int>{};

    for (final constraint in constraints) {
      if (group.containsKey(constraint)) {
        return false;
      }
    }

    return true;
  }

  KVector placeComponents(Map<int, List<ComponentBox>> group, double spacing) {
    KVector sizeC = placeComponentsInRows(
      (group[0] ?? const <ComponentBox>[]),
      spacing,
    );
    KVector sizeN = placeComponentsHorizontally(
      (group[1] ?? const <ComponentBox>[]),
      spacing,
    );
    KVector sizeS = placeComponentsHorizontally(
      (group[4] ?? const <ComponentBox>[]),
      spacing,
    );
    KVector sizeW = placeComponentsVertically(
      (group[8] ?? const <ComponentBox>[]),
      spacing,
    );
    KVector sizeE = placeComponentsVertically(
      (group[2] ?? const <ComponentBox>[]),
      spacing,
    );
    KVector sizeNW = placeComponentsHorizontally(
      (group[9] ?? const <ComponentBox>[]),
      spacing,
    );
    KVector sizeNE = placeComponentsHorizontally(
      (group[3] ?? const <ComponentBox>[]),
      spacing,
    );
    KVector sizeSW = placeComponentsHorizontally(
      (group[12] ?? const <ComponentBox>[]),
      spacing,
    );
    KVector sizeSE = placeComponentsHorizontally(
      (group[6] ?? const <ComponentBox>[]),
      spacing,
    );
    KVector sizeWE = placeComponentsVertically(
      (group[10] ?? const <ComponentBox>[]),
      spacing,
    );
    KVector sizeNS = placeComponentsHorizontally(
      (group[5] ?? const <ComponentBox>[]),
      spacing,
    );
    KVector sizeNWE = placeComponentsHorizontally(
      (group[11] ?? const <ComponentBox>[]),
      spacing,
    );
    KVector sizeSWE = placeComponentsHorizontally(
      (group[14] ?? const <ComponentBox>[]),
      spacing,
    );
    KVector sizeWNS = placeComponentsVertically(
      (group[13] ?? const <ComponentBox>[]),
      spacing,
    );
    KVector sizeENS = placeComponentsVertically(
      (group[7] ?? const <ComponentBox>[]),
      spacing,
    );
    KVector sizeNESW = placeComponentsHorizontally(
      (group[15] ?? const <ComponentBox>[]),
      spacing,
    );

    double colLeftWidth = <double>[
      sizeNW.x,
      sizeW.x,
      sizeSW.x,
      sizeWNS.x,
    ].reduce(math.max);
    double colMidWidth = <double>[
      sizeN.x,
      sizeC.x,
      sizeS.x,
      sizeNESW.x,
    ].reduce(math.max);
    double colNsWidth = sizeNS.x;
    double colRightWidth = <double>[
      sizeNE.x,
      sizeE.x,
      sizeSE.x,
      sizeENS.x,
    ].reduce(math.max);
    double rowTopHeight = <double>[
      sizeNW.y,
      sizeN.y,
      sizeNE.y,
      sizeNWE.y,
    ].reduce(math.max);
    double rowMidHeight = <double>[
      sizeW.y,
      sizeC.y,
      sizeE.y,
      sizeNESW.y,
    ].reduce(math.max);
    double rowWeHeight = sizeWE.y;
    double rowBottomHeight = <double>[
      sizeSW.y,
      sizeS.y,
      sizeSE.y,
      sizeSWE.y,
    ].reduce(math.max);

    offsetGraphs(
      (group[0] ?? const <ComponentBox>[]),
      colLeftWidth + colNsWidth,
      rowTopHeight + rowWeHeight,
    );
    offsetGraphs(
      (group[15] ?? const <ComponentBox>[]),
      colLeftWidth + colNsWidth,
      rowTopHeight + rowWeHeight,
    );
    offsetGraphs(
      (group[1] ?? const <ComponentBox>[]),
      colLeftWidth + colNsWidth,
      0.0,
    );
    offsetGraphs(
      (group[4] ?? const <ComponentBox>[]),
      colLeftWidth + colNsWidth,
      rowTopHeight + rowWeHeight + rowMidHeight,
    );
    offsetGraphs(
      (group[8] ?? const <ComponentBox>[]),
      0.0,
      rowTopHeight + rowWeHeight,
    );
    offsetGraphs(
      (group[2] ?? const <ComponentBox>[]),
      colLeftWidth + colNsWidth + colMidWidth,
      rowTopHeight + rowWeHeight,
    );
    offsetGraphs(
      (group[3] ?? const <ComponentBox>[]),
      colLeftWidth + colNsWidth + colMidWidth,
      0.0,
    );
    offsetGraphs(
      (group[12] ?? const <ComponentBox>[]),
      0.0,
      rowTopHeight + rowWeHeight + rowMidHeight,
    );
    offsetGraphs(
      (group[6] ?? const <ComponentBox>[]),
      colLeftWidth + colNsWidth + colMidWidth,
      rowTopHeight + rowWeHeight + rowMidHeight,
    );
    offsetGraphs((group[10] ?? const <ComponentBox>[]), 0.0, rowTopHeight);
    offsetGraphs((group[5] ?? const <ComponentBox>[]), colLeftWidth, 0.0);
    offsetGraphs(
      (group[14] ?? const <ComponentBox>[]),
      0.0,
      rowTopHeight + rowWeHeight + rowMidHeight,
    );
    offsetGraphs(
      (group[7] ?? const <ComponentBox>[]),
      colLeftWidth + colNsWidth + colMidWidth,
      0.0,
    );

    KVector componentSize = KVector();
    componentSize.x = <double>[
      colLeftWidth + colMidWidth + colNsWidth + colRightWidth,
      sizeWE.x,
      sizeNWE.x,
      sizeSWE.x,
    ].reduce(math.max);
    componentSize.y = <double>[
      rowTopHeight + rowMidHeight + rowWeHeight + rowBottomHeight,
      sizeNS.y,
      sizeWNS.y,
      sizeENS.y,
    ].reduce(math.max);

    return componentSize;
  }

  KVector placeComponentsHorizontally(
    List<ComponentBox> components,
    double spacing,
  ) {
    KVector size = KVector();

    for (final component in components) {
      offsetGraph(component, size.x, 0.0);

      size.x += component.size.x + spacing;
      size.y = math.max(size.y, component.size.y);
    }

    if (size.y > 0.0) {
      size.y += spacing;
    }

    return size;
  }

  KVector placeComponentsVertically(
    List<ComponentBox> components,
    double spacing,
  ) {
    KVector size = KVector();

    for (final component in components) {
      offsetGraph(component, 0.0, size.y);

      size.y += component.size.y + spacing;
      size.x = math.max(size.x, component.size.x);
    }

    if (size.x > 0.0) {
      size.x += spacing;
    }

    return size;
  }

  KVector placeComponentsInRows(List<ComponentBox> components, double spacing) {
    if (components.isEmpty) {
      return KVector();
    }

    double maxRowWidth = 0.0;
    double totalArea = 0.0;
    for (final component in components) {
      KVector componentSize = component.size;
      maxRowWidth = math.max(maxRowWidth, componentSize.x);
      totalArea += componentSize.x * componentSize.y;
    }

    maxRowWidth = math.max(
      maxRowWidth,
      f32(f32(math.sqrt(totalArea)) * f32(aspectRatio)),
    );

    double xpos = 0, ypos = 0, highestBox = 0, broadestRow = spacing;
    for (final graph in components) {
      KVector size = graph.size;

      if (xpos + size.x > maxRowWidth) {
        xpos = 0;
        ypos += highestBox + spacing;
        highestBox = 0;
      }

      offsetGraph(graph, xpos, ypos);

      broadestRow = math.max(broadestRow, xpos + size.x);
      highestBox = math.max(highestBox, size.y);

      xpos += size.x + spacing;
    }

    return KVector(broadestRow + spacing, ypos + highestBox + spacing);
  }

  KVector simpleRows(List<ComponentBox> components, double componentSpacing) {
    components.sort((a, b) {
      final priority = b.priority.compareTo(a.priority);
      if (priority != 0) return priority;
      final size = (a.size.x * a.size.y).compareTo(b.size.x * b.size.y);
      return size != 0 ? size : a.inputOrder.compareTo(b.inputOrder);
    });
    double maxRowWidth = 0.0;
    double totalArea = 0.0;
    for (final graph in components) {
      KVector size = graph.size;
      maxRowWidth = math.max(maxRowWidth, size.x);
      totalArea += size.x * size.y;
    }
    maxRowWidth = math.max(
      maxRowWidth,
      f32(f32(math.sqrt(totalArea)) * f32(aspectRatio)),
    );

    double xpos = 0, ypos = 0, highestBox = 0, broadestRow = componentSpacing;
    for (final graph in components) {
      KVector size = graph.size;
      if (xpos + size.x > maxRowWidth) {
        xpos = 0;
        ypos += highestBox + componentSpacing;
        highestBox = 0;
      }

      offsetGraph(graph, xpos, ypos);

      broadestRow = math.max(broadestRow, xpos + size.x);
      highestBox = math.max(highestBox, size.y);
      xpos += size.x + componentSpacing;
    }

    return KVector(broadestRow, ypos + highestBox);
  }

  KVector externalGroups(List<ComponentBox> boxes, double componentSpacing) {
    final groups = <Map<int, List<ComponentBox>>>[];
    for (final component in boxes) {
      final group = groups.firstWhere(
        (g) => canAdd(g, component),
        orElse: () {
          final g = <int, List<ComponentBox>>{};
          groups.add(g);
          return g;
        },
      );
      (group[component.sides] ??= []).add(component);
    }
    final offset = KVector();
    for (final group in groups) {
      KVector groupSize = placeComponents(group, componentSpacing);
      offsetGraphs(group.values.expand((values) => values), offset.x, offset.y);

      offset.x += groupSize.x;
      offset.y += groupSize.y;
    }

    return KVector(offset.x - componentSpacing, offset.y - componentSpacing);
  }
}
