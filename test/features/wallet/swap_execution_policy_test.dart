import 'package:qwold/features/wallet/presentation/swap_execution_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('remaining tolerance preserves fixed floor with integer precision', () {
    expect(remainingSwapSlippageBps(buyAmount: '99800', minimum: '99000'), 80);
    expect(
      remainingSwapSlippageBps(buyAmount: '100000', minimum: '99000'),
      100,
    );
    expect(
      remainingSwapSlippageBps(buyAmount: '110000', minimum: '99000'),
      100,
    );
    final amount = BigInt.parse('99800000000000000000000000000000');
    final floor = BigInt.parse('99000000000000000000000000000000');
    final bps = remainingSwapSlippageBps(
      buyAmount: amount.toString(),
      minimum: floor.toString(),
    )!;
    expect(
      amount * BigInt.from(10000 - bps) ~/ BigInt.from(10000),
      greaterThanOrEqualTo(floor),
    );
  });

  test('no room for supported slippage requires explicit new limits', () {
    for (final amount in ['98999', '99000', '99001']) {
      expect(
        remainingSwapSlippageBps(buyAmount: amount, minimum: '99000'),
        isNull,
      );
    }
  });

  test('favorable refresh never ratchets the accepted floor upward', () {
    expect(acceptedSwapMinimum('99000', '99900'), '99000');
    expect(acceptedSwapMinimum('99000', '98000'), '98000');
  });
}
