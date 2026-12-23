import 'package:qwold/l10n/app_text.dart';
import 'package:flutter/material.dart';

import 'swap_confirmation_dialog.dart';
import 'swap_screen.dart';

/// Fee limits are separate from price slippage and never increase silently.
class SwapFeeChange {
  const SwapFeeChange({
    required this.confirmed,
    required this.updated,
    this.approval = false,
  });

  final String confirmed;
  final String updated;
  final bool approval;

  bool get increased {
    BigInt units(String value) {
      final units = swapAmountToBaseUnits(value, 18);
      if (units == null) throw const FormatException('Invalid network fee');
      return BigInt.parse(units);
    }

    return units(updated) > units(confirmed);
  }
}

/// Ask once for all limits that would be exceeded by the verified transaction.
Future<bool> confirmSwapQuote(
  BuildContext context, {
  required String confirmedMinimum,
  required String updatedMinimum,
  required String updatedBuyAmount,
  required int decimals,
  required String symbol,
  List<SwapFeeChange> fees = const [],
  String nativeSymbol = '',
  String? previousSellAmount,
  String? updatedSellAmount,
  String sellSymbol = '',
}) async {
  final sellChanged =
      previousSellAmount != null &&
      updatedSellAmount != null &&
      previousSellAmount != updatedSellAmount;
  final lowerMinimum =
      BigInt.parse(updatedMinimum) < BigInt.parse(confirmedMinimum);
  final increases = fees.where((fee) => fee.increased).toList();
  if (!sellChanged && !lowerMinimum && increases.isEmpty) return true;
  // Keep exact limits here; approximate amounts belong in the quote preview.
  final previous = swapAmountFromBaseUnits(confirmedMinimum, decimals);
  final minimum = swapAmountFromBaseUnits(updatedMinimum, decimals);
  final expected = swapAmountFromBaseUnits(updatedBuyAmount, decimals);
  final details = <String>[
    if (sellChanged)
      walletText(
        context,
        zh: '余额或网络费用已变化，最大兑换额已重新计算。\n原支付：$previousSellAmount $sellSymbol\n新支付：$updatedSellAmount $sellSymbol\n最新预计收到：≈ $expected $symbol',
        en: 'Balance or network costs changed. MAX has been recalculated.\nPrevious payment: $previousSellAmount $sellSymbol\nUpdated payment: $updatedSellAmount $sellSymbol\nUpdated expected amount: ≈ $expected $symbol',
        zhTw:
            '餘額或網路費用已變化，最大兌換額已重新計算。\n原支付：$previousSellAmount $sellSymbol\n新支付：$updatedSellAmount $sellSymbol\n最新預計收到：≈ $expected $symbol',
      ),
    if (lowerMinimum)
      walletText(
        context,
        zh: '最新交易无法维持原最低到账量，请确认新的保护底线。\n原最低到账：$previous $symbol\n新最低到账：$minimum $symbol\n最新预计收到：≈ $expected $symbol',
        en: 'The updated transaction cannot preserve your minimum received. Confirm the new limit.\nPrevious minimum: $previous $symbol\nNew minimum: $minimum $symbol\nUpdated expected amount: ≈ $expected $symbol',
        zhTw:
            '最新交易無法維持原最低到帳量，請確認新的保護底線。\n原最低到帳：$previous $symbol\n新最低到帳：$minimum $symbol\n最新預計收到：≈ $expected $symbol',
      ),
    for (final fee in increases)
      walletText(
        context,
        zh: '${fee.approval ? '授权' : '兑换'}网络费上限：${fee.confirmed} → ${fee.updated} $nativeSymbol',
        en: '${fee.approval ? 'Approval' : 'Swap'} maximum network fee: ${fee.confirmed} → ${fee.updated} $nativeSymbol',
        zhTw:
            '${fee.approval ? '授權' : '兌換'}網路費上限：${fee.confirmed} → ${fee.updated} $nativeSymbol',
      ),
  ];
  return showSwapConfirmationDialog(
    context,
    title: walletText(
      context,
      zh: sellChanged || lowerMinimum && increases.isNotEmpty
          ? '确认兑换变更'
          : lowerMinimum
          ? '确认最新兑换报价'
          : '确认最新网络费',
      en: sellChanged || lowerMinimum && increases.isNotEmpty
          ? 'Confirm swap changes'
          : lowerMinimum
          ? 'Confirm updated swap quote'
          : 'Confirm updated network fee',
      zhTw: sellChanged || lowerMinimum && increases.isNotEmpty
          ? '確認兌換變更'
          : lowerMinimum
          ? '確認最新兌換報價'
          : '確認最新網路費',
    ),
    details: details.join('\n\n'),
  );
}
