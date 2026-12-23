import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/models/wallet_chain_codes.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/features/wallet/data/network_icon_repository.dart';
import 'package:qwold/features/wallet/domain/asset_display.dart';
import 'package:qwold/shared/widgets/native_token_icon_asset.dart';
import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

class TransactionRecord {
  const TransactionRecord({
    required this.id,
    required this.chain,
    required this.network,
    required this.sendAddress,
    required this.toAddress,
    required this.walletId,
    required this.tokenName,
    required this.symbol,
    required this.amount,
    required this.gasFee,
    required this.totalAmount,
    required this.contractAddress,
    required this.sendTime,
    required this.successed,
    required this.txid,
    required this.direction,
    required this.confirmed,
    this.decimals,
    this.tokenType,
    this.iconUrl,
    this.networkIconUrl,
  });

  factory TransactionRecord.fromJson(Map<String, Object?> json) {
    return TransactionRecord(
      id: json['id']?.toString() ?? '',
      chain: json['chain']?.toString() ?? '',
      network: json['network']?.toString() ?? '',
      sendAddress: json['sendAddress']?.toString() ?? '',
      toAddress: json['toAddress']?.toString() ?? '',
      walletId: json['walletId']?.toString() ?? '',
      tokenName: json['tokenName']?.toString() ?? '',
      symbol: json['symbol']?.toString() ?? '',
      amount: json['amount']?.toString() ?? '',
      gasFee: json['gasFee']?.toString() ?? '',
      totalAmount: json['totalAmount']?.toString() ?? '',
      contractAddress: json['contractAddress']?.toString(),
      sendTime: int.tryParse(json['sendTime']?.toString() ?? '') ?? 0,
      successed: _boolValue(json['successed']),
      txid: json['txid']?.toString() ?? '',
      direction: int.tryParse(json['direction']?.toString() ?? '') ?? 0,
      confirmed: _boolValue(json['confirmed']),
      decimals: int.tryParse(json['decimals']?.toString() ?? ''),
      tokenType: json['tokenType']?.toString(),
      iconUrl: json['icon']?.toString(),
    );
  }

  final String id;
  final String chain;
  final String network;
  final String sendAddress;
  final String toAddress;
  final String walletId;
  final String tokenName;
  final String symbol;
  final String amount;
  final String gasFee;
  final String totalAmount;
  final String? contractAddress;
  final int sendTime;
  final bool successed;
  final String txid;
  final int direction;
  final bool confirmed;
  final int? decimals;
  final String? tokenType;
  final String? iconUrl;
  final String? networkIconUrl;

  String get displaySymbol => walletAssetDisplaySymbol(
    chainCode: chain,
    symbol: symbol.isEmpty ? tokenName : symbol,
    isToken: isContract,
  );
  bool get isSend => direction == 0;
  bool get isContract => contractAddress?.isNotEmpty ?? false;

  TransactionRecord copyWith({String? iconUrl, String? networkIconUrl}) =>
      TransactionRecord(
        id: id,
        chain: chain,
        network: network,
        sendAddress: sendAddress,
        toAddress: toAddress,
        walletId: walletId,
        tokenName: tokenName,
        symbol: symbol,
        amount: amount,
        gasFee: gasFee,
        totalAmount: totalAmount,
        contractAddress: contractAddress,
        sendTime: sendTime,
        successed: successed,
        txid: txid,
        direction: direction,
        confirmed: confirmed,
        decimals: decimals,
        tokenType: tokenType,
        iconUrl: iconUrl ?? this.iconUrl,
        networkIconUrl: networkIconUrl ?? this.networkIconUrl,
      );

  static bool _boolValue(Object? value) => switch (value) {
    bool result => result,
    num result => result != 0,
    String result => result.toLowerCase() == 'true' || result == '1',
    _ => false,
  };
}

class AcceptedTransactionPayload {
  const AcceptedTransactionPayload({
    required this.chain,
    required this.network,
    required this.sendAddress,
    required this.toAddress,
    required this.walletId,
    required this.tokenName,
    required this.symbol,
    required this.amount,
    required this.gasFee,
    required this.totalAmount,
    required this.txid,
    this.confirmed = true,
    this.contractAddress,
  });

  final String chain;
  final String network;
  final String sendAddress;
  final String toAddress;
  final String walletId;
  final String tokenName;
  final String symbol;
  final String amount;
  final String gasFee;
  final String totalAmount;
  final String txid;
  final bool confirmed;
  final String? contractAddress;

