import 'dart:async';

import 'package:qwold/app/app.dart';
import 'package:qwold/app/router/app_router.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/sdk_bridge/blockchain_sdk_bridge.dart';
import 'package:qwold/features/onboarding/application/recovery_finalization.dart';
import 'package:qwold/features/onboarding/application/wallet_setup_card_operation.dart';
import 'package:qwold/features/onboarding/domain/launch_destination.dart';
import 'package:qwold/features/onboarding/domain/wallet_setup_flow.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final dispatcher = TestWidgetsFlutterBinding.instance.platformDispatcher;
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.huaxin.wallet.qwold/nfc'),
          (call) async => true,
        );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.huaxin.wallet.qwold/secure_storage'),
      (call) async => call.method == 'read' ? Uint8List.fromList([0]) : null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.huaxin.wallet.qwold/app_lock'),
      (_) async => null,
    );
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('prewarms the shared card password UI after app startup', (
    tester,
  ) async {
    await tester.pumpWidget(_testApp());
    await tester.pump();
    expect(
      find.byKey(const Key('cardPinUiPrewarm'), skipOffstage: false),
      findsOneWidget,
    );

    await tester.pump();
    expect(
      find.byKey(const Key('cardPinUiPrewarm'), skipOffstage: false),
      findsNothing,
    );
  });

  testWidgets('starts shared SDK once without blocking the welcome screen', (
    tester,
  ) async {
    final transport = _PendingSdkTransport();
    await tester.pumpWidget(_testApp(transport: transport));
    expect(transport.initializeCalls, 1);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('createWalletButton')), findsOneWidget);
    await tester.pump();
    expect(transport.initializeCalls, 1);
    transport.finishInitialization();
    await tester.pump();
  });

  testWidgets('creation opens the shared dark password sheet', (tester) async {
    await _openCreation(tester);
    expect(find.text('Create wallet'), findsOneWidget);
    expect(find.byKey(const Key('creationPasswordSheet')), findsOneWidget);
    expect(find.byKey(const Key('confirmPinButton')), findsOneWidget);
    final fields = tester.widgetList<TextField>(find.byType(TextField));
    expect(fields, hasLength(2));
    for (final field in fields) {
      expect(field.obscureText, isTrue);
      expect(field.keyboardType, TextInputType.visiblePassword);
      expect(field.keyboardAppearance, Brightness.dark);
      expect(field.enableIMEPersonalizedLearning, isFalse);
      expect(field.decoration?.enabledBorder, isA<OutlineInputBorder>());
    }
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('closing creation password sheet leaves a fixed reopen button', (
    tester,
  ) async {
    await _openCreation(tester);
    await tester.enterText(find.byType(TextField).first, 'Abc123!');
    await tester.tap(find.byKey(const Key('closeCreationPasswordSheet')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('creationPasswordSheet')), findsNothing);
    final button = find.byKey(const Key('openCreationPasswordButton'));
    expect(tester.getBottomLeft(button).dy, greaterThan(500));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      isEmpty,
    );
    await tester.tap(find.byKey(const Key('closeCreationPasswordSheet')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('walletBackButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('createWalletButton')), findsOneWidget);
  });

  testWidgets(
    'creation saves password, auto scans first card, and finishes three cards',
    (tester) async {
      await _openCreation(tester, operation: _FakeCardOperation());
      final save = tester.widget<FilledButton>(
        find.byKey(const Key('confirmPinButton')),
      );
      expect(save.onPressed, isNull);
      await _saveCreationPassword(tester);
      expect(find.text('Set up card 2'), findsOneWidget);
      expect(find.text('03 / 04'), findsOneWidget);
      expect(
        find.byKey(const Key('createCardVisual-1-completed')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('createCardVisual-2-available')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('scanCardButton')));
      await tester.pumpAndSettle();
      expect(find.text('Set up card 3'), findsOneWidget);
      expect(
        find.byKey(const Key('createCardVisual-2-completed')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('scanCardButton')));
      await tester.pumpAndSettle();
      expect(find.text('Wallet cards ready'), findsOneWidget);
      expect(
        find.text('All three cards are set up. Store them separately.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('creationDoneButton')), findsOneWidget);
      expect(
        find.byKey(const Key('createCardVisual-3-completed')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'creation auto opens shared Android NFC only after password sheet closes',
    (tester) async {
      final operation = _PendingCardOperation();
      await _openCreation(tester, operation: operation);
      await tester.enterText(find.byType(TextField).first, 'Abc123!');
      await tester.enterText(find.byType(TextField).last, 'Abc123!');
      await tester.pump();
      await tester.tap(find.byKey(const Key('confirmPinButton')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('creationPasswordSheet')), findsNothing);
      expect(find.byKey(const Key('nfcScanSheet')), findsOneWidget);
      expect(find.text('Ready to Scan'), findsOneWidget);
      expect(find.byKey(const Key('nfcCardTapAnimation')), findsOneWidget);
      expect(find.byKey(const Key('nfcScanSheetHint')), findsNothing);
      operation.detectCard();
      await tester.pump();
      expect(find.byKey(const Key('nfcScanLoadingIndicator')), findsOneWidget);
      expect(find.byKey(const Key('cancelNfcScanButton')), findsNothing);
      operation.complete('card-1');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('nfcScanSuccessIndicator')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nfcScanSheet')), findsNothing);
      expect(find.text('Set up card 2'), findsOneWidget);
    },
  );

  testWidgets('leaving partially created wallet requires an explicit choice', (
    tester,
  ) async {
    await _openCreation(tester, operation: _FakeCardOperation());
    await _saveCreationPassword(tester);
    await tester.tap(find.byKey(const Key('walletBackButton')));
    await tester.pumpAndSettle();
    expect(find.text('Leave setup?'), findsOneWidget);
    await tester.tap(find.text('Continue setup'));
    await tester.pumpAndSettle();
    expect(find.text('Set up card 2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('walletBackButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave setup'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('createWalletButton')), findsOneWidget);
  });

  testWidgets('welcome reproduces every Android entry action', (tester) async {
    await tester.binding.setSurfaceSize(const Size(375, 667));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_testApp());
    await tester.pumpAndSettle();
    expect(find.text('Keys are generated inside the cards'), findsOneWidget);
    expect(find.text('Your assets. Truly yours.'), findsNothing);
    expect(
      find.text(
        'Three-card shares · Local encryption · No exposed private key',
      ),
      findsNothing,
    );
    expect(find.byKey(const Key('createWalletButton')), findsOneWidget);
    expect(find.byKey(const Key('recoverWalletButton')), findsOneWidget);
    expect(find.byKey(const Key('replaceWalletCardButton')), findsOneWidget);
    expect(find.byKey(const Key('welcomeLanguageButton')), findsOneWidget);
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    expect(scrollable.position.maxScrollExtent, 0);
  });

  testWidgets('welcome opens the native language choices', (tester) async {
    await tester.pumpWidget(_testApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('welcomeLanguageButton')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('welcomeLanguageSheet')), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
    expect(find.text('简体中文'), findsOneWidget);
    expect(find.text('繁體中文'), findsOneWidget);
    final sheet = tester.widget<Material>(
      find.byKey(const Key('welcomeLanguageSheet')),
    );
    expect(sheet.color, const Color(0xFF111111));
    expect(
      sheet.shape,
      const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        side: BorderSide(color: Color(0xFF292929)),
      ),
    );
    final selected = tester.widget<Material>(
      find.byKey(const Key('welcomeLanguageOption-en')),
    );
    final unselected = tester.widget<Material>(
      find.byKey(const Key('welcomeLanguageOption-zh')),
    );
    expect(unselected.color, const Color(0xFF1A1A1A));
    expect(selected.color, const Color(0xFF292929));
    expect(
      (unselected.shape! as RoundedRectangleBorder).side.color,
      const Color(0xFF292929),
    );
    expect(
      (selected.shape! as RoundedRectangleBorder).side.color,
      const Color(0xFFA4A4A4),
    );

    await tester.tap(find.byKey(const Key('welcomeLanguageOption-zh')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('welcomeLanguageSheet')), findsNothing);
    expect(find.text('让资产真正属于你'), findsNothing);
    expect(find.text('创建新钱包'), findsOneWidget);
  });

  testWidgets('recovery opens with a card scan before setting a new password', (
    tester,
  ) async {
    await tester.pumpWidget(_testApp(operation: _FakeCardOperation()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('recoverWalletButton')));
    await tester.tap(find.byKey(const Key('recoverWalletButton')));
    await tester.pumpAndSettle();
    expect(find.text('Restore Wallet'), findsOneWidget);
    expect(find.text('01 / 05'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byKey(const Key('scanCardButton')));
    await tester.pumpAndSettle();
    expect(find.text('02 / 05'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    await tester.enterText(find.byType(TextField).first, 'Abc123!');
    await tester.enterText(find.byType(TextField).last, 'Abc123!');
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byKey(const Key('enterRecoveryPinButton')));
    await tester.pumpAndSettle();
    expect(find.text('04 / 05'), findsOneWidget);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byKey(const Key('scanCardButton')));
      await tester.pumpAndSettle();
    }
    expect(find.text('Wallet restored'), findsOneWidget);
  });
  testWidgets(
    'final card succeeds while background setup is pending and errors survive navigation',
    (tester) async {
      final operation = _BackgroundRecoveryOperation();
      await tester.pumpWidget(_testApp(operation: operation));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('recoverWalletButton')));
      await tester.tap(find.byKey(const Key('recoverWalletButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('scanCardButton')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Abc123!');
      await tester.enterText(find.byType(TextField).last, 'Abc123!');
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('enterRecoveryPinButton')));
      await tester.pumpAndSettle();
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byKey(const Key('scanCardButton')));
        if (i == 1) {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          expect(
            find.byKey(const Key('nfcScanSuccessIndicator')),
            findsOneWidget,
          );
          expect(operation.pending.isCompleted, isFalse);
        }
        await tester.pumpAndSettle();
      }
      final container = ProviderScope.containerOf(
        tester.element(find.byType(QwoldApp)),
      );
      expect(operation.finalizationStarts, 1);
      expect(
        container.read(recoveryFinalizationProvider),
        RecoveryFinalizationStatus.running,
      );
      expect(find.text('Wallet restored'), findsOneWidget);
      expect(find.byKey(const Key('nfcScanSheet')), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byKey(const Key('successCelebration')), findsOneWidget);
      // The recovery screen is gone, but the app still observes failures.
      container.read(appRouterProvider).go(AppRoutes.welcome);
      await tester.pumpAndSettle();
      operation.pending.completeError(
        StateError('injected persistence failure'),
      );
      await tester.pumpAndSettle();
      expect(
        container.read(recoveryFinalizationProvider),
        RecoveryFinalizationStatus.failed,
      );
      expect(find.text('Retry setup'), findsOneWidget);
      final scans = operation.scans;
      await tester.tap(find.text('Retry setup'));
      await tester.pumpAndSettle();
      expect(
        container.read(recoveryFinalizationProvider),
        RecoveryFinalizationStatus.completed,
      );
      expect(operation.finalizationStarts, 2);
      expect(operation.scans, scans);
      expect(find.text('Retry setup'), findsNothing);
    },
  );
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      'creation third card succeeds before background setup and can retry after navigation on ${platform.name}',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          final operation = _BackgroundCreationOperation();
          await tester.pumpWidget(_testApp(operation: operation));
          await tester.pumpAndSettle();
          await tester.ensureVisible(
            find.byKey(const Key('createWalletButton')),
          );
          await tester.tap(find.byKey(const Key('createWalletButton')));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField).first, 'Abc123!');
          await tester.enterText(find.byType(TextField).last, 'Abc123!');
          await tester.pump();
          await tester.ensureVisible(find.byKey(const Key('confirmPinButton')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('confirmPinButton')));
          await tester.pumpAndSettle();
          for (var i = 0; i < 2; i++) {
            await tester.tap(find.byKey(const Key('scanCardButton')));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
            if (i == 1 && platform == TargetPlatform.android) {
              expect(
                find.byKey(const Key('nfcScanSuccessIndicator')),
                findsOneWidget,
              );
              expect(operation.pending.isCompleted, isFalse);
            }
            await tester.pump(const Duration(milliseconds: 1000));
            await tester.pump(const Duration(milliseconds: 400));
          }
          final container = ProviderScope.containerOf(
            tester.element(find.byType(QwoldApp)),
          );
          expect(
            container.read(creationFinalizationProvider),
            RecoveryFinalizationStatus.running,
          );
          expect(find.text('Wallet cards ready'), findsWidgets);
          expect(find.byKey(const Key('nfcScanSheet')), findsNothing);
          expect(find.byType(CircularProgressIndicator), findsNothing);
          expect(find.byKey(const Key('successCelebration')), findsOneWidget);
          container.read(appRouterProvider).go(AppRoutes.welcome);
          await tester.pumpAndSettle();
          operation.pending.completeError(
            StateError('injected creation persistence failure'),
          );
          await tester.pumpAndSettle();
          expect(
            container.read(creationFinalizationProvider),
            RecoveryFinalizationStatus.failed,
          );
          expect(
            find.text(
              'Cards created successfully, but background wallet setup failed. Retry to finish saving wallet data; no card scan is needed.',
            ),
            findsOneWidget,
          );
          await tester.tap(find.text('Retry setup'));
          await tester.pumpAndSettle();
          expect(
            container.read(creationFinalizationProvider),
            RecoveryFinalizationStatus.completed,
          );
          expect(operation.finalizationStarts, 2);
          expect(operation.scans, 3);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  }
}

Future<void> _openCreation(
  WidgetTester tester, {
  WalletSetupCardOperation? operation,
}) async {
  await tester.pumpWidget(_testApp(operation: operation));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(const Key('createWalletButton')));
  await tester.tap(find.byKey(const Key('createWalletButton')));
  await tester.pumpAndSettle();
}

