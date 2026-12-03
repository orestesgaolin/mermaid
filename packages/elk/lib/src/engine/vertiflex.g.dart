// Generated from Eclipse ELK cd287dc28 (VertiFlex), copyright Kiel University and others.
// SPDX-License-Identifier: EPL-2.0
part of 'vertiflex.dart';

class _Placement {
  _Placement(
    this.layerDistance,
    this.spacingNodeNode,
    this.considerNodeModelOrder,
  );
  final double layerDistance, spacingNodeNode;
  final bool considerNodeModelOrder;
  double get nodeNodeSpacing => spacingNodeNode;
  void setYLevels(_Node node, double minHeight) {
    if (node.constraint != null) {
      minHeight = node.constraint!;
    }
    node.y = minHeight;
    double newMinHeight =
        minHeight +
        layerDistance +
        node.height +
        math.max(node.margins.bottom, nodeNodeSpacing);
    for (int i = 0; i < node.children.length; i++) {
      _Node child = node.children[i];
      setYLevels(child, newMinHeight);
    }
  }

  double outlineDistance(_Outline outline1, _Outline outline2) {
    _Outline changedOutline1 = _Outline(
      outline1.relativeX,
      (-100.0),
      _Outline(0.0, outline1.absoluteY, outline1.next),
    );
    _Outline changedOutline2 = _Outline(
      outline2.relativeX,
      (-100.0),
      _Outline(0.0, outline2.absoluteY, outline2.next),
    );

    double dist = changedOutline1.relativeX - changedOutline2.relativeX;

    _Outline? o1;
    _Outline? o2;
    double x1;
    double x2;
    double deltaX, deltaY;
    double newdist;

    o1 = changedOutline1;
    o2 = changedOutline2;
    x1 = o1.relativeX;
    x2 = o2.relativeX;
    while (o1 != null && o2 != null && !o2.isLast) {
      if (o2.next!.absoluteY > o1.absoluteY) {
        deltaX = o2.next!.relativeX;
        deltaY = o2.next!.absoluteY - o2.absoluteY;
        newdist = x1 - x2 - ((o1.absoluteY - o2.absoluteY) * deltaX) / deltaY;

        dist = math.max(dist, newdist);

        o1 = o1.next;
        if (o1 != null) {
          x1 += o1.relativeX;
        }
      } else {
        o2 = o2.next!;
        x2 += o2.relativeX;
      }
    }

    o1 = changedOutline1;
    o2 = changedOutline2;
    x1 = o1.relativeX;
    x2 = o2.relativeX;
    while (o2 != null && o1 != null && !o1.isLast) {
      if (o1.next!.absoluteY > o2.absoluteY) {
        deltaX = o1.next!.relativeX;
        deltaY = o1.next!.absoluteY - o1.absoluteY;
        newdist = x1 - x2 + ((o2.absoluteY - o1.absoluteY) * deltaX) / deltaY;

        dist = math.max(dist, newdist);

        o2 = o2.next;
        if (o2 != null) {
          x2 += o2.relativeX;
        }
      } else {
        o1 = o1.next!;
        x1 += o1.relativeX;
      }
    }

    return dist;
  }

