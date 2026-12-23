import 'package:qwold/core/data/models/wallet_chain_codes.dart';
import 'package:qwold/core/data/models/wallet_models.dart';

Map<String, Object?> swapBalanceJson(WalletAssetBalanceRecord r) => {
  'chainCode': r.chainCode,
  'network': r.network,
  'address': r.address,
  'assetType': r.assetType,
  'symbol': r.symbol,
  'balance': r.balance,
  'status': r.status,
  'name': r.name,
  'contractAddress': r.contractAddress,
  'chainId': r.chainId,
  'rpcUrl': r.rpcUrl,
  'isUtxo': r.isUtxo,
  'tokenType': r.tokenType,
  'decimals': r.decimals,
  'rawBalance': r.rawBalance,
  'icon': r.icon,
  'lastSuccessTime': r.lastSuccessTime,
};

List<WalletAssetBalanceRecord> swapBalances(Object? raw) => raw is List
    ? raw
          .whereType<Map<Object?, Object?>>()
          .map(
            (r) =>
                WalletAssetBalanceRecord.fromJson(Map<String, Object?>.from(r)),
          )
          .toList(growable: false)
    : const [];

/// A display snapshot only. Never used to construct or fund a transaction.
class PendingSwap {
  const PendingSwap({
    required this.walletId,
    required this.network,
    required this.chainCode,
    required this.address,
    required this.sellContract,
    required this.sellSymbol,
    required this.buyChainCode,
    required this.buyAddress,
    required this.buyContract,
    required this.buySymbol,
    required this.buyIcon,
    required this.createdAt,
    required this.frozenBalances,
    this.provider = '',
    this.originChainId = '',
    this.destinationChainId = '',
    this.quoteId = '',
    this.bridgeId = '',
    this.txid = '',
    this.syncing = false,
    this.receiveBalanceChanged = false,
    this.settledBalances,
    this.originBalances = const [],
  });

  final String walletId, network, chainCode, address, sellContract, sellSymbol;
  final String buyChainCode, buyAddress, buyContract, buySymbol, buyIcon, txid;
  final String provider, originChainId, destinationChainId, quoteId, bridgeId;
  final int createdAt;
  final bool syncing;
  final bool receiveBalanceChanged;
  final List<WalletAssetBalanceRecord> frozenBalances;
  final List<WalletAssetBalanceRecord>? settledBalances;
  final List<WalletAssetBalanceRecord> originBalances;
  bool get settled => settledBalances != null;
  bool get crossChain => !walletChainCodesEquivalent(chainCode, buyChainCode);

  // SOL receive history supports exact on-chain transaction verification.
  // Keep other destinations on their existing settlement path in this fix.
  bool get usesServerReceiveMonitor =>
      crossChain && canonicalWalletChainCode(buyChainCode) == 'SOLANA';

  Map<String, String> get crossChainMonitor {
    String id(String code) {
      final canonical = canonicalWalletChainCode(code);
      if (canonical.startsWith('EVM:')) return canonical.substring(4);
      return switch (canonical) {
        'BSC' => '56',
        'TRON' => '999999999993',
        'SOLANA' => '999999999991',
        _ => throw StateError('Unsupported swap settlement chain: $code'),
      };
    }

    return {
      'walletId': walletId,
      'network': network,
      'originChainId': originChainId.isEmpty ? id(chainCode) : originChainId,
      'originTxid': txid,
      'destinationChainId': destinationChainId.isEmpty
          ? id(buyChainCode)
          : destinationChainId,
      'destinationChainCode': buyChainCode,
      'destinationAddress': buyAddress,
      'destinationAsset': buyContract.isEmpty ? 'NATIVE' : buyContract,
      'baselineReceiveBalance': baseline(receive: true),
      'provider': provider.isEmpty ? 'auto' : provider,
      'quoteId': quoteId,
      'bridgeId': bridgeId,
    };
  }

