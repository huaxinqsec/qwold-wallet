import 'dart:math' as math;

/// Display estimate only: convert effective annual yield to one day's yield.
/// This value must never be used to construct or validate a transaction.
double? estimateEarnDailyYield(String amount, double apy) {
  if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(amount) || !apy.isFinite || apy < 0) {
    return null;
  }
  final principal = double.tryParse(amount);
  if (principal == null || !principal.isFinite || principal <= 0) return null;
  final daily = principal * (math.pow(1 + apy, 1 / 365) - 1);
  return daily.isFinite ? daily : null;
}
