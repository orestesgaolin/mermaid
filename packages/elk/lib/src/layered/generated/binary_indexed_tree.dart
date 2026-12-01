/*******************************************************************************
 * Copyright (c) 2016 Kiel University and others.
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
// Generated from upstream BinaryIndexedTree.java.
class BinaryIndexedTree {
  late List<int> _binarySums;
  late List<int> _numsPerIndex;
  late int _size;
  late int _maxNum;
  BinaryIndexedTree(int maxNum) {
    this._maxNum = maxNum;
    _binarySums = List<int>.filled((maxNum + 1), 0);
    _numsPerIndex = List<int>.filled(maxNum, 0);
    _size = 0;
  }
  void add(int index) {
    _size++;
    _numsPerIndex[index]++;
    int i = (index + 1);
    while ((i < _binarySums.length)) {
      _binarySums[i]++;
      i += (i & -i);
    }
  }

  int rank(int index) {
    int i = index;
    int sum = 0;
    while ((i > 0)) {
      sum += _binarySums[i];
      i -= (i & -i);
    }
    return sum;
  }

  int size() {
    return _size;
  }

  void removeAll(int index) {
    int numEntries = _numsPerIndex[index];
    if ((numEntries == 0)) {
      return;
    }
    _numsPerIndex[index] = 0;
    _size -= numEntries;
    int i = (index + 1);
    while ((i < _binarySums.length)) {
      _binarySums[i] -= numEntries;
      i += (i & -i);
    }
  }

  void clear() {
    _binarySums = List<int>.filled((_maxNum + 1), 0);
    _numsPerIndex = List<int>.filled(_maxNum, 0);
    _size = 0;
  }

  bool isEmpty() {
    return (_size == 0);
  }
}
