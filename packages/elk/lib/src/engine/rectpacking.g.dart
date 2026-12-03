// Generated from Eclipse ELK cd287dc28. Do not edit.
// SPDX-License-Identifier: EPL-2.0
// ignore_for_file: unnecessary_this, prefer_initializing_formals, prefer_is_empty, prefer_is_not_empty, empty_constructor_bodies
part of 'rectpacking.dart';

double _scaleMeasure(double width, double height, double dar) {
  return math.min(dar / width, 1 / height);
}

double _calculateAreaLPR(
  ElkPoint prev,
  ElkNode last,
  ElkNode node,
  ElkPoint origin,
) {
  double lastPlacedBottomBorder = prev.y + last.height;
  double toPlaceBottomBorder = origin.y + node.height;
  double maxYLPR = math.max(lastPlacedBottomBorder, toPlaceBottomBorder);
  double heightLPR = maxYLPR - math.min(prev.y, origin.y);
  double widthLPR = origin.x + node.width - prev.x;
  return widthLPR * heightLPR;
}

double _calculateAreaLPB(
  ElkPoint prev,
  ElkNode last,
  ElkNode node,
  ElkPoint origin,
) {
  double lastPlacedRightBorder = prev.x + last.width;
  double toPlaceRightBorder = origin.x + node.width;
  double maxXLPB = math.max(lastPlacedRightBorder, toPlaceRightBorder);
  double widthLPB = maxXLPB - math.min(prev.x, origin.x);
  double heightLPB = origin.y + node.height - prev.y;
  return widthLPB * heightLPB;
}

class _BlockRow {
  double x = 0;
  double y = 0;
  double width = 0;
  double height = 0;
  double nodeNodeSpacing = 0;
  List<_PackingRect> rects = [];
  _BlockRow(double x, double y, double nodeNodeSpacing) {
    this.x = x;
    this.y = y;
    this.nodeNodeSpacing = nodeNodeSpacing;
  }
  bool addRectangle(_PackingRect rect) {
    rect.setX(x + width + (this.rects.isEmpty ? 0 : nodeNodeSpacing));
    rect.setY(y);
    this.height = math.max(this.height, rect.getHeight());
    this.width += rect.getWidth() + (this.rects.isEmpty ? 0 : nodeNodeSpacing);
    this.rects.add(rect);
    return true;
  }

  void removeRectangle(_PackingRect rect, bool update) {
    rects.remove(rect);
    if (update) {
      updateRow();
    }
  }

  void updateRow() {
    double width = 0;
    double height = 0;
    for (final rect in rects) {
      rect.setX(x + width);
      rect.setY(this.y);
      width += rect.getWidth() + nodeNodeSpacing;
      height = math.max(height, rect.getHeight() + nodeNodeSpacing);
    }
    this.width = width - nodeNodeSpacing;
    this.height = height - nodeNodeSpacing;
  }

  void expand(double widthForRow, double additionalHeightForRow, int index) {
    double additionalWidthForRect =
        (widthForRow - this.width) / this.rects.length;
    int i = 0;
    this.height += additionalHeightForRow;
    this.width = widthForRow;
    for (final rect in rects) {
      rect.setX(rect.getX() + i * additionalWidthForRect);
      rect.setY(rect.getY() + index * additionalHeightForRow);
      rect.setWidth(rect.getWidth() + additionalWidthForRect);
      rect.setHeight(this.height);
      i++;
    }
  }

  double getY() {
    return y;
  }

  void setY(double y) {
    this.y = y;
  }

  double getWidth() {
    return width;
  }

  double getHeight() {
    return height;
  }

  List<_PackingRect> getNodes() {
    return rects;
  }

  double getX() {
    return x;
  }

  void setX(double x) {
    this.x = x;
  }
}

