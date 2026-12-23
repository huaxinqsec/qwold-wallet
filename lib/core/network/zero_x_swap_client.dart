import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../logging/app_logger.dart';
import 'wallet_server_build_client.dart';

class ZeroXSwapException implements Exception {
  const ZeroXSwapException(this.message, {this.code = 'SWAP_REQUEST_FAILED'});

  final String message;
  final String code;

  @override
  String toString() => 'ZeroXSwapException($message)';
}

class ZeroXSwapToken {
  const ZeroXSwapToken({
    required this.chainId,
    required this.coinId,
    required this.name,
    required this.symbol,
    required this.address,
    required this.decimals,
    required this.nativeAsset,
    this.icon,
    this.tokenType,
  });

  factory ZeroXSwapToken.fromJson(Map<String, Object?> json) => ZeroXSwapToken(
    chainId: int.parse(json['chainId'].toString()),
    coinId: int.parse(json['coinId'].toString()),
    name: json['name']?.toString() ?? '',
    symbol: json['symbol']?.toString() ?? '',
    address: json['address']?.toString() ?? '',
    decimals: int.parse(json['decimals'].toString()),
    nativeAsset: switch (json['nativeAsset']) {
      bool value => value,
      num value => value != 0,
      String value => value == '1' || value.toLowerCase() == 'true',
      _ => false,
    },
    icon: json['icon']?.toString(),
    tokenType: json['tokenType']?.toString(),
  );

  final int chainId;
  final int coinId;
  final String name;
  final String symbol;
  final String address;
  final int decimals;
  final bool nativeAsset;
  final String? icon;
  final String? tokenType;
}

class SwapCatalogToken {
  const SwapCatalogToken({
    required this.chainId,
    required this.coinId,
    required this.name,
    required this.symbol,
    required this.address,
    required this.decimals,
    required this.nativeAsset,
    this.icon,
    this.tokenType,
  });

  factory SwapCatalogToken.fromJson(Map<String, Object?> json) {
    final address = json['address']?.toString().trim() ?? '';
    return SwapCatalogToken(
      chainId: json['chainId']?.toString().trim() ?? '',
      coinId: int.tryParse(json['coinId']?.toString() ?? '') ?? 0,
      name: json['name']?.toString() ?? '',
      symbol: json['symbol']?.toString() ?? '',
      address: address,
      decimals: int.tryParse(json['decimals']?.toString() ?? '') ?? -1,
      nativeAsset: switch (json['nativeAsset']) {
        bool value => value,
        num value => value != 0,
        String value => value == '1' || value.toLowerCase() == 'true',
        _ => address.isEmpty,
      },
      icon: json['icon']?.toString(),
      tokenType: json['tokenType']?.toString(),
    );
  }

  final String chainId;
  final int coinId;
  final String name;
  final String symbol;
  final String address;
  final int decimals;
  final bool nativeAsset;
  final String? icon;
  final String? tokenType;
}

class ZeroXCrossChainPair {
  const ZeroXCrossChainPair({
    required this.originChainId,
    required this.destinationChainId,
  });

  factory ZeroXCrossChainPair.fromJson(Map<String, Object?> json) =>
      ZeroXCrossChainPair(
        originChainId: json['originChainId'].toString(),
        destinationChainId: json['destinationChainId'].toString(),
      );

  final String originChainId;
  final String destinationChainId;
}

class ZeroXCrossChainSources {
  const ZeroXCrossChainSources({
    required this.enabledChainIds,
    required this.pairs,
    this.chains = const [],
  });

  final Set<String> enabledChainIds;
  final Set<ZeroXCrossChainPair> pairs;
  final List<ZeroXCrossChainNetwork> chains;
}

class ZeroXCrossChainNetwork {
  const ZeroXCrossChainNetwork({
    required this.chainId,
    required this.name,
    required this.walletChainCode,
    required this.executable,
  });

