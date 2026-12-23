import 'dart:convert';

import 'package:qwold/core/data/models/wallet_chain_codes.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:sqflite/sqflite.dart';

/// Materializes address identities from the saved derivation payload per network.
/// Shared-address chains retain their address; UTXO derivations keep their network.
class WalletGeneratedAddressRepository {
  const WalletGeneratedAddressRepository(this._database);
  final Database _database;

  WalletNetwork? normalizedNetworkKey(String key) =>
      switch (key.toLowerCase()) {
        'bitcoin' ||
        'fractalbitcoin' ||
        'doge' ||
        'ltc' ||
        'bsv' ||
        'bch' ||
        'bell' => WalletNetwork.mainnet,
        'bitcointestnet' ||
        'fractalbitcointestnet' ||
        'belltestnet' => WalletNetwork.testnet,
        _ => null,
      };

  Future<void> ensureAllNetworks(String walletId, Object? payload) async {
    for (final network in WalletNetwork.values) {
      await ensureNetwork(walletId, network, payload);
    }
  }

  Future<void> ensureNetwork(
    String walletId,
    WalletNetwork network,
    Object? payload,
  ) async {
    final repository = AddressRepository(_database);
    final records = <AddressRecord>[];
    if (payload is String) {
      try {
        payload = jsonDecode(payload);
      } catch (_) {
        return;
      }
    }
    Object? root = payload;
    for (var i = 0; i < 3; i++) {
      if (root is String) {
        try {
          root = jsonDecode(root);
        } catch (_) {
          return;
        }
      }
      if (root is Map && root['addressObj'] != null) {
        root = root['addressObj'];
      } else if (root is Map && root['data'] != null) {
        root = root['data'];
      } else {
        break;
      }
    }
    void visit(Object? value, [String key = '']) {
      if (value is List) {
        for (final child in value) {
          visit(child, key);
        }
        return;
      }
      final node = value is Map ? value : null;
      if (node != null) {
        final address = node['address']?.toString() ?? '';
        if (address.isNotEmpty) {
          final code = key;
          if (normalizedNetworkKey(key) case final networkKey?) {
            if (networkKey != network) return;
          }
          final normalizedKey = code.toLowerCase();
          final isEvmChainId = RegExp(
            r'^(0x[0-9a-f]+|[0-9]+)$',
            caseSensitive: false,
          ).hasMatch(normalizedKey);
          final normalizedCode = canonicalWalletChainCode(
            isEvmChainId
                ? normalizedKey
                : switch (normalizedKey) {
                    'bitcointestnet' => 'BTC',
                    'belltestnet' => 'BELL',
                    'fractalbitcoin' || 'fractalbitcointestnet' => 'FB',
                    _ => code,
                  },
          );
          final typeName = (node['type'] ?? node['addressType'])?.toString();
          final type =
              AddressType.values
                  .where((item) => item.name == typeName)
                  .firstOrNull ??
              AddressType.defaultAddress;
          records.add(
            AddressRecord(
              walletId: walletId,
              tokenCode: normalizedCode,
              network: network,
              address: address,
              addressType: type,
              publicKey: node['publicKey']?.toString(),
              compressedPublicKey: node['compressedPublicKey']?.toString(),
              name: (node['name'] ?? normalizedCode).toString(),
              symbol: walletNativeSymbolForChain(normalizedCode),
              logoUrl: (node['icon'] ?? node['logo'] ?? '').toString(),
            ),
          );
        } else {
          node.forEach((childKey, child) => visit(child, childKey.toString()));
        }
      }
    }

    visit(root);
    final existing = await repository.listForWallet(walletId, network: network);
    for (final record in records) {
      // Rehydration supplies missing address identities, never resets balances.
      if (existing.any(
        (a) =>
            a.tokenCode == record.tokenCode &&
            a.address == record.address &&
            a.addressType == record.addressType,
      )) {
        continue;
      }
      await repository.upsert(record);
    }
  }
}
