import 'dart:math';
import 'dart:typed_data';

import 'package:qwold/core/nfc/protocol/apdu.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:pointycastle/export.dart';

typedef PlainApduExchange = Future<ApduResponse> Function(ApduCommand command);
typedef SecureChannelEstablisher = Future<SecureApduMessenger> Function(
  PlainApduExchange exchange,
);

abstract interface class SecureApduMessenger {
  Future<ApduResponse> send(ApduCommand command);
  void close();
}

class WalletSecureChannelException implements Exception {
  const WalletSecureChannelException(this.message);

  final String message;

  @override
  String toString() => 'WalletSecureChannelException: $message';
}

class WalletCardIdentity {
  WalletCardIdentity({
    required this.issuerKeyId,
    required List<int> serial,
    required List<int> cardId,
    required this.protocolVersion,
    required List<int> publicKey,
  }) : serial = Uint8List.fromList(serial),
       cardId = Uint8List.fromList(cardId),
       publicKey = Uint8List.fromList(publicKey);

  final int issuerKeyId;
  final Uint8List serial;
  final Uint8List cardId;
  final int protocolVersion;
  final Uint8List publicKey;
}

abstract final class WalletSecureChannel {
  static const protocolVersion = 0x10;
  static const suiteP256AesCbcHmacSha512 = 0x01;
  static const getCertificateInstruction = 0x14;
  static const openInstruction = 0x15;
  static const confirmInstruction = 0x16;
  static const secureCommandInstruction = 0x17;

  static final ECDomainParameters _domain = ECDomainParameters('secp256r1');
  static final Uint8List _certificateDomain = Uint8List.fromList(
    'HW-WALLET-CARD-CERT-V1\u0000'.codeUnits,
  );

  static Future<SecureApduMessenger> establish({
    required PlainApduExchange exchange,
    required Map<int, Uint8List> trustedIssuerKeys,
    Random? random,
  }) async {
    final certificateResponse = await exchange(
      ApduCommand(instruction: getCertificateInstruction),
    );
    _requireOuterSuccess(certificateResponse, 'GET_SC_CERTIFICATE');
    final identity = verifyCertificate(
      certificateResponse.data,
      trustedIssuerKeys,
    );

    final secureRandom = random ?? Random.secure();
    final hostNonce = _randomBytes(secureRandom, 16);
    final hostPrivateScalar = _randomScalar(secureRandom);
    final hostPublicPoint = (_domain.G * hostPrivateScalar)!;
    final hostPublicKey = hostPublicPoint.getEncoded(false);

    final openResponse = await exchange(
      ApduCommand(
        instruction: openInstruction,
        data: [protocolVersion, ...hostNonce, ...hostPublicKey],
      ),
    );
    _requireOuterSuccess(openResponse, 'SC_OPEN');
    if (openResponse.data.length != 41 ||
        openResponse.data[0] != protocolVersion) {
      throw const WalletSecureChannelException('Invalid SC_OPEN response.');
    }

    final cardNonce = Uint8List.fromList(openResponse.data.sublist(1, 17));
    final sessionId = Uint8List.fromList(openResponse.data.sublist(17, 25));
    final cardProof = openResponse.data.sublist(25, 41);
    final cardPublicPoint = _decodePublicKey(identity.publicKey);
    final agreement = ECDHBasicAgreement()
      ..init(ECPrivateKey(hostPrivateScalar, _domain));
    final sharedSecret = _bigIntToFixedBytes(
      agreement.calculateAgreement(ECPublicKey(cardPublicPoint, _domain)),
      32,
    );
    final keys = _deriveSessionKeys(
      sharedSecret: sharedSecret,
      cardId: identity.cardId,
      hostNonce: hostNonce,
      cardNonce: cardNonce,
      sessionId: sessionId,
    );
    sharedSecret.fillRange(0, sharedSecret.length, 0);

    final expectedCardProof = _createProof(
      keys.s2cMac,
      2,
      identity.cardId,
      hostNonce,
      cardNonce,
      sessionId,
    );
    if (!_constantTimeEquals(cardProof, expectedCardProof)) {
      keys.clear();
      throw const WalletSecureChannelException(
        'Card failed secure-channel authentication.',
      );
    }

    final hostProof = _createProof(
      keys.c2sMac,
      1,
      identity.cardId,
      hostNonce,
      cardNonce,
      sessionId,
    );
    try {
      final confirmResponse = await exchange(
        ApduCommand(
          instruction: confirmInstruction,
          data: [...sessionId, ...hostProof],
        ),
      );
      _requireOuterSuccess(confirmResponse, 'SC_CONFIRM');
      if (confirmResponse.data.length != 1 ||
          confirmResponse.data[0] != protocolVersion) {
        throw const WalletSecureChannelException(
          'Invalid SC_CONFIRM response.',
        );
      }
    } catch (_) {
      keys.clear();
      rethrow;
    }

    return _WalletSecureChannelSession(
      exchange,
      keys,
      identity: identity,
      sessionId: sessionId,
    );
  }