  factory ZeroXCrossChainNetwork.fromJson(Map<String, Object?> json) =>
      ZeroXCrossChainNetwork(
        chainId: json['chainId'].toString().trim(),
        name: json['name']?.toString().trim() ?? '',
        walletChainCode: json['walletChainCode']?.toString().trim() ?? '',
        executable: json['executable'] == true,
      );

  final String chainId;
  final String name;
  final String walletChainCode;
  final bool executable;
}

class ZeroXSwapClient {
  const ZeroXSwapClient({
    required this.baseUri,
    this.timeout = const Duration(seconds: 20),
    this.preparationTimeout = const Duration(seconds: 30),
  });

  final Uri baseUri;
  final Duration timeout;
  final Duration preparationTimeout;

  Future<List<ZeroXSwapToken>> tokens({required int chainId}) async {
    final data = await _post('tokens', {'chainId': chainId.toString()});
    if (data is! List) {
      throw const ZeroXSwapException('Invalid swap token catalog.');
    }
    return data
        .whereType<Map<Object?, Object?>>()
        .map((item) => ZeroXSwapToken.fromJson(Map<String, Object?>.from(item)))
        .where(
          (item) =>
              item.chainId == chainId &&
              item.symbol.isNotEmpty &&
              item.address.isNotEmpty &&
              item.decimals >= 0 &&
              item.decimals <= 36,
        )
        .toList(growable: false);
  }

  Future<List<SwapCatalogToken>> catalogTokens({
    required String chainId,
  }) async {
    final data = await _getChainRegistryAssets(chainId: chainId);
    if (data is! List) {
      throw const ZeroXSwapException('Invalid token catalog.');
    }
    return data
        .whereType<Map<Object?, Object?>>()
        .map(
          (item) => SwapCatalogToken.fromJson(Map<String, Object?>.from(item)),
        )
        .where(
          (item) => item.chainId.isNotEmpty && item.symbol.trim().isNotEmpty,
        )
        .toList(growable: false);
  }

  Future<Map<String, Object?>> price({
    required int chainId,
    required String sellToken,
    required String buyToken,
    required String sellAmount,
    required String taker,
  }) async {
    final data = await _post('price', {
      'chainId': chainId.toString(),
      'sellToken': sellToken,
      'buyToken': buyToken,
      'sellAmount': sellAmount,
      'taker': taker,
    });
    if (data is! Map) {
      throw const ZeroXSwapException('Invalid 0x response data.');
    }
    return data.map((key, value) => MapEntry(key.toString(), value as Object?));
  }

  Future<Map<String, Object?>> solanaPrice({
    required String sellToken,
    required String buyToken,
    required String sellAmount,
    required String taker,
  }) async {
    final data = await _post('solana/price', {
      'sellToken': sellToken,
      'buyToken': buyToken,
      'sellAmount': sellAmount,
      'taker': taker,
    });
    if (data is! Map) {
      throw const ZeroXSwapException('Invalid 0x Solana response data.');
    }
    return data.map((key, value) => MapEntry(key.toString(), value as Object?));
  }

  Future<Map<String, Object?>> prepareSolanaSwap({
    required String sellToken,
    required String buyToken,
    required String sellAmount,
    required String taker,
    int slippageBps = 100,
  }) async {
    final data = await _post('solana/swap/prepare', {
      'sellToken': sellToken,
      'buyToken': buyToken,
      'sellAmount': sellAmount,
      'taker': taker,
      'slippageBps': slippageBps.toString(),
    });
    if (data is! Map) {
      throw const ZeroXSwapException(
        'Invalid Solana swap preparation response.',
      );
    }
    return data.map((key, value) => MapEntry(key.toString(), value as Object?));
  }

  Future<String> approvalStatus({
    required int chainId,
    required String senderAddr,
    required String token,
    required String spender,
    required String amount,
    required String txid,
  }) async {
    final data = await _post('approval/status', {
      'chainId': chainId.toString(),
      'senderAddr': senderAddr,
      'token': token,
      'spender': spender,
      'amount': amount,
      'txid': txid,
    });
    final status = data is Map ? data['status'] : null;
    if (!const ['pending', 'confirmed', 'reverted'].contains(status)) {
      throw const ZeroXSwapException('Invalid approval status response.');
    }
    return status as String;
  }

