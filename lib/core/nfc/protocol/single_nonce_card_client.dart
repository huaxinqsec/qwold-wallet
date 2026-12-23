import 'package:qwold/core/nfc/config/wallet_card_issuer_config.dart';
import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:qwold/core/nfc/protocol/apdu.dart';
import 'package:qwold/core/nfc/protocol/hex_codec.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_models.dart';
import 'package:qwold/core/nfc/protocol/wallet_secure_channel.dart';
import 'package:flutter/foundation.dart';

typedef SingleNonceCardClientFactory = SingleNonceCardClient Function(
  WalletNfcPlatform platform,
);

class SingleNonceCardClient {
  SingleNonceCardClient(
    this._transport, {
    SecureChannelEstablisher? secureChannelEstablisher,
  }) : _secureChannelEstablisher =
           secureChannelEstablisher ?? _establishSecureChannel;

  @visibleForTesting
  SingleNonceCardClient.withSecureMessenger(
    this._transport,
    SecureApduMessenger secureMessenger,
  ) : _secureChannelEstablisher = _establishSecureChannel,
      _secureMessenger = secureMessenger;

  static final aid = hexToBytes('68756178696e01');
  static const protocolVersion = 0x11;
  static const timeout = Duration(seconds: 30);

  final WalletNfcPlatform _transport;
  final SecureChannelEstablisher _secureChannelEstablisher;
  CardCapabilities? _capabilities;
  SecureApduMessenger? _secureMessenger;

  Future<NfcCardSession> connectAndSelect({
    void Function()? onCardDetected,
  }) async {
    final session = await _transport.startSession(timeout: timeout);
    onCardDetected?.call();
    try {
      _secureMessenger?.close();
      _secureMessenger = null;
      _capabilities = null;
      await _sendPlain(ApduCommand.selectByAid(aid));
      final capabilities = _parseCapabilities(
        await _sendPlain(
          ApduCommand(instruction: SingleNonceInstruction.getCapabilities),
        ),
      );
      _capabilities = capabilities;
      if (capabilities.version != protocolVersion) {
        throw StateError(
          'Unsupported card protocol ${capabilities.version}; expected $protocolVersion.',
        );
      }
      if (!capabilities.hasSssRecovery) {
        throw StateError('Card does not support 2/3 recovery.');
      }
      if (!capabilities.hasRecoveryAuth) {
        throw StateError('Card does not support recovery authorization.');
      }
      if (capabilities.mvpStage != 0 ||
          capabilities.hasInsecureSmallShare ||
          capabilities.smallRangeMin != 0 ||
          capabilities.smallRangeMax != 0) {
        throw StateError('Card advertises an insecure Ed25519 share profile.');
      }
      if (capabilities.secureChannelSuite !=
          WalletSecureChannel.suiteP256AesCbcHmacSha512) {
        throw StateError(
          'Card does not support the required secure-channel suite.',
        );
      }
      await _initializeMathPlain();
      _secureMessenger = await _secureChannelEstablisher(_exchangePlain);
      return session;
    } catch (_) {
      _secureMessenger?.close();
      _secureMessenger = null;
      await _transport.stopSession();
      rethrow;
    }
  }

  Future<void> close({
    bool successful = false,
    NfcSuccessMessage successMessage = NfcSuccessMessage.readWrite,
    String? failureReason,
  }) async {
    _secureMessenger?.close();
    _secureMessenger = null;
    _capabilities = null;
    await _transport.stopSession(
      successful: successful,
      successMessage: successMessage,
      failureReason: failureReason,
    );
  }

  Future<CardCapabilities> getCapabilities() async {
    final cached = _capabilities;
    if (cached != null) return cached;
    final data = await _send(
      ApduCommand(instruction: SingleNonceInstruction.getCapabilities),
    );
    return _capabilities = _parseCapabilities(data);
  }

  static CardCapabilities _parseCapabilities(List<int> data) {
    _requireLength(data, 8, 'GET_CAPABILITIES');
    return CardCapabilities(
      version: data[0],
      scalarLength: data[1],
      pointLength: data[2],
      flags: data[3],
      mvpStage: data[4],
      smallRangeMin: data[5],
      smallRangeMax: data[6],
      secureChannelSuite: data[7],
    );
  }