  static WalletCardIdentity verifyCertificate(
    List<int> certificate,
    Map<int, Uint8List> trustedIssuerKeys,
  ) {
    if (certificate.length != 156 || certificate[0] != 0x01) {
      throw const WalletSecureChannelException('Invalid card certificate.');
    }
    final issuerKeyId = certificate[1];
    final issuerKey = trustedIssuerKeys[issuerKeyId];
    if (issuerKey == null) {
      throw WalletSecureChannelException(
        'Card certificate issuer $issuerKeyId is not trusted.',
      );
    }
    final issuerPoint = _decodePublicKey(issuerKey);
    final signature = ECSignature(
      _bytesToBigInt(certificate.sublist(92, 124)),
      _bytesToBigInt(certificate.sublist(124, 156)),
    );
    final signer = ECDSASigner(SHA256Digest())
      ..init(
        false,
        PublicKeyParameter<ECPublicKey>(ECPublicKey(issuerPoint, _domain)),
      );
    final signedPayload = Uint8List.fromList([
      ..._certificateDomain,
      ...certificate.sublist(0, 92),
    ]);
    if (!signer.verifySignature(signedPayload, signature)) {
      throw const WalletSecureChannelException(
        'Card certificate signature is invalid.',
      );
    }
    final protocol = certificate[26];
    if (protocol != protocolVersion) {
      throw WalletSecureChannelException(
        'Unsupported card certificate protocol $protocol.',
      );
    }
    final cardPublicKey = certificate.sublist(27, 92);
    _decodePublicKey(cardPublicKey);
    return WalletCardIdentity(
      issuerKeyId: issuerKeyId,
      serial: certificate.sublist(2, 10),
      cardId: certificate.sublist(10, 26),
      protocolVersion: protocol,
      publicKey: cardPublicKey,
    );
  }

  static ECPoint _decodePublicKey(List<int> encoded) {
    if (encoded.length != 65 || encoded[0] != 0x04) {
      throw const WalletSecureChannelException(
        'Invalid uncompressed P-256 public key.',
      );
    }
    try {
      final point = _domain.curve.decodePoint(Uint8List.fromList(encoded));
      if (point == null || point.isInfinity) {
        throw const WalletSecureChannelException('Invalid P-256 point.');
      }
      return point;
    } catch (error) {
      if (error is WalletSecureChannelException) rethrow;
      throw const WalletSecureChannelException('Invalid P-256 point.');
    }
  }

  static _SessionKeys _deriveSessionKeys({
    required List<int> sharedSecret,
    required List<int> cardId,
    required List<int> hostNonce,
    required List<int> cardNonce,
    required List<int> sessionId,
  }) {
    final prk = _hmac(cardId, sharedSecret);
    Uint8List derive(int label, int length) => Uint8List.fromList(
      _hmac(prk, [
        ...'HWSC'.codeUnits,
        protocolVersion,
        label,
        ...cardId,
        ...hostNonce,
        ...cardNonce,
        ...sessionId,
      ]).sublist(0, length),
    );
    final keys = _SessionKeys(
      c2sEncryption: derive(1, 16),
      s2cEncryption: derive(2, 16),
      c2sMac: derive(3, 32),
      s2cMac: derive(4, 32),
    );
    prk.fillRange(0, prk.length, 0);
    return keys;
  }