  Future<Map<String, Object?>> prepareSwap({
    required int chainId,
    required String sellToken,
    required String buyToken,
    required String sellAmount,
    required String taker,
    required String provider,
    int slippageBps = 100,
  }) async {
    final data = await _post('swap/prepare', {
      'chainId': chainId.toString(),
      'sellToken': sellToken,
      'buyToken': buyToken,
      'sellAmount': sellAmount,
      'taker': taker,
      'provider': provider,
      'slippageBps': slippageBps.toString(),
    });
    if (data is! Map) {
      throw const ZeroXSwapException('Invalid swap preparation response.');
    }
    return data.map((key, value) => MapEntry(key.toString(), value as Object?));
  }

  Future<ZeroXCrossChainSources> crossChainSources() async {
    final data = await _post('cross-chain/sources', const {});
    if (data is! Map || data['bridges'] is! List) {
      throw const ZeroXSwapException('Invalid cross-chain sources response.');
    }
    final enabledChainIds = <String>{};
    final rawEnabledChainIds = data['enabledChainIds'];
    if (rawEnabledChainIds is List) {
      for (final value in rawEnabledChainIds) {
        final chainId = value.toString().trim();
        if (chainId.isNotEmpty) enabledChainIds.add(chainId);
      }
    }
    final pairs = <String, ZeroXCrossChainPair>{};
    final chains = <ZeroXCrossChainNetwork>[];
    final rawChains = data['chains'];
    if (rawChains is List) {
      for (final value in rawChains) {
        if (value is! Map) continue;
        final chain = ZeroXCrossChainNetwork.fromJson(
          Map<String, Object?>.from(value),
        );
        if (chain.chainId.isEmpty || chain.name.isEmpty) continue;
        chains.add(chain);
        enabledChainIds.add(chain.chainId);
      }
    }
    for (final bridge in data['bridges'] as List) {
      if (bridge is! Map || bridge['chainPairs'] is! List) continue;
      for (final value in bridge['chainPairs'] as List) {
        if (value is! Map) continue;
        final pair = ZeroXCrossChainPair.fromJson(
          Map<String, Object?>.from(value),
        );
        pairs['${pair.originChainId}:${pair.destinationChainId}'] = pair;
        enabledChainIds
          ..add(pair.originChainId)
          ..add(pair.destinationChainId);
      }
    }
    if (enabledChainIds.isEmpty) {
      throw const ZeroXSwapException(
        'Cross-chain sources did not return enabled chains.',
      );
    }
    return ZeroXCrossChainSources(
      enabledChainIds: Set.unmodifiable(enabledChainIds),
      pairs: Set.unmodifiable(pairs.values),
      chains: List.unmodifiable(chains),
    );
  }

  Future<Set<ZeroXCrossChainPair>> crossChainPairs() async =>
      (await crossChainSources()).pairs;

  Future<List<SwapCatalogToken>> crossChainTokens({
    required String chainId,
  }) async {
    final data = await _post('cross-chain/tokens', {'chainId': chainId});
    if (data is! List) {
      throw const ZeroXSwapException('Invalid cross-chain token catalog.');
    }
    return data
        .whereType<Map<Object?, Object?>>()
        .map(
          (item) => SwapCatalogToken.fromJson(Map<String, Object?>.from(item)),
        )
        .where(
          (item) =>
              item.symbol.trim().isNotEmpty &&
              (item.address.trim().isNotEmpty || item.nativeAsset) &&
              item.decimals >= 0 &&
              item.decimals <= 36,
        )
        .toList(growable: false);
  }

