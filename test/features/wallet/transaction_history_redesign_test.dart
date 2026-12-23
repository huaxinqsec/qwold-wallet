import 'dart:async';

import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/wallet/data/transaction_history_repository.dart';
import 'package:qwold/features/wallet/presentation/transaction_history_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final light in [false, true]) {
      testWidgets(
        'dates pin, replace and restore on ${platform.name}, light=$light',
        (tester) async {
          debugDefaultTargetPlatformOverride = platform;
          addTearDown(() => debugDefaultTargetPlatformOverride = null);
          final repo = _Repository(
            (_, _) async => [
              for (var day = 0; day < 3; day++)
                for (var row = 0; row < 6; row++)
                  _record('${day * 1440 + row}'),
            ],
          );
          await tester.pumpWidget(_app(repo, light: light, scale: 1.8));
          await tester.pumpAndSettle();
          Finder header(int day) => find.byKey(
            ValueKey(
              'historyDate-${DateTime(2026, 10, day).toIso8601String()}',
            ),
          );
          final scroll = tester
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position;
          final top = tester
              .getTopLeft(find.byKey(const Key('historyRecordList')))
              .dy;
          scroll.jumpTo(180);
          await tester.pumpAndSettle();
          expect(tester.getTopLeft(header(15)).dy, closeTo(top, .01));
          final firstHeight = tester.getSize(header(15)).height;
          for (
            var step = 0;
            header(14).evaluate().isEmpty && step < 20;
            step++
          ) {
            scroll.jumpTo(scroll.pixels + 80);
            await tester.pumpAndSettle();
          }
          final nextTop = tester.getTopLeft(header(14)).dy;
          final boundary = scroll.pixels + nextTop - top;
          scroll.jumpTo(boundary - firstHeight / 2);
          await tester.pumpAndSettle();
          final previousRect = tester.getRect(header(15));
          final nextRect = tester.getRect(header(14));
          expect(previousRect.top, lessThan(top));
          expect(previousRect.bottom, closeTo(nextRect.top, .01));
          scroll.jumpTo(boundary + 120);
          await tester.pumpAndSettle();
          expect(tester.getTopLeft(header(14)).dy, closeTo(top, .01));
          expect(
            tester.widget<ColoredBox>(header(14)).color,
            light ? const Color(0xFFF4F4F4) : const Color(0xFF0B0B0B),
          );
          scroll.jumpTo(180);
          await tester.pumpAndSettle();
          expect(tester.getTopLeft(header(15)).dy, closeTo(top, .01));
          scroll.jumpTo(0);
          await tester.pumpAndSettle();
          await tester.drag(
            find.byKey(const Key('historyRecordList')),
            const Offset(0, 300),
          );
          await tester.pumpAndSettle();
          expect(repo.starts, [0, 0]);
          expect(tester.getTopLeft(header(15)).dy, closeTo(top, .01));
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          debugDefaultTargetPlatformOverride = null;
        },
      );
    }

    testWidgets(
      'light history and details keep records, scroll and copy state on ${platform.name}',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        String? copied;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String;
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        final repo = _Repository(
          (_, _) async => [for (var i = 0; i < 12; i++) _record('$i')],
        );
        await tester.pumpWidget(_app(repo, light: true));
        await tester.pumpAndSettle();
        final context = tester.element(find.byType(TransactionHistoryScreen));
        final container = ProviderScope.containerOf(context);
        final theme = container.read(
          appThemeProvider.notifier,
        ) as _HistoryTestThemeController;
        final title = tester.widget<Text>(find.text('Transaction History'));
        expect(title.style!.color, Colors.black);
        final size = tester.getSize(find.byType(TransactionHistoryScreen));
        await tester.scrollUntilVisible(
          find.byKey(const Key('transaction-6')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        final scroll = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        final offset = scroll.pixels;
        await tester.tap(find.byKey(const Key('transaction-6')));
        await tester.pumpAndSettle();
        Color sheetColor() =>
            (tester
                        .widget<Container>(
                          find.byKey(const Key('transactionDetailsSheet')),
                        )
                        .decoration
                    as BoxDecoration)
                .color!;
        expect(sheetColor(), Colors.white);
        await tester.ensureVisible(
          find.byKey(const Key('copyTransactionHash')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('copyTransactionHash')));
        await tester.pump();
        expect(find.text('Copied'), findsOneWidget);
        expect(copied, _record('6').txid);
        final detailScroll = tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: find.byKey(const Key('transactionDetailScroll')),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .position;
        final detailOffset = detailScroll.pixels;
        theme.choose(AppThemeChoice.dark);
        await tester.pumpAndSettle();
        expect(sheetColor(), const Color(0xFF181818));
        expect(find.text('Copied'), findsOneWidget);
        expect(detailScroll.pixels, detailOffset);
        theme.choose(AppThemeChoice.light);
        await tester.pumpAndSettle();
        expect(sheetColor(), Colors.white);
        final action = tester.widget<FilledButton>(
          find.byKey(const Key('openTransactionExplorer')),
        );
        expect(
          action.style!.backgroundColor!.resolve({}),
          const Color(0xFF000000),
        );
        expect(action.style!.foregroundColor!.resolve({}), Colors.white);
        await tester.tap(find.byKey(const Key('closeTransactionDetails')));
        await tester.pumpAndSettle();
        expect(scroll.pixels, offset);
        expect(tester.getSize(find.byType(TransactionHistoryScreen)), size);
        expect(repo.starts, [0]);
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      'explorer follows theme without reloading and preserves retry/back on ${platform.name}',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final original = WebViewPlatform.instance;
        final web = _HistoryWebPlatform();
        WebViewPlatform.instance = web;
        addTearDown(() {
          if (original != null) WebViewPlatform.instance = original;
        });
        final repo = _Repository((_, _) async => [_record('web')]);
        await tester.pumpWidget(_app(repo, light: true));
        await tester.pumpAndSettle();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(TransactionHistoryScreen)),
        );
        final theme = container.read(
          appThemeProvider.notifier,
        ) as _HistoryTestThemeController;
        await tester.tap(find.byKey(const Key('transaction-web')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('openTransactionExplorer')));
        await tester.pumpAndSettle();
        expect(web.controller.url!.host, 'etherscan.io');
        expect(web.controller.loads, 1);
        expect(web.controller.background, const Color(0xFFF4F4F4));
        web.delegate.progress(45);
        await tester.pump();
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator),
              )
              .value,
          .45,
        );
        theme.choose(AppThemeChoice.dark);
        await tester.pumpAndSettle();
        expect(web.controller.background, const Color(0xFF0B0B0B));
        expect(web.controller.loads, 1);
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator),
              )
              .value,
          .45,
        );
        theme.choose(AppThemeChoice.light);
        await tester.pumpAndSettle();
        expect(web.controller.background, const Color(0xFFF4F4F4));
        expect(web.controller.loads, 1);
        final style = tester
            .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
              find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
            )
            .map((region) => region.value)
            .where((value) => value.systemNavigationBarColor != null)
            .last;
        expect(style.statusBarIconBrightness, Brightness.dark);
        expect(style.statusBarBrightness, Brightness.light);
        expect(style.systemNavigationBarIconBrightness, Brightness.dark);
        web.delegate.error(
          const WebResourceError(
            errorCode: -2,
            description: 'network',
            isForMainFrame: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Could not load this page'), findsOneWidget);
        await tester.tap(find.text('Try again'));
        await tester.pump();
        expect(web.controller.reloads, 1);
        web.delegate.started(web.controller.url.toString());
        web.delegate.progress(100);
        await tester.pumpAndSettle();
        expect(find.text('Could not load this page'), findsNothing);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('transactionDetailsSheet')),
          findsOneWidget,
        );
        expect(repo.starts, [0]);
        await tester.tap(find.byKey(const Key('closeTransactionDetails')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('transaction-web')), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }

  testWidgets(
    'initial errors have an actionable retry and recover to an empty state',
    (tester) async {
      final repo = _Repository((start, call) async {
        if (call == 1) throw StateError('internal failure is not user copy');
        return [];
      });
      await tester.pumpWidget(_app(repo));
      await tester.pumpAndSettle();
      expect(find.text('History unavailable'), findsOneWidget);
      expect(find.textContaining('internal failure'), findsNothing);
      await tester.tap(find.byKey(const Key('historyStateRetry')));
      await tester.pumpAndSettle();
      expect(find.text('No transactions yet'), findsOneWidget);
      expect(repo.starts, [0, 0]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'date groups show direction, exact details and independent copy feedback',
    (tester) async {
      String? clipboard;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final record = _record('exact', amount: '1234567890.123456789123456789');
      await tester.pumpWidget(
        _app(
          _Repository(
            (_, _) async => [
              record,
              _record('pending', confirmed: false),
              _record('failed', success: false),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sent'), findsNWidgets(3));
      expect(find.text('Confirmed'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('Failed'), findsOneWidget);
      await tester.tap(find.byKey(const Key('transaction-exact')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('transactionDetailsSheet')), findsOneWidget);
      expect(
        tester
            .widget<SelectableText>(
              find.byKey(const Key('transactionExactAmount')),
            )
            .data,
        '-1234567890.123456789123456789 USDC',
      );
      expect(find.text('Ethereum · Mainnet'), findsOneWidget);
      expect(find.text('Total'), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('copyTransactionHash')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('copyTransactionHash')));
      await tester.pump();
      expect(clipboard, record.txid);
      expect(find.text('Copied'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('openTransactionExplorer')),
            )
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.byKey(const Key('closeTransactionDetails')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('transactionDetailsSheet')), findsNothing);
      await tester.tap(find.byKey(const Key('transaction-exact')));
      await tester.pumpAndSettle();
      expect(find.text('Copied'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'date sections distinguish received transfers and native fee details',
    (tester) async {
      final received = _record(
        'received',
        direction: 1,
        contract: false,
        symbol: 'ETH',
      );
      final sent = _record('1440', contract: false, symbol: 'ETH');
      await tester.pumpWidget(
        _app(_Repository((_, _) async => [sent, received])),
      );
      await tester.pumpAndSettle();
      expect(find.text('Received'), findsOneWidget);
      expect(find.text('+1.25 ETH'), findsOneWidget);
      final context = tester.element(find.byType(TransactionHistoryScreen));
      final labels = MaterialLocalizations.of(context);
      expect(
        find.text(labels.formatMediumDate(DateTime(2026, 10, 15))),
        findsOneWidget,
      );
      expect(
        find.text(labels.formatMediumDate(DateTime(2026, 10, 14))),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('transaction-1440')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Total'));
      await tester.pumpAndSettle();
      expect(find.text('Total'), findsOneWidget);
      expect(find.text('0.000123456789123456789 ETH'), findsOneWidget);
      expect(find.text('1.250123456789123456789 ETH'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'pagination failure preserves records and only retries when requested',
    (tester) async {
      final repo = _Repository((start, call) async {
        if (call == 1) return [for (var i = 0; i < 20; i++) _record('$i')];
        if (call == 2) throw StateError('page failure');
        return [_record('20')];
      });
      await tester.pumpWidget(_app(repo));
      await tester.pumpAndSettle();
      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(repo.starts, [0, 20]);
      expect(find.byKey(const Key('historyPageRetry')), findsOneWidget);
      scroll.jumpTo(scroll.maxScrollExtent - 1);
      await tester.pumpAndSettle();
      expect(repo.starts, [0, 20]);
      await tester.ensureVisible(find.byKey(const Key('historyPageRetry')));
      await tester.tap(find.byKey(const Key('historyPageRetry')));
      await tester.pumpAndSettle();
      expect(repo.starts, [0, 20, 20]);
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.text('All transactions shown'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failed refresh retries page zero and retains existing records', (
    tester,
  ) async {
    final repo = _Repository((start, call) async {
      if (call == 2) throw StateError('refresh failed');
      return [_record('kept')];
    });
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('refreshHistoryButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('transaction-kept')), findsOneWidget);
    expect(find.byKey(const Key('historyRefreshIssue')), findsOneWidget);
    await tester.tap(find.byKey(const Key('historyPageRetry')));
    await tester.pumpAndSettle();
    expect(repo.starts, [0, 0, 0]);
    expect(find.byKey(const Key('historyPageRetry')), findsNothing);
  });

  testWidgets(
    'an active refresh blocks duplicate refresh requests until completion',
    (tester) async {
      final pending = Completer<List<TransactionRecord>>();
      final repo = _Repository((_, _) => pending.future);
      await tester.pumpWidget(_app(repo));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('refreshHistoryButton')))
            .onPressed,
        isNull,
      );
      expect(repo.starts, [0]);
      pending.complete([_record('ready')]);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('transaction-ready')), findsOneWidget);
    },
  );

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      'list and details adapt to large text and long data on ${platform.name}',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        for (final locale in [
          const Locale('en'),
          const Locale('zh'),
          const Locale('zh', 'TW'),
        ]) {
          for (final scale in [1.0, 1.8]) {
            for (final light in [false, true]) {
              await tester.pumpWidget(const SizedBox.shrink());
              await tester.pumpAndSettle();
              final record = _record(
                'long',
                amount: '1234567890.123456789123456789',
                chain: 'Unsupported Network With A Long Name',
                symbol: 'LONGTOKEN',
              );
              await tester.pumpWidget(
                _app(
                  _Repository((_, _) async => [record]),
                  locale: locale,
                  scale: scale,
                  light: light,
                ),
              );
              await tester.pumpAndSettle();
              expect(
                tester.takeException(),
                isNull,
                reason: '$platform $locale $scale list',
              );
              final amountText = find.text(
                transactionHistoryDisplayAmount(record),
              );
              final paragraph = tester.renderObject<RenderParagraph>(
                amountText,
              );
              expect(paragraph.didExceedMaxLines, isFalse);
              final amountBox = find
                  .ancestor(of: amountText, matching: find.byType(FittedBox))
                  .first;
              final bounds = tester.getRect(amountBox);
              final paintedAmount = MatrixUtils.transformRect(
                paragraph.getTransformTo(null),
                Offset.zero & paragraph.size,
              );
              expect(
                paintedAmount.left,
                greaterThanOrEqualTo(bounds.left - .01),
                reason: '$platform $locale $scale complete amount fits',
              );
              expect(
                paintedAmount.right,
                lessThanOrEqualTo(bounds.right + .01),
                reason: '$platform $locale $scale symbol remains visible',
              );
              expect(
                paintedAmount.width,
                lessThan(paragraph.size.width),
                reason: 'Long amounts shrink to their available width',
              );
              await tester.tap(find.byKey(const Key('transaction-long')));
              await tester.pumpAndSettle();
              expect(
                tester.takeException(),
                isNull,
                reason: '$platform $locale $scale sheet',
              );
              final explorer = find.byKey(const Key('openTransactionExplorer'));
              expect(tester.getRect(explorer).bottom, lessThanOrEqualTo(640));
              expect(tester.widget<FilledButton>(explorer).onPressed, isNull);
              await tester.ensureVisible(
                find.byKey(const Key('copyTransactionHash')),
              );
              await tester.pumpAndSettle();
              expect(
                tester.takeException(),
                isNull,
                reason: '$platform $locale $scale hash',
              );
              await tester.tap(
                find.byKey(const Key('closeTransactionDetails')),
              );
              await tester.pumpAndSettle();
            }
          }
        }
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }

  test('Tron testnet explorer follows the Nile environment', () {
    expect(
      transactionExplorerUrl(
        _record('tron', chain: 'Tron', network: 'testnet'),
      ),
      contains('nile.tronscan.org'),
    );
  });
}

Widget _app(
  _Repository repo, {
  Locale locale = const Locale('en'),
  double scale = 1,
  bool light = false,
}) => ProviderScope(
  overrides: [
    appThemeProvider.overrideWith(() => _HistoryTestThemeController(light)),
    transactionHistoryRepositoryProvider.overrideWith((ref) async => repo),
  ],
  child: MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(disableAnimations: true, textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: const Scaffold(body: TransactionHistoryScreen(refreshSignal: 1)),
  ),
);

class _Repository implements TransactionHistoryRepository {
  _Repository(this.load);
  final Future<List<TransactionRecord>> Function(int start, int call) load;
  final starts = <int>[];
  @override
  Future<List<TransactionRecord>> getPage({
    required int start,
    int limit = 20,
  }) {
    starts.add(start);
    return load(start, starts.length);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

TransactionRecord _record(
  String id, {
  String amount = '1.25',
  String chain = 'Ethereum',
  String network = 'mainnet',
  String symbol = 'USDC',
  bool confirmed = true,
  bool success = true,
  int direction = 0,
  bool contract = true,
}) => TransactionRecord(
  id: id,
  chain: chain,
  network: network,
  sendAddress: '0x1111111111111111111111111111111111111111',
  toAddress: '0x2222222222222222222222222222222222222222',
  walletId: 'wallet',
  tokenName: symbol,
  symbol: symbol,
  amount: amount,
  gasFee: '0.000123456789123456789',
  totalAmount: '1.250123456789123456789',
  contractAddress: contract ? '0xcontract' : null,
  sendTime: DateTime(
    2026,
    10,
    15,
    12,
  ).subtract(Duration(minutes: int.tryParse(id) ?? 0)).millisecondsSinceEpoch,
  successed: success,
  txid: '0x${List.filled(64, 'a').join()}',
  direction: direction,
  confirmed: confirmed,
);

class _HistoryTestThemeController extends AppThemeController {
  _HistoryTestThemeController(this.light);
  final bool light;
  @override
  AppThemeChoice build() => light ? AppThemeChoice.light : AppThemeChoice.dark;
  void choose(AppThemeChoice choice) => state = choice;
}

class _HistoryWebPlatform extends WebViewPlatform {
  late _HistoryWebController controller;
  late _HistoryWebDelegate delegate;
  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => controller = _HistoryWebController(params);
  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => delegate = _HistoryWebDelegate(params);
  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _HistoryWebWidget(params);
}

class _HistoryWebController extends PlatformWebViewController {
  _HistoryWebController(super.params) : super.implementation();
  Color? background;
  Uri? url;
  int loads = 0;
  int reloads = 0;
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
  Future<void> reload() async {
    reloads++;
  }
}

class _HistoryWebDelegate extends PlatformNavigationDelegate {
  _HistoryWebDelegate(super.params) : super.implementation();
  late void Function(String) started;
  late void Function(int) progress;
  late void Function(WebResourceError) error;
  @override
  Future<void> setOnPageStarted(void Function(String) callback) async {
    started = callback;
  }

  @override
  Future<void> setOnProgress(void Function(int) callback) async {
    progress = callback;
  }

  @override
  Future<void> setOnWebResourceError(
    void Function(WebResourceError) callback,
  ) async {
    error = callback;
  }
}

class _HistoryWebWidget extends PlatformWebViewWidget {
  _HistoryWebWidget(super.params) : super.implementation();
  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
