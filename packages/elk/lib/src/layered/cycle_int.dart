// Java's signed int multiplication, including on Dart web, where the full
// product of two 32-bit operands can exceed the exact range of a double.
int cycleIntProduct(int a, int b) {
  final low = (a & 0xffff) * b;
  final high = ((a >>> 16) * (b & 0xffff)) << 16;
  return (low + high).toSigned(32);
}
