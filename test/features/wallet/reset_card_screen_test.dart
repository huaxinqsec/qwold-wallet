import 'dart:async';

import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:qwold/features/wallet/presentation/reset_card_screen.dart';
import 'package:qwold/features/wallet/presentation/reset_card_success_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/plaintext_secure_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.huaxin.wallet.qwold/nfc'),
          (call) async => true,
        );
  });

  for (final target in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      'ready card reset follows live theme through confirmation PIN and result on $target',
      (tester) async {
        debugDefaultTargetPlatformOverride = target;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        tester.view.physicalSize = const Size(430, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final platform = _ResetNfcPlatform(walletState: 2);
        final container = ProviderContainer(
          overrides: [
            appThemeProvider.overrideWith(_ResetThemeController.new),
            walletNfcPlatformProvider.overrideWithValue(platform),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ResetCardScreen(
                          cardClientFactory: plaintextCardClient,
                        ),
                      ),
                    ),
                    child: const Text('Settings home'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Settings home'));
        await tester.pumpAndSettle();
        final controller =
            container.read(appThemeProvider.notifier) as _ResetThemeController;
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold).last).backgroundColor,
          const Color(0xFFF4F4F4),
        );
        await tester.tap(find.byKey(const Key('resetCardActionButton')));
        await tester.pumpAndSettle();
        for (final choice in [AppThemeChoice.dark, AppThemeChoice.light]) {
          controller.choose(choice);
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<AlertDialog>(find.byType(AlertDialog))
                .backgroundColor,
            choice == AppThemeChoice.light
                ? Colors.white
                : const Color(0xFF181818),
          );
          expect(platform.instructions, isEmpty);
        }
        await tester.tap(find.byKey(const Key('resetCardConfirmButton')));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byKey(const Key('cardPinField')), findsOneWidget);
        expect(platform.instructions, isNot(contains(0x50)));
        await tester.enterText(find.byType(TextField), 'Abc123!');
        for (final choice in [AppThemeChoice.dark, AppThemeChoice.light]) {
          controller.choose(choice);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          final field = tester.widget<TextField>(find.byType(TextField));
          expect(field.controller!.text, 'Abc123!');
          expect(field.obscureText, isTrue);
          expect(field.enableIMEPersonalizedLearning, isFalse);
          expect(
            field.decoration!.fillColor,
            choice == AppThemeChoice.light
                ? Colors.white
                : const Color(0xFF181818),
          );
        }
        await tester.tap(find.byKey(const Key('confirmPinButton')));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(find.byType(ResetCardSuccessScreen), findsOneWidget);
        expect(platform.instructions.where((i) => i == 0x40).length, 1);
        expect(platform.instructions.where((i) => i == 0x22).length, 1);
        expect(platform.instructions.where((i) => i == 0x50).length, 1);
        expect(
          platform.instructions.indexOf(0x22),
          lessThan(platform.instructions.indexOf(0x50)),
        );
        expect(platform.stopSuccessful, isTrue);
        for (final choice in [AppThemeChoice.dark, AppThemeChoice.light]) {
          controller.choose(choice);
          await tester.pumpAndSettle();
          final light = choice == AppThemeChoice.light;
          expect(
            tester.widget<Scaffold>(find.byType(Scaffold).last).backgroundColor,
            light ? const Color(0xFFF4F4F4) : const Color(0xFF0B0B0B),
          );
          final style = tester
              .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
                find
                    .descendant(
                      of: find.byType(ResetCardSuccessScreen),
                      matching: find.byType(
                        AnnotatedRegion<SystemUiOverlayStyle>,
                      ),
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
        }
        await tester.tap(find.byKey(const Key('resetCardSuccessBackButton')));
        await tester.pumpAndSettle();
        expect(find.text('Settings home'), findsOneWidget);
        expect(find.byType(ResetCardScreen), findsNothing);
        expect(tester.takeException(), isNull);
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }

  for (final scenario in ['blank', 'wrong pin']) {
    testWidgets('light reset handles $scenario without erasing a card', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(430, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final platform = _ResetNfcPlatform(
        walletState: scenario == 'blank' ? 0 : 2,
        rejectPin: true,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appThemeProvider.overrideWith(_ResetThemeController.new),
            walletNfcPlatformProvider.overrideWithValue(platform),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: ResetCardScreen(cardClientFactory: plaintextCardClient),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('resetCardActionButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('resetCardConfirmButton')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 500));
      if (scenario == 'blank') {
        expect(find.text('Card is already blank'), findsOneWidget);
        expect(
          tester.widget<AlertDialog>(find.byType(AlertDialog)).backgroundColor,
          Colors.white,
        );
        await tester.tap(find.byKey(const Key('resetCardAlreadyEmptyConfirm')));
      } else {
        await tester.enterText(find.byType(TextField), 'Wrong123');
        await tester.pump();
        await tester.tap(find.byKey(const Key('confirmPinButton')));
      }
      await tester.pumpAndSettle();
      expect(platform.instructions, isNot(contains(0x50)));
      expect(find.byType(ResetCardSuccessScreen), findsNothing);
      if (scenario != 'blank') {
        expect(
          find.text('Failed to reset the card. Please try again.'),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('shows reset description and opens confirm dialog', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: ResetCardScreen())),
    );

    expect(find.text('重置钱包卡'), findsOneWidget);
    expect(find.text('清除卡片数据，恢复为空白卡。'), findsOneWidget);
    expect(find.text('重置为未创建状态'), findsOneWidget);

    await tester.tap(find.byKey(const Key('resetCardActionButton')));
    await tester.pumpAndSettle();

    expect(find.text('确认重置这张钱包卡？'), findsOneWidget);
    expect(find.textContaining('永久擦除'), findsOneWidget);

    await tester.tap(find.byType(TextButton).first);
    await tester.pumpAndSettle();

    expect(find.text('确认重置这张钱包卡？'), findsNothing);
  });

  testWidgets('NFC timeout closes scan without showing failure tip', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          walletNfcPlatformProvider.overrideWithValue(_TimeoutNfcPlatform()),
        ],
        child: MaterialApp(
          home: ResetCardScreen(cardClientFactory: plaintextCardClient),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('resetCardActionButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('resetCardConfirmButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const Key('nfcScanSheet')), findsNothing);
    expect(find.text('重置钱包卡'), findsOneWidget);
    expect(find.text('卡片重置失败，请重试。'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('iOS NFC cancellation does not show reset failure tip', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            walletNfcPlatformProvider.overrideWithValue(
              _CancelledNfcPlatform(),
            ),
          ],
          child: const MaterialApp(home: ResetCardScreen()),
        ),
      );

      await tester.tap(find.byKey(const Key('resetCardActionButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('resetCardConfirmButton')));
      await tester.pumpAndSettle();

      expect(find.text('卡片重置失败，请重试。'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('重置钱包卡'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('cancelling Android NFC scan does not show reset failure tip', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final platform = _CancelOnStopNfcPlatform();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [walletNfcPlatformProvider.overrideWithValue(platform)],
        child: MaterialApp(
          home: ResetCardScreen(cardClientFactory: plaintextCardClient),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('resetCardActionButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('resetCardConfirmButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const Key('nfcScanSheet')), findsOneWidget);
    await tester.tap(find.byKey(const Key('cancelNfcScanButton')));
    await tester.pumpAndSettle();

    expect(platform.stopped, isTrue);
    expect(find.byKey(const Key('nfcScanSheet')), findsNothing);
    expect(find.text('卡片重置失败，请重试。'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('successful reset closes NFC session as successful', (
    tester,
  ) async {
    final platform = _ResetNfcPlatform();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [walletNfcPlatformProvider.overrideWithValue(platform)],
        child: MaterialApp(
          home: ResetCardScreen(cardClientFactory: plaintextCardClient),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('resetCardActionButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('resetCardConfirmButton')));
    await tester.pumpAndSettle();

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(platform.stopSuccessful, isTrue);
    expect(find.text('卡片已重置为空白卡。'), findsOneWidget);
  });
}

class _ResetNfcPlatform implements WalletNfcPlatform {
  _ResetNfcPlatform({this.walletState = 1, this.rejectPin = false});
  final int walletState;
  final bool rejectPin;
  final instructions = <int>[];
  bool? stopSuccessful;

  @override
  NfcSessionState get sessionState => NfcSessionState.connected;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<bool> isEnabled() async => true;

  @override
  Future<NfcCardSession> startSession({Duration? timeout}) async =>
      const NfcCardSession(
        identifier: 'RESET-CARD',
        maxTransceiveLength: 261,
        extendedLengthSupported: false,
      );

  @override
  Future<void> stopSession({
    bool successful = false,
    NfcSuccessMessage successMessage = NfcSuccessMessage.readWrite,
    String? failureReason,
  }) async {
    stopSuccessful = successful;
  }

  @override
  Future<Uint8List> transceive(Uint8List command) async {
    instructions.add(command[1]);
    if (command[1] == 0x22 && rejectPin) {
      return Uint8List.fromList([0x63, 0xc4]);
    }
    final data = switch (command[1]) {
      0xa4 => const <int>[],
      0x10 => const <int>[0x11, 32, 32, 0x60, 0, 0, 0, 1],
      0x70 => <int>[command[2]],
      0x40 => <int>[
        0x11,
        1,
        walletState,
        0,
        1,
        0,
        0,
        0,
        0,
        0,
        0,
        1,
        1,
        20,
        1,
        0,
        1,
        0,
        0,
        0,
        0,
      ],
      0x22 => const <int>[],
      0x20 => const <int>[1, 1, 5, 0, 0, 1],
      0x50 => const <int>[],
      _ => throw StateError('Unexpected instruction ${command[1]}'),
    };
    return Uint8List.fromList([...data, 0x90, 0x00]);
  }
}

class _TimeoutNfcPlatform implements WalletNfcPlatform {
  @override
  NfcSessionState get sessionState => NfcSessionState.idle;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<bool> isEnabled() async => true;

  @override
  Future<NfcCardSession> startSession({Duration? timeout}) async {
    throw PlatformException(code: 'NFC_TIMEOUT');
  }

  @override
  Future<void> stopSession({
    bool successful = false,
    NfcSuccessMessage successMessage = NfcSuccessMessage.readWrite,
    String? failureReason,
  }) async {}

  @override
  Future<Uint8List> transceive(Uint8List command) {
    throw UnimplementedError();
  }
}

class _CancelOnStopNfcPlatform implements WalletNfcPlatform {
  final Completer<NfcCardSession> _session = Completer<NfcCardSession>();
  bool stopped = false;

  @override
  NfcSessionState get sessionState => NfcSessionState.waitingForCard;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<bool> isEnabled() async => true;

  @override
  Future<NfcCardSession> startSession({Duration? timeout}) => _session.future;

  @override
  Future<void> stopSession({
    bool successful = false,
    NfcSuccessMessage successMessage = NfcSuccessMessage.readWrite,
    String? failureReason,
  }) async {
    stopped = true;
    if (!_session.isCompleted) {
      _session.completeError(PlatformException(code: 'NFC_CANCELLED'));
    }
  }

  @override
  Future<Uint8List> transceive(Uint8List command) {
    throw UnimplementedError();
  }
}

class _CancelledNfcPlatform implements WalletNfcPlatform {
  @override
  NfcSessionState get sessionState => NfcSessionState.idle;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<bool> isEnabled() async => true;

  @override
  Future<NfcCardSession> startSession({Duration? timeout}) async {
    throw PlatformException(code: 'NFC_CANCELLED');
  }

  @override
  Future<void> stopSession({
    bool successful = false,
    NfcSuccessMessage successMessage = NfcSuccessMessage.readWrite,
    String? failureReason,
  }) async {}

  @override
  Future<Uint8List> transceive(Uint8List command) {
    throw UnimplementedError();
  }
}

class _ResetThemeController extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.light;
  void choose(AppThemeChoice choice) => state = choice;
}
