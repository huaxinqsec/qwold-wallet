import 'dart:convert';
import 'dart:typed_data';

import 'package:qwold/core/nfc/protocol/hex_codec.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_models.dart';
import 'package:qwold/core/secure_storage/secure_storage.dart';

class WalletCreationSession {
  WalletCreationSession({
    required this.nextCard,
    required this.publicKeyHex,
    required this.secp256k1PublicKeyHex,
    required this.keyVersion,
    required this.initSession,
    required this.cardShare2Le,
    required this.cardShare3Le,
    required this.recoveryShare2Le,
    required this.recoveryShare3Le,
    required this.recoveryAuthKey,
    required this.appShares,
    required this.secpPackages,
    required this.unblockKey,
    this.walletId,
    this.completedCardIds = const <String>[],
  });

  final int nextCard;
  final String? walletId;
  final String publicKeyHex;
  final String secp256k1PublicKeyHex;
  final int keyVersion;
  final Uint8List initSession;
  final Uint8List cardShare2Le;
  final Uint8List cardShare3Le;
  final Uint8List recoveryShare2Le;
  final Uint8List recoveryShare3Le;
  final Uint8List recoveryAuthKey;
  final Map<int, String> appShares;
  final Map<int, Secp256k1ProvisioningResult> secpPackages;
  final Uint8List unblockKey;
  final List<String> completedCardIds;

  WalletCreationSession copyWith({
    int? nextCard,
    String? walletId,
    List<String>? completedCardIds,
  }) => WalletCreationSession(
    nextCard: nextCard ?? this.nextCard,
    walletId: walletId ?? this.walletId,
    publicKeyHex: publicKeyHex,
    secp256k1PublicKeyHex: secp256k1PublicKeyHex,
    keyVersion: keyVersion,
    initSession: Uint8List.fromList(initSession),
    cardShare2Le: Uint8List.fromList(cardShare2Le),
    cardShare3Le: Uint8List.fromList(cardShare3Le),
    recoveryShare2Le: Uint8List.fromList(recoveryShare2Le),
    recoveryShare3Le: Uint8List.fromList(recoveryShare3Le),
    recoveryAuthKey: Uint8List.fromList(recoveryAuthKey),
    appShares: {...appShares},
    secpPackages: {...secpPackages},
    unblockKey: Uint8List.fromList(unblockKey),
    completedCardIds: [...(completedCardIds ?? this.completedCardIds)],
  );

  Map<String, Object?> toJson() => {
    'version': 2,
    'nextCard': nextCard,
    'walletId': walletId,
    'publicKeyHex': publicKeyHex,
    'secp256k1PublicKeyHex': secp256k1PublicKeyHex,
    'keyVersion': keyVersion,
    'initSession': bytesToHex(initSession),
    'cardShare2Le': bytesToHex(cardShare2Le),
    'cardShare3Le': bytesToHex(cardShare3Le),
    'recoveryShare2Le': bytesToHex(recoveryShare2Le),
    'recoveryShare3Le': bytesToHex(recoveryShare3Le),
    'recoveryAuthKey': bytesToHex(recoveryAuthKey),
    'appShares': {
      for (final entry in appShares.entries) '${entry.key}': entry.value,
    },
    'secpPackages': {
      for (final entry in secpPackages.entries)
        '${entry.key}': _packageToJson(entry.value),
    },
    'unblockKey': bytesToHex(unblockKey),
    'completedCardIds': completedCardIds,
  };

  factory WalletCreationSession.fromJson(Map<String, Object?> json) {
    if (json['version'] != 2) {
      throw const FormatException('Unsupported wallet creation checkpoint.');
    }
    final shares = (json['appShares']! as Map).map(
      (key, value) => MapEntry(int.parse(key.toString()), value.toString()),
    );
    final packages = (json['secpPackages']! as Map).map(
      (key, value) => MapEntry(
        int.parse(key.toString()),
        _packageFromJson((value as Map).cast<String, Object?>()),
      ),
    );
    return WalletCreationSession(
      nextCard: json['nextCard']! as int,
      walletId: json['walletId'] as String?,
      publicKeyHex: json['publicKeyHex']! as String,
      secp256k1PublicKeyHex: json['secp256k1PublicKeyHex']! as String,
      keyVersion: json['keyVersion']! as int,
      initSession: hexToBytes(json['initSession']! as String),
      cardShare2Le: hexToBytes(json['cardShare2Le']! as String),
      cardShare3Le: hexToBytes(json['cardShare3Le']! as String),
      recoveryShare2Le: hexToBytes(json['recoveryShare2Le']! as String),
      recoveryShare3Le: hexToBytes(json['recoveryShare3Le']! as String),
      recoveryAuthKey: hexToBytes(json['recoveryAuthKey']! as String),
      appShares: shares,
      secpPackages: packages,
      unblockKey: hexToBytes(json['unblockKey']! as String),
      completedCardIds: (json['completedCardIds'] as List? ?? const [])
          .cast<String>(),
    );
  }

  static Map<String, Object?> _packageToJson(
    Secp256k1ProvisioningResult value,
  ) => {
    'initSession': bytesToHex(value.initSession),
    'cardIndex': value.cardIndex,
    'keyVersion': value.keyVersion,
    'publicKey': bytesToHex(value.publicKey),
    'cardShareD1Be': bytesToHex(value.cardShareD1Be),
    'appShareD2Be': bytesToHex(value.appShareD2Be),
    'appShareD3Be': bytesToHex(value.appShareD3Be),
  };

  static Secp256k1ProvisioningResult _packageFromJson(
    Map<String, Object?> value,
  ) => Secp256k1ProvisioningResult(
    initSession: hexToBytes(value['initSession']! as String),
    cardIndex: value['cardIndex']! as int,
    keyVersion: value['keyVersion']! as int,
    publicKey: hexToBytes(value['publicKey']! as String),
    cardShareD1Be: hexToBytes(value['cardShareD1Be']! as String),
    appShareD2Be: hexToBytes(value['appShareD2Be']! as String),
    appShareD3Be: hexToBytes(value['appShareD3Be']! as String),
  );
}

class WalletCreationSessionStore {
  const WalletCreationSessionStore(this._storage);

  static const _key = 'wallet-creation-session-v1';
  final SecureStorage _storage;

  Future<void> save(WalletCreationSession session) async {
    final plaintext = Uint8List.fromList(
      utf8.encode(jsonEncode(session.toJson())),
    );
    try {
      await _storage.write(_key, plaintext);
    } finally {
      plaintext.fillRange(0, plaintext.length, 0);
    }
  }

  Future<WalletCreationSession?> load() async {
    final plaintext = await _storage.read(_key);
    if (plaintext == null) return null;
    try {
      final value = jsonDecode(utf8.decode(plaintext));
      if (value is! Map) throw const FormatException('Invalid checkpoint.');
      return WalletCreationSession.fromJson(value.cast<String, Object?>());
    } finally {
      plaintext.fillRange(0, plaintext.length, 0);
    }
  }

  Future<void> clear() => _storage.delete(_key);
}
