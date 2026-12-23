import 'package:qwold/core/logging/app_logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('device error output includes reason, stage and trace without long transaction data', () {
    final lines = <String>[];
    final previous = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      lines.add(message ?? '');
    };
    addTearDown(() => debugPrint = previous);
    final signed = '0x${'ab' * 100}';
    AppLogger.error(
      'Swap submission failed',
      error: StateError('invalid params $signed'),
      context: {
        'requestId': 'swap-test',
        'stage': 'broadcast',
        'signedTx': signed,
      },
    );
    final output = lines.join();
    expect(output, contains('invalid params'));
    expect(output, contains('swap-test'));
    expect(output, contains('broadcast'));
    expect(output, isNot(contains(signed)));
  });

  test('sensitive context is redacted and addresses are abbreviated', () {
    final sanitized = AppLogger.sanitize({
      'walletAddress': '0x1234567890abcdef',
      'cardPin': '123456',
      'privateKey': 'never-log-this',
      'operation': 'refresh',
    });

    expect(sanitized['walletAddress'], '0x1234...cdef');
    expect(sanitized['cardPin'], '<redacted>');
    expect(sanitized['privateKey'], '<redacted>');
    expect(sanitized['operation'], 'refresh');
  });
}
