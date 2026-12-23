import 'package:qwold/features/earn/data/solana_staking_read_repository.dart';
import 'package:qwold/features/earn/domain/solana_staking.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const wallet = SolanaStakingWallet(
    walletId: 'one',
    network: 'mainnet',
    owner: 'owner',
  );
  late DateTime now;
  late Map<String, Object> store;
  late List<Map<String, Object?>> requests;
  late SolanaStakingReadRepository repo;
  var fail = false;
  setUp(() {
    now = DateTime.utc(2026, 10, 27);
    store = {};
    requests = [];
    fail = false;
    repo = SolanaStakingReadRepository(
      now: () => now,
      read: (key) async => store[key],
      write: (key, value) async {
        store[key] = value;
      },
      request: (intent) async {
        requests.add(intent);
        if (fail) throw StateError('network down');
        if (intent['operation'] == 'snapshot') {
          return {
            'owner': intent['senderAddr'],
            'network': intent['network'],
            'balanceLamports': '123',
            'epoch': 1,
            'positions': <Object>[],
            'catalog': null,
          };
        }
        return {
          'network': intent['network'],
          'baseApr': .05,
          'aprUnavailable': false,
          'validators': <Object>[],
          'minimumLamports': '1000000000',
          'rentLamports': '2282880',
        };
      },
    );
  });
  test(
    'public data uses its TTL and mainnet/devnet caches are isolated',
    () async {
      await repo.publicData(wallet, 'catalog');
      await repo.publicData(wallet, 'catalog');
      expect(requests.length, 1);
      now = now.add(const Duration(minutes: 6));
      await repo.publicData(wallet, 'catalog');
      expect(requests.length, 2);
      await repo.publicData(
        const SolanaStakingWallet(
          walletId: 'one',
          network: 'testnet',
          owner: 'owner',
        ),
        'catalog',
      );
      expect(requests.length, 3);
    },
  );
  test(
    'failed refresh preserves last successful rate, but stale cache expires',
    () async {
      await repo.publicData(wallet, 'catalog');
      now = now.add(const Duration(minutes: 6));
      fail = true;
      await expectLater(repo.publicData(wallet, 'catalog'), throwsStateError);
      final key = SolanaStakingReadRepository.publicKey('mainnet', 'catalog');
      expect((await repo.cached(key, 'catalog', 'mainnet'))!['baseApr'], .05);
      now = now.add(const Duration(hours: 6));
      expect(await repo.cached(key, 'catalog', 'mainnet'), isNull);
    },
  );
  test('wallet snapshots are isolated, bounded and refreshed on every live request', () async {
    await repo.snapshot(wallet);
    await repo.snapshot(wallet);
    expect(requests.length, 2);
    final key = SolanaStakingReadRepository.snapshotKey(wallet);
    expect(
      await repo.cached(key, 'snapshot', 'mainnet', owner: 'owner'),
      isNotNull,
    );
    expect(
      await repo.cached(key, 'snapshot', 'testnet', owner: 'owner'),
      isNull,
    );
    expect(
      await repo.cached(key, 'snapshot', 'mainnet', owner: 'other'),
      isNull,
    );
    expect(
      await repo.cached(
        SolanaStakingReadRepository.snapshotKey(
          const SolanaStakingWallet(
            walletId: 'two',
            network: 'mainnet',
            owner: 'owner',
          ),
        ),
        'snapshot',
        'mainnet',
        owner: 'owner',
      ),
      isNull,
    );
    now = now.add(const Duration(minutes: 6));
    expect(
      await repo.cached(key, 'snapshot', 'mainnet', owner: 'owner'),
      isNull,
    );
  });
  test('corrupt cache is ignored without suppressing network errors', () async {
    final key = SolanaStakingReadRepository.publicKey('mainnet', 'catalog');
    store[key] = {'savedAt': 'invalid', 'data': 'invalid'};
    expect(await repo.cached(key, 'catalog', 'mainnet'), isNull);
    fail = true;
    await expectLater(repo.publicData(wallet, 'catalog'), throwsStateError);
  });
}