  Map<String, String> get formFields => {
    'chain': chain,
    'network': network,
    'sendAddress': sendAddress,
    'toAddress': toAddress,
    'walletId': walletId,
    'tokenName': tokenName,
    'symbol': symbol,
    'transHex': '0',
    'amount': amount,
    'gasFee': gasFee,
    'totalAmount': totalAmount,
    'txid': txid,
    'confirmed': confirmed.toString(),
    'contractAddress': ?contractAddress,
  };

  Map<String, String> get signingFields => formFields;
}

class TransactionHistoryRepository {
  const TransactionHistoryRepository({
    required this.database,
    required this.config,
    this.walletId,
  });

  final Database database;
  final AppConfig config;
  final String? walletId;

  Future<bool> startPostTransferBalanceMonitor({
    required String walletId,
    required String network,
    required String chainCode,
    required String address,
    required String txid,
    required double assetBalanceBefore,
    String? contractAddress,
  }) async {
    final fields = <String, String>{
      'walletId': walletId,
      'network': network,
      'chainCode': chainCode,
      'address': address,
      'txid': txid,
      'assetBalanceBefore': assetBalanceBefore.toString(),
      if (contractAddress?.trim().isNotEmpty == true)
        'contractAddress': contractAddress!.trim(),
      'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
    };
    final client = HttpClient();
    try {
      final request = await client.postUrl(
        config.apiBaseUri.replace(
          path:
              '${config.apiBaseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-wallet-assets/post-transfer-balance/monitor',
        ),
      );
      request.headers.set('token', _sign(fields));
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
      );
      request.write(
        fields.entries
            .map(
              (entry) =>
                  '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
            )
            .join('&'),
      );
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      final envelope = jsonDecode(body);
      final code = envelope is Map
          ? int.tryParse(envelope['code']?.toString() ?? '')
          : null;
      if (response.statusCode != HttpStatus.ok || code != HttpStatus.ok) {
        throw HttpException(
          envelope is Map
              ? envelope['msg']?.toString() ??
                    'Post-transfer balance monitor failed'
              : 'Post-transfer balance monitor failed',
        );
      }
      final data = envelope is Map ? envelope['data'] : null;
      if (data is! Map) {
        throw const FormatException(
          'Post-transfer monitor response is invalid',
        );
      }
      return _boolValue(data['historySyncSupported']);
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> supportsHistorySync({
    required String network,
    required String chainCode,
  }) async {
    final fields = <String, String>{'network': network, 'chainCode': chainCode};
    final client = HttpClient();
    try {
      final request = await client.getUrl(
        config.apiBaseUri.replace(
          path:
              '${config.apiBaseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-wallet-assets/post-transfer-balance/history-sync-capability',
          queryParameters: fields,
        ),
      );
      request.headers.set('token', _sign(fields));
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      final envelope = jsonDecode(body);
      final code = envelope is Map
          ? int.tryParse(envelope['code']?.toString() ?? '')
          : null;
      if (response.statusCode != HttpStatus.ok || code != HttpStatus.ok) {
        throw HttpException('History sync capability request failed');
      }
      final data = envelope is Map ? envelope['data'] : null;
      return data is Map && _boolValue(data['historySyncSupported']);
    } finally {
      client.close(force: true);
    }
  }

  Future<void> reportAccepted(AcceptedTransactionPayload payload) async {
    final fields = {
      ...payload.formFields,
      'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
    };
    final client = HttpClient();
    try {
      final request = await client.postUrl(
        config.apiBaseUri.replace(
          path:
              '${config.apiBaseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-ledger/accepted',
        ),
      );
      request.headers.set('token', _sign(fields));
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
      );
      request.write(
        fields.entries
            .map(
              (entry) =>
                  '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
            )
            .join('&'),
      );
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Transaction report failed (${response.statusCode})',
        );
      }
      final envelope = jsonDecode(body);
      final code = envelope is Map
          ? int.tryParse(envelope['code']?.toString() ?? '')
          : null;
      if (envelope is! Map || code != HttpStatus.ok) {
        throw HttpException(
          envelope is Map
              ? envelope['msg']?.toString() ?? 'Transaction report failed'
              : 'Transaction report failed',
        );
      }
    } finally {
      client.close(force: true);
    }
  }

  bool _boolValue(Object? value) => switch (value) {
    bool result => result,
    num result => result != 0,
    String result => result.toLowerCase() == 'true' || result == '1',
    _ => false,
  };

  Future<List<TransactionRecord>> getPage({
    required int start,
    int limit = 20,
  }) async {
    final repository = WalletRepository(database);
    final wallet = walletId == null
        ? await repository.getCurrent()
        : await repository.getById(walletId!);
    if (wallet == null) return const [];
    final network = config.isMainnet
        ? WalletNetwork.mainnet
        : WalletNetwork.testnet;
    // Ownership is independent of the selected transaction network. For example,
    // SOL uses the same public address on mainnet/devnet, while wallet setup may
    // only have saved an asset row for mainnet. The ledger request below applies
    // the network filter; asset metadata must still use that network exclusively.
    final ownedAddresses = await AddressRepository(database)
        .listForWallet(wallet.id);
    final addressRecords = ownedAddresses
        .where((record) => record.network == network)
        .toList(growable: false);
    final cacheRepository = CacheRepository(database);
    final assetCatalog = await cacheRepository.get(
      'asset_catalog:${network.name}',
    );
    final tokenCatalog = await cacheRepository.get(
      'coin_management_catalog:${network.name}',
    );
    final catalogIcons = <String, String>{
      ..._catalogIcons([assetCatalog, tokenCatalog]),
      ...await loadNetworkIcons(config),
    };
    final addresses = <String>{
      for (final record in ownedAddresses)
        if (record.address.trim().isNotEmpty) record.address.trim(),
    }.join(',');
    if (addresses.isEmpty) return const [];

    final fields = <String, String>{
      'network': network.name,
      'addresses': addresses,
      'start': start.toString(),
      'limit': limit.toString(),
    };
    final client = HttpClient();
    try {
      final request = await client.getUrl(
        config.apiBaseUri.replace(
          path:
              '${config.apiBaseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-ledger/records',
          queryParameters: fields,
        ),
      );
      request.headers.set('token', _sign(fields));
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('Server unavailable (${response.statusCode})');
      }
      final envelope = jsonDecode(body);
      final code = envelope is Map
          ? int.tryParse(envelope['code'].toString())
          : null;
      if (envelope is! Map || code != HttpStatus.ok) {
        throw HttpException(
          envelope is Map
              ? envelope['msg']?.toString() ?? 'Request failed'
              : 'Request failed',
        );
      }
      final data = envelope['data'];
      if (data is! List) return const [];
      final records = data
          .whereType<Map<Object?, Object?>>()
          .map(
            (item) => TransactionRecord.fromJson(
              item.map((key, value) => MapEntry(key.toString(), value)),
            ),
          )
          .toList(growable: false);
      return records
          .map(
            (record) => record.copyWith(
              iconUrl: resolvedTransactionRecordIcon(
                record,
                addressRecords,
                catalogIcons,
              ),
              networkIconUrl: transactionRecordNetworkIcon(
                record,
                catalogIcons,
              ),
            ),
          )
          .toList(growable: false);
    } finally {
      client.close(force: true);
    }
  }

  String _sign(Map<String, String> fields) {
    const authKey = r'9$kP7sR2vBn5@zXqLgT8mDf3&cJwYhN0aU6';
    final keys = fields.keys.toList()..sort();
    final input = keys.map((key) => fields[key]!).join() + authKey;
    return sha1
        .convert(utf8.encode(base64Encode(utf8.encode(input))))
        .toString();
  }
}

