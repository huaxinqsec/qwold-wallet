import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math';

import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/crypto/single_nonce_recovery_math.dart';
import 'package:qwold/core/crypto/single_nonce_root_key_derivation.dart';
import 'package:qwold/core/crypto/single_nonce_signing_math.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_generated_address_repository.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/logging/app_logger.dart';
import 'package:qwold/core/network/wallet_address_sync_client.dart';
import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:qwold/core/nfc/protocol/apdu.dart';
import 'package:qwold/core/nfc/protocol/hex_codec.dart';
import 'package:qwold/core/nfc/protocol/rotation_resume_policy.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_card_client.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_models.dart';
import 'package:qwold/core/nfc/protocol/wallet_secure_channel.dart';
import 'package:qwold/core/sdk_bridge/blockchain_sdk_bridge.dart';
import 'package:qwold/core/secure_storage/secure_storage.dart';
import 'package:qwold/core/security/receive_address_manifest.dart';
import 'package:qwold/features/onboarding/application/wallet_creation_session.dart';
import 'package:qwold/features/onboarding/domain/recovery_update_policy.dart';
import 'package:qwold/features/onboarding/domain/wallet_setup_flow.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pointycastle/export.dart';

class WalletSetupException implements Exception {
  const WalletSetupException(this.issue, [this.cause]);
  final WalletSetupIssue issue;
  final Object? cause;
}

abstract interface class WalletSetupCardOperation {
  Future<String> process(WalletSetupKind kind, WalletSetupStep step);
}

abstract interface class WalletCreationCardOperation {
  Future<void> configurePin(String pin);
  WalletCreationResume? takeResumeAfterCardOne();
}

abstract interface class WalletRecoveryCardOperation {
  Future<void> configureRecoveryPin(String pin);
  Future<void> skipThirdCard();
}

/// Captures the completed card recovery so persistence can outlive its screen.
abstract interface class WalletRecoveryFinalizationOperation {
  Future<void> Function() prepareRecoveryFinalization();
}

/// Captures post-card wallet creation work so it can run after NFC succeeds.
abstract interface class WalletCreationFinalizationOperation {
  Future<void> Function() prepareCreationFinalization();
}

abstract interface class CancellableWalletCardOperation {
  Future<void> cancel();
}

abstract interface class WalletCardDetectionListener {
  set onCardDetected(void Function()? callback);
}

abstract interface class WalletCardIndexListener {
  int? get lastCardIndex;
}

class WalletCreationResume {
  const WalletCreationResume(this.step, this.cardIds);
  final WalletSetupStep step;
  final Set<String> cardIds;
}

Map<String, Object?> _derivePinVerifier(String pin) {
  final random = Random.secure();
  final salt = Uint8List.fromList(
    List<int>.generate(16, (_) => random.nextInt(256)),
  );
  final derivator = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
    ..init(Pbkdf2Parameters(salt, 120000, 32));
  final pinBytes = Uint8List.fromList(ascii.encode(pin));
  try {
    return {
      'algorithm': 'PBKDF2-HMAC-SHA256',
      'iterations': 120000,
      'saltHex': bytesToHex(salt),
      'verifierHex': bytesToHex(derivator.process(pinBytes)),
    };
  } finally {
    pinBytes.fillRange(0, pinBytes.length, 0);
  }
}

