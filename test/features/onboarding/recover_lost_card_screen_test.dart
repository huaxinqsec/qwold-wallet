import 'dart:async';

import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/onboarding/domain/wallet_setup_flow.dart';
import 'package:qwold/features/onboarding/presentation/recover_wallet_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.huaxin.wallet.qwold/nfc'),
          (call) async => true,
        );
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      'recovery follows four taps and an explicit new password on $platform',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final flow = WalletSetupController(WalletSetupKind.recovery);
        final operations = <WalletSetupStep>[];
        var finished = false;
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: StatefulBuilder(
              builder: (context, refresh) => RecoverWalletScreen(
                state: flow.state,
                replacesLostCard: false,
                onBack: () {},
                onConfirmPin: (pin) async =>
                    refresh(() => flow.confirmRecoveryPin(pin)),
                onScan: (_) async {
                  final step = flow.state.step;
                  operations.add(step);
                  refresh(flow.beginCardOperation);
                  refresh(
                    () => flow.cardSucceeded(
                      'card-${operations.length}',
                      cardIndex: operations.length,
                    ),
                  );
                },
                onCancelScan: () async {},
                onComplete: () => finished = true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('01 / 05'), findsOneWidget);
        expect(
          find.text(
            'Two cards authorize recovery. Your old password is not required.',
          ),
          findsNothing,
        );
        expect(find.byType(Divider), findsNothing);
        expect(find.byType(TextField), findsNothing);
        await tester.tap(find.byKey(const Key('scanCardButton')));
        await tester.pumpAndSettle();
        expect(find.text('02 / 05'), findsOneWidget);
        expect(find.byType(TextField), findsNWidgets(2));
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('enterRecoveryPinButton')),
              )
              .onPressed,
          isNull,
        );
        for (final field in tester.widgetList<TextField>(
          find.byType(TextField),
        )) {
          expect(field.obscureText, isTrue);
          expect(field.enableIMEPersonalizedLearning, isFalse);
          expect(field.autocorrect, isFalse);
          expect(field.keyboardAppearance, Brightness.dark);
        }
        await tester.enterText(find.byType(TextField).first, 'Abc123!');
        await tester.enterText(find.byType(TextField).last, 'different');
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('enterRecoveryPinButton')),
              )
              .onPressed,
          isNull,
        );
        await tester.enterText(find.byType(TextField).last, 'Abc123!');
        await tester.pump();
        await tester.tap(find.byKey(const Key('enterRecoveryPinButton')));
        await tester.pumpAndSettle();
        expect(find.text('04 / 05'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        // Saving the password immediately starts the next NFC action.
        expect(operations, [
          WalletSetupStep.authorizeCardOne,
          WalletSetupStep.authorizeCardTwo,
        ]);
        for (final step in [
          WalletSetupStep.rotateCardOne,
          WalletSetupStep.rotateCardTwo,
        ]) {
          expect(flow.state.step, step);
          await tester.tap(find.byKey(const Key('scanCardButton')));
          await tester.pumpAndSettle();
        }
        expect(operations, [
          WalletSetupStep.authorizeCardOne,
          WalletSetupStep.authorizeCardTwo,
          WalletSetupStep.rotateCardOne,
          WalletSetupStep.rotateCardTwo,
        ]);
        expect(find.text('Wallet restored'), findsOneWidget);
        expect(find.text('Recovery successful'), findsOneWidget);
        await tester.tap(find.byKey(const Key('scanCardButton')));
        expect(finished, isTrue);
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      'lost-card light flow keeps password modal and steps on $platform',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final container = ProviderContainer(
          overrides: [appThemeProvider.overrideWith(_RecoveryTestTheme.new)],
        );
        addTearDown(container.dispose);
        final flow = WalletSetupController(WalletSetupKind.lostCardRecovery);
        final operations = <WalletSetupStep>[];
        var finished = false;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: _app(
              RecoveryThemeScope(
                child: StatefulBuilder(
                  builder: (context, refresh) => RecoverWalletScreen(
                    state: flow.state,
                    replacesLostCard: true,
                    onBack: () {},
                    onConfirmPin: (pin) async =>
                        refresh(() => flow.confirmRecoveryPin(pin)),
                    onScan: (_) async {
                      operations.add(flow.state.step);
                      refresh(flow.beginCardOperation);
                      refresh(
                        () => flow.cardSucceeded(
                          'card-${operations.length}',
                          cardIndex: operations.length,
                        ),
                      );
                    },
                    onCancelScan: () async {},
                    onComplete: () => finished = true,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          const Color(0xFFF4F4F4),
        );
        await tester.tap(find.byKey(const Key('scanCardButton')));
        await tester.pumpAndSettle();
        expect(flow.state.step, WalletSetupStep.setRecoveryPin);
        final sheet = find.byKey(const Key('recoveryPasswordSheet'));
        expect(sheet, findsOneWidget);
        expect(
          (tester.widget<Container>(sheet).decoration as BoxDecoration).color,
          Colors.white,
        );
        await tester.enterText(find.byType(TextField).first, 'Abc123!');
        await tester.enterText(find.byType(TextField).last, 'different');
        await tester.pump();
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('enterRecoveryPinButton')),
              )
              .onPressed,
          isNull,
        );
        for (final choice in [AppThemeChoice.dark, AppThemeChoice.light]) {
          (container.read(appThemeProvider.notifier) as _RecoveryTestTheme)
              .choose(choice);
          await tester.pumpAndSettle();
          final light = choice == AppThemeChoice.light;
          expect(
            (tester.widget<Container>(sheet).decoration as BoxDecoration).color,
            light ? Colors.white : const Color(0xFF181818),
          );
          expect(
            tester
                .widget<TextField>(find.byType(TextField).first)
                .controller!
                .text,
            'Abc123!',
          );
          expect(
            tester
                .widget<TextField>(find.byType(TextField).first)
                .keyboardAppearance,
            light ? Brightness.light : Brightness.dark,
          );
        }
        await tester.enterText(find.byType(TextField).last, 'Abc123!');
        await tester.pump();
        await tester.tap(find.byKey(const Key('enterRecoveryPinButton')));
        await tester.pumpAndSettle();
        expect(flow.state.step, WalletSetupStep.rotateCardOne);
        expect(find.byType(TextField), findsNothing);
        for (final step in [
          WalletSetupStep.rotateCardOne,
          WalletSetupStep.rotateCardTwo,
        ]) {
          expect(flow.state.step, step);
          await tester.tap(find.byKey(const Key('scanCardButton')));
          await tester.pumpAndSettle();
        }
        expect(flow.state.isComplete, isTrue);
        expect(operations, [
          WalletSetupStep.authorizeCardOne,
          WalletSetupStep.authorizeCardTwo,
          WalletSetupStep.rotateCardOne,
          WalletSetupStep.rotateCardTwo,
        ]);
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          const Color(0xFFF4F4F4),
        );
        await tester.tap(find.byKey(const Key('scanCardButton')));
        expect(finished, isTrue);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }

  testWidgets('lost-card scan modal follows theme without restarting NFC', (
    tester,
  ) async {
    final pending = Completer<void>();
    var starts = 0;
    final container = ProviderContainer(
      overrides: [appThemeProvider.overrideWith(_RecoveryTestTheme.new)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _app(
          RecoveryThemeScope(
            child: RecoverWalletScreen(
              state: WalletSetupState.initial(WalletSetupKind.lostCardRecovery),
              replacesLostCard: true,
              onBack: () {},
              onConfirmPin: (_) async {},
              onScan: (_) {
                starts++;
                return pending.future;
              },
              onCancelScan: () async => pending.complete(),
              onComplete: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('scanCardButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    for (final choice in [
      AppThemeChoice.light,
      AppThemeChoice.dark,
      AppThemeChoice.light,
    ]) {
      (container.read(appThemeProvider.notifier) as _RecoveryTestTheme).choose(
        choice,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      final light = choice == AppThemeChoice.light;
      expect(
        (tester
                    .widget<Container>(find.byKey(const Key('nfcScanSheet')))
                    .decoration
                as BoxDecoration)
            .color,
        light ? Colors.white : const Color(0xFF181818),
      );
      final style = tester
          .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
            find
                .descendant(
                  of: find.byType(RecoverWalletScreen),
                  matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
                )
                .first,
          )
          .value;
      expect(
        style.statusBarIconBrightness,
        light ? Brightness.dark : Brightness.light,
      );
      expect(
        style.statusBarBrightness,
        light ? Brightness.light : Brightness.dark,
      );
      expect(starts, 1);
    }
    await tester.tap(find.byKey(const Key('cancelNfcScanButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nfcScanSheet')), findsNothing);
    expect(find.text('01 / 05'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'scan stays on the current step and prevents duplicate requests until cancelled',
    (tester) async {
      final pending = Completer<void>();
      var starts = 0;
      await tester.pumpWidget(
        _app(
          RecoverWalletScreen(
            state: WalletSetupState.initial(WalletSetupKind.recovery),
            replacesLostCard: false,
            onBack: () {},
            onConfirmPin: (_) async {},
            onScan: (_) {
              starts++;
              return pending.future;
            },
            onCancelScan: () async => pending.complete(),
            onComplete: () {},
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('scanCardButton')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(starts, 1);
      expect(find.text('01 / 05'), findsOneWidget);
      expect(
        tester
            .widget<Container>(find.byKey(const Key('nfcScanSheet')))
            .decoration,
        isA<BoxDecoration>().having(
          (d) => d.color,
          'background',
          const Color(0xFF181818),
        ),
      );
      expect(find.byKey(const Key('nfcScanSheetHint')), findsNothing);
      await tester.tap(find.byKey(const Key('cancelNfcScanButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nfcScanSheet')), findsNothing);
      expect(find.text('01 / 05'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
    },
  );

  testWidgets(
    'password sheet closes and reopens without advancing or retaining input',
    (tester) async {
      await tester.pumpWidget(
        _app(
          _screen(
            const WalletSetupState(
              kind: WalletSetupKind.recovery,
              step: WalletSetupStep.setRecoveryPin,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final sheet = find.byKey(const Key('recoveryPasswordSheet'));
      expect(sheet, findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.byType(TextField)),
        findsNWidgets(2),
      );
      expect(
        find.descendant(
          of: sheet,
          matching: find.byKey(const Key('enterRecoveryPinButton')),
        ),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField).first, 'Abc123!');
      await tester.tap(find.byKey(const Key('closeRecoveryPasswordSheet')));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('02 / 05'), findsOneWidget);
      await tester.tap(find.byKey(const Key('openRecoveryPasswordButton')));
      await tester.pumpAndSettle();
      expect(sheet, findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        isEmpty,
      );
    },
  );

  testWidgets(
    'password submission blocks duplicates and dismissal then starts NFC once',
    (tester) async {
      final pending = Completer<void>();
      final scanPending = Completer<void>();
      var state = const WalletSetupState(
        kind: WalletSetupKind.recovery,
        step: WalletSetupStep.setRecoveryPin,
      );
      var submissions = 0;
      var scans = 0;
      await tester.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, refresh) => RecoverWalletScreen(
              state: state,
              replacesLostCard: false,
              onBack: () {},
              onConfirmPin: (password) async {
                submissions++;
                expect(password, 'Abc123!');
                await pending.future;
                refresh(
                  () => state = const WalletSetupState(
                    kind: WalletSetupKind.recovery,
                    step: WalletSetupStep.authorizeCardTwo,
                  ),
                );
              },
              onScan: (_) async {
                expect(
                  find.byKey(const Key('recoveryPasswordSheet')),
                  findsNothing,
                );
                scans++;
                await scanPending.future;
              },
              onCancelScan: () async => scanPending.complete(),
              onComplete: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Abc123!');
      await tester.enterText(find.byType(TextField).last, 'Abc123!');
      await tester.pump();
      final submitFromKeyboard = tester
          .widget<TextField>(find.byType(TextField).last)
          .onSubmitted!;
      submitFromKeyboard('Abc123!');
      submitFromKeyboard('Abc123!');
      await tester.pump();
      expect(submissions, 1);
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const Key('closeRecoveryPasswordSheet')),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('enterRecoveryPinButton')),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField).first).enabled,
        isFalse,
      );
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byKey(const Key('recoveryPasswordSheet')), findsOneWidget);
      pending.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.byKey(const Key('recoveryPasswordSheet')), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('03 / 05'), findsOneWidget);
      expect(scans, 1);
      expect(find.byKey(const Key('nfcScanSheet')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('cancelNfcScanButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nfcScanSheet')), findsNothing);
      expect(find.text('03 / 05'), findsOneWidget);
      expect(scans, 1);
    },
  );

  testWidgets('failed password submission is retryable and preserves input', (
    tester,
  ) async {
    var submissions = 0;
    await tester.pumpWidget(
      _app(
        RecoverWalletScreen(
          state: const WalletSetupState(
            kind: WalletSetupKind.recovery,
            step: WalletSetupStep.setRecoveryPin,
          ),
          replacesLostCard: false,
          onBack: () {},
          onConfirmPin: (_) async {
            submissions++;
            throw StateError('injected failure');
          },
          onScan: (_) async {},
          onCancelScan: () async {},
          onComplete: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Abc123!');
    await tester.enterText(find.byType(TextField).last, 'Abc123!');
    await tester.pump();
    await tester.tap(find.byKey(const Key('enterRecoveryPinButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recoveryPasswordIssue')), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      'Abc123!',
    );
    await tester.tap(find.byKey(const Key('enterRecoveryPinButton')));
    await tester.pumpAndSettle();
    expect(submissions, 2);
  });

  testWidgets(
    'lost card final step asks for a blank replacement and cannot be skipped',
    (tester) async {
      await tester.pumpWidget(
        _app(
          _screen(
            const WalletSetupState(
              kind: WalletSetupKind.lostCardRecovery,
              step: WalletSetupStep.rotateCardTwo,
            ),
            replacesLostCard: true,
          ),
        ),
      );
      expect(find.text('05 / 05'), findsOneWidget);
      expect(find.text('Add new card'), findsOneWidget);
      expect(find.byKey(const Key('recoverySkipThirdCard')), findsNothing);
    },
  );

  testWidgets('wrong-wallet error keeps the current step and offers a retry', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        _screen(
          const WalletSetupState(
            kind: WalletSetupKind.recovery,
            step: WalletSetupStep.authorizeCardTwo,
            issue: WalletSetupIssue.wrongWallet,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('03 / 05'), findsOneWidget);
    expect(find.byKey(const Key('recoveryIssue')), findsOneWidget);
    expect(find.text('Scan again'), findsOneWidget);
    expect(find.text('Wallet restored'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets(
    'all stages adapt to narrow phones, large type and the password keyboard',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      const steps = [
        WalletSetupStep.authorizeCardOne,
        WalletSetupStep.setRecoveryPin,
        WalletSetupStep.authorizeCardTwo,
        WalletSetupStep.rotateCardOne,
        WalletSetupStep.rotateCardTwo,
        WalletSetupStep.complete,
      ];
      for (final width in [320.0, 393.0]) {
        tester.view.physicalSize = Size(width, 740);
        for (final locale in [
          const Locale('zh'),
          const Locale('zh', 'TW'),
          const Locale('en'),
        ]) {
          for (final step in steps) {
            for (final scale in [1.0, 1.8]) {
              await tester.pumpWidget(const SizedBox.shrink());
              await tester.pump();
              await tester.pumpWidget(
                _app(
                  _screen(
                    WalletSetupState(
                      kind: WalletSetupKind.recovery,
                      step: step,
                    ),
                  ),
                  locale: locale,
                  scale: scale,
                  keyboard: step == WalletSetupStep.setRecoveryPin ? 260 : 0,
                ),
              );
              await tester.pumpAndSettle();
              expect(
                tester.takeException(),
                isNull,
                reason: '$width $locale $step $scale',
              );
              final action = step == WalletSetupStep.setRecoveryPin
                  ? find.byKey(const Key('enterRecoveryPinButton'))
                  : find.byType(FilledButton);
              final rect = tester.getRect(action);
              expect(
                rect.bottom,
                lessThanOrEqualTo(
                  740 - (step == WalletSetupStep.setRecoveryPin ? 260 : 0),
                ),
              );
              if (step == WalletSetupStep.setRecoveryPin) {
                await tester.ensureVisible(find.byType(TextField).last);
                await tester.pumpAndSettle();
                expect(
                  tester.getRect(find.byType(TextField).last).bottom,
                  lessThanOrEqualTo(rect.top),
                );
              }
            }
          }
        }
      }
    },
  );
  testWidgets('third-card skip action follows the active locale', (
    tester,
  ) async {
    const state = WalletSetupState(
      kind: WalletSetupKind.recovery,
      step: WalletSetupStep.rotateCardTwo,
      completedCardIds: {'card-a', 'card-b'},
      completedCardIndices: {1, 2},
    );
    final cases = <(Locale, String, String, String, String, String)>[
      (
        const Locale('zh'),
        '跳过，完成恢复',
        '确认暂不更新第三张卡？',
        '可以只用两张卡完成恢复。第三张卡会保留旧版本，之后不能再补刷加入当前钱包；如果找回，请将其视为失效卡并进行替换或重置。',
        '取消',
        '跳过并完成恢复',
      ),
      (
        const Locale('zh', 'TW'),
        '跳過，完成恢復',
        '確認暫不更新第三張卡？',
        '可以只用兩張卡完成恢復。第三張卡會保留舊版本，之後不能再補刷加入目前錢包；如果找回，請將其視為失效卡並進行替換或重置。',
        '取消',
        '跳過並完成恢復',
      ),
      (
        const Locale('en'),
        'Skip, finish recovery',
        'Skip updating the third card?',
        'The app can finish recovery with two cards. The third card will keep its old version and cannot be added to this wallet later. If it is found, treat it as invalid and replace or reset it.',
        'Cancel',
        'Skip and finish',
      ),
    ];

    for (final localeCase in cases) {
      await tester.pumpWidget(
        MaterialApp(
          locale: localeCase.$1,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RecoverWalletScreen(
            state: state,
            replacesLostCard: false,
            onBack: () {},
            onConfirmPin: (_) async {},
            onScan: (_) async {},
            onCancelScan: () async {},
            onComplete: () {},
          ),
        ),
      );

      expect(find.text(localeCase.$2), findsOneWidget);
      await tester.tap(find.text(localeCase.$2));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text(localeCase.$3), findsOneWidget);
      expect(find.text(localeCase.$4), findsOneWidget);
      expect(find.text(localeCase.$5), findsOneWidget);
      expect(find.text(localeCase.$6), findsOneWidget);

      await tester.tap(find.text(localeCase.$5));
      await tester.pump(const Duration(milliseconds: 300));
    }
  });

  testWidgets('confirming the third-card skip invokes completion callback', (
    tester,
  ) async {
    var skipped = false;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: RecoverWalletScreen(
          state: const WalletSetupState(
            kind: WalletSetupKind.recovery,
            step: WalletSetupStep.rotateCardTwo,
            completedCardIds: {'card-a', 'card-b'},
            completedCardIndices: {1, 2},
          ),
          replacesLostCard: false,
          onBack: () {},
          onConfirmPin: (_) async {},
          onScan: (_) async {},
          onCancelScan: () async {},
          onComplete: () {},
          onSkipThirdCard: () async => skipped = true,
        ),
      ),
    );

    await tester.tap(find.text('跳过，完成恢复'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('跳过并完成恢复'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(skipped, isTrue);
  });

  testWidgets('wrong-card messages identify the valid remaining cards', (
    tester,
  ) async {
    final cases = <(WalletSetupStep, WalletSetupIssue, String)>[
      (
        WalletSetupStep.authorizeCardTwo,
        WalletSetupIssue.duplicateCard,
        '这张卡已在第 1 步扫描过。第 3 步请扫描另外两张钱包卡中的任意一张。',
      ),
      (
        WalletSetupStep.rotateCardOne,
        WalletSetupIssue.cardNotPending,
        '这张卡已在第 3 步完成更新。第 4 步请扫描另外两张尚未更新的钱包卡中的任意一张。',
      ),
      (
        WalletSetupStep.rotateCardTwo,
        WalletSetupIssue.cardNotPending,
        '这张卡已经完成更新。最后一步请扫描唯一一张尚未更新的钱包卡。',
      ),
    ];

    for (final stepCase in cases) {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RecoverWalletScreen(
            state: WalletSetupState(
              kind: WalletSetupKind.recovery,
              step: stepCase.$1,
            ),
            replacesLostCard: false,
            onBack: () {},
            onConfirmPin: (_) async {},
            onScan: (_) async {},
            onCancelScan: () async {},
            onComplete: () {},
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RecoverWalletScreen(
            state: WalletSetupState(
              kind: WalletSetupKind.recovery,
              step: stepCase.$1,
              issue: stepCase.$2,
            ),
            replacesLostCard: false,
            onBack: () {},
            onConfirmPin: (_) async {},
            onScan: (_) async {},
            onCancelScan: () async {},
            onComplete: () {},
          ),
        ),
      );
      await tester.pump();

      expect(find.text(stepCase.$3), findsOneWidget);
      expect(find.byKey(const Key('wallet_top_tip')), findsOneWidget);
      expect(find.text('请更换另一张卡重试'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 200));
    }
  });
}

Widget _app(
  Widget child, {
  Locale locale = const Locale('en'),
  double scale = 1,
  double keyboard = 0,
}) => MaterialApp(
  locale: locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      textScaler: TextScaler.linear(scale),
      viewInsets: EdgeInsets.only(bottom: keyboard),
      disableAnimations: true,
    ),
    child: child!,
  ),
  home: child,
);

RecoverWalletScreen _screen(
  WalletSetupState state, {
  bool replacesLostCard = false,
}) => RecoverWalletScreen(
  state: state,
  replacesLostCard: replacesLostCard,
  onBack: () {},
  onConfirmPin: (_) async {},
  onScan: (_) async {},
  onCancelScan: () async {},
  onComplete: () {},
);

class _RecoveryTestTheme extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.light;
  void choose(AppThemeChoice choice) => state = choice;
}