bool walletHistorySyncCapability({
  required String network,
  required String chainCode,
}) {
  final normalized = chainCode.trim().toUpperCase();
  if (normalized.startsWith('EVM:')) {
    const mainnetEvmChainIds = {
      '137',
      '42161',
      '59144',
      '81457',
      '199',
      '42220',
      '252',
      '5000',
      '4352',
      '204',
      '167000',
      '50',
      '33139',
      '480',
      '146',
      '130',
      '2741',
      '80094',
      '143',
      '999',
      '747474',
      '1329',
      '988',
      '9745',
      '4326',
      '4663',
      '5042',
    };
    return network.trim().toLowerCase() == 'mainnet' &&
        mainnetEvmChainIds.contains(normalized.substring(4));
  }
  return const {
    'BITCOIN',
    'BTC',
    'ETHEREUM',
    'ETH',
    'SOLANA',
    'SOL',
    'TRON',
    'TRX',
    'TON',
    'TONCOIN',
    'SUI',
    'APTOS',
    'APT',
    'XRP',
    'RIPPLE',
  }.contains(normalized);
}

String? resolvedTransactionRecordIcon(
  TransactionRecord record,
  List<AddressRecord> assets,
  Map<String, String> catalogIcons,
) {
  final assetIcon = transactionRecordTokenIcon(record, assets, catalogIcons);
  if (!record.isContract && assetIcon?.trim().isNotEmpty == true) {
    return assetIcon;
  }
  if (record.iconUrl?.trim().isNotEmpty == true) return record.iconUrl;
  return assetIcon;
}

String? transactionRecordNativeIcon(TransactionRecord record) {
  if (record.isContract) return null;
  // Native identity comes from the chain, not an unscoped symbol catalog or
  // ledger artwork. A same-symbol token must not replace the native coin icon.
  return nativeTokenIconAsset(walletNativeSymbolForChain(record.chain));
}