class CompleteWalletSetupCardOperation
    implements
        WalletSetupCardOperation,
        WalletCreationCardOperation,
        WalletCreationFinalizationOperation,
        WalletRecoveryCardOperation,
        WalletRecoveryFinalizationOperation,
        CancellableWalletCardOperation,
        WalletCardDetectionListener,
        WalletCardIndexListener {
  CompleteWalletSetupCardOperation(
    this._platform,
    this._secureStorage,
    this._wallets,
    this._cache,
    this._sdk,
    this._registrationService, {
    this.onWalletActivated,
    this.currentNetwork,
    SingleNonceCardClientFactory? cardClientFactory,
  }) : _cardClientFactory = cardClientFactory ?? SingleNonceCardClient.new,
       _sessions = WalletCreationSessionStore(_secureStorage);

  final void Function()? onWalletActivated;
  final WalletNetwork Function()? currentNetwork;
  WalletNetwork get _selectedNetwork =>
      currentNetwork?.call() ??
      (AppConfig.fromEnvironment().isMainnet
          ? WalletNetwork.mainnet
          : WalletNetwork.testnet);

  static const _walletSecretPrefix = 'wallet-secrets-v1:';
  final WalletNfcPlatform _platform;
  final SecureStorage _secureStorage;
  final Future<WalletRepository> _wallets;
  final Future<CacheRepository> _cache;
  final BlockchainSdkApi _sdk;
  final WalletRegistrationService _registrationService;
  final SingleNonceCardClientFactory _cardClientFactory;
  final WalletCreationSessionStore _sessions;
  String? _pin;
  WalletCreationSession? _session;
  WalletCreationResume? _resume;
  bool _cancelRequested = false;
  void Function()? _onCardDetected;
  final Uint8List _recoverySessionId = Uint8List(16);
  final Uint8List _recoveryAppNonce = Uint8List(32);
  RecoveryV2Ticket? _recoveryV2Ticket;
  Uint8List? _recoveryV2Grant;
  RecoveryShare? _firstRecoveryShare;
  RecoveryShare? _secondRecoveryShare;
  RecoveryRotationPlan? _recoveryPlan;
  String? _recoveryPublicKeyHex;
  int? _recoveryKeyVersion;
  int? _recoveryPinVersion;
  int? _lastCardIndex;
  String? _recoveredWalletId;
  final Set<int> _rotatedRecoveryCardIndices = <int>{};

  @override
  set onCardDetected(void Function()? callback) => _onCardDetected = callback;

  @override
  int? get lastCardIndex => _lastCardIndex;

  Future<T> _runCreationStage<T>(
    String stage,
    Future<T> Function() operation, {
    int? cardIndex,
  }) async {
    final startedAt = DateTime.now();
    AppLogger.info(
      'Wallet creation stage started',
      context: {'stage': stage, 'cardIndex': ?cardIndex},
    );
    try {
      final result = await operation();
      AppLogger.info(
        'Wallet creation stage completed',
        context: {
          'stage': stage,
          'cardIndex': ?cardIndex,
          'elapsedMs': DateTime.now().difference(startedAt).inMilliseconds,
        },
      );
      return result;
    } catch (error, stackTrace) {
      AppLogger.error(
        'Wallet creation stage failed',
        error: error,
        stackTrace: stackTrace,
        context: {
          'stage': stage,
          'cardIndex': ?cardIndex,
          'elapsedMs': DateTime.now().difference(startedAt).inMilliseconds,
        },
      );
      rethrow;
    }
  }

  @override
  Future<void> cancel() async {
    _cancelRequested = true;
    await _platform.stopSession();
  }

  @override
  Future<void> configurePin(String pin) async {
    if (!WalletPinPolicy.isValid(pin)) {
      throw const FormatException('Invalid password.');
    }
    _pin = pin;
    _resume = null;
  }

  @override
  Future<void> configureRecoveryPin(String pin) => configurePin(pin);

  @override
  Future<void> skipThirdCard() async {
    if (_recoveryPlan == null || _recoveredWalletId == null || _pin == null) {
      throw const WalletSetupException(WalletSetupIssue.operationFailed);
    }
  }

  @override
  Future<void> Function() prepareRecoveryFinalization() {
    final plan = _recoveryPlan;
    final walletId = _recoveredWalletId;
    final pin = _pin;
    if (plan == null || walletId == null || pin == null) {
      throw const WalletSetupException(WalletSetupIssue.operationFailed);
    }
    return () =>
        _finalizeRecoveredWallet(plan: plan, walletId: walletId, pin: pin);
  }

  @override
  Future<void> Function() prepareCreationFinalization() {
    final session = _session;
    final pin = _pin;
    if (session == null || session.nextCard != 4 || pin == null) {
      throw const WalletSetupException(WalletSetupIssue.operationFailed);
    }
    return () => _finalize(session, pin: pin);
  }

  @override
  WalletCreationResume? takeResumeAfterCardOne() {
    final result = _resume;
    _resume = null;
    return result;
  }

  @override
  Future<String> process(WalletSetupKind kind, WalletSetupStep step) async {
    if (kind != WalletSetupKind.creation) {
      return _processRecovery(
        step,
        replaceMissingCard: kind == WalletSetupKind.lostCardRecovery,
      );
    }
    if (_pin == null) {
      throw const WalletSetupException(WalletSetupIssue.operationFailed);
    }
    if (!await _platform.isAvailable()) {
      throw const WalletSetupException(WalletSetupIssue.nfcUnavailable);
    }
    if (!await _platform.isEnabled()) {
      throw const WalletSetupException(WalletSetupIssue.nfcDisabled);
    }
    final client = _cardClientFactory(_platform);
    final cardIndex = switch (step) {
      WalletSetupStep.cardOne => 1,
      WalletSetupStep.cardTwo => 2,
      WalletSetupStep.cardThree => 3,
      _ => null,
    };
    _cancelRequested = false;
    _lastCardIndex = null;
    var successful = false;
    try {
      final card = await _runCreationStage(
        'connectAndSelect',
        () => client.connectAndSelect(onCardDetected: _onCardDetected),
        cardIndex: cardIndex,
      );
      if (step == WalletSetupStep.cardOne) {
        await _cardOne(client, card.identifier);
      } else if (step == WalletSetupStep.cardTwo) {
        await _importCard(client, card.identifier, 2);
      } else if (step == WalletSetupStep.cardThree) {
        await _importCard(client, card.identifier, 3);
      } else {
        throw const WalletSetupException(WalletSetupIssue.operationFailed);
      }
      successful = true;
      return card.identifier;
    } on PlatformException catch (error) {
      throw WalletSetupException(
        _cancelRequested
            ? WalletSetupIssue.cancelled
            : _mapPlatformIssue(error.code),
        error,
      );
    } on CardStatusException catch (error) {
      throw WalletSetupException(
        error.statusWord == '6983'
            ? WalletSetupIssue.pinBlocked
            : error.statusWord.startsWith('63C')
            ? WalletSetupIssue.pinIncorrect
            : error.statusWord == '6A82' || error.statusWord == '6986'
            ? WalletSetupIssue.unsupportedVersion
            : WalletSetupIssue.operationFailed,
        error,
      );
    } on WalletSetupException {
      rethrow;
    } on FormatException catch (error) {
      throw WalletSetupException(WalletSetupIssue.abnormalCard, error);
    } on WalletSecureChannelException catch (error) {
      throw WalletSetupException(WalletSetupIssue.abnormalCard, error);
    } on StateError catch (error) {
      final message = error.message.toString();
      throw WalletSetupException(
        message.startsWith('Unsupported card protocol') ||
                message == 'Card does not support 2/3 recovery.' ||
                message == 'Card does not support recovery authorization.' ||
                message ==
                    'Card does not support the required secure-channel suite.'
            ? WalletSetupIssue.unsupportedVersion
            : WalletSetupIssue.operationFailed,
        error,
      );
    } finally {
      await _runCreationStage(
        'closeNfcSession',
        () => client.close(successful: successful),
        cardIndex: cardIndex,
      );
      _cancelRequested = false;
    }
  }

  Future<String> _processRecovery(
    WalletSetupStep step, {
    required bool replaceMissingCard,
  }) async {
    if (!await _platform.isAvailable()) {
      throw const WalletSetupException(WalletSetupIssue.nfcUnavailable);
    }
    if (!await _platform.isEnabled()) {
      throw const WalletSetupException(WalletSetupIssue.nfcDisabled);
    }
    final client = _cardClientFactory(_platform);
    if (step == WalletSetupStep.authorizeCardOne ||
        _recoverySessionId.every((value) => value == 0)) {
      final random = Random.secure();
      for (var i = 0; i < _recoverySessionId.length; i++) {
        _recoverySessionId[i] = random.nextInt(256);
      }
      for (var i = 0; i < _recoveryAppNonce.length; i++) {
        _recoveryAppNonce[i] = random.nextInt(256);
      }
    }
    _cancelRequested = false;
    var sessionClosed = false;
    var successful = false;
    String? sessionFailureReason;
    Future<void> closeSession({
      bool successful = false,
      String? failureReason,
    }) async {
      if (sessionClosed) return;
      sessionClosed = true;
      await client.close(successful: successful, failureReason: failureReason);
    }

    try {
      final card = await client.connectAndSelect(
        onCardDetected: _onCardDetected,
      );
      if (step == WalletSetupStep.authorizeCardOne ||
          step == WalletSetupStep.authorizeCardTwo) {
        final info = await client.getWalletInfo();
        // AUTH_FIRST starts a new recovery authorization transaction. Clear
        // any context left by a cancelled/failed scan before validating the
        // card, otherwise a retry can be treated as READ_FIRST and stop
        // before BEGIN_RECOVERY_AUTH is sent.
        if (step == WalletSetupStep.authorizeCardOne) {
          _recoveryPublicKeyHex = null;
          _recoveryKeyVersion = null;
          _recoveryPinVersion = null;
          _recoveryV2Ticket = null;
          _recoveryV2Grant = null;
          _firstRecoveryShare = null;
          _secondRecoveryShare = null;
          _recoveryPlan = null;
          _recoveredWalletId = null;
          _rotatedRecoveryCardIndices.clear();
        }
        final existingPlan = _recoveryPlan;
        final alreadyRotated =
            step == WalletSetupStep.authorizeCardTwo &&
            existingPlan != null &&
            _recoveryPublicKeyHex != null &&
            _secondRecoveryShare != null &&
            RecoveryUpdatePolicy.isCompletedAuthorizationRetry(
              cardIndex: info.cardIndex,
              keyVersion: info.keyVersion,
              publicKeyHex: bytesToHex(info.publicKey),
              expectedCardIndex: _secondRecoveryShare!.cardIndex,
              expectedVersion: existingPlan.newVersion,
              expectedPublicKeyHex: _recoveryPublicKeyHex!,
            );
        if (alreadyRotated) {
          await _rotateRecoveryCard(
            client,
            step,
            allowUnreadCard: !replaceMissingCard,
          );
          _rotatedRecoveryCardIndices.add(info.cardIndex);
          successful = true;
          await closeSession(successful: true);
          final response = await _sdk.call('createWalletId', {
            'secp256k1PublicKeyHex': bytesToHex(
              existingPlan.secp256k1PublicKey,
            ),
            'ed25519PublicKeyHex': bytesToHex(existingPlan.publicKey),
          });
          _recoveredWalletId ??= response['walletId']?.toString();
          if (_recoveredWalletId == null || _recoveredWalletId!.isEmpty) {
            throw const FormatException('SDK did not return walletId.');
          }
          return card.identifier;
        }
        _recoveryPublicKeyHex ??= bytesToHex(info.publicKey);
        if (bytesToHex(info.publicKey) != _recoveryPublicKeyHex ||
            (_recoveryKeyVersion != null &&
                _recoveryKeyVersion != info.keyVersion)) {
          throw StateError('Recovery cards belong to different wallets.');
        }
        _recoveryKeyVersion = info.keyVersion;
        if (step == WalletSetupStep.authorizeCardOne) {
          _recoveryV2Ticket = await client.prepareRecoveryV2(
            sessionId: _recoverySessionId,
            appNonce: _recoveryAppNonce,
            keyVersion: info.keyVersion,
          );
          successful = true;
          return card.identifier;
        }
        final ticket = _recoveryV2Ticket;
        if (ticket == null) {
          throw StateError('Recovery ticket is missing.');
        }
        if (info.cardIndex == ticket.cardIndex) {
          throw const WalletSetupException(WalletSetupIssue.duplicateCard);
        }
        final authorization = await client.completeRecoveryV2(
          sessionId: _recoverySessionId,
          appNonce: _recoveryAppNonce,
          firstCard: ticket,
        );
        if (authorization.cardIndex == ticket.cardIndex ||
            authorization.keyVersion != ticket.keyVersion ||
            bytesToHex(authorization.ed25519PublicKey) !=
                _recoveryPublicKeyHex) {
          throw StateError('Recovery cards belong to different wallets.');
        }
        final pinStatus = await client.getPinStatus();
        _recoveryPinVersion = pinStatus.version;
        final firstShareBytes = _openRecoveryV2Ticket(ticket, authorization);
        _firstRecoveryShare = RecoveryShare(
          cardIndex: ticket.cardIndex,
          keyVersion: ticket.keyVersion,
          ed25519PublicKey: authorization.ed25519PublicKey,
          secp256k1PublicKey: authorization.secp256k1PublicKey,
          share: firstShareBytes,
          recoveryAuthKey: authorization.recoveryAuthKey,
        );
        _secondRecoveryShare = RecoveryShare(
          cardIndex: authorization.cardIndex,
          keyVersion: authorization.keyVersion,
          ed25519PublicKey: authorization.ed25519PublicKey,
          secp256k1PublicKey: authorization.secp256k1PublicKey,
          share: authorization.recoveryShare,
          recoveryAuthKey: authorization.recoveryAuthKey,
        );
        _recoveryV2Grant = Uint8List.fromList(authorization.grant);
        _recoveryPlan = SingleNonceRecoveryMath.createRotationPlan(
          _firstRecoveryShare!,
          _secondRecoveryShare!,
        );
        await _rotateRecoveryCard(
          client,
          step,
          allowUnreadCard: !replaceMissingCard,
          authorizationAlreadyActive: true,
        );
        successful = true;
        await closeSession(successful: true);
        final response = await _sdk.call('createWalletId', {
          'secp256k1PublicKeyHex': bytesToHex(authorization.secp256k1PublicKey),
          'ed25519PublicKeyHex': bytesToHex(authorization.ed25519PublicKey),
        });
        _recoveredWalletId = response['walletId']?.toString();
        if (_recoveredWalletId == null || _recoveredWalletId!.isEmpty) {
          throw const FormatException('SDK did not return walletId.');
        }
        return card.identifier;
      }
      if (step == WalletSetupStep.rotateCardTwo &&
          _rotatedRecoveryCardIndices.length == 3) {
        await _verifyCompletedRecoveryCard(client);
        successful = true;
        await closeSession(successful: true);
        return card.identifier;
      }
      if (replaceMissingCard && step == WalletSetupStep.rotateCardTwo) {
        await _importReplacementCard(client);
      } else {
        await _rotateRecoveryCard(
          client,
          step,
          allowUnreadCard: !replaceMissingCard,
        );
      }
      _lastCardIndex =
          step == WalletSetupStep.rotateCardTwo && replaceMissingCard
          ? ({1, 2, 3}..removeAll({
                  _firstRecoveryShare!.cardIndex,
                  _secondRecoveryShare!.cardIndex,
                }))
                .single
          : _lastCardIndex;
      successful = true;
      if (step == WalletSetupStep.rotateCardTwo) {
        await closeSession(successful: true);
      }
      return card.identifier;
    } on WalletSetupException catch (error) {
      sessionFailureReason = _nfcFailureReason(error.issue);
      rethrow;
    } on PlatformException catch (error) {
      final issue = _cancelRequested
          ? WalletSetupIssue.cancelled
          : _mapPlatformIssue(error.code);
      sessionFailureReason = _nfcFailureReason(issue);
      throw WalletSetupException(issue, error);
    } on CardStatusException catch (error) {
      final issue =
          error.statusWord == '6986' &&
              (step == WalletSetupStep.authorizeCardOne ||
                  step == WalletSetupStep.authorizeCardTwo ||
                  step == WalletSetupStep.readCardOne ||
                  step == WalletSetupStep.readCardTwo)
          ? WalletSetupIssue.blankRecoveryCard
          : error.statusWord == '6983'
          ? WalletSetupIssue.pinBlocked
          : error.statusWord.startsWith('63C')
          ? WalletSetupIssue.pinIncorrect
          : error.statusWord == '6A82' || error.statusWord == '6986'
          ? WalletSetupIssue.unsupportedVersion
          : WalletSetupIssue.operationFailed;
      sessionFailureReason = _nfcFailureReason(issue);
      throw WalletSetupException(issue, error);
    } on FormatException catch (error) {
      sessionFailureReason = _nfcFailureReason(WalletSetupIssue.abnormalCard);
      throw WalletSetupException(WalletSetupIssue.abnormalCard, error);
    } on WalletSecureChannelException catch (error) {
      sessionFailureReason = _nfcFailureReason(WalletSetupIssue.abnormalCard);
      throw WalletSetupException(WalletSetupIssue.abnormalCard, error);
    } on StateError catch (error) {
      final message = error.message.toString();
      final issue = message.contains('different wallets')
          ? WalletSetupIssue.wrongWallet
          : WalletSetupIssue.operationFailed;
      sessionFailureReason = _nfcFailureReason(issue);
      throw WalletSetupException(issue, error);
    } finally {
      await closeSession(
        successful: successful,
        failureReason: sessionFailureReason,
      );
      _cancelRequested = false;
    }
  }

  static String? _nfcFailureReason(WalletSetupIssue issue) => switch (issue) {
    WalletSetupIssue.duplicateCard => 'duplicateCard',
    WalletSetupIssue.cardNotPending => 'wrongStep',
    WalletSetupIssue.wrongWallet => 'wrongWallet',
    WalletSetupIssue.blankRecoveryCard => 'walletCardRequired',
    WalletSetupIssue.blankReplacementRequired => 'blankCardRequired',
    WalletSetupIssue.pinIncorrect => 'pinIncorrect',
    WalletSetupIssue.pinBlocked => 'pinBlocked',
    WalletSetupIssue.unsupportedVersion => 'unsupportedCard',
    WalletSetupIssue.abnormalCard => 'abnormalCard',
    WalletSetupIssue.nfcCommunicationInterrupted => 'communicationFailed',
    WalletSetupIssue.operationFailed => 'operationFailed',
    _ => null,
  };

  Future<void> _importReplacementCard(SingleNonceCardClient client) async {
    final plan = _recoveryPlan;
    final first = _firstRecoveryShare;
    final second = _secondRecoveryShare;
    final pin = _pin;
    final pinVersion = _recoveryPinVersion;
    if (plan == null ||
        first == null ||
        second == null ||
        pin == null ||
        pinVersion == null) {
      throw StateError('Recovery replacement data is incomplete.');
    }
    final missingIndex = ({
      1,
      2,
      3,
    }..removeAll({first.cardIndex, second.cardIndex})).single;
    final package = plan.packages[missingIndex]!;
    await client.ensureMathInitialized();
    final status = await client.getStatus();
    final walletInfo = status.walletState == SingleNonceWalletState.empty
        ? await client.importWalletPackage(
            cardIndex: missingIndex,
            keyVersion: plan.newVersion,
            cardShareLe: package.cardShareLe,
            publicKey: package.publicKey,
            recoveryShareLe: package.recoveryShareLe,
            recoveryAuthKey: first.recoveryAuthKey,
          )
        : status.walletState == SingleNonceWalletState.ready
        ? await client.getWalletInfo()
        : throw const WalletSetupException(
            WalletSetupIssue.blankReplacementRequired,
          );
    if (walletInfo.cardIndex != missingIndex ||
        walletInfo.keyVersion != plan.newVersion ||
        !listEquals(walletInfo.publicKey, plan.publicKey)) {
      throw StateError('Replacement card does not match this wallet.');
    }
    Secp256k1WalletInfo secpInfo;
    try {
      secpInfo = await client.getSecp256k1Info();
    } on Object {
      secpInfo = await client.importSecp256k1(
        cardIndex: missingIndex,
        keyVersion: plan.newVersion,
        publicKey: package.secp256k1PublicKey,
        cardShareD1Be: package.secp256k1CardShareD1Be,
      );
    }
    if (secpInfo.cardIndex != missingIndex ||
        secpInfo.keyVersion != plan.newVersion ||
        !listEquals(secpInfo.publicKey, plan.secp256k1PublicKey)) {
      throw StateError('Replacement card Secp256k1 data is invalid.');
    }
    final currentPin = await client.getPinStatus();
    final nextPinVersion = pinVersion + 1;
    if (currentPin.initialized) {
      if (currentPin.version != nextPinVersion) {
        throw StateError('Replacement card password version does not match.');
      }
      await client.verifyPin(pin);
      await client.syncUnblockKey(plan.unblockKey);
    } else {
      await client.setPin(pin, plan.unblockKey, version: nextPinVersion);
    }
  }

  Uint8List _openRecoveryV2Ticket(
    RecoveryV2Ticket ticket,
    RecoveryV2Authorization authorization,
  ) {
    final tag = crypto.Hmac(
      crypto.sha512,
      authorization.sessionKey,
    ).convert(ticket.encryptedShare).bytes.sublist(0, 32);
    if (!_constantTimeEqual(tag, ticket.authenticationTag)) {
      throw StateError('Recovery ticket authentication failed.');
    }
    final mask = crypto.Hmac(
      crypto.sha512,
      authorization.sessionKey,
    ).convert(ticket.cardNonce).bytes;
    return Uint8List.fromList(
      List<int>.generate(
        ticket.encryptedShare.length,
        (index) => ticket.encryptedShare[index] ^ mask[index],
      ),
    );
  }

  static bool _constantTimeEqual(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    var difference = 0;
    for (var index = 0; index < left.length; index++) {
      difference |= left[index] ^ right[index];
    }
    return difference == 0;
  }

  Future<void> _rotateRecoveryCard(
    SingleNonceCardClient client,
    WalletSetupStep step, {
    required bool allowUnreadCard,
    bool authorizationAlreadyActive = false,
  }) async {
    final plan = _recoveryPlan;
    final first = _firstRecoveryShare;
    final second = _secondRecoveryShare;
    final pin = _pin;
    final pinVersion = _recoveryPinVersion;
    if (plan == null ||
        first == null ||
        second == null ||
        pin == null ||
        pinVersion == null) {
      throw StateError('Recovery rotation data is incomplete.');
    }
    final status = await client.getRotationStatus();
    final expectedIndex = status.cardIndex;
    if (!RecoveryUpdatePolicy.canUpdate(
      cardIndex: expectedIndex,
      firstReadCardIndex: first.cardIndex,
      secondReadCardIndex: second.cardIndex,
      completedCardIndices: _rotatedRecoveryCardIndices,
      replacesLostCard: !allowUnreadCard,
      isFirstRotation: step == WalletSetupStep.authorizeCardTwo,
    )) {
      throw const WalletSetupException(WalletSetupIssue.cardNotPending);
    }
    final package = plan.packages[expectedIndex]!;
    final action = RotationResumePolicy.decide(
      status: status,
      expectedCardIndex: expectedIndex,
      expectedPublicKey: plan.publicKey,
      oldVersion: plan.oldVersion,
      newVersion: plan.newVersion,
      rotationId: plan.rotationId,
    );
    if (!authorizationAlreadyActive &&
        (action == RotationResumeAction.stageCommitFinalize ||
            action == RotationResumeAction.commitFinalize)) {
      final grant = _recoveryV2Grant;
      if (grant == null) throw StateError('Recovery grant is missing.');
      await client.authorizeRecoveryGrant(
        sessionId: _recoverySessionId,
        appNonce: _recoveryAppNonce,
        keyVersion: plan.oldVersion,
        grant: grant,
      );
    }
    switch (action) {
      case RotationResumeAction.stageCommitFinalize:
        await client.stageRotation(_recoverySessionId, package);
        await client.commitRotation(
          _recoverySessionId,
          plan.newVersion,
          plan.rotationId,
        );
        await client.finalizeRotation(
          _recoverySessionId,
          plan.newVersion,
          plan.rotationId,
        );
      case RotationResumeAction.commitFinalize:
        await client.commitRotation(
          _recoverySessionId,
          plan.newVersion,
          plan.rotationId,
        );
        await client.finalizeRotation(
          _recoverySessionId,
          plan.newVersion,
          plan.rotationId,
        );
      case RotationResumeAction.finalize:
        await client.finalizeRotation(
          _recoverySessionId,
          plan.newVersion,
          plan.rotationId,
        );
      case RotationResumeAction.verifyOnly:
        break;
      case RotationResumeAction.rejectWrongWallet:
        throw const WalletSetupException(WalletSetupIssue.wrongWallet);
      case RotationResumeAction.rejectWrongCard:
        throw const WalletSetupException(WalletSetupIssue.cardNotPending);
      case RotationResumeAction.rejectOtherRotation:
      case RotationResumeAction.rejectUnexpectedState:
        throw const WalletSetupException(WalletSetupIssue.operationFailed);
    }
    final finalized = await client.getRotationStatus();
    if (finalized.cardIndex != expectedIndex ||
        finalized.activeVersion != plan.newVersion ||
        finalized.rotationState != SingleNonceRotationState.none ||
        !listEquals(finalized.publicKey, plan.publicKey)) {
      throw StateError('Card did not reach the final recovery state.');
    }
    final secpInfo = await client.getSecp256k1Info();
    if (secpInfo.keyVersion == plan.oldVersion) {
      final rotated = await client.rotateSecp256k1Share(
        _recoverySessionId,
        package,
      );
      if (rotated.cardIndex != expectedIndex ||
          rotated.keyVersion != plan.newVersion ||
          !listEquals(rotated.publicKey, plan.secp256k1PublicKey)) {
        throw StateError('Secp256k1 share rotation verification failed.');
      }
    } else if (secpInfo.keyVersion != plan.newVersion ||
        secpInfo.cardIndex != expectedIndex ||
        !listEquals(secpInfo.publicKey, plan.secp256k1PublicKey)) {
      throw StateError('Unexpected Secp256k1 recovery state.');
    }
    final currentPin = await client.getPinStatus();
    final nextPinVersion = pinVersion + 1;
    final updatedPin = currentPin.version == pinVersion
        ? await client.resetPinAfterRecovery(
            sessionId: _recoverySessionId,
            keyVersion: plan.oldVersion,
            nextPinVersion: nextPinVersion,
            newPin: pin,
            unblockKey: plan.unblockKey,
          )
        : await client.verifyPin(pin);
    if (updatedPin.version != nextPinVersion || updatedPin.blocked) {
      throw StateError('Card password recovery did not complete.');
    }
    await client.endRecoveryAuth(_recoverySessionId);
    _rotatedRecoveryCardIndices.add(expectedIndex);
    _lastCardIndex = expectedIndex;
  }

  Future<void> _verifyCompletedRecoveryCard(
    SingleNonceCardClient client,
  ) async {
    final plan = _recoveryPlan;
    if (plan == null) {
      throw StateError('Recovery rotation data is incomplete.');
    }
    final status = await client.getRotationStatus();
    if (!_rotatedRecoveryCardIndices.contains(status.cardIndex) ||
        status.activeVersion != plan.newVersion ||
        status.rotationState != SingleNonceRotationState.none ||
        !listEquals(status.publicKey, plan.publicKey)) {
      throw const WalletSetupException(WalletSetupIssue.wrongWallet);
    }
  }

  Future<void> _finalizeRecoveredWallet({
    required RecoveryRotationPlan plan,
    required String walletId,
    required String pin,
  }) async {
    final startedAt = DateTime.now();
    Future<T> runStage<T>(String stage, Future<T> Function() operation) async {
      final stageStartedAt = DateTime.now();
      AppLogger.info(
        'Recovery finalization started',
        context: {'stage': stage},
      );
      try {
        final result = await operation();
        AppLogger.info(
          'Recovery finalization completed',
          context: {
            'stage': stage,
            'elapsedMs': DateTime.now()
                .difference(stageStartedAt)
                .inMilliseconds,
          },
        );
        return result;
      } catch (error, stackTrace) {
        AppLogger.error(
          'Recovery finalization failed',
          error: error,
          stackTrace: stackTrace,
          context: {
            'stage': stage,
            'elapsedMs': DateTime.now()
                .difference(stageStartedAt)
                .inMilliseconds,
          },
        );
        rethrow;
      }
    }

    final response = await runStage(
      'deriveAddresses',
      () => _sdk.call('getAccountAddrsByPublicKey', {
        'secp256k1PubKey': bytesToHex(plan.secp256k1PublicKey),
        'ed25519PubKey': bytesToHex(plan.publicKey),
      }),
    );
    final addressPayload = response['addressObj'] is Map
        ? Map<String, Object?>.from(response['addressObj']! as Map)
        : response['data'] is Map
        ? Map<String, Object?>.from(response['data']! as Map)
        : response;
    final secrets = {
      'receiveAddressDigestsV2': receiveAddressEntriesV2(
        addressPayload,
        walletId,
      ).keys.toList(),
      'protocolVersion': SingleNonceCardClient.protocolVersion,
      'publicKeyHex': bytesToHex(plan.publicKey),
      'keyVersion': plan.newVersion,
      'appSharesLeHex': {
        for (final entry in plan.appSharesLeHex.entries)
          '${entry.key}': entry.value,
      },
      'secp256k1PublicKeyHex': bytesToHex(plan.secp256k1PublicKey),
      'secp256k1AppShares': {
        for (final entry in plan.secp256k1AppShares.entries)
          '${entry.key}': entry.value,
      },
      'pinKdf': await runStage(
        'derivePinVerifier',
        () => compute(_derivePinVerifier, pin),
      ),
    };
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(secrets)));
    try {
      await runStage(
        'persistSecrets',
        () => _secureStorage.write('$_walletSecretPrefix$walletId', bytes),
      );
      final wallets = await _wallets;
      await runStage('persistWallet', () async {
        if (await wallets.getById(walletId) == null) {
          await wallets.save(
            WalletRecord(
              id: walletId,
              cardType: WalletCardType.singleNonce,
              publicKeyHex: bytesToHex(plan.publicKey),
              createdAt: DateTime.now(),
              isReady: false,
            ),
          );
        }
      });
      final network = _selectedNetwork;
      final cache = await _cache;
      await runStage('persistAddresses', () async {
        await cache.put('addressJson:$walletId', addressPayload);
        await WalletGeneratedAddressRepository(cache.database)
            .ensureAllNetworks(walletId, addressPayload);
      });
      await runStage(
        'enqueueRegistration',
        () => _registrationService.enqueue(
          walletId: walletId,
          publicKey: bytesToHex(plan.publicKey),
          network: network,
          addressPayload: addressPayload,
        ),
      );
      await runStage('initializeAssets', () async {
        await TokenRepository(cache.database).ensureDefaults(network);
        await _initializeAssetCatalog();
      });
      await wallets.activateReady(walletId);
      onWalletActivated?.call();
      AppLogger.info(
        'Recovery finalization completed',
        context: {
          'stage': 'all',
          'elapsedMs': DateTime.now().difference(startedAt).inMilliseconds,
        },
      );
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  Future<void> _cardOne(SingleNonceCardClient client, String cardId) async {
    final creationStatus = await client.getCreationStatus();
    final status = creationStatus.card;
    if (status.walletState == SingleNonceWalletState.empty) {
      // Scanning a blank first card explicitly starts a new creation. A
      // checkpoint belongs to the previous card's generated root and must
      // never be compared with the fresh INIT_WALLET response.
      await _sessions.clear();
      _session = null;
      _resume = null;
    } else {
      _session ??= await _sessions.load();
      _setResumeFromSession();
    }
    if (status.walletState == SingleNonceWalletState.ready) {
      final saved = _session;
      if (saved == null) throw StateError('Card is not empty.');
      await _verifyWallet(client, saved, 1);
      await _verifySecp(client, saved, 1);
      await _ensurePin(client, saved);
      await _finishCardOne(saved, cardId);
      return;
    }
    if (status.walletState != SingleNonceWalletState.empty &&
        status.walletState != SingleNonceWalletState.exportPending) {
      throw StateError('Card is not empty.');
    }
    final init = status.walletState == SingleNonceWalletState.empty
        ? await client.initWallet()
        : await client.getPendingInit();
    if (init.cardIndex != 1) throw StateError('Wrong initial card index.');
    var saved = _session;
    if (saved == null) {
      saved = await _createCheckpoint(client, init);
    } else if (!listEquals(saved.initSession, init.initSession) ||
        saved.publicKeyHex != bytesToHex(init.publicKey)) {
      throw StateError('Card does not match the saved creation.');
    }
    final completed = await client.finalizeCreation(
      initSession: saved.initSession,
      secpInitSession: saved.secpPackages[1]!.initSession,
      pin: _pin!,
      unblockKey: saved.unblockKey,
    );
    _validateCreationStatus(completed, saved, 1);
    await _finishCardOne(saved, cardId);
  }

  Future<WalletCreationSession> _createCheckpoint(
    SingleNonceCardClient client,
    InitWalletResult init,
  ) async {
    final edPackage2 = await client.getPendingEd25519(2);
    final edPackage3 = await client.getPendingEd25519(3);
    for (final package in [edPackage2, edPackage3]) {
      if (!listEquals(package.initSession, init.initSession) ||
          package.cardIndex != (identical(package, edPackage2) ? 2 : 3) ||
          package.keyVersion != init.keyVersion ||
          !listEquals(package.publicKey, init.publicKey)) {
        throw StateError('Ed25519 provisioning package mismatch.');
      }
    }
    Secp256k1ProvisioningResult package1;
    try {
      package1 = await client.getPendingSecp256k1(1);
    } on Object {
      package1 = await client.initSecp256k1();
    }
    final package2 = await client.getPendingSecp256k1(2);
    final package3 = await client.getPendingSecp256k1(3);
    if (!listEquals(package1.publicKey, package2.publicKey) ||
        !listEquals(package1.publicKey, package3.publicKey)) {
      throw StateError('Secp256k1 provisioning public keys differ.');
    }
    final root = _recoverSecpRoot(package1);
    final unblockKey = SingleNonceRootKeyDerivation.deriveUnblockKey(root);
    root.fillRange(0, root.length, 0);
    final saved = WalletCreationSession(
      nextCard: 1,
      publicKeyHex: bytesToHex(init.publicKey),
      secp256k1PublicKeyHex: bytesToHex(package1.publicKey),
      keyVersion: init.keyVersion,
      initSession: Uint8List.fromList(init.initSession),
      cardShare2Le: edPackage2.cardShareLe,
      cardShare3Le: edPackage3.cardShareLe,
      recoveryShare2Le: Uint8List.fromList(init.recoveryShare2Le),
      recoveryShare3Le: Uint8List.fromList(init.recoveryShare3Le),
      recoveryAuthKey: Uint8List.fromList(init.recoveryAuthKey),
      appShares: {
        1: bytesToHex(init.appShareLe),
        2: bytesToHex(edPackage2.appShareLe),
        3: bytesToHex(edPackage3.appShareLe),
      },
      secpPackages: {1: package1, 2: package2, 3: package3},
      unblockKey: unblockKey,
    );
    await _sessions.save(saved);
    _session = saved;
    return saved;
  }

  Future<void> _finishCardOne(
    WalletCreationSession saved,
    String cardId,
  ) async {
    final updated = saved.copyWith(
      nextCard: saved.nextCard > 1 ? saved.nextCard : 2,
      completedCardIds: saved.completedCardIds.isEmpty
          ? [cardId]
          : saved.completedCardIds,
    );
    await _sessions.save(updated);
    _session = updated;
    // The final persistence phase is started by WalletSetupScreen after the
    // last card operation reports success.
  }

  Future<void> _importCard(
    SingleNonceCardClient client,
    String cardId,
    int cardIndex,
  ) async {
    final saved =
        _session ??
        await _runCreationStage(
          'loadCheckpoint',
          _sessions.load,
          cardIndex: cardIndex,
        );
    if (saved == null ||
        (saved.nextCard != cardIndex &&
            !(cardIndex == 3 && saved.nextCard == 4))) {
      throw StateError('Wallet creation checkpoint is inconsistent.');
    }
    if (cardIndex == 3 && saved.nextCard == 4) {
      await _runCreationStage(
        'verifyWallet',
        () => _verifyWallet(client, saved, cardIndex),
        cardIndex: cardIndex,
      );
      await _runCreationStage(
        'verifySecp256k1',
        () => _verifySecp(client, saved, cardIndex),
        cardIndex: cardIndex,
      );
      await _runCreationStage(
        'verifyPinAndUnblockKey',
        () => _ensurePin(client, saved),
        cardIndex: cardIndex,
      );
      return;
    }
    if (saved.completedCardIds.contains(cardId)) {
      throw const WalletSetupException(WalletSetupIssue.duplicateCard);
    }
    final creationStatus = await _runCreationStage(
      'readCreationStatus',
      client.getCreationStatus,
      cardIndex: cardIndex,
    );
    if (creationStatus.card.walletState == SingleNonceWalletState.empty) {
      final wallet = await _runCreationStage(
        'importWalletPackage',
        () => client.importWalletPackage(
          cardIndex: cardIndex,
          keyVersion: saved.keyVersion,
          cardShareLe: cardIndex == 2 ? saved.cardShare2Le : saved.cardShare3Le,
          publicKey: hexToBytes(saved.publicKeyHex),
          recoveryShareLe: cardIndex == 2
              ? saved.recoveryShare2Le
              : saved.recoveryShare3Le,
          recoveryAuthKey: saved.recoveryAuthKey,
        ),
        cardIndex: cardIndex,
      );
      _validateWalletInfo(wallet, saved, cardIndex);
    } else {
      _validateWalletInfo(creationStatus.wallet, saved, cardIndex);
    }
    if (creationStatus.secp256k1.state == 0) {
      final package = saved.secpPackages[cardIndex]!;
      final secp = await _runCreationStage(
        'importSecp256k1',
        () => client.importSecp256k1(
          cardIndex: cardIndex,
          keyVersion: package.keyVersion,
          publicKey: package.publicKey,
          cardShareD1Be: package.cardShareD1Be,
        ),
        cardIndex: cardIndex,
      );
      _validateSecpInfo(secp, saved, cardIndex);
    } else {
      _validateSecpInfo(creationStatus.secp256k1, saved, cardIndex);
    }
    if (creationStatus.pin.initialized) {
      await _runCreationStage(
        'verifyPinAndUnblockKey',
        () => _ensurePin(client, saved),
        cardIndex: cardIndex,
      );
    } else {
      final completed = await _runCreationStage(
        'setPin',
        () => client.setPin(_pin!, saved.unblockKey),
        cardIndex: cardIndex,
      );
      _validateCreationStatus(completed, saved, cardIndex);
    }
    final updated = saved.copyWith(
      nextCard: cardIndex + 1,
      completedCardIds: [...saved.completedCardIds, cardId],
    );
    await _runCreationStage(
      'persistCheckpoint',
      () => _sessions.save(updated),
      cardIndex: cardIndex,
    );
    _session = updated;
    // Address derivation and persistence are queued separately after this
    // operation succeeds, so they cannot hold the NFC result.
  }

  void _setResumeFromSession() {
    final session = _session;
    final step = switch (session?.nextCard) {
      2 => WalletSetupStep.cardTwo,
      3 => WalletSetupStep.cardThree,
      4 => WalletSetupStep.complete,
      _ => null,
    };
    _resume = step == null
        ? null
        : WalletCreationResume(step, session!.completedCardIds.toSet());
  }

  Future<void> _verifyWallet(
    SingleNonceCardClient client,
    WalletCreationSession saved,
    int cardIndex,
  ) async {
    final info = await client.getWalletInfo();
    if (info.cardIndex != cardIndex ||
        info.keyVersion != saved.keyVersion ||
        !listEquals(info.publicKey, hexToBytes(saved.publicKeyHex))) {
      throw StateError('Card $cardIndex wallet information mismatch.');
    }
  }

  void _validateWalletInfo(
    WalletInfo info,
    WalletCreationSession saved,
    int cardIndex,
  ) {
    if (info.cardIndex != cardIndex ||
        info.keyVersion != saved.keyVersion ||
        !listEquals(info.publicKey, hexToBytes(saved.publicKeyHex))) {
      throw StateError('Card $cardIndex wallet information mismatch.');
    }
  }

  void _validateSecpInfo(
    Secp256k1WalletInfo info,
    WalletCreationSession saved,
    int cardIndex,
  ) {
    if (info.cardIndex != cardIndex ||
        info.keyVersion != saved.keyVersion ||
        info.state != 2 ||
        !listEquals(info.publicKey, hexToBytes(saved.secp256k1PublicKeyHex))) {
      throw StateError('Card $cardIndex Secp256k1 information mismatch.');
    }
  }

  void _validateCreationStatus(
    CreationCardStatus status,
    WalletCreationSession saved,
    int cardIndex,
  ) {
    if (status.card.walletState != SingleNonceWalletState.ready ||
        !status.pin.initialized ||
        status.pin.version != 1) {
      throw StateError('Card $cardIndex creation did not complete.');
    }
    _validateWalletInfo(status.wallet, saved, cardIndex);
    _validateSecpInfo(status.secp256k1, saved, cardIndex);
  }

  Future<void> _verifySecp(
    SingleNonceCardClient client,
    WalletCreationSession saved,
    int cardIndex,
  ) async {
    final info = await client.getSecp256k1Info();
    if (info.cardIndex != cardIndex ||
        info.keyVersion != saved.keyVersion ||
        !listEquals(info.publicKey, hexToBytes(saved.secp256k1PublicKeyHex))) {
      throw StateError('Card $cardIndex Secp256k1 information mismatch.');
    }
  }

  Future<void> _ensurePin(
    SingleNonceCardClient client,
    WalletCreationSession saved,
  ) async {
    if ((await client.getPinStatus()).initialized) {
      await client.verifyPin(_pin!);
      await client.syncUnblockKey(saved.unblockKey);
    } else {
      await client.setPin(_pin!, saved.unblockKey);
    }
  }

  Future<void> _finalize(
    WalletCreationSession saved, {
    required String pin,
  }) async {
    if (saved.walletId == null || saved.walletId!.isEmpty) {
      final response = await _runCreationStage(
        'createWalletId',
        () => _sdk.call('createWalletId', {
          'secp256k1PublicKeyHex': saved.secp256k1PublicKeyHex,
          'ed25519PublicKeyHex': saved.publicKeyHex,
        }),
        cardIndex: 3,
      );
      final walletId = response['walletId']?.toString();
      if (walletId == null || walletId.isEmpty) {
        throw const FormatException('SDK did not return walletId.');
      }
      saved = saved.copyWith(walletId: walletId);
      await _runCreationStage(
        'persistWalletIdCheckpoint',
        () => _sessions.save(saved),
        cardIndex: 3,
      );
    }
    final walletId = saved.walletId!;
    final response = await _runCreationStage(
      'deriveAddresses',
      () => _sdk.call('getAccountAddrsByPublicKey', {
        'secp256k1PubKey': saved.secp256k1PublicKeyHex,
        'ed25519PubKey': saved.publicKeyHex,
      }),
      cardIndex: 3,
    );
    final addresses = response['addressObj'] is Map
        ? Map<String, Object?>.from(response['addressObj']! as Map)
        : response['data'] is Map
        ? Map<String, Object?>.from(response['data']! as Map)
        : response;
    final addressPayload = addresses;
    developer.log(
      'address response keys=${addresses.keys.toList()} addressObjType=${addresses['addressObj']?.runtimeType}',
      name: 'WalletSetup',
    );
    developer.log(
      'address response values=${addresses.values.map((value) => value is String ? 'string(${value.length})' : value.runtimeType).toList()}',
      name: 'WalletSetup',
    );
    final secrets = {
      'receiveAddressDigestsV2': receiveAddressEntriesV2(
        addressPayload,
        walletId,
      ).keys.toList(),
      'protocolVersion': SingleNonceCardClient.protocolVersion,
      'publicKeyHex': saved.publicKeyHex,
      'keyVersion': saved.keyVersion,
      'appSharesLeHex': {
        for (final e in saved.appShares.entries) '${e.key}': e.value,
      },
      'secp256k1PublicKeyHex': saved.secp256k1PublicKeyHex,
      'secp256k1AppShares': {
        for (final e in saved.secpPackages.entries)
          '${e.key}': {
            'd2BeHex': bytesToHex(e.value.appShareD2Be),
            'd3BeHex': bytesToHex(e.value.appShareD3Be),
          },
      },
      'pinKdf': await _runCreationStage(
        'derivePinVerifier',
        () => compute(_derivePinVerifier, pin),
        cardIndex: 3,
      ),
    };
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(secrets)));
    try {
      await _runCreationStage(
        'persistSecrets',
        () => _secureStorage.write('$_walletSecretPrefix$walletId', bytes),
        cardIndex: 3,
      );
      final wallets = await _wallets;
      await _runCreationStage('persistWallet', () async {
        if (await wallets.getById(walletId) == null) {
          await wallets.save(
            WalletRecord(
              id: walletId,
              cardType: WalletCardType.singleNonce,
              publicKeyHex: saved.publicKeyHex,
              createdAt: DateTime.now(),
              isReady: false,
            ),
          );
        }
      }, cardIndex: 3);
      final network = _selectedNetwork;
      final database = (await _cache).database;
      await _runCreationStage('persistAddresses', () async {
        await (await _cache).put('addressJson:$walletId', addressPayload);
        await WalletGeneratedAddressRepository(database)
            .ensureAllNetworks(walletId, addressPayload);
      }, cardIndex: 3);
      await _runCreationStage(
        'enqueueRegistration',
        () => _registrationService.enqueue(
          walletId: walletId,
          publicKey: saved.publicKeyHex,
          network: network,
          addressPayload: addressPayload,
        ),
        cardIndex: 3,
      );
      final persisted = await AddressRepository(database)
          .listForWallet(walletId);
      developer.log(
        'persisted addresses wallet=$walletId count=${persisted.length} tokens=${persisted.map((item) => item.tokenCode).toList()}',
        name: 'WalletSetup',
      );
      await _runCreationStage('initializeAssets', () async {
        await TokenRepository(database).ensureDefaults(network);
        await _initializeAssetCatalog();
      }, cardIndex: 3);
      await wallets.activateReady(walletId);
      await _runCreationStage('clearCheckpoint', _sessions.clear, cardIndex: 3);
      onWalletActivated?.call();
      if (_session?.publicKeyHex == saved.publicKeyHex) {
        _session = null;
        _pin = null;
      }
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  Future<void> _initializeAssetCatalog() async {
    final network = _selectedNetwork.name;
    final catalog = [
      {
        'chain': 'TON',
        'symbol': 'TON',
        'icon':
            'https://assets.coingecko.com/coins/images/17980/large/toncoin.png',
      },
      {
        'chain': 'CARDANO',
        'symbol': 'ADA',
        'icon':
            'https://assets.coingecko.com/coins/images/975/large/cardano.png',
      },
      {
        'chain': 'APTOS',
        'symbol': 'APT',
        'icon':
            'https://assets.coingecko.com/coins/images/26455/large/aptos.png',
      },
    ];
    await (await _cache).put('asset_catalog:$network', catalog);
  }

  static Uint8List _recoverSecpRoot(Secp256k1ProvisioningResult package) {
    var value =
        (_bigEndian(package.cardShareD1Be) * _bigEndian(package.appShareD2Be) +
            _bigEndian(package.appShareD3Be)) %
        SingleNonceSecp256k1Math.order;
    final output = Uint8List(32);
    for (var i = 31; i >= 0; i--) {
      output[i] = (value & BigInt.from(0xff)).toInt();
      value >>= 8;
    }
    return output;
  }

  static BigInt _bigEndian(List<int> value) => BigInt.parse(
    value.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(),
    radix: 16,
  );

  static WalletSetupIssue _mapPlatformIssue(String code) =>
      switch (WalletNfcErrorCode.fromPlatformCode(code)) {
        WalletNfcErrorCode.unavailable => WalletSetupIssue.nfcUnavailable,
        WalletNfcErrorCode.disabled => WalletSetupIssue.nfcDisabled,
        WalletNfcErrorCode.timeout => WalletSetupIssue.timeout,
        WalletNfcErrorCode.cancelled => WalletSetupIssue.cancelled,
        WalletNfcErrorCode.transceiveFailed =>
          WalletSetupIssue.nfcCommunicationInterrupted,
        WalletNfcErrorCode.unsupportedTag => WalletSetupIssue.abnormalCard,
        _ => WalletSetupIssue.operationFailed,
      };
}