Future<void> _saveCreationPassword(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField).first, 'Abc123!');
  await tester.enterText(find.byType(TextField).last, 'Abc123!');
  await tester.pump();
  await tester.tap(find.byKey(const Key('confirmPinButton')));
  await tester.pumpAndSettle();
}

Widget _testApp({
  WalletSetupCardOperation? operation,
  BlockchainSdkTransport? transport,
}) {
  return ProviderScope(
    overrides: [
      blockchainSdkTransportProvider.overrideWithValue(
        transport ?? (_PendingSdkTransport()..finishInitialization()),
      ),
      launchDestinationProvider.overrideWith(
        (ref) async => LaunchDestination.welcome,
      ),
      if (operation != null)
        walletSetupCardOperationProvider.overrideWithValue(operation),
    ],
    child: const QwoldApp(),
  );
}

class _PendingSdkTransport implements BlockchainSdkTransport {
  final _ready = Completer<void>();
  int initializeCalls = 0;

  void finishInitialization() => _ready.complete();

  @override
  Future<void> initialize() {
    initializeCalls++;
    return _ready.future;
  }

  @override
  Future<Map<String, Object?>> call(
    String handler,
    Map<String, Object?>? request, {
    Duration timeout = const Duration(seconds: 30),
  }) => throw UnimplementedError();

