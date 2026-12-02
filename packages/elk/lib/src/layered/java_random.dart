/// Faithful port of `java.util.Random`'s 48-bit linear-congruential generator,
/// which ELK uses (via `InternalProperties.RANDOM`) to drive the deliberate
/// randomization in crossing minimization (randomized first layer + barycenter
/// perturbation, explored across the `thoroughness` restarts and kept-best).
///
/// ELK's barycenter heuristic is non-deterministic by design; reproducing it
/// faithfully means using the same generator. We replicate `java.util.Random`'s
/// LCG (multiplier `0x5DEECE66D`, addend `0xB`, modulus `2^48`).
///
/// IMPORTANT — web safety: this runs on Dart **web** (the Flutter/Jaspr site)
/// as well as the native VM. On web, Dart `int`s are 53-bit doubles and bitwise
/// operators are 32-bit, so the naïve `seed * 0x5DEECE66D & ((1<<48)-1)` and
/// `>> 32` would silently overflow/truncate. All arithmetic here is therefore
/// done with float-safe 24-bit splitting so every intermediate stays below
/// `2^53` and no shift exceeds 32 bits — the generator produces identical
/// results on web and native.
library;

class JavaRandom {
  JavaRandom(int seed) {
    setSeed(seed);
  }

  // Split the 48-bit state so each multiply is exact on native and web.
  static const int _radix = 0x1000000;
  static const int _mask = _radix - 1;
  static const int _multHigh = 1502;
  static const int _multLow = 15525485;
  int _high = 0;
  int _low = 0;

  /// A seed which starts a second Java generator at the current position.
  int get equivalentSeed => (_high ^ _multHigh) * _radix + (_low ^ _multLow);

  void setSeed(int seed) {
    final value = seed % 0x1000000000000;
    _high = (value ~/ _radix) ^ _multHigh;
    _low = (value & _mask) ^ _multLow;
  }

  /// Advances the Java LCG and extracts its most significant [bits] bits.
  int _next(int bits) {
    final lowProduct = _low * _multLow + 11;
    _high =
        (_high * _multLow + _low * _multHigh + lowProduct ~/ _radix) & _mask;
    _low = lowProduct & _mask;
    if (bits <= 24) return _high >>> (24 - bits);
    return _high * (1 << (bits - 24)) + (_low >>> (48 - bits));
  }

  /// Low 48 bits of Java's nextLong(), sufficient for a later setSeed call.
  /// Java sign-extends the second 32-bit draw before adding it to the first.
  int nextLongSeed() {
    final high = _next(32) % 65536;
    final low = _next(32);
    final signedLow = low < 0x80000000 ? low : low - 0x100000000;
    return (high * 0x100000000 + signedLow) % 0x1000000000000;
  }

  /// Mirrors `Random.nextBoolean()`.
  bool nextBoolean() => _next(1) != 0;

  /// Mirrors `Random.nextDouble()` — 53 bits of precision.
  double nextDouble() =>
      (_next(26) * 134217728.0 /* 2^27 */ + _next(27)) /
      9007199254740992.0 /* 2^53 */;

  /// Mirrors `Random.nextFloat()` — 24 bits of precision.
  double nextFloat() => _next(24) / _radix;

  /// Mirrors `Random.nextInt(bound)` — uniform in `[0, bound)`.
  int nextInt(int bound) {
    if (bound <= 0 || bound > 0x7fffffff) {
      throw RangeError.range(bound, 1, 0x7fffffff, 'bound');
    }
    if ((bound & -bound) == bound) {
      // Divide by the equivalent power of two, including on Dart web.
      return _next(31) ~/ (0x80000000 ~/ bound);
    }
    // Java rejects a draw when its signed 32-bit sum overflows.
    int bits, val;
    do {
      bits = _next(31);
      val = bits % bound;
    } while (bits - val + (bound - 1) >= 0x80000000);
    return val;
  }
}
