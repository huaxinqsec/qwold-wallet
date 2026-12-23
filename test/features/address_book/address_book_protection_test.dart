import 'package:qwold/core/security/app_lock_controller.dart';
import 'package:qwold/features/address_book/data/address_book_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/security/app_lock_controller_test.dart'
    show LockTestAuth, LockTestStorage;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'app lock changes do not change address book storage protection',
    () async {
      final methods = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AddressBookStore.channel, (call) async {
            methods.add(call.method);
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(AddressBookStore.channel, null),
      );
      final privacy = <bool>[];
      final lock = AppLockController(
        storage: LockTestStorage(),
        authenticator: LockTestAuth(),
        setProtection: (value) async => privacy.add(value),
      );
      addTearDown(lock.dispose);
      await lock.initialize();
      expect(await lock.setEnabled(true, 'test'), true);
      expect(await lock.setEnabled(false, 'test'), true);
      expect(privacy, [false, true, false]);
      expect(methods, isEmpty);
    },
  );

  test(
    'native verification failure propagates without rewriting the file',
    () async {
      final methods = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AddressBookStore.channel, (call) async {
            methods.add(call.method);
            throw PlatformException(code: 'ADDRESS_BOOK_STORAGE');
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(AddressBookStore.channel, null),
      );
      await expectLater(
        AddressBookStore().read(),
        throwsA(isA<PlatformException>()),
      );
      expect(methods, ['read']);
    },
  );

  test('device lock ends the native session and blocks fresh writes', () async {
    var ended = 0;
    final lock = AppLockController(
      storage: LockTestStorage(),
      authenticator: LockTestAuth(),
      setProtection: (_) async {},
      endAddressBookSession: () async {
        ended++;
      },
    );
    addTearDown(lock.dispose);
    await lock.initialize();
    await lock.setEnabled(true, 'test');
    lock.deviceLocked();
    expect(ended, 1);
    expect(await lock.authorizeAddressBookChange('test'), false);
  });
}