class _Block {
  double smallestRectWidth = double.infinity;
  double minWidth = 0;
  double width = 0;
  double minHeight = 0;
  double smallestRectHeight = double.infinity;
  double averageHeight = 0;
  double maxHeight = 0;
  double height = 0;
  List<_PackingRect> children = <_PackingRect>[];
  List<_BlockRow> rows = <_BlockRow>[];
  double x = 0;
  double y = 0;
  late _RectRow parentRow;
  late _BlockStack stack;
  double nodeNodeSpacing = 0;
  bool fixed = false;
  bool positionFixed = false;
  _Block(
    double xCoord,
    double yCoord,
    _RectRow parentRow,
    double nodeNodeSpacing,
  ) {
    this.nodeNodeSpacing = nodeNodeSpacing;
    this.parentRow = parentRow;
    this.x = xCoord;
    this.y = yCoord;
    this.width = 0;
    this.height = 0;
  }
  void addChild(_PackingRect rect) {
    if (rows.isEmpty) {
      rows.add(_BlockRow(this.x, this.y, nodeNodeSpacing));
    }
    this.children.add(rect);
    this.rows[rows.length - 1].addRectangle(rect);
    adjustSizeAdd(rect);
  }

  void addChildInNewRow(_PackingRect rect) {
    this.children.add(rect);
    _BlockRow lastRow = getLastRow();
    rows.add(
      _BlockRow(
        this.x,
        lastRow.getY() + lastRow.getHeight() + nodeNodeSpacing,
        nodeNodeSpacing,
      ),
    );
    getLastRow().addRectangle(rect);
    adjustSizeAdd(rect);
  }

  void removeChild(_PackingRect rect) {
    this.children.remove(rect);
    for (final row in rows) {
      if (row.getNodes().contains(rect)) {
        row.removeRectangle(rect, true);
        if (row.getNodes().isEmpty) {
          rows.remove(row);
        }
        break;
      }
    }
    adjustSizeAfterRemove();
  }

  void setLocation(double xCoord, double yCoord) {
    adjustChildrensXandY(xCoord - this.x, yCoord - this.y);
    for (final row in rows) {
      row.setX(row.getX() + xCoord - this.x);
      row.setY(row.getY() + yCoord - this.y);
    }
    this.x = xCoord;
    this.y = yCoord;
  }

  void adjustChildrensXandY(double xChange, double yChange) {
    for (final rect in this.children) {
      rect.setLocation(rect.getX() + xChange, rect.getY() + yChange);
    }
  }

  void adjustSizeAdd(_PackingRect rect) {
    double widthOflastRow = getLastRow().getWidth();
    this.smallestRectWidth = math.min(smallestRectWidth, rect.getWidth());
    this.width = math.max(width, widthOflastRow);
    this.minWidth = math.max(
      minWidth,
      rect.getWidth() + (this.children.length == 1 ? 0 : nodeNodeSpacing),
    );
    this.smallestRectHeight = math.min(smallestRectHeight, rect.getHeight());
    this.maxHeight +=
        rect.getHeight() + (this.children.length == 1 ? 0 : nodeNodeSpacing);
    this.minHeight = math.max(minHeight, rect.getHeight());
    double totalHeight = rows.length > 0
        ? (rows.length - 1) * nodeNodeSpacing
        : 0;
    for (final row in rows) {
      totalHeight += row.getHeight();
    }
    this.height = totalHeight;
    this.averageHeight =
        maxHeight / this.children.length -
        nodeNodeSpacing * ((this.children.length - 1) / (this.children.length));
    this.parentRow.notifyAboutNodeChange();
  }

  double getWidthForTargetHeight(double height) {
    if (this.maxHeight <= height) {
      return this.minWidth;
    }
    if (fits(this.minWidth, height, false)) {
      return this.minWidth;
    }
    double upperBound = this.width;
    double lowerBound = this.minWidth;
    double viableWidth = this.width;
    double newWidth = (upperBound - lowerBound) / 2 + lowerBound;
    while (lowerBound + 1 < upperBound) {
      if (fits(newWidth, height, false)) {
        viableWidth = newWidth;
        upperBound = newWidth;
      } else {
        lowerBound = newWidth;
      }
      newWidth = (upperBound - lowerBound) / 2 + lowerBound;
    }
    return viableWidth;
  }

  double getHeightForTargetWidth(double width) {
    ({double width, double height}) bounds = packRows(width, false);
    return bounds.height;
  }

