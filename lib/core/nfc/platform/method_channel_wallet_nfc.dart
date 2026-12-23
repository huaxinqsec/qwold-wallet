import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

class MethodChannelWalletNfc implements WalletNfcPlatform {
  MethodChannelWalletNfc({
    MethodChannel? channel,
    Duration? platformStatusTimeout,
    Duration? platformCallGracePeriod,
    Duration? transceiveTimeout,
    Duration? stopSessionTimeout,
  }) : _channel = channel ?? const MethodChannel(_channelName),
       _platformStatusTimeout =
           platformStatusTimeout ?? const Duration(seconds: 5),
       _platformCallGracePeriod =
           platformCallGracePeriod ?? const Duration(seconds: 5),
       _transceiveTimeout = transceiveTimeout ?? const Duration(seconds: 20),
       _stopSessionTimeout = stopSessionTimeout ?? const Duration(seconds: 5);

  static const _channelName = 'com.huaxin.wallet.qwold/nfc';
  final MethodChannel _channel;
  final Duration _platformStatusTimeout;
  final Duration _platformCallGracePeriod;
  final Duration _transceiveTimeout;
  final Duration _stopSessionTimeout;
  NfcSessionState _sessionState = NfcSessionState.idle;
  String? _locale;

  void setLocale(Locale? locale) {
    _locale = locale?.toLanguageTag();
  }

  @override
  NfcSessionState get sessionState => _sessionState;

  @override
  Future<bool> isAvailable() async {
    return await _channel
            .invokeMethod<bool>('isAvailable')
            .timeout(
              _platformStatusTimeout,
              onTimeout: () => throw PlatformException(
                code: 'NFC_TIMEOUT',
                message: 'NFC availability check timed out.',
              ),
            ) ??
        false;
  }

  @override
  Future<bool> isEnabled() async {
    return await _channel
            .invokeMethod<bool>('isEnabled')
            .timeout(
              _platformStatusTimeout,
              onTimeout: () => throw PlatformException(
                code: 'NFC_TIMEOUT',
                message: 'NFC enabled-state check timed out.',
              ),
            ) ??
        false;
  }

  Future<void> openNfcSettings() async {
    await _channel.invokeMethod<void>('openNfcSettings');
  }

  @override
  Future<NfcCardSession> startSession({
    Duration timeout = const Duration(seconds: 30),
  }) async {
    _sessionState = NfcSessionState.waitingForCard;
    final Map<String, Object?>? result;
    try {
      result = await _channel
          .invokeMapMethod<String, Object?>('startSession', {
            'timeoutMs': timeout.inMilliseconds,
            'locale':
                _locale ??
                WidgetsBinding.instance.platformDispatcher.locale
                    .toLanguageTag(),
          })
          .timeout(
            timeout + _platformCallGracePeriod,
            onTimeout: () => throw PlatformException(
              code: 'NFC_TIMEOUT',
              message: 'NFC session did not finish before timeout.',
            ),
          );
    } on Object {
      _sessionState = NfcSessionState.idle;
      rethrow;
    }
    if (result == null) {
      throw PlatformException(
        code: 'NFC_SESSION_FAILED',
        message: 'NFC session returned no metadata.',
      );
    }
    _sessionState = NfcSessionState.connected;
    return NfcCardSession(
      identifier: result['identifier']! as String,
      maxTransceiveLength: result['maxTransceiveLength']! as int,
      extendedLengthSupported: result['extendedLengthSupported']! as bool,
    );
  }

  @override
  Future<Uint8List> transceive(Uint8List command) async {
    _sessionState = NfcSessionState.transceiving;
    final Uint8List? result;
    try {
      result = await _channel
          .invokeMethod<Uint8List>('transceive', command)
          .timeout(
            _transceiveTimeout,
            onTimeout: () => throw PlatformException(
              code: 'NFC_TRANSCEIVE_FAILED',
              message: 'NFC card communication timed out.',
            ),
          );
    } finally {
      if (_sessionState == NfcSessionState.transceiving) {
        _sessionState = NfcSessionState.connected;
      }
    }
    if (result == null) {
      throw PlatformException(
        code: 'NFC_EMPTY_RESPONSE',
        message: 'NFC transport returned no bytes.',
      );
    }
    return result;
  }

  @override
  Future<void> stopSession({
    bool successful = false,
    NfcSuccessMessage successMessage = NfcSuccessMessage.readWrite,
    String? failureReason,
  }) async {
    try {
      await _channel
          .invokeMethod<void>('stopSession', {
            'successful': successful,
            'successMessage': successMessage.name,
            'failureReason': failureReason,
          })
          .timeout(
            _stopSessionTimeout,
            onTimeout: () => throw PlatformException(
              code: 'NFC_SESSION_CLOSE_TIMEOUT',
              message: 'NFC session did not close before timeout.',
            ),
          );
    } finally {
      _sessionState = NfcSessionState.closed;
    }
  }
}
