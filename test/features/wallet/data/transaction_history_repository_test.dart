import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/features/wallet/data/transaction_history_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test(
    'devnet receipts load when wallet addresses were saved on mainnet only',
    () async {
      sqfliteFfiInit();
      final holder = await WalletDatabase.open(
        factory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await server.close(force: true);
        await holder.close();
      });
      final wallets = WalletRepository(holder.database);
      for (final id in ['receiver', 'other-wallet']) {
        await wallets.save(
          WalletRecord(
            id: id,
            cardType: WalletCardType.singleNonce,
            publicKeyHex: 'public',
            createdAt: DateTime(2026, 10, 22),
            isCurrent: id == 'receiver',
          ),
        );
      }
      const address = 'GY9DwvGkwjSs91cYceBrirbnZBRtJqd2zGGUk8q9EdzL';
      final addresses = AddressRepository(holder.database);
      for (final network in WalletNetwork.values) {
        // Both networks of another wallet must remain excluded.
        await addresses.upsert(
          AddressRecord(
            walletId: 'other-wallet',
            tokenCode: 'SOLANA',
            network: network,
            address: 'unrelated',
            addressType: AddressType.defaultAddress,
          ),
        );
      }
      await addresses.upsert(
        const AddressRecord(
          walletId: 'receiver',
          tokenCode: 'SOLANA',
          network: WalletNetwork.mainnet,
          address: address,
          addressType: AddressType.defaultAddress,
        ),
      );
      var ledgerCalls = 0;
      server.listen((request) async {
        request.response.headers.contentType = ContentType.json;
        if (request.uri.path == '/nova-ledger/records') {
          ledgerCalls++;
          expect(request.uri.queryParameters['network'], 'testnet');
          expect(request.uri.queryParameters['addresses'], address);
          request.response.write(
            jsonEncode({
              'code': 200,
              'data': [
                {
                  'id': 'receipt',
                  'chain': 'Solana',
                  'network': 'testnet',
                  'toAddress': address,
                  'sendAddress': 'sender',
                  'direction': 1,
                  'symbol': 'SOL',
                  'amount': '0.023',
                  'txid': 'confirmed-signature',
                  'successed': true,
                  'confirmed': true,
                },
              ],
            }),
          );
        } else {
          request.response.write(
            jsonEncode({'code': 200, 'data': <Object?>[]}),
          );
        }
        await request.response.close();
      });
      final repository = TransactionHistoryRepository(
        database: holder.database,
        config: AppConfig(
          environment: AppEnvironment.development,
          apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          network: 'testnet',
        ),
      );
      final records = await repository.getPage(start: 0);
      expect(ledgerCalls, 1);
      expect(records.single.toAddress, address);
      expect(records.single.network, 'testnet');
      expect(records.single.isSend, isFalse);
      expect(records.single.amount, '0.023');
      expect(
        await addresses.listForWallet(
          'receiver',
          network: WalletNetwork.testnet,
        ),
        isEmpty,
      );
    },
  );

  final chainCases = <(String, String, String)>[
    ('Ethereum', 'EVM:1', '0xAbCd'),
    ('BNB Chain', 'BSC', '0xAbCd'),
    ('Arbitrum', 'EVM:42161', '0xAbCd'),
    ('Polygon', 'EVM:137', '0xAbCd'),
    ('Base', 'EVM:8453', '0xAbCd'),
    ('Optimism', 'EVM:10', '0xAbCd'),
    ('EVM:59144', 'EVM:59144', '0xAbCd'),
    ('Tron', 'TRX', 'TAbCd'),
    ('Solana', 'SOL', 'MintAbCd'),
    ('Aptos', 'APT', '0xa::coin::Token'),
    ('Sui', 'SUI', '0xa::coin::Token'),
    ('TON', 'TON', 'EQAbCd'),
  ];

  for (final (historyChain, assetChain, contract) in chainCases) {
    test(
      '$historyChain history shares asset identity regardless of symbol',
      () {
        final record = _tokenRecord(historyChain, contract);
        final asset = AddressRecord(
          walletId: 'wallet',
          tokenCode: assetChain,
          network: WalletNetwork.mainnet,
          address: 'wallet-address',
          addressType: AddressType.contract,
          symbol: 'OLD_SYMBOL',
          contractAddress: contract.startsWith('0xAb')
              ? contract.toLowerCase()
              : contract,
          logoUrl: 'https://example.com/server-token.png',
        );
        expect(
          resolvedTransactionRecordIcon(record, [asset], const {}),
          asset.logoUrl,
        );
      },
    );
  }

  test('address metadata preserves non-EVM contract case and network', () {
    final asset = AddressRecord(
      walletId: 'wallet',
      tokenCode: 'SOLANA',
      network: WalletNetwork.mainnet,
      address: 'wallet-address',
      addressType: AddressType.contract,
      contractAddress: 'MintAbC',
      logoUrl: 'sol',
    );
    expect(
      transactionRecordTokenIcon(_tokenRecord('Solana', 'mintabc'), [asset]),
      isNull,
    );
    expect(
      transactionRecordTokenIcon(
        _tokenRecord('Solana', 'MintAbC', network: 'testnet'),
        [asset],
      ),
      isNull,
    );
  });

  test('parses the native transaction response fields', () {
    final record = TransactionRecord.fromJson(const {
      'id': 'record-1',
      'chain': 'Solana',
      'network': 'testnet',
      'sendAddress': 'sender',
      'toAddress': 'receiver',
      'walletId': 'wallet-1',
      'tokenName': 'Solana',
      'symbol': 'SOL',
      'amount': '0.25',
      'gasFee': '0.000005',
      'totalAmount': '0.250005',
      'contractAddress': null,
      'sendTime': 1789006574000,
      'successed': true,
      'txid': 'transaction-hash',
      'direction': 0,
      'confirmed': true,
    });

    expect(record.displaySymbol, 'SOL');
    expect(record.isSend, isTrue);
    expect(record.isContract, isFalse);
    expect(record.successed, isTrue);
    expect(record.confirmed, isTrue);
    expect(record.gasFee, '0.000005');
    expect(record.totalAmount, '0.250005');
  });

  test('accepts numeric and string flags returned by the server', () {
    final record = TransactionRecord.fromJson(const {
      'successed': 1,
      'confirmed': 'true',
      'direction': '1',
      'contractAddress': 'contract',
      'tokenName': 'Tether USD',
    });

    expect(record.displaySymbol, 'Tether USD');
    expect(record.isSend, isFalse);
    expect(record.isContract, isTrue);
    expect(record.successed, isTrue);
    expect(record.confirmed, isTrue);
  });

  test('builds the native accepted transaction fields', () {
    const payload = AcceptedTransactionPayload(
      chain: 'Ethereum',
      network: 'testnet',
      sendAddress: 'sender',
      toAddress: 'receiver',
      walletId: 'wallet-1',
      tokenName: 'Ethereum',
      symbol: 'ETH',
      amount: '0.5',
      gasFee: '0.0004',
      totalAmount: '0.5004',
      txid: 'transaction-hash',
    );

    expect(payload.signingFields, {
      'chain': 'Ethereum',
      'network': 'testnet',
      'sendAddress': 'sender',
      'toAddress': 'receiver',
      'walletId': 'wallet-1',
      'tokenName': 'Ethereum',
      'symbol': 'ETH',
      'transHex': '0',
      'amount': '0.5',
      'gasFee': '0.0004',
      'totalAmount': '0.5004',
      'txid': 'transaction-hash',
      'confirmed': 'true',
    });
    expect(payload.formFields, isNot(contains('contractAddress')));
  });

  test('includes a token contract in accepted transaction form fields', () {
    const payload = AcceptedTransactionPayload(
      chain: 'Ethereum',
      network: 'testnet',
      sendAddress: 'sender',
      toAddress: 'receiver',
      walletId: 'wallet-1',
      tokenName: 'USDT',
      symbol: 'USDT',
      amount: '10',
      gasFee: '0.0004',
      totalAmount: '10',
      contractAddress: '0xcontract',
      txid: 'transaction-hash',
    );

    expect(payload.formFields['contractAddress'], '0xcontract');
    expect(payload.signingFields['contractAddress'], '0xcontract');
    expect(payload.formFields['confirmed'], 'true');
  });

  test('normalizes chain aliases for history capability decisions', () {
    expect(
      walletHistorySyncCapability(network: 'mainnet', chainCode: 'ETH'),
      isTrue,
    );
    expect(
      walletHistorySyncCapability(network: 'testnet', chainCode: 'EVM:137'),
      isFalse,
    );
    expect(
      walletHistorySyncCapability(network: 'mainnet', chainCode: 'EVM:137'),
      isTrue,
    );
    expect(
      walletHistorySyncCapability(network: 'testnet', chainCode: 'SOL'),
      isTrue,
    );
    expect(
      walletHistorySyncCapability(network: 'mainnet', chainCode: 'DOGE'),
      isFalse,
    );
  });
}

TransactionRecord _tokenRecord(
  String chain,
  String contract, {
  String network = 'mainnet',
}) => TransactionRecord.fromJson({
  'chain': chain,
  'network': network,
  'symbol': 'TOKEN',
  'contractAddress': contract,
});