  void recursiveStraightlinePlacement(_Node graph) {
    makeSimpleOutlines(graph);

    if (graph.children.isNotEmpty) {
      List<_Node> children = [];
      for (int i = 0; i < graph.children.length; i++) {
        _Node child = graph.children[i];
        recursiveStraightlinePlacement(child);
        children.add(child);
      }

      sortSubTrees(children);

      for (int i = 0; i < children.length - 1; i++) {
        bundleChildren(children[0], children[i], children[i + 1]);
      }

      int pos = 0;
      double maxDepth = 0.0;
      int maxDepthStartPos = 0;
      while (pos < children.length && children[pos].y >= maxDepth) {
        if (children[pos].y > maxDepth) {
          maxDepthStartPos = pos;
          maxDepth = children[pos].y;
        }
        pos += 1;
      }
      double moveRoot = 0.0;
      if (pos > 0) {
        moveRoot =
            (children[maxDepthStartPos].x +
                    children[pos - 1].x +
                    children[pos - 1].width) /
                2.0 -
            graph.x -
            graph.width / 2.0;
      }

      if (!graph.considerOrder) {
        double betterMoveRoot =
            (children[0].x +
                    children[children.length - 1].x +
                    children[children.length - 1].width -
                    graph.width) /
                2.0 -
            graph.x;
        double newMoveRoot;

        if (betterMoveRoot < moveRoot) {
          _Outline? rightOutline;
          double rightOutlineX, posX;
          for (int i = 0; i < maxDepthStartPos; i++) {
            for (int j = i + 1; j < maxDepthStartPos + 1; j++) {
              rightOutline = children[i].rightOutline;
              rightOutlineX = children[i].x + rightOutline.relativeX;
              posX = children[j].x + children[j].width / 2.0;
              while (rightOutline != null &&
                  rightOutline.absoluteY < maxDepth) {
                newMoveRoot =
                    posX -
                    graph.width / 2.0 +
                    (posX - rightOutlineX) *
                        ((graph.y + graph.height) - maxDepth) /
                        (maxDepth - rightOutline.absoluteY);
                betterMoveRoot = math.max(betterMoveRoot, newMoveRoot);

                rightOutline = rightOutline.next;
                if (rightOutline != null) {
                  rightOutlineX += rightOutline.relativeX;
                }
              }
            }
          }
          moveRoot = betterMoveRoot;
        }

        if (betterMoveRoot > moveRoot) {
          _Outline? leftOutline;
          double leftOutlineX, posX;
          for (int i = pos; i < children.length; i++) {
            for (int j = pos - 1; j < i; j++) {
              leftOutline = children[i].leftOutline;
              leftOutlineX = children[i].x + leftOutline.relativeX;
              posX = children[j].x + children[j].width / 2.0;
              while (leftOutline != null && leftOutline.absoluteY < maxDepth) {
                newMoveRoot =
                    posX -
                    graph.width / 2.0 +
                    (posX - leftOutlineX) *
                        ((graph.y + graph.height) - maxDepth) /
                        (maxDepth - leftOutline.absoluteY);
                betterMoveRoot = math.min(betterMoveRoot, newMoveRoot);

                leftOutline = leftOutline.next;
                if (leftOutline != null) {
                  leftOutlineX += leftOutline.relativeX;
                }
              }
            }
          }
          moveRoot = betterMoveRoot;
        }
      }

      for (final child in children) {
        child.x = child.x - moveRoot;
      }

      double newX;

      _Outline graphLeftOutline = graph.leftOutline;
      _Outline leftChildOutline = children[0].leftOutline;

      newX =
          children[0].x +
          leftChildOutline.relativeX -
          graphLeftOutline.relativeX;
      graphLeftOutline.next!.next!.next!.next = _Outline(
        newX,
        leftChildOutline.absoluteY,
        leftChildOutline.next,
      );

      _Outline graphRightOutline = graph.rightOutline;
      _Outline rightChildOutline = children[children.length - 1].rightOutline;

      newX =
          children[children.length - 1].x +
          rightChildOutline.relativeX -
          graphRightOutline.relativeX;
      graphRightOutline.next!.next!.next!.next = _Outline(
        newX,
        rightChildOutline.absoluteY,
        rightChildOutline.next,
      );

      for (final child in children) {
        graph.outlineMaxDepth = math.max(
          graph.outlineMaxDepth,
          child.outlineMaxDepth,
        );
        graph.minX = math.min(graph.minX, child.x + child.minX);
        graph.maxX = math.max(graph.maxX, child.x + child.maxX);
      }
      graph.maxY = graph.outlineMaxDepth;
    }
  }

