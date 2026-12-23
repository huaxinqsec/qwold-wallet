import 'package:flutter/services.dart';

enum NfcSessionState { idle, waitingForCard, connected, transceiving, closed }

enum NfcSuccessMessage { read, readWrite }

enum WalletNfcErrorCode {
  unavailable,
  disabled,
  sessionActive,
  timeout,
  unsupportedTag,
  connectFailed,
  noSession,
  invalidApdu,
  transceiveFailed,
  cancelled,
  activityDestroyed,
  unknown;

  factory WalletNfcErrorCode.fromPlatformCode(String code) {
    return switch (code) {
      'NFC_UNAVAILABLE' => unavailable,
      'NFC_DISABLED' => disabled,
      'NFC_SESSION_ACTIVE' => sessionActive,
      'NFC_TIMEOUT' => timeout,
      'NFC_UNSUPPORTED_TAG' => unsupportedTag,
      'NFC_CONNECT_FAILED' => connectFailed,
      'NFC_NO_SESSION' => noSession,
      'NFC_INVALID_APDU' => invalidApdu,
      'NFC_TRANSCEIVE_FAILED' => transceiveFailed,
      'NFC_SESSION_CLOSE_TIMEOUT' => transceiveFailed,
      'NFC_CANCELLED' => cancelled,
      'NFC_ACTIVITY_DESTROYED' => activityDestroyed,
      _ => unknown,
    };
  }
}

bool isWalletNfcUserCancellation(Object? error) =>
    error is PlatformException &&
    WalletNfcErrorCode.fromPlatformCode(error.code) ==
        WalletNfcErrorCode.cancelled;

class NfcCardSession {
  const NfcCardSession({
    required this.identifier,
    required this.maxTransceiveLength,
    required this.extendedLengthSupported,
  });

  final String identifier;
  final int maxTransceiveLength;
  final bool extendedLengthSupported;
}

abstract interface class WalletNfcPlatform {
  NfcSessionState get sessionState;
  Future<bool> isAvailable();
  Future<bool> isEnabled();
  Future<NfcCardSession> startSession({Duration timeout});
  Future<Uint8List> transceive(Uint8List command);
  Future<void> stopSession({
    bool successful = false,
    NfcSuccessMessage successMessage = NfcSuccessMessage.readWrite,
    String? failureReason,
  });
}