  Future<Map<String, Object?>> crossChainPrice({
    required String originChainId,
    required String destinationChainId,
    required String sellToken,
    required String buyToken,
    required String sellAmount,
    required String originAddress,
    required String destinationAddress,
  }) async {
    final data = await _post('cross-chain/price', {
      'originChainId': originChainId.toString(),
      'destinationChainId': destinationChainId.toString(),
      'sellToken': sellToken,
      'buyToken': buyToken,
      'sellAmount': sellAmount,
      'originAddress': originAddress,
      'destinationAddress': destinationAddress,
    });
    if (data is! Map) {
      throw const ZeroXSwapException('Invalid cross-chain quote response.');
    }
    return data.map((key, value) => MapEntry(key.toString(), value as Object?));
  }

  Future<Map<String, Object?>> maximumNativeSwap({
    required String originChainId,
    required String destinationChainId,
    required String sellToken,
    required String buyToken,
    required String sellAmount,
    required String originAddress,
    required String destinationAddress,
    String provider = 'auto',
  }) async {
    final data = await _post('swap/maximum', {
      'originChainId': originChainId,
      'destinationChainId': destinationChainId,
      'sellToken': sellToken,
      'buyToken': buyToken,
      'sellAmount': sellAmount,
      'originAddress': originAddress,
      'destinationAddress': destinationAddress,
      'provider': provider,
    });
    if (data is! Map) {
      throw const ZeroXSwapException('Invalid MAX sizing response.');
    }
    return data.map((key, value) => MapEntry(key.toString(), value as Object?));
  }

  Future<Map<String, Object?>> prepareCrossChainSwap({
    required String originChainId,
    required String destinationChainId,
    required String sellToken,
    required String buyToken,
    required String sellAmount,
    required String originAddress,
    required String destinationAddress,
    required String provider,
    int slippageBps = 100,
  }) async {
    final data = await _post('cross-chain/swap/prepare', {
      'originChainId': originChainId.toString(),
      'destinationChainId': destinationChainId.toString(),
      'sellToken': sellToken,
      'buyToken': buyToken,
      'sellAmount': sellAmount,
      'originAddress': originAddress,
      'destinationAddress': destinationAddress,
      'provider': provider,
      'slippageBps': slippageBps.toString(),
    });
    if (data is! Map) {
      throw const ZeroXSwapException(
        'Invalid cross-chain preparation response.',
      );
    }
    return data.map((key, value) => MapEntry(key.toString(), value as Object?));
  }

  Future<Map<String, Object?>> crossChainStatus({
    required String originChainId,
    required String originTxHash,
    String provider = '0x',
    String quoteId = '',
    String bridgeId = '',
  }) async {
    final data = await _post('cross-chain/status', {
      'originChainId': originChainId,
      'originTxHash': originTxHash,
      'provider': provider,
      if (quoteId.isNotEmpty) 'quoteId': quoteId,
      if (bridgeId.isNotEmpty) 'bridgeId': bridgeId,
    });
    if (data is! Map) {
      throw const ZeroXSwapException('Invalid cross-chain status response.');
    }
    return data.map((key, value) => MapEntry(key.toString(), value as Object?));
  }

  Future<Map<String, Object?>> prepareApproval({
    required int chainId,
    required String senderAddress,
    required String token,
    required String spender,
    required String amount,
    String provider = '0x',
  }) async {
    final data = await _post('approval/prepare', {
      'chainId': chainId.toString(),
      'senderAddr': senderAddress,
      'token': token,
      'spender': spender,
      'amount': amount,
      'provider': provider,
    });
    if (data is! Map) {
      throw const ZeroXSwapException('Invalid approval preparation response.');
    }
    return data.map((key, value) => MapEntry(key.toString(), value as Object?));
  }

