import 'package:qwold/features/earn/domain/earn_catalog.dart';
import 'package:qwold/features/wallet/data/transaction_history_repository.dart';

class EarnSupplyActivity {
  const EarnSupplyActivity(
    this.transfer,
    this.receipt,
    this.asset, {
    this.withdrawal = false,
  });
  final bool withdrawal;
  final TransactionRecord transfer, receipt;
  final EarnAsset asset;
  bool get confirmed => transfer.confirmed && receipt.confirmed;
  factory EarnSupplyActivity.fromJson(Map<String, dynamic> json) {
    final transfer = TransactionRecord.fromJson({
      ...json,
      'direction': json['action'] == 'withdraw' ? 1 : 0,
      'successed': true,
    });
    final receipt = TransactionRecord.fromJson({
      ...json,
      'direction': 1,
      'confirmed': json['receiptConfirmed'],
      'contractAddress': json['receiptAddress'],
    });
    return EarnSupplyActivity(
      transfer,
      receipt,
      EarnAsset.fromJson(Map<String, dynamic>.from(json['asset'] as Map)),
      withdrawal: json['action'] == 'withdraw',
    );
  }
}

class EarnActivityPage {
  const EarnActivityPage({
    required this.items,
    required this.hasMore,
    this.refreshing = false,
    this.coverageIncomplete = false,
  });
  final List<EarnSupplyActivity> items;
  final bool hasMore, refreshing, coverageIncomplete;
  factory EarnActivityPage.fromJson(Map<String, dynamic> json) =>
      EarnActivityPage(
        items: (json['items'] as List)
            .map(
              (item) => EarnSupplyActivity.fromJson(
                Map<String, dynamic>.from(item as Map),
              ),
            )
            .toList(),
        hasMore: json['hasMore'] == true,
        refreshing: json['refreshing'] == true,
        // Older servers used 'incomplete' for market discovery coverage too.
        coverageIncomplete:
            json['coverageIncomplete'] == true || json['incomplete'] == true,
      );
}
