import 'dart:io';
import 'dart:ui' as ui;

import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/sdk_bridge/blockchain_sdk_bridge.dart';
import 'package:qwold/core/security/app_lock_controller.dart';
import 'package:qwold/features/address_book/data/address_book_store.dart';
import 'package:qwold/features/address_book/presentation/address_book_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/security/app_lock_controller_test.dart'
    show LockTestAuth, LockTestStorage;

class _Store extends AddressBookStore {
  List<AddressBookEntry> entries = [];
  bool failRead = false, failWrite = false, legacyUnsigned = false;
  int migrations = 0;
  int writes = 0;
  @override
  Future<List<AddressBookEntry>> read() async {
    if (legacyUnsigned) throw PlatformException(code: 'ADDRESS_BOOK_LEGACY');
    if (failRead) throw StateError('corrupt');
    return List.of(entries);
  }

  @override
  Future<void> migrateLegacy() async {
    migrations++;
    legacyUnsigned = false;
  }

  @override
  Future<void> clear() async {
    entries = [];
    writes++;
  }

  @override
  Future<void> write(List<AddressBookEntry> entries) async {
    if (failWrite) throw StateError('disk full');
    writes++;
    this.entries = List.of(entries);
  }
}

class _Transport implements BlockchainSdkTransport {
  Map<String, Object?>? lastRequest;
  bool testnetOnly = false;
  @override
  Future<void> initialize() async {}
  @override
  Future<void> dispose() async {}
  @override
  Future<Map<String, Object?>> call(
    String handler,
    Map<String, Object?>? request, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    lastRequest = request;
    return {
      'data':
          request?['address'] != 'invalid' &&
          (!testnetOnly || request?['network'] == 'testnet'),
    };
  }
}

class _Light extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.light;
}

