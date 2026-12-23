import 'package:qwold/features/earn/application/earn_deposit_balance.dart';
import 'package:qwold/features/earn/domain/earn_catalog.dart';

class EarnPosition {
  const EarnPosition({
    required this.asset,
    required this.owner,
    required this.receiptAddress,
    required this.receiptSymbol,
    required this.balance,
    required this.decimals,
    required this.networkName,
    required this.updatedAt,
    required this.blockNumber,
  });
  final EarnAsset asset;
  final String owner, receiptAddress, receiptSymbol, balance, networkName;
  final int decimals, blockNumber;
  final DateTime updatedAt;
  String get id => '${asset.id}:${owner.toLowerCase()}';
  Map<String, Object?> toJson() => {
    'asset': asset.toJson(),
    'owner': owner,
    'receiptAddress': receiptAddress,
    'receiptSymbol': receiptSymbol,
    'balance': balance,
    'decimals': decimals,
    'networkName': networkName,
    'updatedAt': updatedAt.toIso8601String(),
    'blockNumber': blockNumber,
  };
  factory EarnPosition.fromJson(Map<String, dynamic> json) {
    final amount = json['balance'] as String;
    final decimals = (json['decimals'] as num).toInt();
    if (amount.length > 80 ||
        !isEarnDepositAmount(amount) ||
        decimals < 0 ||
        decimals > 36 ||
        !RegExp(r'^0x[0-9a-fA-F]{40}$')
            .hasMatch(json['receiptAddress'] as String) ||
        !RegExp(r'^0x[0-9a-fA-F]{40}$').hasMatch(json['owner'] as String)) {
      throw const FormatException('Invalid protocol position');
    }
    return EarnPosition(
      asset: EarnAsset.fromJson(
        Map<String, dynamic>.from(json['asset'] as Map),
      ),
      owner: json['owner'] as String,
      receiptAddress: json['receiptAddress'] as String,
      receiptSymbol: json['receiptSymbol'] as String,
      balance: amount,
      decimals: decimals,
      networkName: json['networkName'] as String,
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      blockNumber: (json['blockNumber'] as num).toInt(),
    );
  }
}

class EarnPositionsSnapshot {
  const EarnPositionsSnapshot({
    required this.positions,
    required this.receipts,
    required this.partial,
    required this.updatedAt,
    this.unavailableScopes = const {},
    this.refreshing = false,
    this.refreshError = false,
  });
  final List<EarnPosition> positions;

  /// chainId:contract identities, including reserves with zero balance.
  final Set<String> receipts;
  final bool partial;
  final bool refreshing;
  final bool refreshError;
  final DateTime updatedAt;
  final Set<String> unavailableScopes;
  factory EarnPositionsSnapshot.fromJson(Map<String, dynamic> json) {
    final positions = (json['positions'] as List)
        .map((p) => EarnPosition.fromJson(Map<String, dynamic>.from(p as Map)))
        .toList();
    if (positions.map((p) => p.id.toLowerCase()).toSet().length !=
        positions.length) {
      throw const FormatException('Duplicate protocol positions');
    }
    final receipts = (json['verifiedReceipts'] as List)
        .map(
          (r) =>
              '${r['networkId']}:${(r['receiptAddress'] as String).toLowerCase()}',
        )
        .toSet();
    if (positions.any(
      (p) => !receipts.contains(
        '${p.asset.networkId}:${p.receiptAddress.toLowerCase()}',
      ),
    )) {
      throw const FormatException('Position has no verified receipt binding');
    }
    return EarnPositionsSnapshot(
      positions: positions,
      receipts: receipts,
      partial:
          (json['failures'] as List).isNotEmpty ||
          json['refreshing'] == true ||
          json['refreshError'] == true,
      refreshing: json['refreshing'] == true,
      refreshError: json['refreshError'] == true,
      unavailableScopes: (json['failures'] as List)
          .map(
            (f) => f['marketAddress'] == null
                ? '${f['networkId']}:*'
                : '${f['networkId']}:${f['marketAddress']}:${f['address']}'
                      .toLowerCase(),
          )
          .toSet(),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
    );
  }
  bool containsReceipt(int chainId, String? address) =>
      address != null && receipts.contains('$chainId:${address.toLowerCase()}');

  bool unavailable(EarnPosition position) =>
      refreshError ||
      unavailableScopes.contains('${position.asset.networkId}:*') ||
      unavailableScopes.contains(position.asset.id.toLowerCase());

  /// A failed reserve is unknown, not zero. Retain only its last known balance
  /// with the partial warning; successful zero-balance reserves are removed.
  EarnPositionsSnapshot retainUnavailable(EarnPositionsSnapshot? previous) {
    if (!partial || previous == null) return this;
    final identities = positions.map((p) => p.id.toLowerCase()).toSet();
    return EarnPositionsSnapshot(
      positions: [
        ...positions,
        ...previous.positions.where(
          (p) => unavailable(p) && !identities.contains(p.id.toLowerCase()),
        ),
      ],
      receipts: {...previous.receipts, ...receipts},
      partial: true,
      refreshing: refreshing,
      refreshError: refreshError,
      updatedAt: updatedAt,
      unavailableScopes: unavailableScopes,
    );
  }
}
