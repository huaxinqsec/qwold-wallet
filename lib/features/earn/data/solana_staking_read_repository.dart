import 'package:qwold/features/earn/domain/solana_staking.dart';

/// Only display data is cached. Transaction preparation never uses this cache.
class SolanaStakingReadRepository {
  SolanaStakingReadRepository({
    required this.read,
    required this.write,
    required this.request,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;
  final Future<Object?> Function(String) read;
  final Future<void> Function(String, Object) write;
  final Future<Map<String, Object?>> Function(Map<String, Object?>) request;
  final DateTime Function() now;

  static String snapshotKey(SolanaStakingWallet wallet) =>
      'sol-staking-read:v2:${wallet.walletId}:${wallet.network}:${wallet.owner}';
  static String publicKey(String network, String section) =>
      'sol-staking-public:v2:$network:$section';
  static Duration maxAge(String section) => switch (section) {
    'snapshot' => const Duration(minutes: 5),
    'validators' => const Duration(minutes: 15),
    'catalog' => const Duration(hours: 6),
    _ => const Duration(hours: 24),
  };
  static Duration freshAge(String section) => switch (section) {
    'validators' => const Duration(minutes: 1),
    'catalog' => const Duration(minutes: 5),
    _ => const Duration(hours: 1),
  };

  Future<Map<String, Object?>?> cached(
    String key,
    String section,
    String network, {
    String? owner,
    bool freshOnly = false,
  }) async {
    try {
      final envelope = await read(key);
      if (envelope is! Map ||
          envelope['savedAt'] is! int ||
          envelope['data'] is! Map) {
        return null;
      }
      final age = now().millisecondsSinceEpoch - (envelope['savedAt'] as int);
      final limit = freshOnly ? freshAge(section) : maxAge(section);
      if (age < 0 || age > limit.inMilliseconds) return null;
      final data = Map<String, Object?>.from(envelope['data'] as Map);
      if (data['network'] != network ||
          (owner != null && data['owner'] != owner)) {
        return null;
      }
      return data;
    } catch (_) {
      // Invalid display cache is discarded; RPC/network errors are never hidden.
      return null;
    }
  }

  Future<void> _save(String key, Map<String, Object?> data) async {
    try {
      await write(key, {'savedAt': now().millisecondsSinceEpoch, 'data': data});
    } catch (_) {
      // Cache persistence must not turn a successful chain read into a failure.
    }
  }

  Future<Map<String, Object?>> snapshot(SolanaStakingWallet wallet) async {
    final data = await request({
      'operation': 'snapshot',
      'network': wallet.network,
      'senderAddr': wallet.owner,
    });
    if (data['owner'] != wallet.owner || data['network'] != wallet.network) {
      throw const FormatException('Staking wallet mismatch');
    }
    SolanaStakingSnapshot.fromJson(Map<String, dynamic>.from(data));
    await _save(snapshotKey(wallet), data);
    return data;
  }

  Future<Map<String, Object?>> publicData(
    SolanaStakingWallet wallet,
    String section,
  ) async {
    final key = publicKey(wallet.network, section);
    final existing = await cached(
      key,
      section,
      wallet.network,
      freshOnly: true,
    );
    if (existing != null) return existing;
    final data = await request({
      'operation': section,
      'network': wallet.network,
      'senderAddr': wallet.owner,
    });
    if (data['network'] != wallet.network) {
      throw const FormatException('Staking network mismatch');
    }
    final valid = switch (section) {
      'catalog' => data['baseApr'] is num && data['aprUnavailable'] != true,
      'validators' => data['incomplete'] != true && data['validators'] is List,
      'parameters' =>
        data['minimumLamports'] is String && data['rentLamports'] is String,
      _ => false,
    };
    if (!valid) throw StateError('Staking $section unavailable');
    await _save(key, data);
    return data;
  }
}
