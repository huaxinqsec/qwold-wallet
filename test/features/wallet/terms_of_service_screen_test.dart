import 'dart:async';

import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/wallet/presentation/terms_of_service_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

void main() {
  late _WebPlatform platform;
  setUp(() {
    platform = _WebPlatform();
    WebViewPlatform.instance = platform;
  });

  Future<void> open(
    WidgetTester tester, {
    bool largeText = false,
    bool privacy = false,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appThemeProvider.overrideWith(_TestThemeController.new)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(largeText ? 2 : 1),
              disableAnimations: largeText,
            ),
            child: child!,
          ),
          home: privacy
              ? const TermsOfServiceScreen.privacy()
              : const TermsOfServiceScreen(),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('privacy mode loads privacy policy with its own title', (
    tester,
  ) async {
    await open(tester, privacy: true);
    expect(platform.controller.url.toString(), privacyPolicyUrl);
    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(find.text('Loading privacy policy'), findsOneWidget);
    platform.delegate.finished(privacyPolicyUrl);
    await tester.pumpAndSettle();
    expect(find.text('Loading privacy policy'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('updates document theme without reloading official terms', (
    tester,
  ) async {
    await open(tester);
    platform.delegate.finished(termsOfServiceUrl);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TermsOfServiceScreen)),
    );
    for (final choice in [AppThemeChoice.light, AppThemeChoice.dark]) {
      (container.read(appThemeProvider.notifier) as _TestThemeController)
          .setChoice(choice);
      await tester.pumpAndSettle();
      final light = choice == AppThemeChoice.light;
      expect(
        platform.controller.background,
        light ? const Color(0xFFF4F4F4) : const Color(0xFF0B0B0B),
      );
      expect(
        platform.controller.script,
        contains(light ? 'color-scheme: light' : 'color-scheme: dark'),
      );
      expect(
        platform.controller.script,
        contains(light ? '#000000' : '#A4A4A4'),
      );
      expect(platform.controller.loads, 1);
      expect(find.text('Loading terms of service'), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets('shows the document only after dark styling completes', (
    tester,
  ) async {
    await open(tester);
    expect(platform.controller.background, const Color(0xFF0B0B0B));
    expect(platform.controller.url.toString(), termsOfServiceUrl);
    expect(find.text('Loading terms of service'), findsOneWidget);
    final styling = Completer<void>();
    platform.controller.styling = styling;
    platform.delegate.finished(termsOfServiceUrl);
    await tester.pump();
    expect(find.text('Loading terms of service'), findsOneWidget);
    expect(platform.controller.script, contains('#A4A4A4'));
    styling.complete();
    await tester.pumpAndSettle();
    expect(find.text('Loading terms of service'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('main document failure stays visible after finish and retries', (
    tester,
  ) async {
    await open(tester);
    platform.delegate.error(
      const WebResourceError(
        errorCode: -2,
        description: 'offline',
        isForMainFrame: true,
      ),
    );
    platform.delegate.finished(termsOfServiceUrl);
    await tester.pumpAndSettle();
    expect(find.text('Unable to load the terms'), findsOneWidget);
    await tester.tap(find.byKey(const Key('termsRetryButton')));
    await tester.pumpAndSettle();
    expect(platform.controller.loads, 2);
    expect(find.text('Loading terms of service'), findsOneWidget);
    platform.delegate.finished(termsOfServiceUrl);
    await tester.pumpAndSettle();
    expect(find.text('Unable to load the terms'), findsNothing);
  });

  testWidgets('subresource failure does not hide readable terms', (
    tester,
  ) async {
    await open(tester);
    platform.delegate.error(
      const WebResourceError(
        errorCode: -2,
        description: 'image',
        isForMainFrame: false,
      ),
    );
    platform.delegate.finished(termsOfServiceUrl);
    await tester.pumpAndSettle();
    expect(find.text('Unable to load the terms'), findsNothing);
    expect(find.text('Loading terms of service'), findsNothing);
  });

  testWidgets('a stalled document offers retry instead of loading forever', (
    tester,
  ) async {
    await open(tester);
    await tester.pump(const Duration(seconds: 31));
    expect(find.byKey(const Key('termsRetryButton')), findsOneWidget);
    platform.delegate.finished(termsOfServiceUrl);
    await tester.pumpAndSettle();
    expect(find.text('Unable to load the terms'), findsOneWidget);
  });

  testWidgets('narrow reader supports large text and reduced motion', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await open(tester, largeText: true);
    platform.delegate.finished(termsOfServiceUrl);
    await tester.pumpAndSettle();
    expect(platform.controller.script, contains('font-size: 32.0px'));
    expect(platform.controller.script, contains('scroll-behavior: auto'));
    expect(tester.takeException(), isNull);
    platform.delegate.error(
      const WebResourceError(
        errorCode: -2,
        description: 'offline',
        isForMainFrame: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('termsRetryButton')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _WebPlatform extends WebViewPlatform {
  late _Controller controller;
  late _Delegate delegate;
  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => controller = _Controller(params);
  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => delegate = _Delegate(params);
  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _WebWidget(params);
}

class _Controller extends PlatformWebViewController {
  _Controller(super.params) : super.implementation();
  Color? background;
  Uri? url;
  int loads = 0;
  String script = '';
  Completer<void>? styling;
  @override
  Future<void> setBackgroundColor(Color color) async {
    background = color;
  }

  @override
  Future<void> setJavaScriptMode(JavaScriptMode mode) async {}
  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {}
  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    url = params.uri;
    loads++;
  }

  @override
  Future<void> runJavaScript(String javaScript) async {
    script = javaScript;
    await styling?.future;
  }
}

class _Delegate extends PlatformNavigationDelegate {
  _Delegate(super.params) : super.implementation();
  late void Function(String) finished;
  late void Function(WebResourceError) error;
  @override
  Future<void> setOnPageStarted(void Function(String) callback) async {}
  @override
  Future<void> setOnPageFinished(void Function(String) callback) async {
    finished = callback;
  }

  @override
  Future<void> setOnProgress(void Function(int) callback) async {}
  @override
  Future<void> setOnWebResourceError(
    void Function(WebResourceError) callback,
  ) async {
    error = callback;
  }

  @override
  Future<void> setOnHttpError(
    void Function(HttpResponseError) callback,
  ) async {}
}

class _WebWidget extends PlatformWebViewWidget {
  _WebWidget(super.params) : super.implementation();
  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

class _TestThemeController extends AppThemeController {
  void setChoice(AppThemeChoice choice) => state = choice;
}