  void recursiveBentlinePlacement(_Node graph) {
    makeSimpleOutlines(graph);

    if (graph.children.isNotEmpty) {
      List<_Node> children = [];
      for (int i = 0; i < graph.children.length; i++) {
        _Node child = graph.children[i];
        recursiveBentlinePlacement(child);
        children.add(child);
      }

      int childrenSize = children.length;

      for (int i = 0; i < children.length - 1; i++) {
        bundleChildren(children[0], children[i], children[i + 1]);
      }

      double moveRoot =
          (children[0].x +
                  children[0].width / 2.0 +
                  children[children.length - 1].x +
                  children[children.length - 1].width / 2.0 -
                  graph.width) /
              2.0 -
          graph.x;

      for (final child in children) {
        child.x = child.x - moveRoot;
        child.edgeBendHeight = child.leftOutline.absoluteY;
      }

      int i = 0;
      while (i < childrenSize - 1 &&
          children[i].x +
                  children[i].width +
                  children[i].margins.right -
                  graph.width / 2.0 <=
              0.0) {
        i++;
      }

      double globalBendHeight = children[i].edgeBendHeight;
      for (int a = 0; a < childrenSize; a++) {
        if (globalBendHeight < children[a].edgeBendHeight) {
          children[a].edgeBendHeight = globalBendHeight;
        } else {
          globalBendHeight = children[a].edgeBendHeight;
        }
      }

      i = childrenSize - 1;
      while (i > 0 &&
          children[i].x - children[i].margins.left - graph.width / 2.0 >= 0.0) {
        i--;
      }

      if (i < childrenSize) {
        for (int a = i; a >= 0; a--) {
          if (globalBendHeight < children[a].edgeBendHeight) {
            children[a].edgeBendHeight = globalBendHeight;
          } else {
            globalBendHeight = children[a].edgeBendHeight;
          }
        }
      }

      double newX;
      _Outline newOutlinepart;

      _Outline leftChildOutline = children[0].leftOutline;
      _Outline graphLeftOutline = graph.leftOutline;

      newX =
          children[0].x +
          leftChildOutline.relativeX -
          graphLeftOutline.relativeX;
      newOutlinepart = _Outline(
        0.0,
        leftChildOutline.absoluteY,
        leftChildOutline.next,
      );
      graphLeftOutline.next!.next!.next!.next = _Outline(
        newX,
        children[0].edgeBendHeight,
        newOutlinepart,
      );

      _Outline graphRightOutline = graph.rightOutline;
      _Outline rightChildOutline = children[childrenSize - 1].rightOutline;

      newX =
          children[childrenSize - 1].x +
          rightChildOutline.relativeX -
          graphRightOutline.relativeX;
      newOutlinepart = _Outline(
        0.0,
        rightChildOutline.absoluteY,
        rightChildOutline.next,
      );
      graphRightOutline.next!.next!.next!.next = _Outline(
        newX,
        children[childrenSize - 1].edgeBendHeight,
        newOutlinepart,
      );

      for (final child in children) {
        graph.outlineMaxDepth = math.max(
          graph.outlineMaxDepth,
          child.outlineMaxDepth,
        );
        graph.minX = math.min(graph.minX, child.x + child.minX);
        graph.maxX = math.max(graph.maxX, child.x + child.maxX);
      }
      graph.maxY = graph.outlineMaxDepth;
    }
  }

  void sortSubTrees(List<_Node> children) {
    _sort(children, false);

    List<_Node> a = [];
    List<_Node> b = [];

    if (considerNodeModelOrder) {
      splitNodesWithModelOrder(children, a, b);
    } else {
      a.add(children[children.length - 1]);
      double widthA = 0.0, widthB = 0.0;
      for (int i = 1; i < children.length; i++) {
        if (widthA <= widthB) {
          a.add(children[children.length - 1 - i]);
          widthA += children[children.length - 1 - i].width;
        } else {
          b.add(children[children.length - 1 - i]);
          widthB += children[children.length - 1 - i].width;
        }
      }
      a = a.reversed.toList();
    }

    _sort(b, true);
    a.addAll(b);
    for (int i = 0; i < children.length; i++) {
      children[i] = a[i];
    }
  }

