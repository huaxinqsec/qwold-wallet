import 'package:qwold/features/earn/data/sui_staking_read_repository.dart';
import 'package:qwold/features/earn/domain/sui_staking.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const wallet = SuiStakingWallet(
    walletId: 'one',
    network: 'mainnet',
    owner: '0x1',
  );
  test('public cache reuses fresh data and separates network from private snapshots', () async {
    final memory = <String, Object>{};
    var calls = 0;
    var now = DateTime(2026, 10, 27);
    final repo = SuiStakingReadRepository(
      read: (k) async => memory[k],
      write: (k, v) async {
        memory[k] = v;
      },
      now: () => now,
      request: (i) async {
        calls++;
        return {'network': i['network'], 'validators': <Object>[]};
      },
    );
    await repo.publicData(wallet, 'catalog');
    await repo.publicData(wallet, 'catalog');
    expect(calls, 1);
    now = now.add(const Duration(minutes: 6));
    await repo.publicData(wallet, 'catalog');
    expect(calls, 2);
    expect(
      await repo.cached(
        SuiStakingReadRepository.publicKey('mainnet', 'catalog'),
        'catalog',
        'testnet',
      ),
      isNull,
    );
    expect(
      SuiStakingReadRepository.snapshotKey(wallet),
      isNot(
        SuiStakingReadRepository.snapshotKey(
          const SuiStakingWallet(
            walletId: 'two',
            network: 'mainnet',
            owner: '0x1',
          ),
        ),
      ),
    );
    expect(() => repo.publicData(wallet, 'prepare'), throwsArgumentError);
  });
  test(
    'wrong owner, expired and future-dated display caches are discarded',
    () async {
      final now = DateTime(2026, 10, 27);
      Object? value;
      final repo = SuiStakingReadRepository(
        read: (_) async => value,
        write: (_, _) async {},
        now: () => now,
        request: (_) async => {},
      );
      for (final age in [
        const Duration(minutes: 6),
        const Duration(minutes: -1),
      ]) {
        value = {
          'savedAt': now.subtract(age).millisecondsSinceEpoch,
          'data': {'network': 'mainnet', 'owner': '0x1'},
        };
        expect(
          await repo.cached('key', 'snapshot', 'mainnet', owner: '0x1'),
          isNull,
        );
      }
      value = {
        'savedAt': now.millisecondsSinceEpoch,
        'data': {'network': 'mainnet', 'owner': '0x2'},
      };
      expect(
        await repo.cached('key', 'snapshot', 'mainnet', owner: '0x1'),
        isNull,
      );
    },
  );
}