  Future<Object?> _post(String endpoint, Map<String, String> parameters) async {
    final signedParameters = <String, String>{
      ...parameters,
      'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
    };
    final uri = baseUri.replace(
      path:
          '${baseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-swap/0x/$endpoint',
      query: null,
      fragment: null,
    );
    final started = Stopwatch()..start();
    final logContext = <String, Object?>{
      'endpoint': endpoint,
      'chainId': parameters['chainId'] ?? parameters['originChainId'],
      'provider': parameters['provider'],
    };
    final requestTimeout =
        endpoint.endsWith('/prepare') || endpoint.endsWith('/maximum')
        ? preparationTimeout
        : timeout;
    final client = HttpClient()..connectionTimeout = requestTimeout;
    try {
      Future<Object?> exchange() async {
        final request = await client.postUrl(uri);
        request.headers.contentType = ContentType(
          'application',
          'x-www-form-urlencoded',
          charset: 'UTF-8',
        );
        request.headers.set('Token', walletServerToken(signedParameters));
        request.write(
          signedParameters.entries
              .map(
                (entry) =>
                    '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
              )
              .join('&'),
        );
        final response = await request.close();
        final responseText = await utf8.decoder.bind(response).join();
        if (response.statusCode != HttpStatus.ok) {
          throw ZeroXSwapException(
            'HTTP ${response.statusCode}: $responseText',
            code: response.statusCode == HttpStatus.serviceUnavailable
                ? 'SWAP_SERVICE_UNAVAILABLE'
                : 'SWAP_HTTP_${response.statusCode}',
          );
        }
        final decoded = jsonDecode(responseText);
        if (decoded is! Map) {
          throw const ZeroXSwapException('Invalid response envelope.');
        }
        final responseCode = int.tryParse(decoded['code'].toString());
        if (responseCode != HttpStatus.ok && responseCode != 0) {
          final message =
              (decoded['msg'] ?? decoded['message'] ?? decoded['err'])
                  ?.toString() ??
              'Server returned code ${decoded['code']}.';
          throw ZeroXSwapException(
            message,
            // Existing servers wrap the Node connection failure in code 500.
            code:
                responseCode == HttpStatus.serviceUnavailable ||
                    message.contains('Node swap build API request failed')
                ? 'SWAP_SERVICE_UNAVAILABLE'
                : 'SWAP_SERVER_${responseCode ?? 'INVALID'}',
          );
        }
        return decoded['data'];
      }

      try {
        return await exchange().timeout(requestTimeout);
      } catch (error, stackTrace) {
        AppLogger.error(
          'Swap HTTP request failed',
          error: error,
          stackTrace: stackTrace,
          context: {
            ...logContext,
            'elapsedMs': started.elapsedMilliseconds,
            if (error is ZeroXSwapException) 'failureCode': error.code,
          },
        );
        rethrow;
      }
    } on TimeoutException {
      throw ZeroXSwapException(
        endpoint.endsWith('/prepare')
            ? 'Swap preparation request timed out.'
            : '0x price request timed out.',
        code: 'SWAP_REQUEST_TIMEOUT',
      );
    } on FormatException {
      throw const ZeroXSwapException('Invalid 0x response body.');
    } finally {
      client.close(force: true);
    }
  }

  Future<Object?> _getChainRegistryAssets({required String chainId}) async {
    final signedParameters = <String, String>{
      'chainId': chainId,
      'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
    };
    final uri = baseUri.replace(
      path:
          '${baseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-chain-registry/assets',
      queryParameters: signedParameters,
      fragment: null,
    );
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      request.headers.set('Token', walletServerToken(signedParameters));
      final response = await request.close().timeout(timeout);
      final responseText = await utf8.decoder
          .bind(response)
          .join()
          .timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw ZeroXSwapException('HTTP ${response.statusCode}: $responseText');
      }
      final decoded = jsonDecode(responseText);
      if (decoded is! Map) {
        throw const ZeroXSwapException('Invalid response envelope.');
      }
      final responseCode = int.tryParse(decoded['code'].toString());
      if (responseCode != HttpStatus.ok && responseCode != 0) {
        throw ZeroXSwapException(
          (decoded['msg'] ?? decoded['message'] ?? decoded['err'])
                  ?.toString() ??
              'Server returned code ${decoded['code']}.',
        );
      }
      return decoded['data'];
    } on TimeoutException {
      throw const ZeroXSwapException('Token catalog request timed out.');
    } on FormatException {
      throw const ZeroXSwapException('Invalid token catalog response body.');
    } finally {
      client.close(force: true);
    }
  }
}