  static Uint8List _createProof(
    List<int> macKey,
    int direction,
    List<int> cardId,
    List<int> hostNonce,
    List<int> cardNonce,
    List<int> sessionId,
  ) => Uint8List.fromList(
    _hmac(macKey, [
      0x50,
      protocolVersion,
      direction,
      ...cardId,
      ...hostNonce,
      ...cardNonce,
      ...sessionId,
    ]).sublist(0, 16),
  );

  static Uint8List _deriveIv(
    List<int> macKey,
    int direction,
    List<int> sessionId,
    int sequence,
  ) => Uint8List.fromList(
    _hmac(macKey, [
      0x49,
      protocolVersion,
      direction,
      ...sessionId,
      ..._uint32(sequence),
    ]).sublist(0, 16),
  );

  static Uint8List _frameTag(
    List<int> macKey,
    int direction,
    List<int> cardId,
    List<int> sessionId,
    int sequence,
    List<int> ciphertext,
  ) => Uint8List.fromList(
    _hmac(macKey, [
      0x4d,
      protocolVersion,
      direction,
      0x80,
      secureCommandInstruction,
      ...cardId,
      ...sessionId,
      ..._uint32(sequence),
      ciphertext.length >> 8,
      ciphertext.length & 0xff,
      ...ciphertext,
    ]).sublist(0, 16),
  );

  static Uint8List _crypt({
    required bool encrypt,
    required List<int> key,
    required List<int> iv,
    required List<int> input,
  }) {
    final cipher = PaddedBlockCipher('AES/CBC/PKCS7')
      ..init(
        encrypt,
        PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>, Null>(
          ParametersWithIV<KeyParameter>(
            KeyParameter(Uint8List.fromList(key)),
            Uint8List.fromList(iv),
          ),
          null,
        ),
      );
    try {
      return cipher.process(Uint8List.fromList(input));
    } catch (_) {
      throw const WalletSecureChannelException('Invalid encrypted payload.');
    }
  }

  static Uint8List _hmac(List<int> key, List<int> data) =>
      Uint8List.fromList(crypto.Hmac(crypto.sha512, key).convert(data).bytes);

  static Uint8List _randomBytes(Random random, int length) =>
      Uint8List.fromList(List.generate(length, (_) => random.nextInt(256)));

  static BigInt _randomScalar(Random random) {
    while (true) {
      final candidate = _bytesToBigInt(_randomBytes(random, 32));
      if (candidate > BigInt.zero && candidate < _domain.n) return candidate;
    }
  }

  static BigInt _bytesToBigInt(List<int> bytes) {
    var value = BigInt.zero;
    for (final byte in bytes) {
      value = (value << 8) | BigInt.from(byte);
    }
    return value;
  }

  static Uint8List _bigIntToFixedBytes(BigInt value, int length) {
    final output = Uint8List(length);
    var remaining = value;
    for (var index = length - 1; index >= 0; index--) {
      output[index] = (remaining & BigInt.from(0xff)).toInt();
      remaining >>= 8;
    }
    if (remaining != BigInt.zero) {
      throw const WalletSecureChannelException('ECDH output is too large.');
    }
    return output;
  }

  static Uint8List _uint32(int value) {
    if (value < 0 || value > 0xffffffff) {
      throw const WalletSecureChannelException(
        'Secure-channel sequence exhausted.',
      );
    }
    return Uint8List.fromList([
      value >> 24,
      (value >> 16) & 0xff,
      (value >> 8) & 0xff,
      value & 0xff,
    ]);
  }

  static bool _constantTimeEquals(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    var difference = 0;
    for (var index = 0; index < left.length; index++) {
      difference |= left[index] ^ right[index];
    }
    return difference == 0;
  }

  static void _requireOuterSuccess(ApduResponse response, String operation) {
    if (!response.isSuccess) {
      throw WalletSecureChannelException(
        '$operation failed with SW=${response.statusWordHex}.',
      );
    }
  }
}