  ({double width, double height}) packRows(double width, bool placeRects) {
    double currentX = 0;
    double currentY = this.y;
    double currentWidth = 0;
    double currentHeight = 0;
    double maxHeightInRow = 0;
    double widthInRow = 0;
    int row = 0;
    if (placeRects) {
      rows.clear();
      rows.add(_BlockRow(this.x, this.y, nodeNodeSpacing));
    }
    int index = 0;
    for (final rect in children) {
      if (currentX + rect.getWidth() + (index > 0 ? nodeNodeSpacing : 0) >
              width &&
          maxHeightInRow > 0) {
        currentX = 0;
        currentY += maxHeightInRow + nodeNodeSpacing;
        currentWidth = math.max(currentWidth, widthInRow);
        currentHeight += maxHeightInRow + nodeNodeSpacing;
        maxHeightInRow = 0;
        widthInRow = 0;
        if (placeRects) {
          row++;
          rows.add(_BlockRow(this.x, currentY, nodeNodeSpacing));
        }
        index = 0;
      }
      widthInRow += rect.getWidth() + (index > 0 ? nodeNodeSpacing : 0);
      maxHeightInRow = math.max(maxHeightInRow, rect.getHeight());
      if (placeRects) {
        rows[row].addRectangle(rect);
      }
      currentX += rect.getWidth() + (index > 0 ? nodeNodeSpacing : 0);
      index++;
    }
    currentWidth = math.max(currentWidth, widthInRow);
    currentHeight += maxHeightInRow;
    if (placeRects) {
      this.width = currentWidth;
      this.height = currentHeight;
      this.parentRow.notifyAboutNodeChange();
    }
    return (width: currentWidth, height: currentHeight);
  }

  bool fits(double width, double height, bool placeRects) {
    ({double width, double height}) bounds = packRows(width, placeRects);
    return bounds.width <= width && bounds.height <= height;
  }

  bool placeInBounds(double width, double height) {
    return fits(width, height, true);
  }

  bool placeRectsIn(double width) {
    double oldWidth = this.width;
    double oldHeight = this.height;
    ({double width, double height}) bounds = packRows(width, true);
    return bounds.width != oldWidth || bounds.height != oldHeight;
  }

  void adjustSizeAfterRemove() {
    double newWidth = 0;
    double newHeight = 0;
    List<_BlockRow> rowsToDelete = [];
    int index = 0;
    for (final row in this.rows) {
      if (row.getNodes().isEmpty) {
        rowsToDelete.add(row);
      } else {
        newWidth = math.max(newWidth, row.getWidth());
        newHeight += row.getHeight() + (index > 0 ? nodeNodeSpacing : 0);
      }
      index++;
    }
    rows.removeWhere(rowsToDelete.contains);
    this.height = newHeight;
    this.width = newWidth;
    this.minWidth = 0;
    this.minHeight = 0;
    this.maxHeight = 0;
    this.smallestRectHeight = double.infinity;
    this.smallestRectWidth = double.infinity;
    for (final rect in children) {
      this.smallestRectWidth = math.min(smallestRectWidth, rect.getWidth());
      this.minWidth = math.max(minWidth, rect.getWidth());
      this.minHeight = math.max(minHeight, rect.getHeight());
      this.smallestRectHeight = math.min(smallestRectHeight, rect.getHeight());
      this.maxHeight += rect.getHeight() + nodeNodeSpacing;
    }
    this.averageHeight =
        maxHeight / this.children.length -
        nodeNodeSpacing * ((this.children.length - 1) / (this.children.length));
    this.parentRow.notifyAboutNodeChange();
  }

  void expand(double additionalWidthPerBlock, double additionalHeightForBlock) {
    double widthForRow = this.width + additionalWidthPerBlock;
    this.width += additionalWidthPerBlock;
    this.height += additionalHeightForBlock;
    double additionalHeightForRow = additionalHeightForBlock / this.rows.length;
    int index = 0;
    for (final row in rows) {
      row.expand(widthForRow, additionalHeightForRow, index);
      index++;
    }
  }

  double getWidth() {
    return width;
  }

  void setWidth(double width) {
    this.width = width;
  }

  double getHeight() {
    return height;
  }

  void setHeight(double height) {
    this.height = height;
  }

  List<_PackingRect> getChildren() {
    return children;
  }

  double getX() {
    return x;
  }

  double getY() {
    return y;
  }

  _RectRow getParentRow() {
    return parentRow;
  }

  void setParentRow(_RectRow parentRow) {
    this.parentRow = parentRow;
  }

  double getMinWidth() {
    return minWidth;
  }

