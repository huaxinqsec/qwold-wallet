import 'dart:async';
import 'dart:typed_data';

import 'package:qwold/core/security/app_lock_controller.dart';
import 'package:qwold/features/onboarding/application/recovery_finalization.dart';
import 'package:qwold/features/security/presentation/app_lock_gate.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/security/app_lock_controller_test.dart'
    show LockTestAuth, LockTestStorage;

void main() {
  late LockTestStorage storage;
  late LockTestAuth auth;
  late AppLockController controller;

  setUp(() {
    storage = LockTestStorage();
    auth = LockTestAuth();
    controller = AppLockController(
      storage: storage,
      authenticator: auth,
      setProtection: (_) async {},
    );
  });
  tearDown(() => controller.dispose());

  Widget app({
    bool protected = true,
    ProviderContainer? container,
    Widget? content,
    Locale locale = const Locale('en'),
    TargetPlatform? platform,
  }) {
    final view = MaterialApp(
      theme: ThemeData(platform: platform),
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const SizedBox(),
      builder: (context, child) => AppLockGate(
        protected: protected,
        child: content ?? const Text('PRIVATE BALANCE'),
      ),
    );
    return container == null
        ? ProviderScope(
            overrides: [appLockProvider.overrideWithValue(controller)],
            child: view,
          )
        : UncontrolledProviderScope(container: container, child: view);
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('foreground system sheets preserve the page on $platform', (
      tester,
    ) async {
      storage.policy = Uint8List.fromList([1]);
      await tester.pumpWidget(app(platform: platform));
      await tester.pumpAndSettle();
      final calls = auth.calls;
      for (var i = 0; i < 2; i++) {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        expect(find.text('PRIVATE BALANCE'), findsOneWidget);
        expect(find.text('Qwold'), findsNothing);
        expect(controller.obscured, isFalse);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(find.text('PRIVATE BALANCE'), findsOneWidget);
        expect(auth.calls, calls);
      }
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(find.text('PRIVATE BALANCE'), findsNothing);
      expect(controller.obscured, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.text('PRIVATE BALANCE'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('PRIVATE BALANCE'), findsOneWidget);
      expect(auth.calls, calls);
      // A device lock still hides content even while a system sheet is open.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      auth.result = false;
      controller.deviceLocked();
      await tester.pumpAndSettle();
      expect(find.text('PRIVATE BALANCE'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('PRIVATE BALANCE'), findsNothing);
    });
  }

  testWidgets(
    'cold start hides content until successful system authentication',
    (tester) async {
      storage.policy = Uint8List.fromList([1]);
      auth.pending = Completer<bool>();
      await tester.pumpWidget(app());
      await tester.pump();
      await tester.pump();
      expect(find.text('PRIVATE BALANCE'), findsNothing);
      expect(find.text('Wallet locked'), findsOneWidget);
      auth.pending!.complete(true);
      await tester.pumpAndSettle();
      expect(find.text('PRIVATE BALANCE'), findsOneWidget);
    },
  );

  testWidgets(
    'cancel and navigation to an unprotected route cannot expose content',
    (tester) async {
      storage.policy = Uint8List.fromList([1]);
      auth.result = false;
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.text('PRIVATE BALANCE'), findsNothing);
      expect(find.text('Authentication cancelled. Try again.'), findsOneWidget);
      await tester.pumpWidget(app(protected: false));
      await tester.pumpAndSettle();
      expect(find.text('PRIVATE BALANCE'), findsNothing);
      expect(controller.enabled, isTrue);
    },
  );

  testWidgets(
    'first wallet setup can skip even with no supported authenticator',
    (tester) async {
      auth.supported = false;
      auth.biometrics = false;
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.text('Protect your wallet'), findsOneWidget);
      expect(find.text('Open device settings'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('appLockSkip')));
      await tester.tap(find.byKey(const Key('appLockSkip')));
      await tester.pumpAndSettle();
      expect(find.text('PRIVATE BALANCE'), findsOneWidget);
      expect(storage.policy, [0]);
    },
  );

  testWidgets('first wallet setup waits for local finalization', (
    tester,
  ) async {
    final pending = Completer<void>();
    final container = ProviderContainer(
      overrides: [appLockProvider.overrideWithValue(controller)],
    );
    addTearDown(container.dispose);
    container
        .read(creationFinalizationProvider.notifier)
        .start(() => pending.future);
    await tester.pumpWidget(app(container: container));
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('Preparing your wallet'), findsOneWidget);
    expect(find.text('Protect your wallet'), findsNothing);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('Protect your wallet'), findsOneWidget);
  });

  testWidgets(
    'system lock hides an admitted nested page and preserves it after unlock',
    (tester) async {
      storage.policy = Uint8List.fromList([1]);
      await tester.pumpWidget(
        app(
          content: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (context) => Scaffold(
                body: TextButton(
                  child: const Text('OPEN TRANSFER'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          const Scaffold(body: Text('PRIVATE TRANSFER')),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('OPEN TRANSFER'));
      await tester.pumpAndSettle();
      expect(find.text('PRIVATE TRANSFER'), findsOneWidget);
      auth.result = false;
      controller.deviceLocked();
      await tester.pumpAndSettle();
      expect(find.text('PRIVATE TRANSFER'), findsNothing);
      auth.result = true;
      await tester.tap(find.byKey(const Key('appLockAction')));
      await tester.pumpAndSettle();
      expect(find.text('PRIVATE TRANSFER'), findsOneWidget);
    },
  );

  for (final locale in [
    const Locale('en'),
    const Locale('zh', 'CN'),
    const Locale('zh', 'TW'),
  ]) {
    testWidgets('setup scrolls on a narrow screen in $locale', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(app(locale: locale));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('appLockSkip')));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('appLockSkip')));
      await tester.pumpAndSettle();
      expect(controller.configured, isTrue);
    });
  }
}