class _SessionKeys {
  _SessionKeys({
    required this.c2sEncryption,
    required this.s2cEncryption,
    required this.c2sMac,
    required this.s2cMac,
  });

  final Uint8List c2sEncryption;
  final Uint8List s2cEncryption;
  final Uint8List c2sMac;
  final Uint8List s2cMac;

  void clear() {
    for (final key in [c2sEncryption, s2cEncryption, c2sMac, s2cMac]) {
      key.fillRange(0, key.length, 0);
    }
  }
}

class _WalletSecureChannelSession implements SecureApduMessenger {
  _WalletSecureChannelSession(
    this._exchange,
    this._keys, {
    required this.identity,
    required List<int> sessionId,
  }) : _sessionId = Uint8List.fromList(sessionId);

  final PlainApduExchange _exchange;
  final WalletCardIdentity identity;
  final Uint8List _sessionId;
  final _SessionKeys _keys;
  var _sequence = 1;
  var _closed = false;

  @override
  Future<ApduResponse> send(ApduCommand command) async {
    if (_closed) {
      throw const WalletSecureChannelException('Secure channel is closed.');
    }
    final sequence = _sequence;
    try {
      final plaintext = Uint8List.fromList([
        command.instruction,
        command.p1,
        command.p2,
        command.data.length,
        ...command.data,
      ]);
      final iv = WalletSecureChannel._deriveIv(
        _keys.c2sMac,
        1,
        _sessionId,
        sequence,
      );
      final ciphertext = WalletSecureChannel._crypt(
        encrypt: true,
        key: _keys.c2sEncryption,
        iv: iv,
        input: plaintext,
      );
      final tag = WalletSecureChannel._frameTag(
        _keys.c2sMac,
        1,
        identity.cardId,
        _sessionId,
        sequence,
        ciphertext,
      );
      final frame = Uint8List.fromList([
        ...WalletSecureChannel._uint32(sequence),
        ...ciphertext,
        ...tag,
      ]);
      if (frame.length > 0xff) {
        throw const WalletSecureChannelException(
          'Protected command exceeds short APDU limit.',
        );
      }
      final outerResponse = await _exchange(
        ApduCommand(
          instruction: WalletSecureChannel.secureCommandInstruction,
          data: frame,
        ),
      );
      WalletSecureChannel._requireOuterSuccess(outerResponse, 'SECURE_COMMAND');
      final response = _decodeResponse(outerResponse.data, sequence);
      _sequence++;
      return response;
    } catch (_) {
      close();
      rethrow;
    }
  }

  ApduResponse _decodeResponse(List<int> frame, int sequence) {
    if (frame.length < 36 || (frame.length - 20) % 16 != 0) {
      throw const WalletSecureChannelException(
        'Invalid secure response length.',
      );
    }
    if (!WalletSecureChannel._constantTimeEquals(
      frame.sublist(0, 4),
      WalletSecureChannel._uint32(sequence),
    )) {
      throw const WalletSecureChannelException(
        'Unexpected secure response sequence.',
      );
    }
    final ciphertext = frame.sublist(4, frame.length - 16);
    final expectedTag = WalletSecureChannel._frameTag(
      _keys.s2cMac,
      2,
      identity.cardId,
      _sessionId,
      sequence,
      ciphertext,
    );
    if (!WalletSecureChannel._constantTimeEquals(
      frame.sublist(frame.length - 16),
      expectedTag,
    )) {
      throw const WalletSecureChannelException(
        'Invalid secure response authentication tag.',
      );
    }
    final plaintext = WalletSecureChannel._crypt(
      encrypt: false,
      key: _keys.s2cEncryption,
      iv: WalletSecureChannel._deriveIv(_keys.s2cMac, 2, _sessionId, sequence),
      input: ciphertext,
    );
    if (plaintext.length < 2) {
      throw const WalletSecureChannelException(
        'Secure response omitted its status word.',
      );
    }
    return ApduResponse(
      statusWord: (plaintext[0] << 8) | plaintext[1],
      data: plaintext.sublist(2),
    );
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _keys.clear();
    _sessionId.fillRange(0, _sessionId.length, 0);
  }
}
