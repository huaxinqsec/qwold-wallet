import 'dart:async';

import 'package:qwold/features/onboarding/domain/wallet_setup_flow.dart';
import 'package:qwold/features/onboarding/presentation/create_wallet_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.huaxin.wallet.qwold/nfc'),
          (_) async => true,
        );
  });

  testWidgets(
    'password errors stay in sheet; busy submit blocks dismissal and duplicates',
    (tester) async {
      final flow = WalletSetupController(WalletSetupKind.creation);
      final configured = Completer<void>();
      var attempts = 0;
      var scans = 0;
      await tester.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, refresh) => _screen(
              flow.state,
              onConfirm: (pin) async {
                attempts++;
                if (attempts == 1) {
                  throw StateError('injected configuration failure');
                }
                await configured.future;
                refresh(() => flow.confirmPin(pin, pin));
              },
              onScan: (_) async {
                scans++;
                refresh(flow.beginCardOperation);
                refresh(() => flow.cardSucceeded('card-1'));
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Abc123!');
      await tester.enterText(find.byType(TextField).last, 'different');
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('confirmPinButton')))
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField).last, 'Abc123!');
      await tester.pump();
      await tester.tap(find.byKey(const Key('confirmPinButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('creationPasswordIssue')), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        'Abc123!',
      );
      expect(scans, 0);
      await tester.tap(find.byKey(const Key('confirmPinButton')));
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('confirmPinButton')))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const Key('closeCreationPasswordSheet')),
            )
            .onPressed,
        isNull,
      );
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byKey(const Key('creationPasswordSheet')), findsOneWidget);
      expect(attempts, 2);
      configured.complete();
      await tester.pumpAndSettle();
      expect(scans, 1);
      expect(flow.state.step, WalletSetupStep.cardTwo);
      expect(find.byKey(const Key('creationPasswordSheet')), findsNothing);
      expect(find.byKey(const Key('nfcScanSheet')), findsNothing);
    },
  );

  testWidgets(
    'cancel NFC keeps the stage; failure retries without advancing a card',
    (tester) async {
      final flow = WalletSetupController(WalletSetupKind.creation)
        ..confirmPin('Abc123!', 'Abc123!');
      final pending = Completer<void>();
      var scans = 0;
      await tester.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, refresh) => _screen(
              flow.state,
              onScan: (_) async {
                scans++;
                refresh(flow.beginCardOperation);
                if (scans == 1) {
                  await pending.future;
                  refresh(flow.cardCancelled);
                } else {
                  refresh(
                    () => flow.cardFailed(WalletSetupIssue.duplicateCard),
                  );
                }
              },
              onCancel: () async => pending.complete(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('scanCardButton')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('scanCardButton')))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byKey(const Key('cancelNfcScanButton')));
      await tester.pumpAndSettle();
      expect(flow.state.step, WalletSetupStep.cardOne);
      expect(find.byKey(const Key('creationIssue')), findsNothing);
      await tester.tap(find.byKey(const Key('scanCardButton')));
      await tester.pumpAndSettle();
      expect(flow.state.step, WalletSetupStep.cardOne);
      expect(scans, 2);
      expect(find.byKey(const Key('creationIssue')), findsOneWidget);
      expect(find.text('Scan again'), findsOneWidget);
    },
  );

  testWidgets(
    'stages, errors and password keyboard fit small phones in every locale',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      for (final width in [320.0, 393.0]) {
        tester.view.physicalSize = Size(width, 740);
        for (final locale in [
          const Locale('en'),
          const Locale('zh'),
          const Locale('zh', 'TW'),
        ]) {
          for (final scale in [1.0, 1.8]) {
            for (final step in [
              WalletSetupStep.enterPin,
              WalletSetupStep.cardOne,
              WalletSetupStep.cardTwo,
              WalletSetupStep.cardThree,
              WalletSetupStep.complete,
            ]) {
              final password = step == WalletSetupStep.enterPin;
              await tester.pumpWidget(const SizedBox.shrink());
              await tester.pumpAndSettle();
              await tester.pumpWidget(
                _app(
                  _screen(
                    WalletSetupState(
                      kind: WalletSetupKind.creation,
                      step: step,
                      issue: step == WalletSetupStep.cardTwo
                          ? WalletSetupIssue.nfcCommunicationInterrupted
                          : null,
                    ),
                  ),
                  locale: locale,
                  scale: scale,
                  keyboard: password ? 260 : 0,
                ),
              );
              await tester.pumpAndSettle();
              expect(
                tester.takeException(),
                isNull,
                reason: '$width $locale $scale $step',
              );
              final action = find.byKey(
                Key(
                  password
                      ? 'confirmPinButton'
                      : step == WalletSetupStep.complete
                      ? 'creationDoneButton'
                      : 'scanCardButton',
                ),
              );
              final rect = tester.getRect(action);
              expect(
                rect.bottom,
                lessThanOrEqualTo(740 - (password ? 260 : 0)),
              );
              if (password) {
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
      disableAnimations: true,
      textScaler: TextScaler.linear(scale),
      viewInsets: EdgeInsets.only(bottom: keyboard),
    ),
    child: child!,
  ),
  home: child,
);

CreateWalletScreen _screen(
  WalletSetupState state, {
  Future<void> Function(String)? onConfirm,
  Future<void> Function(VoidCallback)? onScan,
  Future<void> Function()? onCancel,
}) => CreateWalletScreen(
  state: state,
  onBack: () {},
  onConfirmPin: onConfirm ?? (_) async {},
  onScan: onScan ?? (_) async {},
  onCancelScan: onCancel ?? () async {},
  onComplete: () {},
);