  double getMinHeight() {
    return minHeight;
  }

  double getMaxHeight() {
    return maxHeight;
  }

  double getSmallestRectHeight() {
    return smallestRectHeight;
  }

  double getAverageHeight() {
    return averageHeight;
  }

  bool isFixed() {
    return fixed;
  }

  void setFixed(bool fixed) {
    this.fixed = fixed;
  }

  bool isPositionFixed() {
    return positionFixed;
  }

  void setPositionFixed(bool positionFixed) {
    this.positionFixed = positionFixed;
  }

  List<_BlockRow> getRows() {
    return rows;
  }

  double getLastRowNewX() {
    _BlockRow lastRow = getLastRow();
    return lastRow.getX() + lastRow.getWidth();
  }

  double getLastRowY() {
    _BlockRow lastRow = getLastRow();
    return lastRow.getY();
  }

  _BlockRow getLastRow() {
    return this.rows[rows.length - 1];
  }

  _BlockStack getStack() {
    return stack;
  }

  void setStack(_BlockStack stack) {
    this.stack = stack;
  }

  void resetBlock() {
    adjustSizeAfterRemove();
  }
}

class _RectRow {
  double height = 0;
  double width = 0;
  double y = 0;
  double nodeNodeSpacing = 0;
  List<_Block> children = <_Block>[];
  List<_BlockStack> stacks = <_BlockStack>[];

  _RectRow(double y, double nodeNodeSpacing) {
    this.y = y;
    this.nodeNodeSpacing = nodeNodeSpacing;
  }
  void notifyAboutNodeChange() {
    double totalStackWidth = 0;
    double newMaxHeight = double.negativeInfinity;
    int index = 0;
    for (final child in this.children) {
      totalStackWidth += child.getWidth() + (index > 0 ? nodeNodeSpacing : 0);
      newMaxHeight = math.max(newMaxHeight, child.getHeight());
      index++;
    }
    this.width = totalStackWidth;
    this.height = newMaxHeight;
  }

  void expand(double width, double additionalHeight) {
    double additionalWidth = width - this.width;
    double additionalWidthPerStack = additionalWidth / stacks.length;
    int index = 0;
    for (final stack in stacks) {
      double additionalHeightForStack =
          this.getHeight() - stack.getHeight() + additionalHeight;
      stack.setLocation(
        stack.getX() + index * additionalWidthPerStack,
        stack.getY(),
      );
      stack.expand(additionalWidthPerStack, additionalHeightForStack);
      index++;
    }
  }

  _Block getFirstBlock() {
    return this.children[0];
  }

  _Block getLastBlock() {
    return this.children[this.children.length - 1];
  }

  int getNumberOfAssignedBlocks() {
    return this.children.length;
  }

  void addBlock(_Block block) {
    this.height = math.max(this.height, block.getHeight());
    this.width +=
        block.getWidth() + (this.children.isEmpty ? 0 : nodeNodeSpacing);
    this.children.add(block);
  }

  void removeBlock(_Block block) {
    this.children.remove(block);
    this.width -=
        block.getWidth() + (this.children.isEmpty ? 0 : nodeNodeSpacing);
    double newMaxHeight = double.minPositive;
    for (final child in this.children) {
      newMaxHeight = math.max(newMaxHeight, child.getHeight());
    }
    this.height = newMaxHeight;
  }

  double getHeight() {
    return height;
  }

  void setHeight(double height) {
    this.height = height;
  }

  double getWidth() {
    return width;
  }

  void setWidth(double width) {
    this.width = width;
  }

  double getY() {
    return y;
  }

  void setY(double y) {
    double yChange = y - this.y;
    for (final stack in stacks) {
      stack.setLocation(stack.getX(), stack.getY() + yChange);
    }
    this.y = y;
  }

  List<_Block> getChildren() {
    return children;
  }

  List<_BlockStack> getStacks() {
    return stacks;
  }

  void resetStacks() {
    this.stacks = <_BlockStack>[];
  }
}

