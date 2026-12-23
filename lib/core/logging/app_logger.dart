import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

abstract final class AppLogger {
  static const _sensitiveKeyFragments = {
    'mnemonic',
    'password',
    'pin',
    'private',
    'secret',
    'seed',
    'share',
    'token',
    'signature',
    'rawtx',
    'signedtx',
    'payload',
  };

  static void info(String message, {Map<String, Object?> context = const {}}) {
    debugPrint('[Qwold] $message ${sanitize(context)}');
    developer.log('$message ${sanitize(context)}', name: 'Qwold', level: 800);
  }

  static void warning(
    String message, {
    Map<String, Object?> context = const {},
  }) {
    debugPrint('[Qwold] $message ${sanitize(context)}');
    developer.log('$message ${sanitize(context)}', name: 'Qwold', level: 900);
  }

  static void error(
    String message, {
    Object? error,
    StackTrace? stackTrace,
    Map<String, Object?> context = const {},
  }) {
    final detail = sanitizeText(error?.toString() ?? 'unknown');
    final line =
        '$message ${sanitize(context)} errorType=${error?.runtimeType} reason=$detail';
    // developer.log alone may not appear in Xcode/device production logs.
    debugPrint('[Qwold] $line');
    if (stackTrace != null) debugPrint(stackTrace.toString());
    developer.log(
      line,
      name: 'Qwold',
      level: 1000,
      error: error?.runtimeType,
      stackTrace: stackTrace,
    );
  }

  static Map<String, Object?> sanitize(Map<String, Object?> context) {
    return context.map((key, value) {
      final normalizedKey = key.toLowerCase();
      final isSensitive = _sensitiveKeyFragments.any(normalizedKey.contains);
      if (isSensitive) {
        return MapEntry(key, '<redacted>');
      }
      if (normalizedKey.contains('address') && value is String) {
        return MapEntry(key, _abbreviate(value));
      }
      return MapEntry(
        key,
        value is Map<String, Object?>
            ? sanitize(value)
            : value is String
            ? sanitizeText(value)
            : value,
      );
    });
  }

  static String sanitizeText(String value) {
    final cleaned = value
        .replaceAll(RegExp(r'https?://[^\s]+'), '<url-redacted>')
        .replaceAll(RegExp(r'(?:0x)?[0-9a-fA-F]{40,}'), '<hex-redacted>')
        .replaceAll(RegExp(r'[A-Za-z0-9+/=_-]{80,}'), '<data-redacted>')
        .replaceAll(RegExp(r'[\r\n]'), ' ');
    return cleaned.length > 800 ? '${cleaned.substring(0, 800)}…' : cleaned;
  }

  static String _abbreviate(String value) {
    if (value.length <= 12) {
      return '<redacted>';
    }
    return '${value.substring(0, 6)}...${value.substring(value.length - 4)}';
  }
}
