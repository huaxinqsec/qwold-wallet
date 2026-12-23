import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/network/wallet_address_sync_client.dart';
import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:qwold/core/nfc/protocol/hex_codec.dart';
import 'package:qwold/core/sdk_bridge/blockchain_sdk_bridge.dart';
import 'package:qwold/core/secure_storage/secure_storage.dart';
import 'package:qwold/core/security/receive_address_manifest.dart';
import 'package:qwold/features/onboarding/application/wallet_setup_card_operation.dart';
import 'package:qwold/features/onboarding/domain/wallet_setup_flow.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/plaintext_secure_channel.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'three scripted NFC taps create and persist a complete wallet',
    () async {
      final database = await WalletDatabase.open(
        factory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      addTearDown(database.close);
      final secureStorage = _MemorySecureStorage();
      final sdkTransport = _CreationSdkTransport();
      final platform = _CreationNfcPlatform(_creationResponses());
      final wallets = WalletRepository(database.database);
      final cache = CacheRepository(database.database);
      final registrationClient = _RecordingRegistrationClient();
      final registrationService = WalletRegistrationService(
        Future.value(cache),
        registrationClient,
      );
      final operation = CompleteWalletSetupCardOperation(
        platform,
        secureStorage,
        Future.value(wallets),
        Future.value(cache),
        BlockchainSdkApi(sdkTransport),
        registrationService,
        currentNetwork: () => WalletNetwork.testnet,
        cardClientFactory: plaintextCardClient,
      );

      await operation.configurePin('123456');
      expect(
        await operation.process(
          WalletSetupKind.creation,
          WalletSetupStep.cardOne,
        ),
        'CARD1',
      );
      expect(
        await operation.process(
          WalletSetupKind.creation,
          WalletSetupStep.cardTwo,
        ),
        'CARD2',
      );
      expect(
        await operation.process(
          WalletSetupKind.creation,
          WalletSetupStep.cardThree,
        ),
        'CARD3',
      );

      // All three cards finish without making any SDK request.
      expect(sdkTransport.handlers, isEmpty);
      expect(platform.responses, isEmpty);
      expect(platform.commandCounts, [15, 11, 11]);
      expect(await wallets.getCurrent(), isNull);
      await operation.prepareCreationFinalization()();
      final wallet = await wallets.getCurrent();
      expect(wallet?.id, 'HX1-TEST-WALLET-ID');
      expect(wallet?.publicKeyHex, _ed25519PublicKey);
      final protectedSecrets = await secureStorage.read(
        'wallet-secrets-v1:HX1-TEST-WALLET-ID',
      );
      final secrets =
          jsonDecode(utf8.decode(protectedSecrets!)) as Map<String, dynamic>;
      expect(
        secrets['receiveAddressDigestsV2'],
        receiveAddressEntriesV2({
          'ethereum': {'address': '0x1234'},
        }, 'HX1-TEST-WALLET-ID').keys.toList(),
      );
      expect(await cache.get('addressJson:HX1-TEST-WALLET-ID'), {
        'ethereum': {'address': '0x1234'},
      });
      final addresses = <AddressRecord>[];
      for (final network in WalletNetwork.values) {
        addresses.addAll(
          await AddressRepository(database.database)
              .listForWallet('HX1-TEST-WALLET-ID', network: network),
        );
      }
      expect(addresses, hasLength(2));
      expect(
        addresses.map((a) => a.network).toSet(),
        WalletNetwork.values.toSet(),
      );
      expect(addresses.every((a) => a.address == '0x1234'), isTrue);
      expect(
        secureStorage.values.keys,
        contains('wallet-secrets-v1:HX1-TEST-WALLET-ID'),
      );
      expect(
        secureStorage.values.keys,
        isNot(contains('wallet-creation-session-v1')),
      );
      expect(sdkTransport.handlers, [
        'createWalletId',
        'getAccountAddrsByPublicKey',
      ]);
      expect(platform.responses, isEmpty);
      expect(platform.commandCounts, [15, 11, 11]);
      expect(registrationClient.walletId, isNull);
      await registrationService.retryPending();
      expect(registrationClient.walletId, 'HX1-TEST-WALLET-ID');
      expect(registrationClient.network, WalletNetwork.testnet);
      expect(registrationClient.addressPayload, {
        'ethereum': {'address': '0x1234'},
      });
      expect(await cache.get(WalletRegistrationService.pendingKey), isNull);
    },
  );

  test('blank card starts fresh after an interrupted creation', () async {
    final database = await WalletDatabase.open(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    addTearDown(database.close);
    final secureStorage = _MemorySecureStorage();
    final firstAttempt = _creationResponses().take(15).toList();
    final secondAttempt = _creationResponses().take(15).toList();
    for (final index in [8, 9, 10]) {
      secondAttempt[index] = Uint8List.fromList(secondAttempt[index]);
      secondAttempt[index][0] = 0x43;
    }
    final platform = _CreationNfcPlatform([...firstAttempt, ...secondAttempt]);
    final cache = CacheRepository(database.database);
    final operation = CompleteWalletSetupCardOperation(
      platform,
      secureStorage,
      Future.value(WalletRepository(database.database)),
      Future.value(cache),
      BlockchainSdkApi(_CreationSdkTransport()),
      WalletRegistrationService(
        Future.value(cache),
        _RecordingRegistrationClient(),
      ),
      cardClientFactory: plaintextCardClient,
    );

    await operation.configurePin('123456');
    await operation.process(WalletSetupKind.creation, WalletSetupStep.cardOne);
    await operation.process(WalletSetupKind.creation, WalletSetupStep.cardOne);

    expect(platform.responses, isEmpty);
    expect(secureStorage.values.keys, contains('wallet-creation-session-v1'));
  });

  test('address sync failure does not fail wallet completion', () async {
    final database = await WalletDatabase.open(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    addTearDown(database.close);
    final cache = CacheRepository(database.database);
    final registrationService = WalletRegistrationService(
      Future.value(cache),
      _FailingRegistrationClient(),
    );
    final operation = CompleteWalletSetupCardOperation(
      _CreationNfcPlatform(_creationResponses()),
      _MemorySecureStorage(),
      Future.value(WalletRepository(database.database)),
      Future.value(cache),
      BlockchainSdkApi(_CreationSdkTransport()),
      registrationService,
      cardClientFactory: plaintextCardClient,
    );

    await operation.configurePin('123456');
    await operation.process(WalletSetupKind.creation, WalletSetupStep.cardOne);
    await operation.process(WalletSetupKind.creation, WalletSetupStep.cardTwo);
    await operation.process(
      WalletSetupKind.creation,
      WalletSetupStep.cardThree,
    );

    await operation.prepareCreationFinalization()();
    expect(
      (await WalletRepository(database.database).getCurrent())?.id,
      'HX1-TEST-WALLET-ID',
    );
    await registrationService.retryPending();
    final pending = await cache.get(WalletRegistrationService.pendingKey);
    expect(pending, isA<Map<Object?, Object?>>());
    expect((pending! as Map<Object?, Object?>), contains('HX1-TEST-WALLET-ID'));
  });

  test(
    'finalization failure preserves the completed card checkpoint',
    () async {
      final database = await WalletDatabase.open(
        factory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      addTearDown(database.close);
      final secureStorage = _MemorySecureStorage();
      final cache = CacheRepository(database.database);
      final operation = CompleteWalletSetupCardOperation(
        _CreationNfcPlatform(_creationResponses()),
        secureStorage,
        Future.value(WalletRepository(database.database)),
        Future.value(cache),
        BlockchainSdkApi(_FailingFinalizationSdkTransport()),
        WalletRegistrationService(
          Future.value(cache),
          _RecordingRegistrationClient(),
        ),
        cardClientFactory: plaintextCardClient,
      );

      await operation.configurePin('123456');
      await operation.process(
        WalletSetupKind.creation,
        WalletSetupStep.cardOne,
      );
      await operation.process(
        WalletSetupKind.creation,
        WalletSetupStep.cardTwo,
      );
      await operation.process(
        WalletSetupKind.creation,
        WalletSetupStep.cardThree,
      );
      final finalize = operation.prepareCreationFinalization();
      await expectLater(
        finalize(),
        throwsA(
          isA<BlockchainSdkException>().having(
            (error) => error.code,
            'code',
            'SDK_CALL_TIMEOUT',
          ),
        ),
      );

      final checkpoint = secureStorage.values['wallet-creation-session-v1'];
      expect(checkpoint, isNotNull);
      expect(
        (jsonDecode(utf8.decode(checkpoint!))
            as Map<String, Object?>)['nextCard'],
        4,
      );
      await finalize();
      expect(
        (await WalletRepository(database.database).getCurrent())?.id,
        'HX1-TEST-WALLET-ID',
      );
      expect(secureStorage.values['wallet-creation-session-v1'], isNull);
    },
  );

  test('registration queue preserves wallet network', () async {
    final database = await WalletDatabase.open(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    addTearDown(database.close);
    final cache = CacheRepository(database.database);
    final client = _RecordingRegistrationClient();
    final service = WalletRegistrationService(Future.value(cache), client);

    await service.enqueue(
      walletId: 'HX1-NETWORK-TEST',
      publicKey: _ed25519PublicKey,
      network: WalletNetwork.testnet,
      addressPayload: const {'ethereum': '0x1234'},
    );
    await service.retryPending();

    expect(client.network, WalletNetwork.testnet);
  });

  test(
    'registration enqueue is not blocked by an active network retry',
    () async {
      final database = await WalletDatabase.open(
        factory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      addTearDown(database.close);
      final cache = CacheRepository(database.database);
      final client = _HangingRegistrationClient();
      final service = WalletRegistrationService(Future.value(cache), client);

      await service.enqueue(
        walletId: 'OLD-WALLET',
        publicKey: _ed25519PublicKey,
        network: WalletNetwork.testnet,
        addressPayload: const {'ethereum': '0x1111'},
      );
      final retry = service.retryPending();
      await client.started.future;

      await service
          .enqueue(
            walletId: 'NEW-WALLET',
            publicKey: _ed25519PublicKey,
            network: WalletNetwork.testnet,
            addressPayload: const {'ethereum': '0x2222'},
          )
          .timeout(const Duration(seconds: 1));

      final pending = await cache.get(WalletRegistrationService.pendingKey);
      expect(pending, isA<Map<Object?, Object?>>());
      expect(pending! as Map<Object?, Object?>, contains('NEW-WALLET'));

      client.release.complete();
      await retry;
    },
  );
}

class _RecordingRegistrationClient implements WalletRegistrationClient {
  String? walletId;
  WalletNetwork? network;
  Object? addressPayload;

  @override
  Future<void> registerWallet({
    required String walletId,
    required String publicKey,
    required WalletNetwork? network,
    required Object? addressPayload,
  }) async {
    this.walletId = walletId;
    this.network = network;
    this.addressPayload = addressPayload;
  }
}

class _FailingRegistrationClient implements WalletRegistrationClient {
  @override
  Future<void> registerWallet({
    required String walletId,
    required String publicKey,
    required WalletNetwork? network,
    required Object? addressPayload,
  }) => throw StateError('registration endpoint unavailable');
}

class _HangingRegistrationClient implements WalletRegistrationClient {
  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Future<void> registerWallet({
    required String walletId,
    required String publicKey,
    required WalletNetwork? network,
    required Object? addressPayload,
  }) async {
    if (!started.isCompleted) started.complete();
    await release.future;
  }
}

const _ed25519PublicKey =
    '5866666666666666666666666666666666666666666666666666666666666666';

List<Uint8List> _creationResponses() {
  final capabilities = [0x11, 32, 32, 0x60, 0, 0, 0, 1];
  final publicKey = hexToBytes(_ed25519PublicKey);
  final secpPublicKey = [0x02, ...List<int>.filled(32, 0x44)];
  final init = [
    0x12,
    0x34,
    1,
    0,
    1,
    ...List<int>.filled(32, 0),
    ...publicKey,
    ...List<int>.filled(32, 0x22),
    ...List<int>.filled(32, 0x33),
    ...List<int>.filled(32, 0x55),
  ];
  List<int> walletInfo(int index) => [index, 0, 1, ...publicKey];
  List<int> edPackage(int index) => [
    0x12,
    0x34,
    index,
    0,
    1,
    ...List<int>.filled(32, index + 0x10),
    ...List<int>.filled(32, index + 0x20),
    ...publicKey,
    ...List<int>.filled(32, index == 2 ? 0x22 : 0x33),
  ];
  List<int> secpPackage(int index) => [
    0x56,
    index,
    index,
    0,
    1,
    ...secpPublicKey,
    ...List<int>.filled(32, index + 1),
    ...List<int>.filled(32, index + 2),
    ...List<int>.filled(32, index + 3),
  ];
  List<int> secpInfo(int index, {int state = 2}) => [
    index,
    0,
    1,
    ...secpPublicKey,
    state,
  ];
  Uint8List ok(List<int> data) => Uint8List.fromList([...data, 0x90, 0]);
  List<Uint8List> cardHeader() => [
    ok(const []),
    ok(capabilities),
    for (var step = 1; step <= 5; step++) ok([step]),
  ];
  List<int> creationStatus({required int walletState, int cardIndex = 0}) => [
    ..._status(walletState: walletState, cardIndex: cardIndex),
    if (walletState == 0)
      ...List<int>.filled(35, 0)
    else
      ...walletInfo(cardIndex),
    if (walletState == 0)
      ...List<int>.filled(37, 0)
    else
      ...secpInfo(cardIndex),
    if (walletState == 0) ...[0, 0, 5, 0, 0, 0] else ...[1, 0, 5, 0, 0, 1],
  ];
  List<Uint8List> importedCard(int index) => [
    ...cardHeader(),
    ok(creationStatus(walletState: 0)),
    ok(walletInfo(index)),
    ok(secpInfo(index)),
    ok(creationStatus(walletState: 2, cardIndex: index)),
  ];

  return [
    ...cardHeader(),
    ok(creationStatus(walletState: 0)),
    ok(init),
    ok(edPackage(2)),
    ok(edPackage(3)),
    ok(secpPackage(1)),
    ok(secpPackage(2)),
    ok(secpPackage(3)),
    ok(creationStatus(walletState: 2, cardIndex: 1)),
    ...importedCard(2),
    ...importedCard(3),
  ];
}

List<int> _status({required int walletState, int cardIndex = 0}) => [
  0x11,
  1,
  walletState,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  cardIndex,
  0,
  1,
  0,
  0,
  0,
  0,
];

class _CreationNfcPlatform implements WalletNfcPlatform {
  _CreationNfcPlatform(this.responses);
  final List<Uint8List> responses;
  var _session = 0;
  final List<int> commandCounts = [];

  @override
  NfcSessionState sessionState = NfcSessionState.idle;
  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<bool> isEnabled() async => true;
  @override
  Future<NfcCardSession> startSession({Duration? timeout}) async {
    _session++;
    commandCounts.add(0);
    return NfcCardSession(
      identifier: 'CARD$_session',
      maxTransceiveLength: 261,
      extendedLengthSupported: false,
    );
  }

  @override
  Future<void> stopSession({
    bool successful = false,
    NfcSuccessMessage successMessage = NfcSuccessMessage.readWrite,
    String? failureReason,
  }) async {}
  @override
  Future<Uint8List> transceive(Uint8List command) async {
    commandCounts[commandCounts.length - 1]++;
    return responses.removeAt(0);
  }
}

class _MemorySecureStorage implements SecureStorage {
  final values = <String, Uint8List>{};
  @override
  Future<bool> containsKey(String key) async => values.containsKey(key);
  @override
  Future<void> delete(String key) async => values.remove(key);
  @override
  Future<Uint8List?> read(String key) async {
    final value = values[key];
    return value == null ? null : Uint8List.fromList(value);
  }

  @override
  Future<void> write(String key, Uint8List value) async {
    values[key] = Uint8List.fromList(value);
  }
}

class _CreationSdkTransport implements BlockchainSdkTransport {
  final handlers = <String>[];
  @override
  Future<Map<String, Object?>> call(
    String handler,
    Map<String, Object?>? request, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    handlers.add(handler);
    return handler == 'createWalletId'
        ? {'walletId': 'HX1-TEST-WALLET-ID'}
        : {
            'addressObj': {
              'ethereum': {'address': '0x1234'},
            },
          };
  }

  @override
  Future<void> dispose() async {}
  @override
  Future<void> initialize() async {}
}

class _FailingFinalizationSdkTransport implements BlockchainSdkTransport {
  bool failed = false;
  @override
  Future<Map<String, Object?>> call(
    String handler,
    Map<String, Object?>? request, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (handler == 'createWalletId') {
      return {'walletId': 'HX1-TEST-WALLET-ID'};
    }
    if (!failed) {
      failed = true;
      throw const BlockchainSdkException(
        'SDK_CALL_TIMEOUT',
        'Address derivation timed out.',
      );
    }
    return {
      'addressObj': {
        'ethereum': {'address': '0x1234'},
      },
    };
  }

  @override
  Future<void> dispose() async {}

  @override
  Future<void> initialize() async {}
}