class _BlockStack {
  late List<_Block> blocks;
  double x = 0;
  double y = 0;
  double width = 0;
  double height = 0;
  double nodeNodeSpacing = 0;
  _BlockStack(double x, double y, double nodeNodeSpacing) {
    blocks = [];
    this.x = x;
    this.y = y;
    this.nodeNodeSpacing = nodeNodeSpacing;
  }
  void addBlock(_Block block) {
    block.setStack(this);
    this.width = math.max(this.width, block.getWidth());
    this.height +=
        block.getHeight() + (this.blocks.isEmpty ? 0 : nodeNodeSpacing);
    blocks.add(block);
  }

  void updateDimension() {
    double height = 0;
    double width = 0;
    int index = 0;
    for (final block in blocks) {
      width = math.max(width, block.getWidth());
      height += block.getHeight() + (index > 0 ? nodeNodeSpacing : 0);
      index++;
    }
    this.height = height;
    this.width = width;
  }

  void setLocation(double x, double y) {
    double xDiff = x - this.x;
    double yDiff = y - this.y;
    for (final block in blocks) {
      block.setLocation(block.getX() + xDiff, block.getY() + yDiff);
    }
    this.x = x;
    this.y = y;
  }

  double getWidthForFixedHeight(double height) {
    if (blocks.length == 1) {
      return blocks[0].getWidthForTargetHeight(height);
    }
    double minWidth = getMinimumWidth();
    double totalHeight = 0;
    double upperBound = this.width;
    double lowerBound = minWidth;
    double viableWidth = this.width;
    double newWidth = (upperBound - lowerBound) / 2 + lowerBound;
    while (lowerBound + 1 < upperBound) {
      totalHeight = 0;
      for (final block in blocks) {
        totalHeight += block.getHeightForTargetWidth(newWidth);
      }
      if (totalHeight < height) {
        viableWidth = newWidth;
        upperBound = newWidth;
      } else {
        lowerBound = newWidth;
      }
      newWidth = (upperBound - lowerBound) / 2 + lowerBound;
    }
    return viableWidth;
  }

  void placeRectsIn(double targetWidth) {
    double currentY = this.getY();
    double currentHeight = 0;
    double currentWidth = 0;
    for (final block in blocks) {
      block.setLocation(this.x, currentY);
      block.placeRectsIn(targetWidth);
      currentWidth = math.max(currentWidth, block.getWidth());
      currentY += block.getHeight() + nodeNodeSpacing;
      currentHeight = currentY;
    }
    this.width = currentWidth;
    this.height = currentHeight;
  }

  void expand(double additionalWidth, double additionalHeight) {
    int index = 0;
    double additionalHeightPerBlock = additionalHeight / blocks.length;
    for (final block in blocks) {
      block.setLocation(
        block.getX(),
        block.getY() + index * additionalHeightPerBlock,
      );
      block.expand(
        this.getWidth() - block.getWidth() + additionalWidth,
        additionalHeightPerBlock,
      );
      index++;
    }
  }

  double getMinimumWidth() {
    double minWidth = 0;
    for (final block in blocks) {
      minWidth = math.max(minWidth, block.getMinWidth());
    }
    return minWidth;
  }

  List<_Block> getBlocks() {
    return blocks;
  }

  double getX() {
    return x;
  }

  double getY() {
    return y;
  }

  double getWidth() {
    return width;
  }

  void setWidth(double width) {
    this.width = width;
  }

  double getHeight() {
    return height;
  }

  void setHeight(double height) {
    this.height = height;
  }
}

class _InitialPlacement {
  _InitialPlacement() {}
  static List<_RectRow> place(
    List<_PackingRect> rectangles,
    double boundingWidth,
    double nodeNodeSpacing,
  ) {
    List<_RectRow> rows = <_RectRow>[];
    _RectRow row = _RectRow(0, nodeNodeSpacing);
    double drawingHeight = 0;
    row.addBlock(_Block(0, 0, row, nodeNodeSpacing));
    double currentWidth = 0;
    for (final rect in rectangles) {
      _Block block = row.getLastBlock();
      double potentialRowWidth =
          currentWidth +
          rect.getWidth() +
          (row.getChildren()[0].getChildren().isEmpty ? 0 : nodeNodeSpacing);
      if (potentialRowWidth > boundingWidth || rect.inNewRow) {
        currentWidth = 0;
        drawingHeight += row.getHeight() + nodeNodeSpacing;
        rows.add(row);
        row = _RectRow(drawingHeight, nodeNodeSpacing);
        block = _Block(0, row.getY(), row, nodeNodeSpacing);
        row.addBlock(block);
        currentWidth = 0;
      }
      if (block.getChildren().isEmpty ||
          !rect.reevaluate && isSimilarHeight(block, rect, nodeNodeSpacing)) {
        block.addChild(rect);
      } else {
        _Block newBlock = _Block(
          block.getX() + block.getWidth() + nodeNodeSpacing,
          row.getY(),
          row,
          nodeNodeSpacing,
        );
        row.addBlock(newBlock);
        newBlock.addChild(rect);
      }
      currentWidth = rect.getX() + rect.getWidth();
    }
    rows.add(row);
    return rows;
  }

