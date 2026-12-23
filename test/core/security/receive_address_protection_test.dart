import 'dart:convert';
import 'dart:typed_data';

import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/sdk_bridge/blockchain_sdk_bridge.dart';
import 'package:qwold/core/security/receive_address_manifest.dart';
import 'package:qwold/core/security/receive_address_protection.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/receive_address_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ReceiveAddressFixture fixture;
  setUp(() async {
    fixture = await ReceiveAddressFixture.create();
  });
  tearDown(() async {
    await fixture.close();
  });
  Future<void> unlock() =>
      fixture.protection.authorize('wallet-1', WalletNetwork.mainnet, 'Verify');
  Future<Object> load() =>
      fixture.protection.load('wallet-1', WalletNetwork.mainnet);

  test('manifest ignores metadata/order but protects address case, chain, and type', () {
    final a = {
      'ethereum': {'address': '0xAb', 'name': 'A'},
      'solana': {'address': 'Base58'},
    };
    final b = {
      'solana': {'address': 'Base58', 'icon': 'changed'},
      'ethereum': {'address': '0xAb', 'name': 'B'},
    };
    expect(receiveAddressDigest(a), receiveAddressDigest(b));
    expect(
      receiveAddressDigest({
        'ethereum': {'address': '0xab'},
        'solana': {'address': 'Base58'},
      }),
      isNot(receiveAddressDigest(a)),
    );
    expect(
      receiveAddressDigest({
        'tron': {'address': '0xAb'},
        'solana': {'address': 'Base58'},
      }),
      isNot(receiveAddressDigest(a)),
    );
    expect(
      receiveAddressDigest({
        'ethereum': {'address': '0xAb', 'type': 'other'},
        'solana': {'address': 'Base58'},
      }),
      isNot(receiveAddressDigest(a)),
    );
    expect(
      receiveAddressDigest(jsonEncode({'addressObj': a})),
      receiveAddressDigest(a),
    );
  });

  test(
    'requires native auth before HMAC and reuses only authorized context',
    () async {
      await expectLater(load(), throwsStateError);
      await unlock();
      expect(await load(), fixture.payload);
      await unlock();
      await load();
      expect(fixture.authCalls, 1);
      expect(fixture.macCalls, 2);
      expect(fixture.transport.calls, 0);
      await expectLater(
        fixture.protection.load('other-wallet', WalletNetwork.mainnet),
        throwsStateError,
      );
      await expectLater(
        fixture.protection.load('wallet-1', WalletNetwork.testnet),
        throwsStateError,
      );
      await fixture.protection.endSession();
      await expectLater(load(), throwsStateError);
    },
  );

  test(
    'platform read-only secret buffers support migration and subsequent reads',
    () async {
      await fixture.close();
      fixture = await ReceiveAddressFixture.create(legacy: true);
      fixture.storage.readOnly = true;
      await unlock();
      expect(await load(), fixture.payload);
      await fixture.protection.endSession();
      await unlock();
      expect(await load(), fixture.payload);
      expect(fixture.transport.calls, 1);
    },
  );

  test('cancellation never accesses the HMAC key', () async {
    fixture.allow = false;
    await expectLater(unlock(), throwsStateError);
    await expectLater(load(), throwsStateError);
    expect(fixture.macCalls, 0);
  });

  test(
    'address substitution cannot be enrolled even after deleting HMAC',
    () async {
      await unlock();
      await load();
      await fixture.cache.remove('receive-proof:v1:wallet-1:mainnet');
      await fixture.cache.put('addressJson:wallet-1', {
        'ethereum': {'address': 'attacker'},
      });
      await expectLater(load(), throwsStateError);
      expect(
        await fixture.cache.get('receive-proof:v1:wallet-1:mainnet'),
        isNull,
      );
    },
  );

  test('modified HMAC fails and is never overwritten', () async {
    await unlock();
    await load();
    final key = ReceiveAddressProtection.entryKey('wallet-1');
    final registry =
        jsonDecode(utf8.decode((await fixture.storage.read(key))!)) as Map;
    final proofs = registry['proofs'] as Map;
    proofs[proofs.keys.first] = 'attacker';
    await fixture.storage.write(
      key,
      Uint8List.fromList(utf8.encode(jsonEncode(registry))),
    );
    await expectLater(load(), throwsStateError);
    expect(
      (jsonDecode(utf8.decode((await fixture.storage.read(key))!))
          as Map)['proofs'],
      proofs,
    );
  });

  test('legacy migration derives from protected public keys, rejects modified cache', () async {
    await fixture.close();
    fixture = await ReceiveAddressFixture.create(legacy: true);
    await unlock();
    await load();
    expect(fixture.transport.lastRequest, {
      'secp256k1PubKey': 'trusted-secp-key',
      'ed25519PubKey': 'trusted-ed-key',
    });
    await fixture.cache.put('addressJson:wallet-1', {
      'ethereum': {'address': 'attacker'},
    });
    await expectLater(load(), throwsStateError);
    expect(fixture.transport.calls, 2);
  });

  test('legacy address formatting differences enroll once without changing wallet secrets', () async {
    await fixture.close();
    fixture = await ReceiveAddressFixture.create(legacy: true);
    final secretBefore = await fixture.storage.read(
      'wallet-secrets-v1:wallet-1',
    );
    final oldPayload = {
      'ETH': [
        {
          'address': ReceiveAddressFixture.defaultAddress,
          'type': 'legacy label',
          'symbol': 'ETH',
        },
      ],
    };
    await fixture.cache.put('addressJson:wallet-1', oldPayload);
    await unlock();
    expect(await load(), oldPayload);
    expect(fixture.transport.calls, 1);
    await fixture.protection.endSession();
    await unlock();
    expect(await load(), oldPayload);
    expect(fixture.transport.calls, 1);
    expect(
      await fixture.storage.read('wallet-secrets-v1:wallet-1'),
      secretBefore,
    );
  });

  test('legacy wallet with missing cache persists derived addresses and baseline once', () async {
    await fixture.close();
    fixture = await ReceiveAddressFixture.create(legacy: true);
    await fixture.cache.remove('addressJson:wallet-1');
    await unlock();
    expect(await load(), fixture.payload);
    expect(await fixture.cache.get('addressJson:wallet-1'), fixture.payload);
    expect(
      await fixture.storage.read(ReceiveAddressProtection.entryKey('wallet-1')),
      isNotNull,
    );
    await fixture.protection.endSession();
    await unlock();
    await load();
    expect(fixture.transport.calls, 1);
  });

  test('legacy migration rejects actual address changes without saving a baseline or proof', () async {
    await fixture.close();
    fixture = await ReceiveAddressFixture.create(legacy: true);
    await fixture.cache.put('addressJson:wallet-1', {
      'ETH': {'address': 'attacker'},
    });
    await unlock();
    await expectLater(load(), throwsStateError);
    expect(
      await fixture.storage.read(ReceiveAddressProtection.entryKey('wallet-1')),
      isNull,
    );
    expect(
      await fixture.cache.get('receive-proof:v1:wallet-1:mainnet'),
      isNull,
    );
  });

  test(
    'existing proof mismatch cannot be overwritten during legacy enrollment',
    () async {
      await fixture.close();
      fixture = await ReceiveAddressFixture.create(legacy: true);
      await fixture.cache.put(
        'receive-proof:v1:wallet-1:mainnet',
        'old-mismatched-proof',
      );
      await unlock();
      await expectLater(load(), throwsStateError);
      expect(
        await fixture.storage.read(
          ReceiveAddressProtection.entryKey('wallet-1'),
        ),
        isNull,
      );
      expect(
        await fixture.cache.get('receive-proof:v1:wallet-1:mainnet'),
        'old-mismatched-proof',
      );
    },
  );

  test('legacy migration tolerates newer SDK chains but rejects cross-chain substitution', () {
    final trusted = {
      'ethereum': {'address': 'same-evm'},
      'SOLANA': {'address': 'same-sol'},
      'bitcoinTestnet': [
        {'address': 'btc-test'},
      ],
    };
    expect(
      legacyReceiveAddressesMatch(
        {
          'ETH': [
            {'address': 'same-evm', 'type': 'old'},
          ],
        },
        trusted,
        'wallet-1',
      ),
      isTrue,
    );
    expect(
      legacyReceiveAddressesMatch(
        {
          'SOLANA': {'address': 'same-evm'},
        },
        trusted,
        'wallet-1',
      ),
      isFalse,
    );
    expect(
      legacyReceiveAddressesMatch(
        {
          'bitcoin': [
            {'address': 'btc-test'},
          ],
        },
        trusted,
        'wallet-1',
      ),
      isFalse,
    );
  });

  test('persisted legacy baseline survives protection restart and skips SDK derivation', () async {
    await fixture.close();
    fixture = await ReceiveAddressFixture.create(legacy: true);
    await unlock();
    await load();
    await fixture.protection.endSession();
    fixture.protection.dispose();
    fixture.protection = ReceiveAddressProtection(
      storage: fixture.storage,
      cache: Future.value(fixture.cache),
      sdk: BlockchainSdkApi(fixture.transport),
    );
    await unlock();
    expect(await load(), fixture.payload);
    expect(fixture.transport.calls, 1);
  });

  test(
    'device-key failure never enrolls an unprotected legacy baseline',
    () async {
      await fixture.close();
      fixture = await ReceiveAddressFixture.create(legacy: true);
      fixture.failMac = true;
      await unlock();
      await expectLater(load(), throwsStateError);
      expect(
        await fixture.storage.read(
          ReceiveAddressProtection.entryKey('wallet-1'),
        ),
        isNull,
      );
      expect(
        await fixture.cache.get('receive-proof:v1:wallet-1:mainnet'),
        isNull,
      );
      fixture.failMac = false;
      await load();
      expect(
        await fixture.storage.read(
          ReceiveAddressProtection.entryKey('wallet-1'),
        ),
        isNotNull,
      );
    },
  );

  test('interrupted protected-baseline write can retry without touching signing secrets', () async {
    await fixture.close();
    fixture = await ReceiveAddressFixture.create(legacy: true);
    final before = await fixture.storage.read('wallet-secrets-v1:wallet-1');
    fixture.storage.failWriteKey = ReceiveAddressProtection.entryKey(
      'wallet-1',
    );
    await unlock();
    await expectLater(load(), throwsStateError);
    expect(
      await fixture.cache.get('receive-proof:v1:wallet-1:mainnet'),
      isNull,
    );
    fixture.storage.failWriteKey = null;
    await load();
    await load();
    expect(fixture.transport.calls, 2);
    expect(await fixture.storage.read('wallet-secrets-v1:wallet-1'), before);
  });

  test('wallet tombstone prevents first-time baseline enrollment', () async {
    await fixture.close();
    fixture = await ReceiveAddressFixture.create(legacy: true);
    await WalletRepository(fixture.database.database).markDeleting('wallet-1');
    await unlock();
    await expectLater(load(), throwsStateError);
    expect(
      await fixture.storage.read(ReceiveAddressProtection.entryKey('wallet-1')),
      isNull,
    );
  });

  test('detail validates membership, network, wallet, and chain', () async {
    await unlock();
    final payload = await load();
    AddressRecord record({
      String wallet = 'wallet-1',
      String chain = 'ETH',
      String address = ReceiveAddressFixture.defaultAddress,
    }) => AddressRecord(
      walletId: wallet,
      tokenCode: chain,
      network: WalletNetwork.mainnet,
      address: address,
      addressType: AddressType.defaultAddress,
    );
    fixture.protection.verifyAddress(payload, record());
    expect(
      () => fixture.protection.verifyAddress(
        payload,
        record(address: 'attacker'),
      ),
      throwsStateError,
    );
    expect(
      () => fixture.protection.verifyAddress(payload, record(wallet: 'other')),
      throwsStateError,
    );
    expect(
      () => fixture.protection.verifyAddress(payload, record(chain: 'TRON')),
      throwsStateError,
    );
  });

  test('network-specific receive records do not cross mainnet/testnet', () {
    final payload = {
      'bitcoin': [
        {'address': 'btc-main'},
      ],
      'bitcoinTestnet': [
        {'address': 'btc-test'},
      ],
      'fractalBitcoin': [
        {'address': 'fb-main'},
      ],
      'fractalBitcoinTestnet': [
        {'address': 'fb-test'},
      ],
      'BELL': {'address': 'bell-main'},
      'bellTestnet': {'address': 'bell-test'},
      'SOLANA': {'address': 'sol'},
    };
    expect(
      receiveAddressRecords(
        payload,
        'wallet-1',
        WalletNetwork.mainnet,
      ).map((r) => r.address),
      ['btc-main', 'fb-main', 'bell-main', 'sol'],
    );
    expect(
      receiveAddressRecords(
        payload,
        'wallet-1',
        WalletNetwork.testnet,
      ).map((r) => r.address),
      ['btc-test', 'fb-test', 'bell-test', 'sol'],
    );
  });

  test(
    'wallet removal deletes its proofs and late writes cannot resurrect them',
    () async {
      await unlock();
      await load();
      final wallets = WalletRepository(fixture.database.database);
      await wallets.markDeleting('wallet-1');
      await wallets.removeLocalData('wallet-1');
      expect(
        await fixture.cache.get('receive-proof:v1:wallet-1:mainnet'),
        isNull,
      );
      await fixture.cache.put('receive-proof:v1:wallet-1:mainnet', 'late');
      expect(
        await fixture.cache.get('receive-proof:v1:wallet-1:mainnet'),
        isNull,
      );
    },
  );

  test('non-string injected addresses cannot bypass the signed manifest', () {
    final payload = {
      'ethereum': {'address': ReceiveAddressFixture.defaultAddress},
      'SOLANA': {'address': 12345},
    };
    expect(() => receiveAddressDigest(payload), throwsFormatException);
    expect(
      () => receiveAddressRecords(payload, 'wallet-1', WalletNetwork.mainnet),
      throwsFormatException,
    );
  });

  test('individual identities ignore map and array order but retain type and address', () {
    final a = {
      'bitcoin': [
        {'address': 'a', 'type': 'Native Segwit'},
        {'address': 'b', 'type': 'Legacy'},
      ],
      'SOLANA': {'address': 'sol'},
    };
    final b = {
      'SOLANA': {'address': 'sol', 'name': 'changed'},
      'bitcoin': [
        {'address': 'b', 'type': 'Legacy'},
        {'address': 'a', 'type': 'Native Segwit'},
      ],
    };
    expect(
      receiveAddressEntriesV2(a, 'wallet-1'),
      receiveAddressEntriesV2(b, 'wallet-1'),
    );
    expect(
      receiveAddressEntriesV2(a, 'wallet-1').keys.toSet(),
      isNot(receiveAddressEntriesV2(a, 'other').keys.toSet()),
    );
    expect(
      receiveAddressEntriesV2({
        'bitcoin': [
          {'address': 'a', 'type': 'Legacy'},
        ],
      }, 'wallet-1').keys.toSet().intersection(
        receiveAddressEntriesV2(a, 'wallet-1').keys.toSet(),
      ),
      isEmpty,
    );
  });

  test('persisted proofs survive address array reorder and removal without derivation', () async {
    await fixture.close();
    fixture = await ReceiveAddressFixture.create(legacy: true);
    final original = {
      'bitcoin': [
        {'address': 'first', 'type': 'Legacy'},
        {'address': 'second', 'type': 'Native Segwit'},
      ],
    };
    fixture.protection.dispose();
    fixture.transport = ReceiveSdkTransport(original);
    fixture.protection = ReceiveAddressProtection(
      storage: fixture.storage,
      cache: Future.value(fixture.cache),
      sdk: BlockchainSdkApi(fixture.transport),
    );
    await fixture.cache.put('addressJson:wallet-1', original);
    await unlock();
    await load();
    final before = await fixture.storage.read(
      ReceiveAddressProtection.entryKey('wallet-1'),
    );
    final reordered = {'bitcoin': (original['bitcoin']!).reversed.toList()};
    await fixture.cache.put('addressJson:wallet-1', reordered);
    expect(await load(), reordered);
    final reduced = {
      'bitcoin': [original['bitcoin']!.first],
    };
    await fixture.cache.put('addressJson:wallet-1', reduced);
    expect(await load(), reduced);
    expect(
      await fixture.storage.read(ReceiveAddressProtection.entryKey('wallet-1')),
      before,
    );
    expect(fixture.transport.calls, 1);
  });

  test('adding and removing a verified chain preserves existing per-address proofs', () async {
    await unlock();
    await load();
    final before = jsonDecode(
      utf8.decode(
        (await fixture.storage.read(
          ReceiveAddressProtection.entryKey('wallet-1'),
        ))!,
      ),
    ) as Map;
    final expanded = {
      ...fixture.payload,
      'SOLANA': {'address': 'derived-sol'},
    };
    fixture.protection.dispose();
    fixture.transport = ReceiveSdkTransport(expanded);
    fixture.protection = ReceiveAddressProtection(
      storage: fixture.storage,
      cache: Future.value(fixture.cache),
      sdk: BlockchainSdkApi(fixture.transport),
    );
    await fixture.cache.put('addressJson:wallet-1', expanded);
    await unlock();
    expect(await load(), expanded);
    expect(fixture.transport.calls, 1);
    final after = jsonDecode(
      utf8.decode(
        (await fixture.storage.read(
          ReceiveAddressProtection.entryKey('wallet-1'),
        ))!,
      ),
    ) as Map;
    for (final entry in (before['proofs'] as Map).entries) {
      expect((after['proofs'] as Map)[entry.key], entry.value);
    }
    await fixture.cache.put('addressJson:wallet-1', fixture.payload);
    expect(await load(), fixture.payload);
    await fixture.cache.put('addressJson:wallet-1', expanded);
    expect(await load(), expanded);
    expect(fixture.transport.calls, 1);
  });

  test(
    'wrong added chain cannot be enrolled and does not block verified detail',
    () async {
      await unlock();
      await load();
      final key = ReceiveAddressProtection.entryKey('wallet-1');
      final before = await fixture.storage.read(key);
      await fixture.cache.put('addressJson:wallet-1', {
        ...fixture.payload,
        'SOLANA': {'address': 'attacker'},
      });
      await expectLater(load(), throwsStateError);
      expect(await fixture.storage.read(key), before);
      final candidate = receiveAddressRecords(
        fixture.payload,
        'wallet-1',
        WalletNetwork.mainnet,
      ).single;
      final payload = await fixture.protection.load(
        'wallet-1',
        WalletNetwork.mainnet,
        address: candidate,
      );
      fixture.protection.verifyAddress(payload, candidate);
      expect(await fixture.storage.read(key), before);
    },
  );

  test(
    'mainnet change cannot block an already enrolled testnet address',
    () async {
      await unlock();
      await load();
      await fixture.cache.put('addressJson:wallet-1', {
        ...fixture.payload,
        'bitcoin': [
          {'address': 'untrusted-mainnet'},
        ],
      });
      await fixture.protection.endSession();
      await fixture.protection.authorize(
        'wallet-1',
        WalletNetwork.testnet,
        'Verify',
      );
      await fixture.protection.load('wallet-1', WalletNetwork.testnet);
    },
  );

  test(
    'version one baseline upgrades without signing-secret rewrites',
    () async {
      final secretKey = 'wallet-secrets-v1:wallet-1';
      final secrets = jsonDecode(
        utf8.decode((await fixture.storage.read(secretKey))!),
      ) as Map;
      secrets.remove('receiveAddressDigestsV2');
      secrets['receiveAddressDigestV1'] = receiveAddressDigest(fixture.payload);
      final before = Uint8List.fromList(utf8.encode(jsonEncode(secrets)));
      await fixture.storage.write(secretKey, before);
      await unlock();
      await load();
      expect(fixture.transport.calls, 0);
      expect(await fixture.storage.read(secretKey), before);
      expect(
        await fixture.storage.read(
          ReceiveAddressProtection.entryKey('wallet-1'),
        ),
        isNotNull,
      );
      await fixture.cache.put('addressJson:wallet-1', {
        'ethereum': {'address': 'attacker'},
      });
      await expectLater(load(), throwsStateError);
    },
  );

  test('constant time comparison handles different values and lengths', () {
    expect(constantTimeTextEquals('same', 'same'), isTrue);
    expect(constantTimeTextEquals('same', 'samo'), isFalse);
    expect(constantTimeTextEquals('same', 'same0'), isFalse);
  });
}