  Future<CardStatus> getStatus() async {
    final data = await _send(
      ApduCommand(instruction: SingleNonceInstruction.getStatus),
    );
    _requireLength(data, 21, 'GET_STATUS');
    return _parseCardStatus(data, 0);
  }

  Future<CreationCardStatus> getCreationStatus() async => _parseCreationStatus(
    await _send(
      ApduCommand(instruction: SingleNonceInstruction.getCreationStatus),
    ),
    'GET_CREATION_STATUS',
  );

  static CardStatus _parseCardStatus(List<int> data, int offset) => CardStatus(
    version: data[offset],
    mathInitialized: data[offset + 1] != 0,
    walletState: data[offset + 2],
    initSession: decodeBeUint16(data, offset + 3),
    signSession: decodeBeUint16(data, offset + 5),
    beginCounter: decodeBeUint16(data, offset + 7),
    burnCounter: decodeBeUint16(data, offset + 9),
    mvpStage: data[offset + 11],
    smallRangeMin: data[offset + 12],
    smallRangeMax: data[offset + 13],
    cardIndex: data[offset + 14],
    activeVersion: decodeBeUint16(data, offset + 15),
    rotationState: data[offset + 17],
    stagedVersion: decodeBeUint16(data, offset + 18),
    activeSlot: data[offset + 20],
  );

  Future<void> ensureMathInitialized() async {
    if ((await getStatus()).mathInitialized) {
      return;
    }
    for (var step = 1; step <= 5; step++) {
      final data = await _send(
        ApduCommand(instruction: SingleNonceInstruction.initMath, p1: step),
      );
      if (data.isEmpty || data.first != step) {
        throw StateError('INIT_MATH step $step returned an invalid response.');
      }
    }
  }

  Future<InitWalletResult> initWallet() => _readInitWallet(
    ApduCommand(instruction: SingleNonceInstruction.initWallet, p1: 1),
    'INIT_WALLET',
  );

  Future<InitWalletResult> getPendingInit() => _readInitWallet(
    ApduCommand(instruction: SingleNonceInstruction.getPendingInit),
    'GET_PENDING_INIT',
  );