  static bool placeRectInBlock(
    _RectRow row,
    _Block block,
    _PackingRect rect,
    double boundingWidth,
    double nodeNodeSpacing,
  ) {
    if (isSimilarHeight(block, rect, nodeNodeSpacing)) {
      if (block.getLastRowNewX() + rect.getWidth() + nodeNodeSpacing <=
              boundingWidth &&
          (block.getLastRowY() - row.getY() + rect.getHeight() <=
                  row.getHeight() ||
              row.getChildren().length == 1)) {
        block.addChild(rect);
        return true;
      } else if (block.getX() + rect.getWidth() <= boundingWidth &&
          (block.getY() +
                  block.getHeight() +
                  rect.getHeight() +
                  nodeNodeSpacing <=
              row.getY() + row.getHeight())) {
        block.addChildInNewRow(rect);
        return true;
      }
    }
    return false;
  }

  static bool isSimilarHeight(
    _Block block,
    _PackingRect rect,
    double nodeNodeSpacing,
  ) {
    if (rect.getHeight() >= block.getSmallestRectHeight() &&
        rect.getHeight() <= block.getMinHeight()) {
      return true;
    } else {
      return block.getAverageHeight() * 0.5 <= rect.getHeight() &&
          block.getAverageHeight() * 1.5 >= rect.getHeight();
    }
  }
}

class _Compaction {
  _Compaction() {}
  static (bool, bool) compact(
    int rowIdx,
    List<_RectRow> rows,
    double boundingWidth,
    double nodeNodeSpacing,
    bool rowHeightReevaluation,
  ) {
    bool somethingWasChanged = false;
    bool compactRowAgain = false;
    int nextRowIndex = rowIdx + 1;
    _RectRow row = rows[rowIdx];
    List<_Block> blocks = row.getChildren();
    _BlockStack? currentStack;
    for (
      int blockId = 0;
      blockId < row.getNumberOfAssignedBlocks();
      blockId++
    ) {
      _Block block = blocks[blockId];
      if (block.isFixed()) {
        continue;
      }
      if (block.getChildren().isEmpty) {
        row.removeBlock(block);
        blockId--;
        somethingWasChanged = true;
        continue;
      }
      if (!block.isPositionFixed()) {
        if (currentStack != null) {
          currentStack.updateDimension();
        }
        currentStack = _BlockStack(
          currentStack == null
              ? 0
              : currentStack.getX() + currentStack.getWidth() + nodeNodeSpacing,
          row.getY(),
          nodeNodeSpacing,
        );
        block.setLocation(
          currentStack.getX() + currentStack.getWidth(),
          row.getY(),
        );
        row.getStacks().add(currentStack);
        currentStack.addBlock(block);
        block.setPositionFixed(true);
      }
      _Block? nextBlock;
      nextBlock = getNextBlock(rows, row, blockId, nextRowIndex);
      bool wasFromNextRow = false;
      if (nextBlock != null) {
        wasFromNextRow = nextBlock.getParentRow() != row;
      }
      if (nextBlock != null) {
        if (!nextBlock.getChildren().isEmpty &&
            !nextBlock.getChildren()[0].inNewRow) {
          useRowWidth(block, boundingWidth);
          somethingWasChanged =
              absorbBlocks(
                row,
                block,
                nextBlock,
                boundingWidth,
                nodeNodeSpacing,
              ) ||
              somethingWasChanged;
        } else {
          row.removeBlock(nextBlock);
          break;
        }
        if (nextBlock.getChildren().isEmpty) {
          if (rows.length > nextRowIndex) {
            rows[nextRowIndex].removeBlock(nextBlock);
          }
          nextBlock = null;
          while (rows.length > nextRowIndex &&
              rows[nextRowIndex].getChildren().isEmpty) {
            rows.remove(rows[nextRowIndex]);
          }
        }
        if (nextBlock == null) {
          blockId--;
          continue;
        }
        if (!nextBlock.getChildren()[0].inNewRow &&
            placeBelow(
              rows,
              row,
              block,
              nextBlock,
              wasFromNextRow,
              boundingWidth,
              nextRowIndex,
              nodeNodeSpacing,
            )) {
          somethingWasChanged = true;
          continue;
        }
        if (wasFromNextRow) {
          double oldRowHeight = row.getHeight();
          double nextBlockMinHeight = nextBlock.getMinHeight();
          if (!nextBlock.getChildren()[0].inNewRow &&
              placeBeside(
                rows,
                row,
                block,
                nextBlock,
                wasFromNextRow,
                boundingWidth,
                nextRowIndex,
                nodeNodeSpacing,
                rowHeightReevaluation,
              )) {
            somethingWasChanged = true;
            if (oldRowHeight < nextBlockMinHeight) {
              compactRowAgain = true;
              nextBlock.setParentRow(row);
              break;
            }
            continue;
          } else if (useRowHeight(row, block)) {
            block.setFixed(true);
            somethingWasChanged = true;
            continue;
          }
        } else if (useRowHeight(row, block)) {
          block.setFixed(true);
          somethingWasChanged = true;
          continue;
        }
        if (somethingWasChanged) {
          continue;
        }
      }
      if (useRowHeight(row, block)) {
        block.setFixed(true);
        somethingWasChanged = true;
        if (nextBlock != null) {
          nextBlock.setPositionFixed(false);
        }
        continue;
      } else {
        block.getStack().updateDimension();
      }
    }
    return (somethingWasChanged, compactRowAgain);
  }