  String baseline({required bool receive}) {
    final code = receive ? buyChainCode : chainCode;
    final owner = receive ? buyAddress : address;
    final contract = receive ? buyContract : sellContract;
    final evm =
        canonicalWalletChainCode(code).startsWith('EVM:') || code == 'BSC';
    bool equal(String a, String b) =>
        evm ? a.toLowerCase() == b.toLowerCase() : a == b;
    return frozenBalances
            .where(
              (r) =>
                  r.network == network &&
                  walletChainCodesEquivalent(r.chainCode, code) &&
                  equal(r.address, owner) &&
                  equal(r.contractAddress ?? '', contract),
            )
            .firstOrNull
            ?.balance ??
        '0';
  }

  PendingSwap update({
    String? txid,
    bool? syncing,
    bool? receiveBalanceChanged,
    List<WalletAssetBalanceRecord>? settledBalances,
    List<WalletAssetBalanceRecord>? originBalances,
  }) => PendingSwap(
    walletId: walletId,
    network: network,
    chainCode: chainCode,
    address: address,
    sellContract: sellContract,
    sellSymbol: sellSymbol,
    buyChainCode: buyChainCode,
    buyAddress: buyAddress,
    buyContract: buyContract,
    buySymbol: buySymbol,
    buyIcon: buyIcon,
    createdAt: createdAt,
    frozenBalances: frozenBalances,
    provider: provider,
    originChainId: originChainId,
    destinationChainId: destinationChainId,
    quoteId: quoteId,
    bridgeId: bridgeId,
    txid: txid ?? this.txid,
    syncing: syncing ?? this.syncing,
    receiveBalanceChanged: receiveBalanceChanged ?? this.receiveBalanceChanged,
    settledBalances: settledBalances ?? this.settledBalances,
    originBalances: originBalances ?? this.originBalances,
  );

  Map<String, Object?> toJson() => {
    'walletId': walletId,
    'network': network,
    'chainCode': chainCode,
    'address': address,
    'sellContract': sellContract,
    'sellSymbol': sellSymbol,
    'buyChainCode': buyChainCode,
    'buyAddress': buyAddress,
    'buyContract': buyContract,
    'buySymbol': buySymbol,
    'buyIcon': buyIcon,
    'createdAt': createdAt,
    'provider': provider,
    'originChainId': originChainId,
    'destinationChainId': destinationChainId,
    'quoteId': quoteId,
    'bridgeId': bridgeId,
    'txid': txid,
    'syncing': syncing,
    'receiveBalanceChanged': receiveBalanceChanged,
    'frozenBalances': frozenBalances.map(swapBalanceJson).toList(),
    'originBalances': originBalances.map(swapBalanceJson).toList(),
    if (settledBalances != null)
      'settledBalances': settledBalances!.map(swapBalanceJson).toList(),
  };

  factory PendingSwap.fromJson(Map<String, Object?> json) => PendingSwap(
    walletId: json['walletId'] as String,
    network: json['network'] as String,
    chainCode: json['chainCode'] as String,
    address: json['address'] as String,
    sellContract: json['sellContract'] as String,
    sellSymbol: json['sellSymbol'] as String,
    buyChainCode: json['buyChainCode'] as String,
    buyAddress: json['buyAddress'] as String,
    buyContract: json['buyContract'] as String,
    buySymbol: json['buySymbol'] as String,
    buyIcon: json['buyIcon'] as String,
    createdAt: json['createdAt'] as int,
    provider: json['provider'] as String? ?? '',
    originChainId: json['originChainId'] as String? ?? '',
    destinationChainId: json['destinationChainId'] as String? ?? '',
    quoteId: json['quoteId'] as String? ?? '',
    bridgeId: json['bridgeId'] as String? ?? '',
    txid: json['txid'] as String,
    syncing: json['syncing'] == true,
    receiveBalanceChanged: json['receiveBalanceChanged'] == true,
    frozenBalances: swapBalances(json['frozenBalances']),
    originBalances: swapBalances(json['originBalances']),
    settledBalances: json['settledBalances'] == null
        ? null
        : swapBalances(json['settledBalances']),
  );
}
