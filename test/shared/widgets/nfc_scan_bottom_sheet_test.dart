import 'dart:async';

import 'package:qwold/core/nfc/platform/method_channel_wallet_nfc.dart';
import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/nfc_scan_bottom_sheet.dart';
import 'package:qwold/shared/widgets/nfc_scan_visual.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const nfcChannel = MethodChannel('com.huaxin.wallet.qwold/nfc');
  final invokedMethods = <String>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(nfcChannel, (call) async {
        invokedMethods.add(call.method);
        return switch (call.method) {
          'isAvailable' || 'isEnabled' => true,
          _ => null,
        };
      });

  testWidgets('disabled NFC retries show a tip and reopen Android settings', (
    tester,
  ) async {
    var operationStarts = 0;
    var settingsRequests = 0;
    var nfcEnabled = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(nfcChannel, (call) async {
          return switch (call.method) {
            'isAvailable' => true,
            'isEnabled' => nfcEnabled,
            'openNfcSettings' => settingsRequests++,
            _ => null,
          };
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(nfcChannel, (call) async {
            invokedMethods.add(call.method);
            return switch (call.method) {
              'isAvailable' || 'isEnabled' => true,
              _ => null,
            };
          });
    });

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showNfcScanBottomSheet(
                context: context,
                title: 'Ready to Scan',
                hint: 'Hold the card',
                cancelLabel: 'Cancel',
                operation: (_) async => operationStarts++,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    expect(find.text('请开启 NFC 后重试。'), findsOneWidget);
    expect(find.byKey(const Key('nfcScanSheet')), findsNothing);
    expect(operationStarts, 0);
    await tester.pump(const Duration(milliseconds: 1499));
    expect(settingsRequests, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(settingsRequests, 1);

    await tester.tap(find.text('Open'));
    await tester.pump();
    expect(find.text('请开启 NFC 后重试。'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(settingsRequests, 2);
    expect(operationStarts, 0);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 200));

    nfcEnabled = true;
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(operationStarts, 1);
    expect(settingsRequests, 2);
  });

  testWidgets('uses only the native NFC prompt on iOS', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      var operationStarted = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showNfcScanBottomSheet(
                  context: context,
                  title: 'Ready to Scan',
                  hint: 'Hold the card',
                  cancelLabel: 'Cancel',
                  operation: (_) async {
                    operationStarted = true;
                  },
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();

      expect(operationStarted, isTrue);
      expect(find.byKey(const Key('nfcScanSheet')), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('shows and removes the iOS processing overlay on success', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final operationCompleter = Completer<void>();
    late void Function() cardDetected;
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showNfcScanBottomSheet(
                  context: context,
                  title: 'Ready to Scan',
                  hint: 'Hold the card',
                  cancelLabel: 'Cancel',
                  showIosProcessingOverlay: true,
                  operation: (onCardDetected) {
                    cardDetected = onCardDetected;
                    return operationCompleter.future;
                  },
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      expect(find.byKey(const Key('iosNfcProcessingOverlay')), findsNothing);

      cardDetected();
      await tester.pump();
      expect(invokedMethods, contains('showProcessingOverlay'));

      operationCompleter.complete();
      await tester.pump();
      expect(invokedMethods, contains('hideProcessingOverlay'));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('removes the iOS processing overlay on failure', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final operationCompleter = Completer<void>();
    late void Function() cardDetected;
    Object? receivedError;
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  try {
                    await showNfcScanBottomSheet(
                      context: context,
                      title: 'Ready to Scan',
                      hint: 'Hold the card',
                      cancelLabel: 'Cancel',
                      showIosProcessingOverlay: true,
                      operation: (onCardDetected) {
                        cardDetected = onCardDetected;
                        return operationCompleter.future;
                      },
                    );
                  } catch (error) {
                    receivedError = error;
                  }
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      cardDetected();
      await tester.pump();
      expect(invokedMethods, contains('showProcessingOverlay'));

      operationCompleter.completeError(StateError('card rejected'));
      await tester.pump();
      expect(invokedMethods, contains('hideProcessingOverlay'));
      expect(receivedError, isA<StateError>());
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('returns the NFC operation error after closing the sheet', (
    tester,
  ) async {
    Object? receivedError;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                try {
                  await showNfcScanBottomSheet(
                    context: context,
                    title: 'Ready to Scan',
                    hint: 'Hold the card',
                    cancelLabel: 'Cancel',
                    operation: (_) async => throw StateError('card rejected'),
                  );
                } catch (error) {
                  receivedError = error;
                }
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('nfcScanSheet')), findsNothing);
    expect(receivedError, isA<StateError>());
  });

  for (final outcome in ['success', 'handled failure', 'thrown failure']) {
    testWidgets('loading completion handles $outcome', (tester) async {
      final completion = Completer<void>();
      late VoidCallback detected;
      Object? receivedError;
      var closed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  try {
                    await showNfcScanBottomSheet(
                      context: context,
                      title: 'Scan',
                      hint: 'Hold the card',
                      cancelLabel: 'Cancel',
                      operationSucceeded: () => outcome == 'success',
                      operation: (onDetected) {
                        detected = onDetected;
                        return completion.future;
                      },
                    );
                  } catch (error) {
                    receivedError = error;
                  }
                  closed = true;
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      detected();
      await tester.pump();
      expect(find.byKey(const Key('nfcScanLoadingIndicator')), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(NfcScanVisual), findsNothing);
      expect(find.byKey(const Key('cancelNfcScanButton')), findsNothing);
      if (outcome == 'thrown failure') {
        completion.completeError(StateError('read failed'));
      } else {
        completion.complete();
      }
      await tester.pump();
      if (outcome == 'success') {
        expect(find.byKey(const Key('nfcScanLoadingIndicator')), findsNothing);
        expect(
          find.byKey(const Key('nfcScanSuccessIndicator')),
          findsOneWidget,
        );
        expect(closed, isFalse);
        await tester.pump(const Duration(milliseconds: 450));
        expect(
          find.byKey(const Key('nfcScanSuccessIndicator')),
          findsOneWidget,
        );
        await tester.pump(const Duration(milliseconds: 450));
      } else {
        expect(find.byKey(const Key('nfcScanSuccessIndicator')), findsNothing);
      }
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nfcScanSheet')), findsNothing);
      expect(closed, isTrue);
      expect(
        receivedError,
        outcome == 'thrown failure' ? isA<StateError>() : isNull,
      );
    });
  }

  testWidgets('cancel button uses the monochrome scan panel style', (
    tester,
  ) async {
    final operationCompleter = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showNfcScanBottomSheet(
                  context: context,
                  title: 'Ready to Scan',
                  hint: 'Hold the card',
                  cancelLabel: 'Cancel',
                  operation: (_) => operationCompleter.future,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump();

    final button = find.byKey(const Key('cancelNfcScanButton'));
    expect(button, findsOneWidget);
    expect(tester.getSize(button).height, 48);
    expect(find.text('Cancel'), findsOneWidget);
    expect(
      find.descendant(of: button, matching: find.byType(InkWell)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: button, matching: find.byType(DecoratedBox)),
      findsOneWidget,
    );
  });

  testWidgets('cancel stops a pending native session and permits retry', (
    tester,
  ) async {
    final platform = MethodChannelWalletNfc();
    Completer<Object?>? pendingSession;
    var stops = 0;
    var signingStarts = 0;
    var finished = 0;
    Object? receivedError;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(nfcChannel, (call) async {
          switch (call.method) {
            case 'isAvailable':
            case 'isEnabled':
              return true;
            case 'startSession':
              pendingSession = Completer<Object?>();
              return pendingSession!.future;
            case 'stopSession':
              stops++;
              if (pendingSession?.isCompleted == false) {
                pendingSession!.completeError(
                  PlatformException(code: 'NFC_CANCELLED'),
                );
              }
              return null;
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(nfcChannel, (call) async {
            invokedMethods.add(call.method);
            return switch (call.method) {
              'isAvailable' || 'isEnabled' => true,
              _ => null,
            };
          });
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                try {
                  await showNfcScanBottomSheet(
                    context: context,
                    title: 'Tap a card to sign',
                    hint: 'Hold the card',
                    cancelLabel: 'Cancel',
                    onCancel: () => platform.stopSession(),
                    operation: (detected) async {
                      try {
                        await platform.startSession();
                        detected();
                        signingStarts++;
                      } finally {
                        await platform.stopSession();
                      }
                    },
                  );
                } catch (error) {
                  receivedError = error;
                } finally {
                  finished++;
                }
              },
              child: const Text('Confirm & sign'),
            ),
          ),
        ),
      ),
    );

    for (var attempt = 1; attempt <= 2; attempt++) {
      await tester.tap(find.text('Confirm & sign'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(platform.sessionState, NfcSessionState.waitingForCard);
      await tester.tap(find.byKey(const Key('cancelNfcScanButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('nfcScanSheet')), findsNothing);
      expect(find.text('Confirm & sign'), findsOneWidget);
      expect(isWalletNfcUserCancellation(receivedError), isTrue);
      expect(platform.sessionState, NfcSessionState.closed);
      expect(finished, attempt);
      expect(stops, attempt * 2);
      expect(signingStarts, 0);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('cancel waits for the NFC operation to finish', (tester) async {
    final operationCompleter = Completer<void>();
    var cancelled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showNfcScanBottomSheet(
                  context: context,
                  title: 'Ready to Scan',
                  hint: 'Hold the card',
                  cancelLabel: 'Cancel',
                  onCancel: () async {
                    cancelled = true;
                    operationCompleter.complete();
                  },
                  operation: (_) => operationCompleter.future,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump();
    final cancelButton = tester.widget<InkWell>(
      find.descendant(
        of: find.byKey(const Key('cancelNfcScanButton')),
        matching: find.byType(InkWell),
      ),
    );
    cancelButton.onTap!();
    await tester.pump();

    expect(cancelled, isTrue);
    expect(find.byKey(const Key('nfcScanSheet')), findsNothing);
  });

  testWidgets('cancel closes only the NFC sheet', (tester) async {
    final operationCompleter = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (context) => Scaffold(
                    body: Column(
                      children: [
                        const Text('Reset card page'),
                        ElevatedButton(
                          onPressed: () => showNfcScanBottomSheet(
                            context: context,
                            title: 'Reset Wallet Card',
                            hint: 'Hold the card',
                            cancelLabel: 'Cancel',
                            onCancel: () async {
                              operationCompleter.complete();
                            },
                            operation: (_) => operationCompleter.future,
                          ),
                          child: const Text('Open scan'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              child: const Text('Settings page'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Settings page'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open scan'));
    await tester.pump();
    await tester.pump();

    final cancelButton = tester.widget<InkWell>(
      find.descendant(
        of: find.byKey(const Key('cancelNfcScanButton')),
        matching: find.byType(InkWell),
      ),
    );
    cancelButton.onTap!();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('nfcScanSheet')), findsNothing);
    expect(find.text('Reset card page'), findsOneWidget);
    expect(find.text('Settings page'), findsNothing);
  });
  for (final locale in [
    const Locale('en'),
    const Locale('zh'),
    const Locale('zh', 'TW'),
  ]) {
    testWidgets(
      'compact scan panel fits small screens and large text in $locale',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 568));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final pending = Completer<void>();
        late VoidCallback detected;
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: const EdgeInsets.only(top: 24, bottom: 24),
                textScaler: TextScaler.linear(1.8),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showNfcScanBottomSheet(
                    context: context,
                    title: AppLocalizations.of(context).nfcScanSheetTitle,
                    hint: 'Repeated step and long explanation should be absent',
                    cancelLabel: AppLocalizations.of(context)
                        .nfcScanSheetCancel,
                    operation: (onDetected) {
                      detected = onDetected;
                      return pending.future;
                    },
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('nfcScanSheetHint')), findsNothing);
        expect(
          find.text('Repeated step and long explanation should be absent'),
          findsNothing,
        );
        expect(find.byType(NfcScanVisual), findsOneWidget);
        final sheet = tester.widget<Container>(
          find.byKey(const Key('nfcScanSheet')),
        );
        expect(
          (sheet.decoration! as BoxDecoration).color,
          const Color(0xFF181818),
        );
        final cancel = tester.getRect(
          find.byKey(const Key('cancelNfcScanButton')),
        );
        expect(cancel.bottom, lessThanOrEqualTo(568 - 24));
        expect(cancel.height, closeTo(48, .001));
        final height = tester
            .getSize(find.byKey(const Key('nfcScanSheet')))
            .height;
        final scrollable = tester.state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const Key('nfcScanSheet')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(scrollable.position.maxScrollExtent, 0);
        detected();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('cancelNfcScanButton')), findsNothing);
        expect(
          find.byKey(const Key('nfcScanLoadingIndicator')),
          findsOneWidget,
        );
        expect(
          tester.getSize(find.byKey(const Key('nfcScanSheet'))).height,
          height,
        );
        expect(find.byType(NfcScanVisual), findsNothing);
        final loading = tester.widget<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator),
        );
        expect(loading.value, .25);
        expect(
          find.text(switch (locale.countryCode) {
            'TW' => '請保持貼卡',
            _ when locale.languageCode == 'zh' => '请保持贴卡',
            _ => 'Keep card in place',
          }),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        pending.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 900));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('nfcScanSheet')), findsNothing);
      },
    );
  }
}
