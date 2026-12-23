import 'dart:convert';

import 'package:qwold/core/data/models/wallet_chain_codes.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:crypto/crypto.dart';

/// Only immutable address identities participate; prices, labels and icons do not.
/// JSON arrays provide unambiguous framing and preserve address case.
String receiveAddressManifest(Object? payload) {
  final identities = <String>[];
  void visit(Object? node, List<String> path) {
    if (node is String) {
      try {
        visit(jsonDecode(node), path);
      } on FormatException {
        /* metadata */
      }
    } else if (node is List) {
      for (var i = 0; i < node.length; i++) {
        visit(node[i], [...path, '$i']);
      }
    } else if (node is Map) {
      if (node['address'] != null && node['address'] is! String) {
        throw const FormatException('Invalid receive address value');
      }
      if (node['address'] is String && (node['address'] as String).isNotEmpty) {
        identities.add(
          jsonEncode([
            path,
            node['address'],
            node['type'] ?? node['addressType'] ?? 'defaultAddress',
            node['code'],
            node['symbol'],
          ]),
        );
      } else {
        for (final key in node.keys) {
          visit(node[key], [...path, key.toString()]);
        }
      }
    }
  }

  Object? root = payload;
  for (var i = 0; i < 6; i++) {
    if (root is String) {
      root = jsonDecode(root);
    } else if (root is Map && root['addressObj'] != null) {
      root = root['addressObj'];
    } else if (root is Map && root['data'] != null) {
      root = root['data'];
    } else {
      break;
    }
  }
  visit(root, []);
  if (identities.isEmpty) throw const FormatException('No receive addresses');
  identities.sort();
  return jsonEncode(['qwold-receive-addresses', 1, identities]);
}

String receiveAddressDigest(Object? payload) =>
    sha256.convert(utf8.encode(receiveAddressManifest(payload))).toString();

List<AddressRecord> receiveAddressRecords(
  Object? value,
  String walletId,
  WalletNetwork network,
) {
  return _receiveAddressRecords(value, walletId, network);
}

List<AddressRecord> _receiveAddressRecords(
  Object? value,
  String walletId,
  WalletNetwork network, {
  void Function(AddressRecord record, String type)? onAddress,
}) {
  final result = <AddressRecord>[];
  void visit(Object? node, [String hint = '']) {
    if (node is String) {
      Object? decoded;
      try {
        decoded = jsonDecode(node);
      } on FormatException {
        return;
      }
      visit(decoded, hint);
    } else if (node is Map) {
      if (node['address'] != null && node['address'] is! String) {
        throw const FormatException('Invalid receive address value');
      }
      final address = node['address'] as String? ?? '';
      if (address.isNotEmpty) {
        final rawCode =
            (hint.isNotEmpty ? hint : (node['symbol'] ?? node['code'] ?? ''))
                .toString();
        final code = rawCode.toLowerCase();
        final isEvmChainId = RegExp(
          r'^(0x[0-9a-f]+|[0-9]+)$',
          caseSensitive: false,
        ).hasMatch(code);
        final specificNetwork = switch (code) {
          'bitcoin' ||
          'fractalbitcoin' ||
          'bell' ||
          'doge' ||
          'ltc' ||
          'bsv' ||
          'bch' => WalletNetwork.mainnet,
          'bitcointestnet' ||
          'fractalbitcointestnet' ||
          'belltestnet' => WalletNetwork.testnet,
          _ => null,
        };
        if (specificNetwork != null && specificNetwork != network) {
          return;
        }
        final normalizedCode = switch (code.toLowerCase()) {
          'bitcoin' || 'bitcointestnet' => 'BTC',
          'ethereum' => 'ETH',
          'tron' => 'TRON',
          'fractalbitcoin' || 'fractalbitcointestnet' => 'FB',
          'belltestnet' => 'BELL',
          _ when isEvmChainId => 'EVM',
          _ => code,
        };
        final record = AddressRecord(
          walletId: walletId,
          tokenCode: normalizedCode,
          network: network,
          address: address,
          addressType: AddressType.defaultAddress,
          name:
              (node['name'] ??
                      (code == 'bitcointestnet'
                          ? 'Bitcoin Testnet'
                          : code == 'bsc'
                          ? 'BNB Chain'
                          : code == 'evm'
                          ? 'Ethereum'
                          : normalizedCode))
                  .toString(),
          symbol: normalizedCode,
          logoUrl: (node['icon'] ?? node['logo'] ?? '').toString(),
        );
        result.add(record);
        onAddress?.call(
          record,
          (node['type'] ?? node['addressType'] ?? 'defaultAddress').toString(),
        );
      } else {
        node.forEach((key, child) => visit(child, key.toString()));
      }
    } else if (node is List) {
      for (final child in node) {
        visit(child, hint);
      }
    }
  }

  if (value is Map && value['addressObj'] != null) {
    visit(value['addressObj']);
  } else if (value is Map && value['data'] is Map) {
    final data = value['data'] as Map;
    visit(data['addressObj'] ?? data);
  } else {
    visit(value);
  }
  return result;
}

/// One identity per address, independent of map/list ordering and JSON paths.
/// Retain all enrolled identities when a chain is hidden or removed.
Map<String, String> receiveAddressEntriesV2(
  Object? payload,
  String walletId, {
  WalletNetwork? network,
}) {
  final entries = <String, String>{};
  for (final selected in network == null ? WalletNetwork.values : [network]) {
    _receiveAddressRecords(
      payload,
      walletId,
      selected,
      onAddress: (record, type) {
        final chain = canonicalWalletChainCode(record.tokenCode);
        if (chain.isEmpty) throw const FormatException('Missing receive chain');
        final identity = jsonEncode([
          'qwold-receive-address',
          2,
          walletId,
          selected.name,
          chain,
          type,
          record.address,
        ]);
        entries[sha256.convert(utf8.encode(identity)).toString()] = identity;
      },
    );
  }
  if (entries.isEmpty) throw const FormatException('No receive addresses');
  return entries;
}
