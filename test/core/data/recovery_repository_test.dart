import 'dart:typed_data';

import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/recovery_repository.dart';
import 'package:qwold/core/secure_storage/secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late WalletDatabase holder;
  late _MemorySecureStorage secureStorage;
  late RecoveryRepository repository;

  setUp(() async {
    holder = await WalletDatabase.open(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    secureStorage = _MemorySecureStorage();
    repository = RecoveryRepository(holder.database, secureStorage);
  });

  tearDown(() => holder.close());

  test(
    'checkpoint survives repository restart without secrets in SQLite',
    () async {
      await repository.begin(_operation(), {
        'rootShare': 'SECRET_SHARE',
        'rotationPackages': [1, 2, 3],
      });
      repository = RecoveryRepository(holder.database, secureStorage);

      final restored = await repository.get('recover-1');
      expect(restored?.nextStep, 1);
      expect(
        (await repository.readSecretPayload('recover-1'))?['rootShare'],
        'SECRET_SHARE',
      );
      final databaseText = (await holder.database.rawQuery(
        'SELECT * FROM recovery_operations',
      )).toString();
      expect(databaseText, isNot(contains('SECRET_SHARE')));
    },
  );

  test('advance is idempotent and rejects skipped steps', () async {
    await repository.begin(_operation(), {'secret': 'value'});
    await repository.advance(id: 'recover-1', completedStep: 1, cardIndex: 2);
    await repository.advance(id: 'recover-1', completedStep: 1, cardIndex: 2);
    expect((await repository.get('recover-1'))?.nextStep, 2);
    expect((await repository.get('recover-1'))?.completedCardIndexes, [2]);
    await expectLater(
      repository.advance(id: 'recover-1', completedStep: 3, cardIndex: 3),
      throwsStateError,
    );
  });

  test('failure can resume and rollback removes encrypted payload', () async {
    await repository.begin(_operation(), {'secret': 'value'});
    await repository.recordFailure('recover-1', 'NFC_TIMEOUT');
    expect((await repository.get('recover-1'))?.lastErrorCode, 'NFC_TIMEOUT');
    expect(await repository.readSecretPayload('recover-1'), isNotNull);

    await repository.rollback('recover-1');
    expect(
      (await repository.get('recover-1'))?.status,
      RecoveryOperationStatus.rolledBack,
    );
    expect(await repository.readSecretPayload('recover-1'), isNull);
  });

  test('completion requires and then deletes encrypted payload', () async {
    await repository.begin(_operation(), {'secret': 'value'});
    await repository.markVerificationRequired('recover-1');
    await repository.complete('recover-1');
    expect(
      (await repository.get('recover-1'))?.status,
      RecoveryOperationStatus.completed,
    );
    expect(await repository.readSecretPayload('recover-1'), isNull);
  });
}

RecoveryOperationRecord _operation() => RecoveryOperationRecord(
  id: 'recover-1',
  kind: RecoveryOperationKind.recovery,
  status: RecoveryOperationStatus.pending,
  nextStep: 1,
  updatedAt: DateTime.utc(2026, 8, 28),
);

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
