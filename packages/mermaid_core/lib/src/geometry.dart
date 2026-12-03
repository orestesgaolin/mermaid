/// Minimal immutable 2D geometry types, independent of dart:ui.
library;

import 'dart:math' as math;

/// An immutable 2D point or vector in logical pixels. x grows right and y grows
/// down.
class Point {
  /// Creates a point at ([x], [y]).
  const Point(this.x, this.y);

  /// Horizontal position in logical pixels.
  final double x;

  /// Vertical position in logical pixels.
  final double y;

  /// The origin, (0, 0).
  static const zero = Point(0, 0);

  /// Component-wise sum of this point and [other].
  Point operator +(Point other) => Point(x + other.x, y + other.y);

  /// Component-wise difference of this point and [other].
  Point operator -(Point other) => Point(x - other.x, y - other.y);

  /// This point with both components multiplied by [f].
  Point operator *(double f) => Point(x * f, y * f);

  /// Straight-line distance to [other], in logical pixels.
  double distanceTo(Point other) {
    final dx = x - other.x;
    final dy = y - other.y;
    return math.sqrt(dx * dx + dy * dy);
  }

  @override
  bool operator ==(Object other) =>
      other is Point && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'Point($x, $y)';
}

/// An immutable width and height in logical pixels.
class Size {
  /// Creates a size of [width] by [height].
  const Size(this.width, this.height);

  /// Horizontal extent in logical pixels.
  final double width;

  /// Vertical extent in logical pixels.
  final double height;

  /// A size with zero width and zero height.
  static const zero = Size(0, 0);

  @override
  bool operator ==(Object other) =>
      other is Size && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(width, height);

  @override
  String toString() => 'Size($width, $height)';
}

/// An immutable axis-aligned rectangle in logical pixels. Edges are inclusive.
class Rect {
  /// Creates a rectangle from its left and top edges, width and height.
  const Rect.fromLTWH(this.left, this.top, this.width, this.height);

  /// Creates a rectangle from its left, top, right and bottom edges.
  const Rect.fromLTRB(double left, double top, double right, double bottom)
    : this.fromLTWH(left, top, right - left, bottom - top);

  /// Creates a rectangle of [width] by [height] centered on [center].
  Rect.fromCenter(Point center, double width, double height)
    : this.fromLTWH(center.x - width / 2, center.y - height / 2, width, height);

  /// Position of the left edge in logical pixels.
  final double left;

  /// Position of the top edge in logical pixels.
  final double top;

  /// Horizontal extent in logical pixels. Equals [right] minus [left].
  final double width;

  /// Vertical extent in logical pixels. Equals [bottom] minus [top].
  final double height;

  /// Position of the right edge in logical pixels.
  double get right => left + width;

  /// Position of the bottom edge in logical pixels.
  double get bottom => top + height;

  /// Point in the middle of the rectangle.
  Point get center => Point(left + width / 2, top + height / 2);

  /// Width and height of the rectangle.
  Size get size => Size(width, height);

  /// A rectangle grown by [d] on every side. A negative [d] shrinks it.
  Rect inflate(double d) =>
      Rect.fromLTWH(left - d, top - d, width + 2 * d, height + 2 * d);

  /// This rectangle moved by ([dx], [dy]); its size does not change.
  Rect translate(double dx, double dy) =>
      Rect.fromLTWH(left + dx, top + dy, width, height);

  /// The smallest rectangle that contains this rectangle and [other].
  Rect union(Rect other) => Rect.fromLTRB(
    math.min(left, other.left),
    math.min(top, other.top),
    math.max(right, other.right),
    math.max(bottom, other.bottom),
  );

  /// Whether [p] is inside the rectangle or on its edge.
  bool contains(Point p) =>
      p.x >= left && p.x <= right && p.y >= top && p.y <= bottom;

  @override
  bool operator ==(Object other) =>
      other is Rect &&
      other.left == left &&
      other.top == top &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(left, top, width, height);

  @override
  String toString() => 'Rect.fromLTWH($left, $top, $width, $height)';
}
