import 'package:qwold/l10n/app_text.dart';
import 'package:flutter/material.dart';

import 'swap_confirmation_dialog.dart';
import 'swap_screen.dart';

/// Consent applies to the fee verified from the transaction that will be signed.
Future<bool> confirmSwapNetworkFee(
  BuildContext context, {
  required String confirmedFee,
  required String updatedFee,
  required String nativeSymbol,
}) async {
  BigInt units(String fee) {
    final value = swapAmountToBaseUnits(fee, 18);
    if (value == null) throw const FormatException('Invalid network fee');
    return BigInt.parse(value);
  }

  if (units(updatedFee) <= units(confirmedFee)) return true;
  return showSwapConfirmationDialog(
    context,
    title: walletText(
      context,
      zh: '确认最新网络费',
      en: 'Confirm updated network fee',
      zhTw: '確認最新網路費',
    ),
    details: walletText(
      context,
      zh: '网络费上限已更新，请确认后再贴卡签名。\n原上限：$confirmedFee $nativeSymbol\n新上限：$updatedFee $nativeSymbol',
      en: 'The maximum network fee has changed. Confirm before signing.\nPrevious maximum: $confirmedFee $nativeSymbol\nNew maximum: $updatedFee $nativeSymbol',
      zhTw:
          '網路費上限已更新，請確認後再貼卡簽名。\n原上限：$confirmedFee $nativeSymbol\n新上限：$updatedFee $nativeSymbol',
    ),
  );
}
