import 'package:qwold/l10n/app_text.dart';
import 'package:flutter/widgets.dart';

String? solanaTransferErrorMessage(BuildContext context, Object error) {
  final detail = error.toString();
  String? solAmount(String field) {
    final value = RegExp('$field=(\\d+)').firstMatch(detail)?.group(1);
    if (value == null) return null;
    final digits = BigInt.parse(value).toString().padLeft(10, '0');
    final whole = digits.substring(0, digits.length - 9);
    final fraction = digits
        .substring(digits.length - 9)
        .replaceFirst(RegExp(r'0+$'), '');
    return fraction.isEmpty ? whole : '$whole.$fraction';
  }

  if (detail.contains('SOLANA_RECIPIENT_RENT_INSUFFICIENT')) {
    final minimum = solAmount('minimumTransferLamports');
    if (minimum == null) return null;
    return walletText(
      context,
      zh: '收款账户至少需要 $minimum SOL。',
      en: 'Recipient needs at least $minimum SOL.',
      zhTw: '收款帳戶至少需要 $minimum SOL。',
    );
  }
  if (detail.contains('SOLANA_SENDER_RENT_INSUFFICIENT')) {
    final minimum = solAmount('minimumBalanceLamports');
    if (minimum == null) return null;
    return walletText(
      context,
      zh: '转账并扣除手续费后，付款账户需保留至少 $minimum SOL。请减少转账额或补充 SOL。',
      en: 'Keep at least $minimum SOL after the amount and fee. Reduce the amount or add SOL.',
      zhTw: '轉帳並扣除手續費後，付款帳戶需保留至少 $minimum SOL。請減少轉帳額或補充 SOL。',
    );
  }
  if (detail.contains('SOLANA_INSUFFICIENT_BALANCE')) {
    return walletText(
      context,
      zh: 'SOL 余额不足以支付转账金额和手续费，请减少转账额或补充 SOL。',
      en: 'Insufficient SOL for the amount and fee. Reduce the amount or add SOL.',
      zhTw: 'SOL 餘額不足以支付轉帳金額和手續費，請減少轉帳額或補充 SOL。',
    );
  }
  return null;
}
