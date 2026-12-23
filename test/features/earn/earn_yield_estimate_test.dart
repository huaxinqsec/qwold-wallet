import 'dart:math' as math;

import 'package:qwold/features/earn/domain/earn_yield_estimate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('daily rate compounds back to the effective annual yield', () {
    final daily = estimateEarnDailyYield('1000', .0329)!;
    expect(math.pow(1 + daily / 1000, 365) - 1, closeTo(.0329, 1e-12));
    expect(estimateEarnDailyYield('2000', .0329), closeTo(daily * 2, 1e-12));
    expect(estimateEarnDailyYield('5', 0), 0);
    expect(estimateEarnDailyYield('0.000001', .0329), greaterThan(0));
  });

  test('invalid principal and APY do not produce an estimate', () {
    for (final amount in ['', '0', '-1', '.', '1e4', 'NaN']) {
      expect(estimateEarnDailyYield(amount, .0329), isNull);
    }
    for (final apy in [-.1, double.nan, double.infinity]) {
      expect(estimateEarnDailyYield('5', apy), isNull);
    }
  });
}