  Future<Ed25519ProvisioningResult> getPendingEd25519(int cardIndex) async {
    if (cardIndex < 2 || cardIndex > 3) {
      throw RangeError.range(cardIndex, 2, 3, 'cardIndex');
    }
    final data = await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.getPendingInit,
        p1: cardIndex,
      ),
    );
    _requireLength(data, 133, 'GET_PENDING_INIT_ED25519');
    return Ed25519ProvisioningResult(
      initSession: data.sublist(0, 2),
      cardIndex: data[2],
      keyVersion: decodeBeUint16(data, 3),
      cardShareLe: data.sublist(5, 37),
      appShareLe: data.sublist(37, 69),
      publicKey: data.sublist(69, 101),
      recoveryShareLe: data.sublist(101, 133),
    );
  }

  Future<InitWalletResult> _readInitWallet(
    ApduCommand command,
    String operation,
  ) async {
    final data = await _send(command);
    _requireLength(data, 165, operation);
    return InitWalletResult(
      initSession: data.sublist(0, 2),
      cardIndex: data[2],
      keyVersion: decodeBeUint16(data, 3),
      appShareLe: data.sublist(5, 37),
      publicKey: data.sublist(37, 69),
      recoveryShare2Le: data.sublist(69, 101),
      recoveryShare3Le: data.sublist(101, 133),
      recoveryAuthKey: data.sublist(133, 165),
    );
  }

  Future<void> acknowledgeInit(List<int> initSession) async {
    _requireInputLength(initSession, 2, 'initSession');
    await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.acknowledgeInit,
        data: initSession,
      ),
    );
  }

  Future<WalletInfo> importWalletPackage({
    required int cardIndex,
    required int keyVersion,
    required List<int> cardShareLe,
    required List<int> publicKey,
    required List<int> recoveryShareLe,
    List<int>? recoveryAuthKey,
  }) async {
    if (cardIndex < 1 || cardIndex > 3) {
      throw RangeError.range(cardIndex, 1, 3, 'cardIndex');
    }
    if (keyVersion < 1 || keyVersion > 0x7fff) {
      throw RangeError.range(keyVersion, 1, 0x7fff, 'keyVersion');
    }
    _requireInputLength(cardShareLe, 32, 'cardShareLe');
    _requireInputLength(publicKey, 32, 'publicKey');
    _requireInputLength(recoveryShareLe, 32, 'recoveryShareLe');
    final authKey = recoveryAuthKey;
    if (authKey == null) throw ArgumentError.notNull('recoveryAuthKey');
    _requireInputLength(authKey, 32, 'recoveryAuthKey');
    final data = await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.importWalletPackage,
        p1: cardIndex,
        data: [
          ...encodeBeUint16(keyVersion),
          ...cardShareLe,
          ...publicKey,
          ...recoveryShareLe,
          ...authKey,
        ],
      ),
    );
    return _parseWalletInfo(data, 'IMPORT_WALLET_PACKAGE');
  }

  Future<WalletInfo> getWalletInfo() async {
    final data = await _send(
      ApduCommand(instruction: SingleNonceInstruction.getWalletInfo),
    );
    return _parseWalletInfo(data, 'GET_WALLET_INFO');
  }

  Future<BeginSignResult> beginSign() async {
    final data = await _send(
      ApduCommand(instruction: SingleNonceInstruction.beginSign),
    );
    _requireLength(data, 69, 'BEGIN_SIGN');
    return BeginSignResult(
      signSession: data.sublist(0, 2),
      cardIndex: data[2],
      keyVersion: decodeBeUint16(data, 3),
      publicKey: data.sublist(5, 37),
      rCard: data.sublist(37, 69),
    );
  }

  Future<Uint8List> finishSign(
    List<int> signSession,
    List<int> challengeLe,
  ) async {
    _requireInputLength(signSession, 2, 'signSession');
    _requireInputLength(challengeLe, 32, 'challengeLe');
    final data = await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.finishSign,
        data: [...signSession, ...challengeLe],
      ),
    );
    _requireLength(data, 32, 'FINISH_SIGN');
    return data;
  }

  Future<void> abortSign(List<int> signSession) async {
    _requireInputLength(signSession, 2, 'signSession');
    await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.abortSign,
        data: signSession,
      ),
    );
  }

  Future<Secp256k1BeginSignResult> beginSecp256k1Sign() async {
    final data = await _send(
      ApduCommand(instruction: SingleNonceInstruction.secpBeginSign),
    );
    _requireLength(data, 103, 'SECP_BEGIN_SIGN');
    return Secp256k1BeginSignResult(
      signSession: data.sublist(0, 2),
      cardIndex: data[2],
      keyVersion: decodeBeUint16(data, 3),
      publicKey: data.sublist(5, 38),
      q1: data.sublist(38, 71),
      blindedNonce: data.sublist(71, 103),
    );
  }

  Future<Uint8List> finishSecp256k1Sign(
    List<int> signSession,
    List<int> t1Be,
    List<int> t2Be,
  ) async {
    _requireInputLength(signSession, 2, 'signSession');
    _requireInputLength(t1Be, 32, 't1Be');
    _requireInputLength(t2Be, 32, 't2Be');
    final data = await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.secpFinishSign,
        data: [...signSession, ...t1Be, ...t2Be],
      ),
    );
    _requireLength(data, 32, 'SECP_FINISH_SIGN');
    return data;
  }

  Future<void> abortSecp256k1Sign(List<int> signSession) async {
    _requireInputLength(signSession, 2, 'signSession');
    await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.secpAbortSign,
        data: signSession,
      ),
    );
  }

  WalletInfo _parseWalletInfo(List<int> data, String operation) {
    _requireLength(data, 35, operation);
    return _parseWalletInfoAt(data, 0);
  }

  WalletInfo _parseWalletInfoAt(List<int> data, int offset) => WalletInfo(
    cardIndex: data[offset],
    keyVersion: decodeBeUint16(data, offset + 1),
    publicKey: data.sublist(offset + 3, offset + 35),
  );

  Future<Secp256k1ProvisioningResult> initSecp256k1() => _readSecpProvisioning(
    ApduCommand(instruction: SingleNonceInstruction.secpInit),
    'SECP_INIT',
  );

  Future<Secp256k1ProvisioningResult> getPendingSecp256k1(int cardIndex) {
    if (cardIndex < 1 || cardIndex > 3) {
      throw RangeError.range(cardIndex, 1, 3, 'cardIndex');
    }
    return _readSecpProvisioning(
      ApduCommand(
        instruction: SingleNonceInstruction.secpGetPending,
        p1: cardIndex,
      ),
      'SECP_GET_PENDING',
    );
  }

  Future<Secp256k1ProvisioningResult> _readSecpProvisioning(
    ApduCommand command,
    String operation,
  ) async {
    final data = await _send(command);
    _requireLength(data, 134, operation);
    return Secp256k1ProvisioningResult(
      initSession: data.sublist(0, 2),
      cardIndex: data[2],
      keyVersion: decodeBeUint16(data, 3),
      publicKey: data.sublist(5, 38),
      cardShareD1Be: data.sublist(38, 70),
      appShareD2Be: data.sublist(70, 102),
      appShareD3Be: data.sublist(102, 134),
    );
  }

  Future<void> acknowledgeSecp256k1Init(List<int> initSession) async {
    _requireInputLength(initSession, 2, 'initSession');
    await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.secpAcknowledgeInit,
        data: initSession,
      ),
    );
  }

  Future<Secp256k1WalletInfo> importSecp256k1({
    required int cardIndex,
    required int keyVersion,
    required List<int> publicKey,
    required List<int> cardShareD1Be,
  }) async {
    if (cardIndex < 1 || cardIndex > 3) {
      throw RangeError.range(cardIndex, 1, 3, 'cardIndex');
    }
    _requireInputLength(publicKey, 33, 'publicKey');
    _requireInputLength(cardShareD1Be, 32, 'cardShareD1Be');
    final data = await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.secpImport,
        p1: cardIndex,
        data: [...encodeBeUint16(keyVersion), ...publicKey, ...cardShareD1Be],
      ),
    );
    return _parseSecp256k1Info(data, 'SECP_IMPORT');
  }

  Future<Secp256k1WalletInfo> getSecp256k1Info() async => _parseSecp256k1Info(
    await _send(ApduCommand(instruction: SingleNonceInstruction.secpGetInfo)),
    'SECP_GET_INFO',
  );

  Secp256k1WalletInfo _parseSecp256k1Info(List<int> data, String operation) {
    _requireLength(data, 37, operation);
    return _parseSecp256k1InfoAt(data, 0);
  }

  Secp256k1WalletInfo _parseSecp256k1InfoAt(List<int> data, int offset) =>
      Secp256k1WalletInfo(
        cardIndex: data[offset],
        keyVersion: decodeBeUint16(data, offset + 1),
        publicKey: data.sublist(offset + 3, offset + 36),
        state: data[offset + 36],
      );

  Future<PinStatus> getPinStatus() async {
    final data = await _send(
      ApduCommand(instruction: SingleNonceInstruction.getPinStatus),
    );
    _requireLength(data, 6, 'GET_PIN_STATUS');
    return _parsePinStatus(data, 0);
  }

  PinStatus _parsePinStatus(List<int> data, int offset) => PinStatus(
    initialized: data[offset] != 0,
    validated: data[offset + 1] != 0,
    retriesRemaining: data[offset + 2],
    blocked: data[offset + 3] != 0,
    version: decodeBeUint16(data, offset + 4),
  );

  CreationCardStatus _parseCreationStatus(List<int> data, String operation) {
    _requireLength(data, 99, operation);
    return CreationCardStatus(
      card: _parseCardStatus(data, 0),
      wallet: _parseWalletInfoAt(data, 21),
      secp256k1: _parseSecp256k1InfoAt(data, 56),
      pin: _parsePinStatus(data, 93),
    );
  }

  Future<CreationCardStatus> setPin(
    String pin,
    Uint8List unblockKey, {
    int version = 1,
  }) async {
    if (version < 1 || version > 0xffff) {
      throw ArgumentError.value(version, 'version');
    }
    if (unblockKey.length != 32) {
      throw ArgumentError.value(unblockKey.length, 'unblockKey.length');
    }
    final pinBytes = _encodePin(pin);
    try {
      return _parseCreationStatus(
        await _send(
          ApduCommand(
            instruction: SingleNonceInstruction.setPin,
            data: Uint8List.fromList([
              ...encodeBeUint16(version),
              pinBytes.length,
              ...pinBytes,
              ...unblockKey,
            ]),
          ),
        ),
        'SET_PIN',
      );
    } finally {
      pinBytes.fillRange(0, pinBytes.length, 0);
    }
  }

  Future<CreationCardStatus> finalizeCreation({
    required List<int> initSession,
    required List<int> secpInitSession,
    required String pin,
    required Uint8List unblockKey,
    int pinVersion = 1,
  }) async {
    _requireInputLength(initSession, 2, 'initSession');
    _requireInputLength(secpInitSession, 2, 'secpInitSession');
    _requireInputLength(unblockKey, 32, 'unblockKey');
    final pinBytes = _encodePin(pin);
    try {
      return _parseCreationStatus(
        await _send(
          ApduCommand(
            instruction: SingleNonceInstruction.finalizeCreation,
            data: [
              ...initSession,
              ...secpInitSession,
              ...encodeBeUint16(pinVersion),
              pinBytes.length,
              ...pinBytes,
              ...unblockKey,
            ],
          ),
        ),
        'FINALIZE_CREATION',
      );
    } finally {
      pinBytes.fillRange(0, pinBytes.length, 0);
    }
  }

  Future<PinStatus> verifyPin(String pin) async {
    final pinBytes = _encodePin(pin);
    try {
      await _send(
        ApduCommand(
          instruction: SingleNonceInstruction.verifyPin,
          data: pinBytes,
        ),
      );
    } finally {
      pinBytes.fillRange(0, pinBytes.length, 0);
    }
    return getPinStatus();
  }

  Future<void> syncUnblockKey(List<int> unblockKey) async {
    _requireInputLength(unblockKey, 32, 'unblockKey');
    await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.syncUnblockKey,
        data: unblockKey,
      ),
    );
  }

  Future<UnblockChallenge> getUnblockChallenge() async {
    final data = await _send(
      ApduCommand(instruction: SingleNonceInstruction.getUnblockChallenge),
    );
    _requireLength(data, 51, 'GET_UNBLOCK_CHALLENGE');
    return UnblockChallenge(
      counter: decodeBeUint16(data, 0),
      targetCardIndex: data[2],
      walletPublicKey: data.sublist(3, 35),
      challenge: data.sublist(35, 51),
    );
  }

  Future<Uint8List> authorizeUnblock(UnblockChallenge challenge) async {
    final data = await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.authorizeUnblock,
        data: challenge.encode(),
      ),
    );
    _requireLength(data, 32, 'AUTHORIZE_UNBLOCK');
    return data;
  }

  Future<PinStatus> unblockPin(
    UnblockChallenge challenge,
    List<int> authorization,
  ) async {
    _requireInputLength(authorization, 32, 'authorization');
    await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.unblockPin,
        data: [
          ...encodeBeUint16(challenge.counter),
          ...challenge.challenge,
          ...authorization,
        ],
      ),
    );
    return getPinStatus();
  }

  Future<PinStatus> changePin(String newPin, int nextVersion) async {
    if (nextVersion < 1 || nextVersion > 0xffff) {
      throw ArgumentError.value(nextVersion, 'nextVersion');
    }
    final pinBytes = _encodePin(newPin);
    try {
      await _send(
        ApduCommand(
          instruction: SingleNonceInstruction.changePin,
          data: Uint8List.fromList([
            ...encodeBeUint16(nextVersion),
            pinBytes.length,
            ...pinBytes,
          ]),
        ),
      );
    } finally {
      pinBytes.fillRange(0, pinBytes.length, 0);
    }
    return getPinStatus();
  }

  Future<RecoveryAuthChallenge> beginRecoveryAuth({
    required List<int> sessionId,
    required List<int> appNonce,
    required int keyVersion,
    RecoveryAuthChallenge? peer,
  }) async {
    _requireInputLength(sessionId, 16, 'sessionId');
    _requireInputLength(appNonce, 32, 'appNonce');
    final peerChallenge = peer;
    final data = <int>[
      ...sessionId,
      ...appNonce,
      ...encodeBeUint16(keyVersion),
      1,
      peerChallenge?.cardIndex ?? 0,
      ...(peerChallenge?.cardNonce ?? List<int>.filled(16, 0)),
    ];
    final response = await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.beginRecoveryAuth,
        data: data,
      ),
    );
    _requireLength(response, 51, 'BEGIN_RECOVERY_AUTH');
    return RecoveryAuthChallenge(
      cardIndex: response[0],
      keyVersion: decodeBeUint16(response, 1),
      cardNonce: response.sublist(3, 19),
      proof: response.sublist(19, 51),
    );
  }

  Future<RecoveryV2Ticket> prepareRecoveryV2({
    required List<int> sessionId,
    required List<int> appNonce,
    required int keyVersion,
  }) async {
    _requireInputLength(sessionId, 16, 'sessionId');
    _requireInputLength(appNonce, 32, 'appNonce');
    final response = await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.prepareRecoveryV2,
        data: [...sessionId, ...appNonce, ...encodeBeUint16(keyVersion)],
      ),
    );
    _requireLength(response, 115, 'PREPARE_RECOVERY_V2');
    return RecoveryV2Ticket(
      cardIndex: response[0],
      keyVersion: decodeBeUint16(response, 1),
      cardNonce: response.sublist(3, 19),
      proof: response.sublist(19, 51),
      encryptedShare: response.sublist(51, 83),
      authenticationTag: response.sublist(83, 115),
    );
  }

  Future<RecoveryV2Authorization> completeRecoveryV2({
    required List<int> sessionId,
    required List<int> appNonce,
    required RecoveryV2Ticket firstCard,
  }) async {
    _requireInputLength(sessionId, 16, 'sessionId');
    _requireInputLength(appNonce, 32, 'appNonce');
    final response = await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.completeRecoveryV2,
        data: [
          ...sessionId,
          ...appNonce,
          ...encodeBeUint16(firstCard.keyVersion),
          firstCard.cardIndex,
          ...firstCard.cardNonce,
          ...firstCard.proof,
        ],
      ),
    );
    _requireLength(response, 212, 'COMPLETE_RECOVERY_V2');
    return RecoveryV2Authorization(
      cardIndex: response[0],
      keyVersion: decodeBeUint16(response, 1),
      cardNonce: response.sublist(3, 19),
      ed25519PublicKey: response.sublist(19, 51),
      secp256k1PublicKey: response.sublist(51, 84),
      recoveryShare: response.sublist(84, 116),
      sessionKey: response.sublist(116, 148),
      grant: response.sublist(148, 180),
      recoveryAuthKey: response.sublist(180, 212),
    );
  }

  Future<void> authorizeRecoveryGrant({
    required List<int> sessionId,
    required List<int> appNonce,
    required int keyVersion,
    required List<int> grant,
  }) async {
    _requireInputLength(sessionId, 16, 'sessionId');
    _requireInputLength(appNonce, 32, 'appNonce');
    _requireInputLength(grant, 32, 'grant');
    await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.authorizeRecoveryGrant,
        data: [
          ...sessionId,
          ...appNonce,
          ...encodeBeUint16(keyVersion),
          ...grant,
        ],
      ),
    );
  }

  Future<Uint8List> confirmRecoveryAuth(RecoveryAuthChallenge peer) async {
    _requireInputLength(peer.cardNonce, 16, 'peer.cardNonce');
    _requireInputLength(peer.proof, 32, 'peer.proof');
    final result = await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.confirmRecoveryAuth,
        data: [peer.cardIndex, ...peer.cardNonce, ...peer.proof],
      ),
    );
    _requireLength(result, 32, 'CONFIRM_RECOVERY_AUTH');
    return result;
  }

  Future<void> endRecoveryAuth(List<int> sessionId) async {
    _requireInputLength(sessionId, 16, 'sessionId');
    await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.endRecoveryAuth,
        data: sessionId,
      ),
    );
  }

  Future<RecoveryShare> getRecoveryShare(
    int keyVersion, {
    List<int>? sessionId,
  }) async {
    final request = <int>[
      ...(sessionId ?? const <int>[]),
      ...encodeBeUint16(keyVersion),
    ];
    final data = await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.getRecoveryShare,
        data: request,
      ),
    );
    if (data.length != 100 && data.length != 132) {
      throw FormatException(
        'GET_RECOVERY_SHARE returned ${data.length} bytes.',
      );
    }
    return RecoveryShare(
      cardIndex: data[0],
      keyVersion: decodeBeUint16(data, 1),
      ed25519PublicKey: data.sublist(3, 35),
      secp256k1PublicKey: data.sublist(35, 68),
      share: data.sublist(68, 100),
      recoveryAuthKey: data.length >= 132 ? data.sublist(100, 132) : const [],
    );
  }

  Future<RotationStatus> getRotationStatus() async {
    final data = await _send(
      ApduCommand(instruction: SingleNonceInstruction.getRotationStatus),
    );
    _requireLength(data, 42, 'GET_ROTATION_STATUS');
    return RotationStatus(
      cardIndex: data[0],
      publicKey: data.sublist(1, 33),
      activeVersion: decodeBeUint16(data, 33),
      inactiveVersion: decodeBeUint16(data, 35),
      rotationState: data[37],
      rotationId: data.sublist(38, 42),
    );
  }

  Future<RotationStatus> stageRotation(
    List<int> sessionId,
    RotationPackage package,
  ) async {
    _requireInputLength(sessionId, 16, 'sessionId');
    final data = await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.stageRotation,
        p1: package.cardIndex,
        data: [
          ...sessionId,
          ...encodeBeUint16(package.expectedVersion),
          ...encodeBeUint16(package.newVersion),
          ...package.rotationId,
          ...package.cardShareLe,
          ...package.recoveryShareLe,
          ...package.publicKey,
        ],
      ),
    );
    return _parseRotationStatus(data, 'STAGE_ROTATION');
  }

  Future<RotationStatus> commitRotation(
    List<int> sessionId,
    int newVersion,
    List<int> rotationId,
  ) => _rotationControl(
    SingleNonceInstruction.commitRotation,
    sessionId,
    newVersion,
    rotationId,
  );

  Future<RotationStatus> finalizeRotation(
    List<int> sessionId,
    int newVersion,
    List<int> rotationId,
  ) => _rotationControl(
    SingleNonceInstruction.finalizeRotation,
    sessionId,
    newVersion,
    rotationId,
  );

  Future<RotationStatus> _rotationControl(
    int instruction,
    List<int> sessionId,
    int version,
    List<int> rotationId,
  ) async {
    _requireInputLength(sessionId, 16, 'sessionId');
    _requireInputLength(rotationId, 4, 'rotationId');
    final data = await _send(
      ApduCommand(
        instruction: instruction,
        data: [...sessionId, ...encodeBeUint16(version), ...rotationId],
      ),
    );
    return _parseRotationStatus(data, 'ROTATION_CONTROL');
  }

  RotationStatus _parseRotationStatus(List<int> data, String operation) {
    _requireLength(data, 42, operation);
    return RotationStatus(
      cardIndex: data[0],
      publicKey: data.sublist(1, 33),
      activeVersion: decodeBeUint16(data, 33),
      inactiveVersion: decodeBeUint16(data, 35),
      rotationState: data[37],
      rotationId: data.sublist(38, 42),
    );
  }

  Future<Secp256k1WalletInfo> rotateSecp256k1Share(
    List<int> sessionId,
    RotationPackage package,
  ) async {
    _requireInputLength(sessionId, 16, 'sessionId');
    final data = await _send(
      ApduCommand(
        instruction: SingleNonceInstruction.secpRotateShare,
        p1: package.cardIndex,
        data: [
          ...sessionId,
          ...encodeBeUint16(package.expectedVersion),
          ...encodeBeUint16(package.newVersion),
          ...package.secp256k1PublicKey,
          ...package.secp256k1CardShareD1Be,
        ],
      ),
    );
    return _parseSecp256k1Info(data, 'SECP_ROTATE_SHARE');
  }

  Future<PinStatus> resetPinAfterRecovery({
    required List<int> sessionId,
    required int keyVersion,
    required int nextPinVersion,
    required String newPin,
    required List<int> unblockKey,
  }) async {
    final pinBytes = _encodePin(newPin);
    try {
      final data = await _send(
        ApduCommand(
          instruction: SingleNonceInstruction.resetPinAfterRecovery,
          data: [
            ...sessionId,
            ...encodeBeUint16(keyVersion),
            ...encodeBeUint16(nextPinVersion),
            pinBytes.length,
            ...pinBytes,
            ...unblockKey,
          ],
        ),
      );
      _requireLength(data, 6, 'RESET_PIN_AFTER_RECOVERY');
      return PinStatus(
        initialized: data[0] != 0,
        validated: data[1] != 0,
        retriesRemaining: data[2],
        blocked: data[3] != 0,
        version: decodeBeUint16(data, 4),
      );
    } finally {
      pinBytes.fillRange(0, pinBytes.length, 0);
    }
  }

  Future<void> resetCard() async {
    await _send(ApduCommand(instruction: SingleNonceInstruction.wipe));
  }

  Future<Uint8List> sendRaw(ApduCommand command) => _send(command);

  Future<Uint8List> _send(ApduCommand command) async {
    final messenger = _secureMessenger;
    if (messenger == null) {
      throw StateError('A verified card secure channel is required.');
    }
    final ApduResponse response;
    try {
      response = await messenger.send(command);
    } catch (_) {
      messenger.close();
      if (identical(_secureMessenger, messenger)) {
        _secureMessenger = null;
      }
      rethrow;
    }
    return _requireSuccessfulResponse(response, command);
  }

  Future<void> _initializeMathPlain() async {
    for (var step = 1; step <= 5; step++) {
      final data = await _sendPlain(
        ApduCommand(instruction: SingleNonceInstruction.initMath, p1: step),
      );
      if (data.length != 1 || data[0] != step) {
        throw StateError('INIT_MATH step $step returned an invalid response.');
      }
    }
  }

  Future<ApduResponse> _exchangePlain(ApduCommand command) async =>
      ApduResponse.decode(await _transport.transceive(command.encode()));

  Future<Uint8List> _sendPlain(ApduCommand command) async =>
      _requireSuccessfulResponse(await _exchangePlain(command), command);

  static Uint8List _requireSuccessfulResponse(
    ApduResponse response,
    ApduCommand command,
  ) {
    if (!response.isSuccess) {
      throw CardStatusException(
        statusWord: response.statusWordHex,
        instruction: command.instructionHex,
        message: cardStatusMessage(
          response.statusWordHex,
          command.instructionHex,
        ),
      );
    }
    return response.data;
  }

  static Future<SecureApduMessenger> _establishSecureChannel(
    PlainApduExchange exchange,
  ) => WalletSecureChannel.establish(
    exchange: exchange,
    trustedIssuerKeys: WalletCardIssuerConfig.trustedIssuerKeys,
  );

  static void _requireLength(List<int> data, int expected, String operation) {
    if (data.length != expected) {
      throw FormatException(
        '$operation returned ${data.length} bytes; expected $expected.',
      );
    }
  }

  static void _requireInputLength(List<int> data, int expected, String name) {
    if (data.length != expected) {
      throw ArgumentError.value(
        data.length,
        name,
        'Must contain $expected bytes.',
      );
    }
  }

  static Uint8List _encodePin(String pin) {
    if (pin.length < 6 ||
        pin.length > 16 ||
        !pin.codeUnits.every((unit) => unit >= 0x21 && unit <= 0x7e)) {
      throw ArgumentError.value(
        pin.length,
        'pin',
        'Card password must be 6 to 16 printable ASCII characters.',
      );
    }
    return Uint8List.fromList(pin.codeUnits);
  }
}
