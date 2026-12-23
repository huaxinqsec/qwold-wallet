import 'package:qwold/features/earn/application/earn_deposit_balance.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Display only. Truncate to six decimals, or the first nonzero decimal for dust.
String compactWithdrawAmount(String amount) {
  final normalized = normalizeEarnAmount(amount);
  final parts = normalized.split('.');
  if (parts.length < 2) return normalized;
  var digits = 6;
  if (BigInt.parse(parts[0]) == BigInt.zero) {
    final first = parts[1].indexOf(RegExp(r'[1-9]'));
    if (first >= digits) digits = first + 1;
  }
  if (parts[1].length <= digits) return normalized;
  return normalizeEarnAmount('${parts[0]}.${parts[1].substring(0, digits)}');
}

String withdrawAmountLabel(String amount) {
  final compact = compactWithdrawAmount(amount);
  return compact == normalizeEarnAmount(amount) ? compact : '≈ $compact';
}

/// Presentation only: the signing intent always retains the exact amount.
class EarnWithdrawAmount extends StatelessWidget {
  const EarnWithdrawAmount({
    required this.amount,
    required this.symbol,
    this.onEdit,
    super.key,
  });
  final String amount, symbol;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final compact = compactWithdrawAmount(amount);
    final shortened = compact != normalizeEarnAmount(amount);
    String t(String zh, String en, String tw) =>
        walletText(context, zh: zh, en: en, zhTw: tw);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: onEdit != null,
          child: GestureDetector(
            onTap: onEdit,
            behavior: HitTestBehavior.opaque,
            child: SizedBox(
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  withdrawAmountLabel(amount),
                  key: const Key('earn-withdraw-received'),
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (shortened)
          TextButton(
            key: const Key('earn-withdraw-exact-amount'),
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              foregroundColor: assetColor(context, 0xFFA4A4A4),
            ),
            onPressed: () => showExactWithdrawAmount(context, amount, symbol),
            child: Text(
              t(
                '已精简显示 · 查看完整金额',
                'Shortened display · view exact amount',
                '已精簡顯示 · 查看完整金額',
              ),
              style: const TextStyle(fontSize: 12),
            ),
          ),
      ],
    );
  }
}

Future<void> showExactWithdrawAmount(
  BuildContext context,
  String amount,
  String symbol,
) {
  String t(String zh, String en, String tw) =>
      walletText(context, zh: zh, en: en, zhTw: tw);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: assetColor(context, 0xFF181818),
    builder: (_) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              t('完整金额', 'Exact amount', '完整金額'),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 24),
            SelectableText(
              '$amount $symbol',
              key: const Key('earn-withdraw-exact-value'),
              style: const TextStyle(fontSize: 18, height: 1.5),
            ),
            const SizedBox(height: 16),
            TextButton.icon(
              onPressed: () => Clipboard.setData(ClipboardData(text: amount)),
              icon: const Icon(Icons.copy_outlined, size: 16),
              label: Text(t('复制金额', 'Copy amount', '複製金額')),
            ),
          ],
        ),
      ),
    ),
  );
}