  @override
  Future<void> dispose() async {}
}

class _FakeCardOperation implements WalletSetupCardOperation {
  var _creationCall = 0;
  var _recoveryCall = 0;

  @override
  Future<String> process(WalletSetupKind kind, WalletSetupStep step) async {
    if (kind == WalletSetupKind.creation) {
      const ids = ['card-1', 'card-2', 'card-3'];
      return ids[_creationCall++];
    }
    const ids = ['card-1', 'card-2', 'card-1', 'card-2', 'card-3'];
    return ids[_recoveryCall++];
  }
}

class _PendingCardOperation
    implements WalletSetupCardOperation, WalletCardDetectionListener {
  final _result = Completer<String>();
  void Function()? _onCardDetected;

  @override
  set onCardDetected(void Function()? callback) => _onCardDetected = callback;

  @override
  Future<String> process(WalletSetupKind kind, WalletSetupStep step) {
    return _result.future;
  }

  void complete(String cardId) => _result.complete(cardId);

  void detectCard() => _onCardDetected?.call();
}

class _BackgroundRecoveryOperation extends _FakeCardOperation
    implements
        WalletRecoveryFinalizationOperation,
        WalletCardDetectionListener {
  void Function()? _onDetected;

  @override
  set onCardDetected(void Function()? callback) => _onDetected = callback;

  final pending = Completer<void>();
  int finalizationStarts = 0;
  int scans = 0;

  @override
  Future<String> process(WalletSetupKind kind, WalletSetupStep step) {
    scans++;
    if (step == WalletSetupStep.rotateCardTwo) _onDetected?.call();
    return super.process(kind, step);
  }

  @override
  Future<void> Function() prepareRecoveryFinalization() => () async {
    finalizationStarts++;
    if (finalizationStarts == 1) await pending.future;
  };
}

class _BackgroundCreationOperation extends _FakeCardOperation
    implements
        WalletCreationFinalizationOperation,
        WalletCardDetectionListener {
  void Function()? _onDetected;
  final pending = Completer<void>();
  int scans = 0;
  int finalizationStarts = 0;

  @override
  set onCardDetected(void Function()? callback) => _onDetected = callback;

  @override
  Future<String> process(WalletSetupKind kind, WalletSetupStep step) {
    scans++;
    if (step == WalletSetupStep.cardThree) _onDetected?.call();
    return super.process(kind, step);
  }

  @override
  Future<void> Function() prepareCreationFinalization() => () async {
    finalizationStarts++;
    if (finalizationStarts == 1) await pending.future;
  };
}