  void splitNodesWithModelOrder(
    List<_Node> original,
    List<_Node> left,
    List<_Node> right,
  ) {
    if (original.isEmpty) {
      return;
    }
    if (original.length == 1) {
      left.add(original[0]);
    }
    if (original.length == 2) {
      _Node first = original[0];
      _Node second = original[1];

      if (first.nodeModelOrder > second.nodeModelOrder) {
        left.add(second);
        right.add(first);
      } else {
        left.add(first);
        right.add(second);
      }
    }

    List<_Node> currentGroup = [];
    final widthLeftRight = [0.0, 0.0];
    widthLeftRight[0] = 0.0;
    widthLeftRight[1] = 0.0;
    _Node current = original[0];
    currentGroup.add(current);
    for (int i = 1; i < original.length; i++) {
      _Node next = original[i];
      if (current.y.compareTo(next.y) == 0) {
        currentGroup.add(next);
      } else {
        int finalIndexOfLeft = splitGroup(currentGroup, widthLeftRight);
        left.addAll(currentGroup.sublist(0, finalIndexOfLeft + 1));
        right.addAll(
          currentGroup.sublist(finalIndexOfLeft + 1, currentGroup.length),
        );

        currentGroup = [];
        currentGroup.add(next);
      }
      current = next;

      if (i == original.length - 1) {
        int finalIndexOfLeft = splitGroup(currentGroup, widthLeftRight);
        left.addAll(currentGroup.sublist(0, finalIndexOfLeft + 1));
        right.addAll(
          currentGroup.sublist(finalIndexOfLeft + 1, currentGroup.length),
        );
      }
    }
  }

  int splitGroup(List<_Node> group, List<double> widthLeftRight) {
    if (group.length == 1) {
      return 0;
    } else {
      double widthLeft = widthLeftRight[0];
      double widthRight = widthLeftRight[1];

      double totalNewWidth = 0;
      for (final node in group) {
        totalNewWidth += node.width;
      }

      double desiredLeft = (totalNewWidth - widthLeft + widthRight) / 2;

      int i = 0;
      double newLeftWidth = 0;
      while (desiredLeft < newLeftWidth && i < group.length - 1) {
        newLeftWidth += group[i].width;
        i++;
      }

      double exceed = newLeftWidth - desiredLeft;
      double under = desiredLeft - (newLeftWidth - group[i].width);

      int resultIndex;
      if (exceed > under) {
        resultIndex = i;
      } else {
        resultIndex = i - 1;
      }

      widthLeftRight[0] = widthLeft + exceed;
      double newRightWidth = 0;
      for (int j = resultIndex + 1; j < group.length; j++) {
        newRightWidth += group[j].width;
      }
      widthLeftRight[1] = widthRight + newRightWidth;

      return resultIndex;
    }
  }

  void makeSimpleOutlines(_Node graph) {
    final margins = graph.margins;

    _Outline endpart;
    endpart = _Outline(
      0.0,
      graph.y + graph.height + margins.bottom + spacingNodeNode / 2,
      _Outline(
        graph.width / 2.0,
        graph.y + graph.height + margins.bottom + spacingNodeNode / 2,
        null,
      ),
    );

    graph.leftOutline = _Outline(
      (-margins.left - spacingNodeNode / 2) + graph.width / 2.0,
      graph.y - margins.top - spacingNodeNode / 2,
      _Outline(-graph.width / 2.0, graph.y - margins.top, endpart),
    );

    endpart = _Outline(
      0.0,
      graph.y + graph.height + margins.bottom,
      _Outline(
        -graph.width / 2.0,
        graph.y + graph.height + margins.bottom + spacingNodeNode / 2,
        null,
      ),
    );

    graph.rightOutline = _Outline(
      graph.width / 2.0 + margins.right + spacingNodeNode / 2,
      graph.y - margins.top,
      _Outline(
        graph.width / 2.0,
        graph.y - margins.top - spacingNodeNode / 2,
        endpart,
      ),
    );

    graph.minX = graph.x - margins.left;
    graph.maxX = graph.x + margins.right + graph.width;
    graph.minY = graph.y - margins.top;
    graph.maxY = graph.y + margins.bottom + graph.height;
    graph.outlineMaxDepth = graph.leftOutline.next!.next!.absoluteY;
  }

