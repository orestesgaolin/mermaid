// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
//
// Java TimSort comparison order is observable for model-order promotion:
// unordered nodes compare equal even to nodes with different model orders.
import 'dart:math' as math;

void sortLayerModelOrder<T>(List<T> items, bool Function(T, T) less) {
  if (items.length < 2) return;
  var minRun = items.length, rounded = 0;
  while (minRun >= 32) {
    rounded |= minRun & 1;
    minRun >>= 1;
  }
  minRun += rounded;
  final starts = <int>[], lengths = <int>[];
  var minGallop = 7;

  // Return the boundary between false and true, starting at an end of a run.
  // Search exponentially, then bisect. The sequence of comparisons matters
  // for a run that contains nodes without model order.
  int boundary(int count, bool fromEnd, bool Function(int) atOrAfter) {
    if (count == 0) return 0;
    final hint = fromEnd ? count - 1 : 0;
    var step = 1, previous = 0, lo = 0, hi = count;
    if (atOrAfter(hint)) {
      while (step <= hint && atOrAfter(hint - step)) {
        previous = step;
        step = 2 * step + 1;
      }
      lo = math.max(0, hint - step + 1);
      hi = hint - previous;
    } else {
      while (hint + step < count && !atOrAfter(hint + step)) {
        previous = step;
        step = 2 * step + 1;
      }
      lo = hint + previous + 1;
      hi = math.min(count, hint + step);
    }
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (atOrAfter(mid)) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo;
  }

  void merge(int i) {
    final start = starts[i],
        split = starts[i + 1],
        end = split + lengths[i + 1];
    starts.removeAt(i + 1);
    lengths[i] += lengths.removeAt(i + 1);
    final first =
        start +
        boundary(
          split - start,
          false,
          (k) => less(items[split], items[start + k]),
        );
    if (first == split) return;
    final limit =
        split +
        boundary(
          end - split,
          true,
          (k) => !less(items[split + k], items[split - 1]),
        );
    if (limit == split) return;
    final left = items.sublist(first, split),
        right = items.sublist(split, limit);
    final forward = left.length <= right.length;
    final a = forward ? left : right.reversed.toList();
    final b = forward ? right : left.reversed.toList();
    // In a backwards merge equal elements are taken from the right run.
    bool takeB(T u, T v) => forward ? less(v, u) : less(u, v);
    int leftIndex = 0, rightIndex = 0;
    var out = forward ? first : limit - 1;
    void write(T value) {
      items[out] = value;
      out += forward ? 1 : -1;
    }

    int prefix(List<T> run, int consumed, bool Function(T) precedes) {
      final remaining = run.length - consumed;
      if (forward) {
        return boundary(remaining, false, (j) => !precedes(run[consumed + j]));
      }
      // The unconsumed values are in reverse order. Java searches from the
      // end of the original run, including its binary-search midpoint rule.
      final k = boundary(
        remaining,
        true,
        (j) => precedes(run[run.length - 1 - j]),
      );
      return remaining - k;
    }

    write(b[rightIndex++]);
    outer:
    while (leftIndex < a.length - 1 && rightIndex < b.length) {
      var winsA = 0, winsB = 0;
      do {
        if (takeB(a[leftIndex], b[rightIndex])) {
          write(b[rightIndex++]);
          winsA = 0;
          winsB++;
          if (rightIndex == b.length) break outer;
        } else {
          write(a[leftIndex++]);
          winsA++;
          winsB = 0;
          if (leftIndex == a.length - 1) break outer;
        }
      } while (math.max(winsA, winsB) < minGallop);
      bool copyA() {
        winsA = prefix(a, leftIndex, (u) => !takeB(u, b[rightIndex]));
        for (var j = 0; j < winsA; j++) {
          write(a[leftIndex++]);
        }
        if (leftIndex >= a.length - 1) return false;
        write(b[rightIndex++]);
        return rightIndex != b.length;
      }

      bool copyB() {
        winsB = prefix(b, rightIndex, (v) => takeB(a[leftIndex], v));
        for (var j = 0; j < winsB; j++) {
          write(b[rightIndex++]);
        }
        if (rightIndex == b.length) return false;
        write(a[leftIndex++]);
        return leftIndex < a.length - 1;
      }

      do {
        if (forward ? !(copyA() && copyB()) : !(copyB() && copyA())) {
          break outer;
        }
        minGallop--;
      } while (winsA >= 7 || winsB >= 7);
      minGallop = math.max(0, minGallop) + 2;
    }
    minGallop = math.max(1, minGallop);
    if (leftIndex == a.length) {
      throw ArgumentError('Comparison method violates its general contract');
    }
    while (rightIndex < b.length) {
      write(b[rightIndex++]);
    }
    while (leftIndex < a.length) {
      write(a[leftIndex++]);
    }
  }

  for (var start = 0; start < items.length;) {
    var end = start + 1;
    if (end < items.length) {
      final descending = less(items[end], items[start]);
      end++;
      while (end < items.length &&
          less(items[end], items[end - 1]) == descending) {
        end++;
      }
      if (descending) {
        items.setRange(start, end, items.sublist(start, end).reversed);
      }
    }
    final limit = math.min(items.length, start + minRun);
    for (; end < limit; end++) {
      final node = items[end];
      var lo = start, hi = end;
      while (lo < hi) {
        final mid = (lo + hi) ~/ 2;
        if (less(node, items[mid])) {
          hi = mid;
        } else {
          lo = mid + 1;
        }
      }
      items.setRange(lo + 1, end + 1, items, lo);
      items[lo] = node;
    }
    starts.add(start);
    lengths.add(end - start);
    start = end;
    while (lengths.length >= 2) {
      var i = lengths.length - 2;
      if ((i > 0 && lengths[i - 1] <= lengths[i] + lengths[i + 1]) ||
          (i > 1 && lengths[i - 2] <= lengths[i - 1] + lengths[i])) {
        if (lengths[i - 1] < lengths[i + 1]) i--;
      } else if (lengths[i] > lengths[i + 1]) {
        break;
      }
      merge(i);
    }
  }
  while (lengths.length > 1) {
    var i = lengths.length - 2;
    if (i > 0 && lengths[i - 1] < lengths[i + 1]) i--;
    merge(i);
  }
}