  static _Block? getNextBlock(
    List<_RectRow> rows,
    _RectRow row,
    int blockId,
    int nextRowIndex,
  ) {
    _Block? nextBlock;
    if (blockId < row.getNumberOfAssignedBlocks() - 1) {
      nextBlock = row.getChildren()[blockId + 1];
    } else if (nextRowIndex < rows.length &&
        !rows[nextRowIndex].getChildren().isEmpty) {
      nextBlock = rows[nextRowIndex].getChildren()[0];
    }
    return nextBlock;
  }

  static bool useRowHeight(_RectRow row, _Block block) {
    bool somethingWasChanged = false;
    double previousWidth = block.getStack().getWidth();
    if (block.getHeight() < row.getHeight()) {
      double targetWidth = block.getStack().getWidthForFixedHeight(
        row.getHeight(),
      );
      if (block.getStack().getWidth() > targetWidth) {
        block.getStack().placeRectsIn(targetWidth);
        somethingWasChanged = previousWidth != block.getStack().getWidth();
      }
    }
    return somethingWasChanged;
  }

  static void useRowWidth(_Block block, double boundingWidth) {
    block.placeRectsIn(boundingWidth - block.getX());
    block.getStack().updateDimension();
  }

  static bool absorbBlocks(
    _RectRow row,
    _Block block,
    _Block nextBlock,
    double boundingWidth,
    double nodeNodeSpacing,
  ) {
    bool somethingWasChanged = false;
    _PackingRect rect = nextBlock.getChildren()[0];
    while (_InitialPlacement.placeRectInBlock(
      row,
      block,
      rect,
      boundingWidth,
      nodeNodeSpacing,
    )) {
      somethingWasChanged = true;
      nextBlock.removeChild(rect);
      if (nextBlock.getChildren().isEmpty) {
        break;
      }
      rect = nextBlock.getChildren()[0];
    }
    if (nextBlock.getChildren().isEmpty) {
      nextBlock.getParentRow().removeBlock(nextBlock);
    }
    if (somethingWasChanged) {
      block.getStack().updateDimension();
    }
    return somethingWasChanged;
  }