  void bundleChildren(_Node leftSubtree, _Node a, _Node b) {
    double deltaX, deltaY, change;

    double dist = outlineDistance(a.rightOutline, b.leftOutline);
    b.x = a.x + dist;

    if (leftSubtree.outlineMaxDepth < b.outlineMaxDepth) {
      _Outline lastL = leftSubtree.leftOutline;
      double lAbsX = lastL.relativeX + leftSubtree.x;

      while (!lastL.isLast) {
        lastL = lastL.next!;
        lAbsX += lastL.relativeX;
      }

      _Outline bItterator = _Outline(
        b.leftOutline.relativeX,
        (-100.0),
        b.leftOutline.next,
      );
      double rAbsX = bItterator.relativeX + b.x;
      while (bItterator.next!.absoluteY <= lastL.absoluteY) {
        bItterator = bItterator.next!;
        rAbsX += bItterator.relativeX;
      }

      deltaX = bItterator.next!.relativeX;
      deltaY = bItterator.next!.absoluteY - bItterator.absoluteY;
      change = ((lastL.absoluteY - bItterator.absoluteY) * deltaX) / deltaY;

      double newX = -lAbsX + rAbsX + change;
      _Outline newNext = _Outline(
        bItterator.next!.relativeX - change,
        bItterator.next!.absoluteY,
        bItterator.next!.next,
      );
      lastL.next = _Outline(newX, lastL.absoluteY, newNext);

      leftSubtree.outlineMaxDepth = b.outlineMaxDepth;
    }

    if (b.outlineMaxDepth < a.outlineMaxDepth) {
      _Outline lastB = b.rightOutline;
      double rAbsX = lastB.relativeX + b.x;

      while (!lastB.isLast) {
        lastB = lastB.next!;
        rAbsX += lastB.relativeX;
      }

      _Outline aItterator = _Outline(
        a.rightOutline.relativeX,
        (-100.0),
        a.rightOutline.next,
      );
      double aAbsX = aItterator.relativeX + a.x;
      while (aItterator.next!.absoluteY <= lastB.absoluteY) {
        aItterator = aItterator.next!;
        aAbsX += aItterator.relativeX;
      }

      deltaX = aItterator.next!.relativeX;
      deltaY = aItterator.next!.absoluteY - aItterator.absoluteY;
      change = ((lastB.absoluteY - aItterator.absoluteY) * deltaX) / deltaY;

      double newX = aAbsX - rAbsX + change;
      _Outline newNext = _Outline(
        aItterator.next!.relativeX - change,
        aItterator.next!.absoluteY,
        aItterator.next!.next,
      );
      lastB.next = _Outline(newX, lastB.absoluteY, newNext);

      b.outlineMaxDepth = a.outlineMaxDepth;
    }
  }

  double findMinimalX(_Node tree) {
    int numOfChildren = tree.children.length;
    if (numOfChildren == 0) {
      return tree.x;
    } else {
      double minSubtreeX = 0.0;
      double testX = 0.0;
      for (int i = 0; i < numOfChildren; i++) {
        testX = findMinimalX(tree.children[i]);
        minSubtreeX = (testX < minSubtreeX) ? testX : minSubtreeX;
      }
      return minSubtreeX + tree.x;
    }
  }

  void absoluteTreeCoords(_Node tree) {
    int numOfChildren = tree.children.length;
    if (numOfChildren > 0) {
      _Node child;
      for (int i = 0; i < numOfChildren; i++) {
        child = tree.children[i];
        child.x = child.x + tree.x;
        absoluteTreeCoords(child);
      }
    }
  }
}