const _entry = AddressBookEntry(
  id: '1',
  name: 'Hardware vault',
  address: '0x1111111111111111111111111111111111111111',
  chain: 'EVM:1',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (const bool.fromEnvironment('ADDRESS_BOOK_SCREENSHOTS')) {
      final loader = FontLoader('TestArial')
        ..addFont(
          Future.value(
            ByteData.sublistView(
              File('/System/Library/Fonts/Supplemental/Arial.ttf')
                  .readAsBytesSync(),
            ),
          ),
        );
      await loader.load();
      final icons = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
    }
  });
  late _Store store;
  late _Transport transport;
  late LockTestAuth auth;
  late AppLockController lock;

  setUp(() {
    store = _Store();
    transport = _Transport();
    auth = LockTestAuth();
    lock = AppLockController(
      storage: LockTestStorage(),
      authenticator: auth,
      setProtection: (_) async {},
    );
  });
  tearDown(() => lock.dispose());
  Future<void> pump(
    WidgetTester tester, {
    bool enabled = false,
    bool light = false,
    double textScale = 1,
  }) async {
    await lock.initialize();
    if (enabled) await lock.setEnabled(true, 'test');
    auth.calls = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appLockProvider.overrideWithValue(lock),
          addressBookStoreProvider.overrideWithValue(store),
          blockchainSdkApiProvider.overrideWithValue(
            BlockchainSdkApi(transport),
          ),
          if (light) appThemeProvider.overrideWith(_Light.new),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          theme: ThemeData(
            fontFamily: const bool.fromEnvironment('ADDRESS_BOOK_SCREENSHOTS')
                ? 'TestArial'
                : null,
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const RepaintBoundary(
            key: Key('capture'),
            child: AddressBookScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> fill(
    WidgetTester tester, {
    String name = 'Exchange',
    String address = '0x2222222222222222222222222222222222222222',
  }) async {
    await tester.tap(find.byKey(const Key('addRecipient')));
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
    expect(find.text('Network'), findsOneWidget);
    expect(find.text('Blockchain'), findsNothing);
    expect(find.text('Mainnet'), findsNothing);
    expect(find.text('Testnet'), findsNothing);
    await tester.enterText(find.byKey(const Key('recipientName')), name);
    await tester.enterText(find.byKey(const Key('recipientAddress')), address);
    final save = find.text('Review & save');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  }

  test(
    'legacy address records remain readable without an environment field',
    () {
      final restored = AddressBookEntry.fromJson({
        ..._entry.toJson(),
        'network': 'mainnet',
      });
      expect(restored.address, _entry.address);
      expect(restored.toJson().containsKey('network'), isFalse);
      expect(
        AddressBookEntry.fromJson(restored.toJson()).sameDestination(restored),
        isTrue,
      );
    },
  );

  testWidgets(
    'unsigned legacy requires explicit trust and authentication before migration',
    (tester) async {
      store.legacyUnsigned = true;
      store.entries = [_entry];
      await pump(tester);
      expect(find.text('Exchange'), findsNothing);
      await tester.tap(find.text('Authenticate & retry'));
      await tester.pumpAndSettle();
      expect(store.migrations, 0);
      expect(auth.calls, 0);
      await tester.tap(find.text('Trust & migrate'));
      await tester.pumpAndSettle();
      expect(auth.calls, 1);
      expect(store.migrations, 1);
      expect(find.text(_entry.name), findsOneWidget);
    },
  );

  testWidgets('cancelling legacy trust leaves unsigned records untouched', (
    tester,
  ) async {
    store.legacyUnsigned = true;
    store.entries = [_entry];
    await pump(tester);
    await tester.tap(find.text('Authenticate & retry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.migrations, 0);
    expect(store.legacyUnsigned, true);
    expect(auth.calls, 0);
  });

  testWidgets('unprotected CRUD does not request authentication', (
    tester,
  ) async {
    await pump(tester);
    expect(
      find.textContaining('Integrity protection always on'),
      findsOneWidget,
    );
    await fill(tester);
    await confirm(tester);
    expect(store.entries.single.name, 'Exchange');

    expect(transport.lastRequest?['network'], 'testnet');
    expect(store.entries.single.toJson().containsKey('network'), isFalse);
    expect(auth.calls, 0);
    await tester.tap(find.text('Exchange'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('recipientName')), 'Savings');
    await tester.ensureVisible(find.text('Review & save'));
    await tester.tap(find.text('Review & save'));
    await tester.pumpAndSettle();
    await confirm(tester);
    expect(store.entries.single.name, 'Savings');
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(store.entries, isEmpty);
    expect(auth.calls, 0);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });
  testWidgets(
    'protected viewing reuses app unlock; saves require fresh authentication',
    (tester) async {
      await pump(tester, enabled: true);
      expect(auth.calls, 0);
      await fill(tester);
      await confirm(tester);
      expect(auth.calls, 1);

      expect(store.entries.length, 1);
    },
  );
  testWidgets(
    'add and edit accept testnet-only addresses without storing an environment',
    (tester) async {
      transport.testnetOnly = true;
      await pump(tester);
      await fill(tester, address: 'testnet-address');
      await confirm(tester);
      expect(store.entries.single.address, 'testnet-address');
      expect(store.entries.single.toJson().containsKey('network'), false);
      await tester.tap(find.text('Exchange'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('recipientAddress')),
        'another-testnet-address',
      );
      await tester.ensureVisible(find.text('Review & save'));
      await tester.tap(find.text('Review & save'));
      await tester.pumpAndSettle();
      await confirm(tester);
      expect(store.entries.single.address, 'another-testnet-address');
    },
  );
  testWidgets('authentication cancellation never writes a recipient', (
    tester,
  ) async {
    await pump(tester, enabled: true);
    auth.result = false;
    await fill(tester);
    await confirm(tester);
    expect(store.writes, 0);
    expect(find.byKey(const Key('recipientName')), findsOneWidget);
  });
  testWidgets('invalid address cannot reach save confirmation', (tester) async {
    await pump(tester);
    await fill(tester, address: 'invalid');
    expect(
      find.text('Address does not match the selected network'),
      findsOneWidget,
    );
    expect(store.writes, 0);
  });
  testWidgets('duplicate destination cannot be saved under another name', (
    tester,
  ) async {
    store.entries = [_entry];
    await pump(tester);
    await fill(tester, address: _entry.address);
    expect(find.textContaining('already saved'), findsOneWidget);
    expect(store.writes, 0);
  });
  testWidgets(
    'unreadable storage disables writes instead of showing an empty book',
    (tester) async {
      store.failRead = true;
      await pump(tester);
      expect(find.textContaining('Cannot open address book'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('addRecipient')))
            .onPressed,
        isNull,
      );
      expect(store.writes, 0);
    },
  );
  testWidgets('failed persistence preserves previous entries', (tester) async {
    store.entries = [_entry];
    store.failWrite = true;
    await pump(tester);
    await fill(tester);
    await confirm(tester);
    expect(store.entries.single.id, _entry.id);
    expect(find.byKey(const Key('recipientName')), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('recipientName')))
          .controller!
          .text,
      'Exchange',
    );
    expect(
      find.textContaining('Existing records were retained'),
      findsOneWidget,
    );
  });
  testWidgets('device lock clears visible recipients and prevents edits', (
    tester,
  ) async {
    store.entries = [_entry];
    await pump(tester, enabled: true);
    expect(find.text(_entry.name), findsOneWidget);
    lock.deviceLocked();
    await tester.pumpAndSettle();
    expect(find.text(_entry.name), findsNothing);
    expect(find.text(_entry.address), findsNothing);
    expect(find.text('Address book locked'), findsOneWidget);
  });
  testWidgets(
    'protected deletion cancelled at authentication preserves records',
    (tester) async {
      store.entries = [_entry];
      await pump(tester, enabled: true);
      auth.result = false;
      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(auth.calls, 1);
      expect(store.entries.single.id, _entry.id);
      expect(store.writes, 0);
    },
  );
  testWidgets('clear all requires confirmation and fresh authentication', (
    tester,
  ) async {
    store.entries = [_entry];
    await pump(tester, enabled: true);
    await tester.tap(find.byKey(const Key('clearAddressBook')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(auth.calls, 1);
    expect(store.entries, isEmpty);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });
  testWidgets('locking during editing discards the editor and its snapshot', (
    tester,
  ) async {
    store.entries = [_entry];
    await pump(tester, enabled: true);
    await tester.tap(find.text(_entry.name));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('recipientName')),
      'Unsaved change',
    );
    lock.deviceLocked();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recipientName')), findsNothing);
    expect(find.text(_entry.address), findsNothing);
    await lock.unlock('test');
    await tester.pumpAndSettle();
    expect(find.text(_entry.name), findsOneWidget);
    expect(store.writes, 0);
  });
  for (final light in [false, true]) {
    testWidgets(
      'list and editor support narrow ${light ? 'light' : 'dark'} screens and large text',
      (tester) async {
        tester.view.resetPhysicalSize();
        await tester.binding.setSurfaceSize(const Size(360, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        store.entries = [_entry];
        await pump(tester, light: light, textScale: 1.5);
        expect(tester.takeException(), isNull);
        if (const bool.fromEnvironment('ADDRESS_BOOK_SCREENSHOTS')) {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const Key('capture')),
          );
          final image = await tester.runAsync(
            () => boundary.toImage(pixelRatio: 2),
          );
          final data = await tester.runAsync(
            () => image!.toByteData(format: ui.ImageByteFormat.png),
          );
          File('/tmp/address-book-${light ? 'light' : 'dark'}.png')
              .writeAsBytesSync(data!.buffer.asUint8List());
          image!.dispose();
        }
        await tester.ensureVisible(find.text(_entry.name));
        await tester.tap(find.text(_entry.name));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
