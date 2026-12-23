import 'package:flutter/services.dart';

abstract interface class SecureStorage {
  Future<void> write(String key, Uint8List value);
  Future<Uint8List?> read(String key);
  Future<void> delete(String key);
  Future<bool> containsKey(String key);
}

class MethodChannelSecureStorage implements SecureStorage {
  MethodChannelSecureStorage({
    MethodChannel? channel,
    Duration? operationTimeout,
  }) : _channel = channel ?? const MethodChannel(_channelName),
       _operationTimeout = operationTimeout ?? const Duration(seconds: 15);

  static const _channelName = 'com.huaxin.wallet.qwold/secure_storage';
  final MethodChannel _channel;
  final Duration _operationTimeout;

  Future<T?> _invoke<T>(String method, String key, [Uint8List? value]) {
    return _channel
        .invokeMethod<T>(method, {'key': key, 'value': ?value})
        .timeout(
          _operationTimeout,
          onTimeout: () => throw PlatformException(
            code: 'SECURE_STORAGE_TIMEOUT',
            message: 'Secure storage $method operation timed out.',
            details: {'operation': method},
          ),
        );
  }

  @override
  Future<void> write(String key, Uint8List value) async {
    await _invoke<void>('write', key, value);
  }

  @override
  Future<Uint8List?> read(String key) => _invoke<Uint8List>('read', key);

  @override
  Future<void> delete(String key) async {
    await _invoke<void>('delete', key);
  }

  @override
  Future<bool> containsKey(String key) async =>
      await _invoke<bool>('containsKey', key) ?? false;
}
