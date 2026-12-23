import 'dart:async';

import 'package:qwold/core/secure_storage/secure_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/secure_storage');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('secure storage channel uses typed keys and byte payloads', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'read' => Uint8List.fromList([1, 2, 3]),
        'containsKey' => true,
        _ => null,
      };
    });
    final storage = MethodChannelSecureStorage(channel: channel);

    await storage.write('wallet:one', Uint8List.fromList([1, 2, 3]));
    expect(await storage.read('wallet:one'), Uint8List.fromList([1, 2, 3]));
    expect(await storage.containsKey('wallet:one'), isTrue);
    await storage.delete('wallet:one');

    expect(calls.map((call) => call.method), [
      'write',
      'read',
      'containsKey',
      'delete',
    ]);
  });

  test(
    'secure storage channel times out when native code never replies',
    () async {
      messenger.setMockMethodCallHandler(
        channel,
        (_) => Completer<Object?>().future,
      );
      final storage = MethodChannelSecureStorage(
        channel: channel,
        operationTimeout: const Duration(milliseconds: 10),
      );

      await expectLater(
        storage.write('wallet:one', Uint8List.fromList([1, 2, 3])),
        throwsA(
          isA<PlatformException>().having(
            (error) => error.code,
            'code',
            'SECURE_STORAGE_TIMEOUT',
          ),
        ),
      );
    },
  );
}
