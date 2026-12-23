import 'dart:convert';
import 'dart:typed_data';

import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/secure_storage/secure_storage.dart';
import 'package:sqflite/sqflite.dart';

class RecoveryRepository {
  const RecoveryRepository(this._database, this._secureStorage);

  static const _secretPrefix = 'recovery-operation-v1:';

  final Database _database;
  final SecureStorage _secureStorage;

  Future<void> begin(
    RecoveryOperationRecord operation,
    Map<String, Object?> secretPayload,
  ) async {
    if (operation.isTerminal || operation.nextStep < 0) {
      throw ArgumentError('A new recovery operation must be non-terminal.');
    }
    final existing = await get(operation.id);
    if (existing != null) {
      throw StateError('Recovery operation ${operation.id} already exists.');
    }
    await _secureStorage.write(
      _secretKey(operation.id),
      Uint8List.fromList(utf8.encode(jsonEncode(secretPayload))),
    );
    try {
      await _database.insert('recovery_operations', _toMap(operation));
    } on Object {
      await _secureStorage.delete(_secretKey(operation.id));
      rethrow;
    }
  }

  Future<RecoveryOperationRecord?> get(String id) async {
    final rows = await _database.query(
      'recovery_operations',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : _fromMap(rows.single);
  }

  Future<Map<String, Object?>?> readSecretPayload(String id) async {
    final bytes = await _secureStorage.read(_secretKey(id));
    if (bytes == null) {
      return null;
    }
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map) {
      throw const FormatException('Recovery payload must be a JSON object.');
    }
    return decoded.map(
      (key, value) => MapEntry(key.toString(), value as Object?),
    );
  }

  Future<void> advance({
    required String id,
    required int completedStep,
    required int cardIndex,
  }) async {
    await _database.transaction((transaction) async {
      final current = await _getInTransaction(transaction, id);
      if (current == null) {
        throw StateError('Recovery operation $id does not exist.');
      }
      if (current.isTerminal) {
        throw StateError('Recovery operation $id is already terminal.');
      }
      if (completedStep < current.nextStep) {
        return;
      }
      if (completedStep != current.nextStep) {
        throw StateError(
          'Expected step ${current.nextStep}, received $completedStep.',
        );
      }
      if (cardIndex < 1 || cardIndex > 3) {
        throw ArgumentError.value(cardIndex, 'cardIndex');
      }
      final completed = {...current.completedCardIndexes, cardIndex}.toList()
        ..sort();
      await transaction.update(
        'recovery_operations',
        {
          'status': RecoveryOperationStatus.pending.name,
          'next_step': completedStep + 1,
          'completed_card_indexes': jsonEncode(completed),
          'last_error_code': null,
          'updated_at_ms': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  Future<void> markVerificationRequired(String id) => _setStatus(
    id,
    RecoveryOperationStatus.verificationRequired,
    errorCode: null,
  );

  Future<void> recordFailure(String id, String safeErrorCode) {
    if (!RegExp(r'^[A-Z0-9_]{1,64}$').hasMatch(safeErrorCode)) {
      throw ArgumentError.value(safeErrorCode, 'safeErrorCode');
    }
    return _setStatus(
      id,
      RecoveryOperationStatus.pending,
      errorCode: safeErrorCode,
    );
  }

  Future<void> deleteWalletSecrets(String walletId) async {
    final operations = await _database.query(
      'recovery_operations',
      columns: ['id'],
      where: 'wallet_id = ?',
      whereArgs: [walletId],
    );
    for (final operation in operations) {
      await _secureStorage.delete(_secretKey(operation['id']! as String));
    }
  }

  Future<void> complete(String id) async {
    final secretExists = await _secureStorage.containsKey(_secretKey(id));
    if (!secretExists) {
      throw StateError('Recovery secret payload is missing.');
    }
    await _setStatus(id, RecoveryOperationStatus.completed, errorCode: null);
    await _secureStorage.delete(_secretKey(id));
  }

  Future<void> rollback(String id) async {
    await _setStatus(id, RecoveryOperationStatus.rolledBack, errorCode: null);
    await _secureStorage.delete(_secretKey(id));
  }

  Future<void> _setStatus(
    String id,
    RecoveryOperationStatus status, {
    required String? errorCode,
  }) async {
    final updated = await _database.update(
      'recovery_operations',
      {
        'status': status.name,
        'last_error_code': errorCode,
        'updated_at_ms': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    if (updated != 1) {
      throw StateError('Recovery operation $id does not exist.');
    }
  }

  Future<RecoveryOperationRecord?> _getInTransaction(
    Transaction transaction,
    String id,
  ) async {
    final rows = await transaction.query(
      'recovery_operations',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : _fromMap(rows.single);
  }

  static String _secretKey(String id) => '$_secretPrefix$id';
}

Map<String, Object?> _toMap(RecoveryOperationRecord operation) => {
  'id': operation.id,
  'kind': operation.kind.name,
  'status': operation.status.name,
  'next_step': operation.nextStep,
  'wallet_id': operation.walletId,
  'completed_card_indexes': jsonEncode(operation.completedCardIndexes),
  'last_error_code': operation.lastErrorCode,
  'updated_at_ms': operation.updatedAt.millisecondsSinceEpoch,
};

RecoveryOperationRecord _fromMap(Map<String, Object?> row) =>
    RecoveryOperationRecord(
      id: row['id']! as String,
      kind: RecoveryOperationKind.values.byName(row['kind']! as String),
      status: RecoveryOperationStatus.values.byName(row['status']! as String),
      nextStep: row['next_step']! as int,
      walletId: row['wallet_id'] as String?,
      completedCardIndexes: (jsonDecode(
        row['completed_card_indexes']! as String,
      ) as List).cast<int>(),
      lastErrorCode: row['last_error_code'] as String?,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        row['updated_at_ms']! as int,
      ),
    );