  static bool placeBelow(
    List<_RectRow> rows,
    _RectRow row,
    _Block block,
    _Block nextBlock,
    bool wasFromNextRow,
    double boundingWidth,
    int nextRowIndex,
    double nodeNodeSpacing,
  ) {
    bool somethingWasChanged = false;
    double remainingWidth = boundingWidth - block.getX();
    double currentBlockMinHeight =
        block.getY() -
        row.getY() +
        block.getHeightForTargetWidth(remainingWidth);
    if (nextBlock.getMinWidth() + nodeNodeSpacing > remainingWidth) {
      return false;
    }
    double nextBlockMinHeight = nextBlock.getHeightForTargetWidth(
      remainingWidth,
    );
    if (currentBlockMinHeight + nodeNodeSpacing + nextBlockMinHeight <=
        row.getHeight()) {
      block.placeRectsIn(boundingWidth - block.getX());
      block.setFixed(true);
      nextBlock.placeRectsIn(boundingWidth - block.getX());
      nextBlock.setLocation(
        block.getX(),
        block.getY() + block.getHeight() + nodeNodeSpacing,
      );
      nextBlock.setPositionFixed(true);
      block.getStack().addBlock(nextBlock);
      somethingWasChanged = true;
      if (wasFromNextRow) {
        row.addBlock(nextBlock);
        nextBlock.setParentRow(row);
        if (rows.length > nextRowIndex) {
          rows[nextRowIndex].removeBlock(nextBlock);
          if (rows[nextRowIndex].getChildren().isEmpty) {
            rows.removeAt(nextRowIndex);
          }
        }
      }
    }
    return somethingWasChanged;
  }

  static bool placeBeside(
    List<_RectRow> rows,
    _RectRow row,
    _Block block,
    _Block nextBlock,
    bool wasFromNextRow,
    double boundingWidth,
    int nextRowIndex,
    double nodeNodeSpacing,
    bool rowHeightReevaluation,
  ) {
    bool somethingWasChanged = false;
    double currentBlockMinWidth = block.getStack().getWidthForFixedHeight(
      row.getY() + row.getHeight() - block.getStack().getY(),
    );
    bool shouldRowHeigthBeReevalauted =
        nextBlock.getMinHeight() > row.getHeight() && rowHeightReevaluation;
    double targetWidthOfNextBlock =
        boundingWidth -
        (block.getStack().getX() + currentBlockMinWidth - nodeNodeSpacing);
    double nextBlockHeight = nextBlock.getHeightForTargetWidth(
      targetWidthOfNextBlock,
    );
    if (shouldRowHeigthBeReevalauted &&
        nextBlockHeight > nextBlock.getMinHeight()) {
      return false;
    }
    if (shouldRowHeigthBeReevalauted) {
      double potentialWidth = 0.0;
      for (final stack in row.getStacks()) {
        potentialWidth +=
            stack.getWidthForFixedHeight(nextBlock.getMinHeight()) +
            nodeNodeSpacing;
      }
      targetWidthOfNextBlock = boundingWidth - potentialWidth;
    }
    if (targetWidthOfNextBlock < nextBlock.getMinWidth()) {
      return false;
    }
    bool lastRowOptimization =
        nextRowIndex == rows.length - 1 &&
        targetWidthOfNextBlock >= rows[nextRowIndex].getWidth();
    if (!(shouldRowHeigthBeReevalauted) &&
        nextBlockHeight > row.getHeight() &&
        !lastRowOptimization) {
      return false;
    }
    if (lastRowOptimization ||
        shouldRowHeigthBeReevalauted ||
        nextBlockHeight <= row.getHeight()) {
      if (lastRowOptimization && nextBlockHeight > row.getHeight()) {
        block.setHeight(nextBlockHeight);
        block.placeRectsIn(block.getWidthForTargetHeight(nextBlockHeight));
      } else {
        block.getStack().placeRectsIn(currentBlockMinWidth);
        block.setFixed(true);
      }
      nextBlock.placeRectsIn(boundingWidth - (block.getX() + block.getWidth()));
      nextBlock.setLocation(
        block.getStack().getX() + block.getStack().getWidth(),
        row.getY(),
      );
      row.addBlock(nextBlock);
      nextBlock.setParentRow(row);
      if (rows.length > nextRowIndex) {
        rows[nextRowIndex].removeBlock(nextBlock);
        if (rows[nextRowIndex].getChildren().isEmpty) {
          rows.removeAt(nextRowIndex);
        }
      }
      somethingWasChanged = true;
    }
    return somethingWasChanged;
  }
}