String? transactionRecordNetworkIcon(
  TransactionRecord record,
  Map<String, String> catalogIcons,
) {
  if (!record.isContract) return null;
  final chain = record.chain.trim().toUpperCase();
  final candidates = switch (chain) {
    'APT' || 'APTOS' => const ['APTOS', 'APT'],
    'TRX' || 'TRON' => const ['TRON', 'TRX'],
    'ETH' || 'ETHEREUM' => const ['ETHEREUM', 'ETH'],
    'ARBITRUM' || 'ARBITRUM_ONE' => const ['ARBITRUM', 'ARBITRUM_ONE'],
    'SOL' || 'SOLANA' => const ['SOLANA', 'SOL'],
    _ => [chain],
  };
  for (final candidate in candidates) {
    final icon = catalogIcons[candidate]?.trim();
    if (icon != null && icon.isNotEmpty) return icon;
  }
  if (chain == 'ARBITRUM' || chain == 'ARBITRUM_ONE') {
    return 'https://raw.githubusercontent.com/trustwallet/assets/master/blockchains/arbitrum/info/logo.png';
  }
  return null;
}

String? transactionRecordTokenIcon(
  TransactionRecord record,
  List<AddressRecord> assets, [
  Map<String, String> catalogIcons = const {},
]) {
  final nativeIcon = transactionRecordNativeIcon(record);
  if (nativeIcon != null) return nativeIcon;
  final matchingAssets = assets.where(
    (asset) =>
        (record.isContract
            ? asset.addressType == AddressType.contract &&
                  _transactionContractMatches(record, asset)
            : asset.addressType != AddressType.contract) &&
        asset.network.name == record.network &&
        (record.isContract ||
            asset.symbol.trim().toLowerCase() ==
                record.symbol.trim().toLowerCase()) &&
        _transactionChainMatches(asset.tokenCode, record.chain),
  );
  if (!record.isContract &&
      (record.symbol.trim().toUpperCase() == 'ARB_ETH' ||
          record.chain.trim().toUpperCase().contains('ARBITRUM'))) {
    return 'assets/native_wallet/eth_icon.png';
  }
  final addressIcon = matchingAssets
      .map((asset) => asset.logoUrl.trim())
      .where((icon) => icon.isNotEmpty)
      .firstOrNull;
  // A contract asset must never inherit its chain's catalog icon. Match the
  // asset by contract first; unknown tokens render their symbol placeholder.
  if (record.isContract) return addressIcon;
  final candidates = {
    record.symbol,
    record.tokenName,
    record.chain,
    ...matchingAssets.map((asset) => asset.tokenCode),
  };
  for (final candidate in candidates) {
    final icon = catalogIcons[candidate.trim().toUpperCase()]?.trim();
    if (icon != null && icon.isNotEmpty) return icon;
  }
  return addressIcon;
}

bool _transactionContractMatches(
  TransactionRecord record,
  AddressRecord asset,
) {
  final expected = record.contractAddress?.trim() ?? '';
  final actual = asset.contractAddress.trim();
  return expected.isNotEmpty &&
      actual.isNotEmpty &&
      _normalizedContract(record.chain, expected) ==
          _normalizedContract(record.chain, actual);
}

Map<String, String> _catalogIcons(List<Object?> catalogs) => {
  for (final catalog in catalogs)
    for (final item in catalog is List ? catalog : const [])
      if (item is Map &&
          item['symbol'] is String &&
          item['icon'] is String &&
          (item['icon'] as String).trim().isNotEmpty)
        (item['symbol'] as String).trim().toUpperCase():
            (item['icon'] as String).trim(),
};

String _historyChainCode(String value) {
  final canonical = canonicalWalletChainCode(value);
  return switch (canonical) {
    'BSC' => 'EVM:56',
    'ARBITRUM_ONE' => 'EVM:42161',
    'OPTIMISM' => 'EVM:10',
    'BASE' => 'EVM:8453',
    'AVAX' => 'EVM:43114',
    'MNT' => 'EVM:5000',
    'FLOW EVM TESTNET' => 'FLOW',
    _ => canonical,
  };
}

String _normalizedContract(String chain, String contract) {
  final code = _historyChainCode(chain);
  // Base58 and other non-EVM token identifiers must retain their case.
  return code.startsWith('EVM:') || code == 'FLOW'
      ? contract.trim().toLowerCase()
      : contract.trim();
}

bool _transactionChainMatches(String left, String right) =>
    _historyChainCode(left) == _historyChainCode(right);
