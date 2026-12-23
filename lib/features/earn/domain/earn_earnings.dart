import 'package:qwold/features/earn/domain/earn_catalog.dart';

class EarnEarningsItem {
  EarnEarningsItem.fromJson(Map<String, dynamic> json)
    : asset = EarnAsset.fromJson(
        Map<String, dynamic>.from(json['asset'] as Map),
      ),
      owner = json['owner'] as String,
      untracked = json['status'] == 'UNTRACKED',
      failed = json['status'] == 'ERROR',
      ready = json['status'] == 'READY',
      earned = json['earned'] as String?;
  final EarnAsset asset;
  final String owner;
  final bool untracked;
  final bool ready;
  final bool failed;
  final String? earned;
  String get id => '${asset.id}:${owner.toLowerCase()}';
}

class EarnEarnings {
  EarnEarnings.fromJson(Map<String, dynamic> json)
    : untracked = json['status'] == 'UNTRACKED',
      failed = json['status'] == 'ERROR',
      partial = json['status'] == 'PARTIAL',
      ready = json['status'] == 'READY' || json['status'] == 'PARTIAL',
      totalUsd = json['totalUsd'] as String?,
      items = (json['items'] as List)
          .map(
            (e) =>
                EarnEarningsItem.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList();
  final bool ready;
  final bool partial;
  final bool failed;
  final bool untracked;
  final String? totalUsd;
  final List<EarnEarningsItem> items;
}

String formatEarnedAmount(String amount) {
  // Preserve the sign and indicate dust instead of rounding actual interest to zero.
  final value = double.tryParse(amount);
  if (value == null || !value.isFinite || value < 0) return '—';
  if (value == 0) return '0';
  if (value > 0 && value < .000001) return '< 0.000001';
  return value.toStringAsFixed(6).replaceFirst(RegExp(r'\.?0+$'), '');
}

String formatEarnedUsd(String amount) {
  final formatted = formatEarnedAmount(amount);
  return formatted.startsWith('< ')
      ? '< \$${formatted.substring(2)}'
      : '≈ \$$formatted';
}
