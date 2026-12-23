/// Remaining tolerance relative to a fixed, user-approved output floor.
/// Round down so requesting a quote cannot spend more than the remaining room.
/// Providers currently require at least one basis point of slippage.
int? remainingSwapSlippageBps({
  required String buyAmount,
  required String minimum,
  int maximumBps = 100,
}) {
  final amount = BigInt.parse(buyAmount);
  final floor = BigInt.parse(minimum);
  if (amount <= BigInt.zero || floor <= BigInt.zero || maximumBps < 1) {
    throw const FormatException('Invalid swap limits');
  }
  if (amount <= floor) return null;
  final remaining = (amount - floor) * BigInt.from(10000) ~/ amount;
  if (remaining < BigInt.one) return null;
  return remaining > BigInt.from(maximumBps) ? maximumBps : remaining.toInt();
}

/// Keep an accepted floor across refreshes, including favorable price changes.
String acceptedSwapMinimum(String previous, String updated) =>
    BigInt.parse(updated) < BigInt.parse(previous) ? updated : previous;
