import 'dart:async';

import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/core/data/models/wallet_chain_codes.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/wallet/data/transaction_history_repository.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/constants/wallet_refresh.dart';
import 'package:qwold/shared/formatters/crypto_value_formatter.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';

part 'transaction_history_details.dart';
part 'transaction_history_theme.dart';

const _black = Color(0xFF0B0B0B);
const _surface = Color(0xFF181818);
const _line = Color(0xFF292929);
const _white = Color(0xFFF5F5F5);
const _gray = Color(0xFFA4A4A4);

final transactionHistoryRepositoryProvider =
    FutureProvider<TransactionHistoryRepository>((ref) async {
      final walletFuture = ref.watch(activeWalletProvider.future);
      final holder = await ref.watch(walletDatabaseProvider.future);
      final wallet = await walletFuture;
      return TransactionHistoryRepository(
        database: holder.database,
        config: ref.watch(appConfigProvider),
        walletId: wallet?.id,
      );
    });

class TransactionHistoryScreen extends ConsumerStatefulWidget {
  const TransactionHistoryScreen({this.refreshSignal = 0, super.key});

  final int refreshSignal;

  @override
  ConsumerState<TransactionHistoryScreen> createState() =>
      _TransactionHistoryScreenState();
}

class _TransactionHistoryScreenState
    extends ConsumerState<TransactionHistoryScreen> {
  static const _pageSize = 20;
  static const _refreshCacheDuration = Duration(seconds: 30);
  final _refreshIndicatorKey = GlobalKey<RefreshIndicatorState>();
  final _scrollController = ScrollController();
  final List<TransactionRecord> _records = [];
  bool _refreshing = false;
  bool _programmaticRefresh = false;
  bool _loadingMore = false;
  bool _loaded = false;
  bool _hasMore = true;
  String? _error;
  bool _refreshFailed = false;
  DateTime? _lastSuccessfulRefresh;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    if (widget.refreshSignal > 0) _showRefreshIndicator();
  }

  @override
  void didUpdateWidget(covariant TransactionHistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshSignal != oldWidget.refreshSignal) {
      _showRefreshIndicator();
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.extentAfter < 240) unawaited(_loadMore());
  }

  Future<TransactionHistoryRepository> _repository() =>
      ref.read(transactionHistoryRepositoryProvider.future);

  Future<void> _refresh({bool force = false}) async {
    final lastSuccessfulRefresh = _lastSuccessfulRefresh;
    if (!force &&
        lastSuccessfulRefresh != null &&
        DateTime.now().difference(lastSuccessfulRefresh) <
            _refreshCacheDuration) {
      return;
    }
    if (_refreshing || _loadingMore) return;
    setState(() {
      _refreshing = true;
      _error = null;
    });
    try {
      final page = await (await _repository()).getPage(
        start: 0,
        limit: _pageSize,
      );
      if (!mounted) return;
      setState(() {
        _records
          ..clear()
          ..addAll(page);
        _hasMore = page.length >= _pageSize;
        _loaded = true;
        _lastSuccessfulRefresh = DateTime.now();
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _refreshFailed = true;
        });
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _onPullToRefresh() async {
    await Future.wait([
      _refresh(force: true),
      Future<void>.delayed(walletPullRefreshDuration),
    ]);
  }

  Future<void> _handleRefresh() {
    if (_programmaticRefresh) return _refresh();
    return _onPullToRefresh();
  }

  bool get _refreshCacheIsFresh {
    final lastSuccessfulRefresh = _lastSuccessfulRefresh;
    return lastSuccessfulRefresh != null &&
        DateTime.now().difference(lastSuccessfulRefresh) <
            _refreshCacheDuration;
  }

  void _showRefreshIndicator() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_refreshCacheIsFresh) return;
      final indicator = _refreshIndicatorKey.currentState;
      if (indicator == null) {
        unawaited(_refresh());
        return;
      }
      _programmaticRefresh = true;
      unawaited(
        indicator.show().whenComplete(() => _programmaticRefresh = false),
      );
    });
  }

  Future<void> _loadMore() async {
    if (_refreshing ||
        _loadingMore ||
        !_hasMore ||
        !_loaded ||
        _error != null) {
      return;
    }
    setState(() => _loadingMore = true);
    try {
      final page = await (await _repository()).getPage(
        start: _records.length,
        limit: _pageSize,
      );
      if (!mounted) return;
      setState(() {
        _records.addAll(page);
        _hasMore = page.length >= _pageSize;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _refreshFailed = false;
        });
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _requestRefresh() async {
    final indicator = _refreshIndicatorKey.currentState;
    if (indicator != null) {
      await indicator.show();
    } else {
      await _refresh(force: true);
    }
  }

  Future<void> _retry() async {
    final firstPage = !_loaded || _records.isEmpty || _refreshFailed;
    setState(() => _error = null);
    if (firstPage) {
      await _refresh(force: true);
    } else {
      await _loadMore();
    }
  }

  @override
  Widget build(BuildContext context) => _HistoryThemeScope(
    child: Builder(builder: (context) => _buildPage(context)),
  );

  Widget _buildPage(BuildContext context) => ColoredBox(
    color: _historyColor(context, _black),
    child: SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        walletText(
                          context,
                          zh: '链上足迹',
                          en: 'ON-CHAIN ACTIVITY',
                          zhTw: '鏈上足跡',
                        ),
                        style: TextStyle(
                          color: _historyColor(context, _gray),
                          fontSize: 10,
                          letterSpacing: 1.5,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        walletText(
                          context,
                          zh: '交易记录',
                          en: 'Transaction History',
                          zhTw: '交易記錄',
                        ),
                        style: TextStyle(
                          color: _historyColor(context, _white),
                          fontSize: 24,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -.5,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const Key('refreshHistoryButton'),
                  tooltip: walletText(
                    context,
                    zh: '刷新记录',
                    en: 'Refresh history',
                    zhTw: '重新整理記錄',
                  ),
                  onPressed: _refreshing || _loadingMore
                      ? null
                      : _requestRefresh,
                  style: IconButton.styleFrom(
                    backgroundColor: _historyColor(
                      context,
                      const Color(0xFF1A1A1A),
                    ),
                    foregroundColor: _historyColor(context, _white),
                    disabledForegroundColor: _historyColor(context, _gray),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: _historyColor(context, _line)),
                    ),
                  ),
                  icon: const Icon(Icons.refresh, size: 21),
                ),
              ],
            ),
          ),
          if (_error != null && _refreshFailed && _records.isNotEmpty)
            Padding(
              key: const Key('historyRefreshIssue'),
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Semantics(liveRegion: true, child: _retryNotice(context)),
            ),
          Expanded(
            child: RefreshIndicator(
              key: _refreshIndicatorKey,
              color: _historyColor(context, _gray),
              backgroundColor: _historyColor(context, _surface),
              onRefresh: _handleRefresh,
              child: _historyBody(context),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _historyBody(BuildContext context) {
    if (!_loaded || _records.isEmpty) {
      return ListView(
        key: const Key('historyStateList'),
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 48, 16, 32),
        children: [
          if (_error != null)
            _stateMessage(context, error: true)
          else if (_loaded)
            _stateMessage(context, error: false)
          else
            const _HistorySkeleton(),
        ],
      );
    }
    final records = [..._records]
      ..sort((a, b) => b.sendTime.compareTo(a.sendTime));
    final groups = <DateTime, List<TransactionRecord>>{};
    for (final record in records) {
      final date = DateUtils.dateOnly(
        DateTime.fromMillisecondsSinceEpoch(record.sendTime),
      );
      (groups[date] ??= []).add(record);
    }
    final dateStyle = TextStyle(
      color: _historyColor(context, _gray),
      fontSize: 12,
      height: 1.5,
      fontWeight: FontWeight.w500,
    );
    final headerHeight = MediaQuery.textScalerOf(context).scale(12) * 1.5 + 12;
    return _HistoryReveal(
      child: CustomScrollView(
        key: const Key('historyRecordList'),
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          for (final (index, entry) in groups.entries.indexed) ...[
            // Bound each pinned header to its own date section so the next
            // section pushes it away instead of stacking pinned headers.
            SliverMainAxisGroup(
              key: ValueKey(entry.key),
              slivers: [
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _HistoryDateHeader(
                    date: entry.key,
                    height: headerHeight,
                    style: dateStyle,
                    background: _historyColor(context, _black),
                    label: MaterialLocalizations.of(context)
                        .formatMediumDate(entry.key),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverList.builder(
                    itemCount: entry.value.length,
                    itemBuilder: (context, index) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _TransactionRow(record: entry.value[index]),
                        Divider(
                          height: 1,
                          color: _historyColor(
                            context,
                            const Color(0xFF202020),
                          ),
                          indent: 52,
                        ),
                      ],
                    ),
                  ),
                ),
                if (index < groups.length - 1)
                  const SliverToBoxAdapter(child: SizedBox(height: 28)),
              ],
            ),
          ],
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            sliver: SliverToBoxAdapter(child: _historyFooter(context)),
          ),
        ],
      ),
    );
  }

  Widget _historyFooter(BuildContext context) {
    if (_error != null && !_refreshFailed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: _retryNotice(context),
      );
    }
    if (_loadingMore) {
      return Padding(
        padding: EdgeInsets.all(20),
        child: Center(
          child: SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(
              color: _historyColor(context, _gray),
              strokeWidth: 1.5,
            ),
          ),
        ),
      );
    }
    if (_error != null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: _hasMore
            ? TextButton(
                onPressed: _loadMore,
                style: TextButton.styleFrom(
                  foregroundColor: _historyColor(context, _gray),
                ),
                child: Text(
                  walletText(
                    context,
                    zh: '加载更多',
                    en: 'Load more',
                    zhTw: '載入更多',
                  ),
                ),
              )
            : Text(
                walletText(
                  context,
                  zh: '已显示全部记录',
                  en: 'All transactions shown',
                  zhTw: '已顯示全部記錄',
                ),
                style: TextStyle(
                  color: _historyColor(context, _gray),
                  fontSize: 11,
                ),
              ),
      ),
    );
  }

  Widget _stateMessage(BuildContext context, {required bool error}) => Column(
    children: [
      _LedgerMark(error: error),
      const SizedBox(height: 32),
      Text(
        error
            ? walletText(
                context,
                zh: '记录暂时无法加载',
                en: 'History unavailable',
                zhTw: '暫時無法載入記錄',
              )
            : walletText(
                context,
                zh: '暂无交易',
                en: 'No transactions yet',
                zhTw: '暫無交易',
              ),
        textAlign: TextAlign.center,
        style: TextStyle(
          color: _historyColor(context, _white),
          fontSize: 20,
          height: 1.4,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 12),
      Text(
        error
            ? walletText(
                context,
                zh: '请检查网络连接后重试。',
                en: 'Check your connection and try again.',
                zhTw: '請檢查網路連線後重試。',
              )
            : walletText(
                context,
                zh: '收款和转账记录将在这里显示。',
                en: 'Your transfers will appear here.',
                zhTw: '收款與轉帳記錄將顯示於此。',
              ),
        textAlign: TextAlign.center,
        style: TextStyle(
          color: _historyColor(context, _gray),
          fontSize: 13,
          height: 1.6,
        ),
      ),
      const SizedBox(height: 24),
      FilledButton.icon(
        key: const Key('historyStateRetry'),
        onPressed: _refreshing ? null : _requestRefresh,
        style: _actionStyle(context),
        icon: Icon(error ? Icons.refresh : Icons.sync, size: 18),
        label: Text(
          walletText(
            context,
            zh: error ? '重试' : '刷新记录',
            en: error ? 'Try again' : 'Refresh history',
            zhTw: error ? '重試' : '重新整理記錄',
          ),
        ),
      ),
    ],
  );

  Widget _retryNotice(BuildContext context) => Column(
    children: [
      Text(
        walletText(
          context,
          zh: '更新失败，已有记录已保留',
          en: 'Could not update. Your loaded history is still available.',
          zhTw: '更新失敗，已保留現有記錄',
        ),
        textAlign: TextAlign.center,
        style: TextStyle(
          color: _historyColor(context, _gray),
          fontSize: 12,
          height: 1.5,
        ),
      ),
      TextButton(
        key: const Key('historyPageRetry'),
        onPressed: _retry,
        style: TextButton.styleFrom(
          foregroundColor: _historyColor(context, _white),
        ),
        child: Text(walletText(context, zh: '重试', en: 'Try again', zhTw: '重試')),
      ),
    ],
  );
}

class _HistoryDateHeader extends SliverPersistentHeaderDelegate {
  const _HistoryDateHeader({
    required this.date,
    required this.height,
    required this.style,
    required this.background,
    required this.label,
  });

  final DateTime date;
  final double height;
  final TextStyle style;
  final Color background;
  final String label;

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => ColoredBox(
    key: ValueKey('historyDate-${date.toIso8601String()}'),
    color: background,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: Semantics(header: true, child: Text(label, style: style)),
      ),
    ),
  );

  @override
  bool shouldRebuild(covariant _HistoryDateHeader oldDelegate) =>
      date != oldDelegate.date ||
      height != oldDelegate.height ||
      style != oldDelegate.style ||
      background != oldDelegate.background ||
      label != oldDelegate.label;
}

class _TransactionRow extends StatelessWidget {
  const _TransactionRow({required this.record});
  final TransactionRecord record;

  @override
  Widget build(BuildContext context) {
    final direction = _direction(context, record);
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(
        DateTime.fromMillisecondsSinceEpoch(record.sendTime),
      ),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final amount = transactionHistoryDisplayAmount(record);
    // Fit the complete amount, including its symbol, instead of truncating
    // the trailing asset identity. Short values keep their normal text size.
    final amountWidget = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.topEnd,
      child: Text(
        amount,
        maxLines: 1,
        softWrap: false,
        textAlign: TextAlign.end,
        style: TextStyle(
          color: _historyColor(context, _white),
          fontSize: 15,
          height: 1.5,
          fontWeight: FontWeight.w600,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('transaction-${record.id}'),
        onTap: () => _showTransactionDetails(context, record),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: LayoutBuilder(
            builder: (context, _) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _RecordIcon(record: record),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                direction,
                                style: TextStyle(
                                  color: _historyColor(context, _white),
                                  fontSize: 15,
                                  height: 1.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Flexible(flex: 2, child: amountWidget),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                '${transactionHistoryNetworkName(record)} · $time',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: _historyColor(context, _gray),
                                  fontSize: 11,
                                  height: 1.5,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(child: _StatusLabel(record: record)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _RecordIcon extends StatelessWidget {
  const _RecordIcon({required this.record});
  final TransactionRecord record;
  @override
  Widget build(BuildContext context) {
    final icon = transactionHistoryAssetIcon(record);
    final network = record.networkIconUrl?.isNotEmpty == true
        ? record.networkIconUrl
        : _networkIcon(record);
    return WalletTokenIcon(
      primaryUrl: icon?.startsWith('http') == true ? icon : null,
      primaryAsset: icon?.startsWith('http') == true ? null : icon,
      primarySymbol: record.displaySymbol,
      secondaryUrl: network?.startsWith('http') == true ? network : null,
      secondaryAsset: network?.startsWith('http') == true ? null : network,
      secondarySymbol: _networkSymbol(record),
      size: 40,
    );
  }
}

String? transactionHistoryAssetIcon(TransactionRecord record) {
  final nativeIcon = transactionRecordNativeIcon(record);
  if (nativeIcon != null) return nativeIcon;
  if (record.iconUrl?.trim().isNotEmpty == true) return record.iconUrl;
  return record.isContract
      ? _contractAssetIcon(record.displaySymbol)
      : _assetIcon(record.chain, record.displaySymbol);
}

String _direction(BuildContext context, TransactionRecord record) =>
    record.isSend
    ? walletText(context, zh: '转出', en: 'Sent', zhTw: '轉出')
    : walletText(context, zh: '转入', en: 'Received', zhTw: '轉入');

class _StatusLabel extends StatelessWidget {
  const _StatusLabel({required this.record});
  final TransactionRecord record;
  @override
  Widget build(BuildContext context) {
    final icon = !record.successed
        ? Icons.error_outline
        : !record.confirmed
        ? Icons.schedule
        : Icons.check;
    final text = !record.successed
        ? walletText(context, zh: '失败', en: 'Failed', zhTw: '失敗')
        : !record.confirmed
        ? walletText(context, zh: '确认中', en: 'Pending', zhTw: '確認中')
        : walletText(context, zh: '已确认', en: 'Confirmed', zhTw: '已確認');
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 13, color: _historyColor(context, _gray)),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            style: TextStyle(
              color: _historyColor(context, _gray),
              fontSize: 11,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }
}

class _HistoryReveal extends StatelessWidget {
  const _HistoryReveal({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    duration: Duration(
      milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 220,
    ),
    tween: Tween(begin: 0, end: 1),
    builder: (context, value, child) => Opacity(
      opacity: value,
      child: Transform.translate(
        offset: Offset(0, 6 * (1 - value)),
        child: child,
      ),
    ),
    child: child,
  );
}

class _HistorySkeleton extends StatelessWidget {
  const _HistorySkeleton();
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Column(
      children: [
        for (var i = 0; i < 4; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 32),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: _historyColor(context, _surface),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 10,
                        width: 128,
                        decoration: BoxDecoration(
                          color: _historyColor(context, _surface),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        height: 8,
                        width: 80,
                        decoration: BoxDecoration(
                          color: _historyColor(context, _surface),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class _LedgerMark extends StatelessWidget {
  const _LedgerMark({required this.error});
  final bool error;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    duration: Duration(
      milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 220,
    ),
    tween: Tween(begin: 0, end: 1),
    builder: (context, value, child) => Opacity(
      opacity: value,
      child: Transform.translate(
        offset: Offset(0, 6 * (1 - value)),
        child: child,
      ),
    ),
    child: SizedBox(
      width: 160,
      height: 104,
      child: CustomPaint(
        painter: _LedgerPainter(error, light: _historyLight(context)),
      ),
    ),
  );
}

class _LedgerPainter extends CustomPainter {
  const _LedgerPainter(this.error, {required this.light});
  final bool light;
  final bool error;
  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = _historyColorValue(light, const Color(0xFF626262))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round;
    final frame = RRect.fromRectAndRadius(
      Rect.fromCenter(center: size.center(Offset.zero), width: 72, height: 88),
      const Radius.circular(12),
    );
    canvas.drawRRect(
      frame,
      Paint()..color = _historyColorValue(light, const Color(0xFF111111)),
    );
    canvas.drawRRect(frame, stroke);
    for (var i = 0; i < 3; i++) {
      canvas.drawLine(
        Offset(60, 32.0 + i * 16),
        Offset(i == 2 ? 87 : 100, 32.0 + i * 16),
        stroke,
      );
    }
    for (final side in [-1, 1]) {
      final x = 80.0 + side * 36;
      final path = Path()
        ..moveTo(x, 52)
        ..lineTo(x + side * 12, 52)
        ..lineTo(x + side * 24, 40)
        ..lineTo(x + side * 36, 40);
      canvas.drawPath(path, stroke);
      canvas.drawCircle(Offset(x + side * 36, 40), 2, stroke);
    }
    if (error) {
      canvas.drawCircle(
        const Offset(112, 80),
        12,
        Paint()..color = _historyColorValue(light, _surface),
      );
      canvas.drawLine(const Offset(112, 74), const Offset(112, 81), stroke);
      canvas.drawCircle(
        const Offset(112, 86),
        .8,
        Paint()..color = _historyColorValue(light, _gray),
      );
    }
  }

  @override
  bool shouldRepaint(_LedgerPainter oldDelegate) =>
      oldDelegate.error != error || oldDelegate.light != light;
}

ButtonStyle _actionStyle(BuildContext context) => FilledButton.styleFrom(
  backgroundColor: _historyLight(context)
      ? const Color(0xFF000000)
      : const Color(0xFF1A1A1A),
  foregroundColor: _historyLight(context) ? Colors.white : _white,
  disabledBackgroundColor: _historyColor(context, const Color(0xFF111111)),
  disabledForegroundColor: _historyColor(context, _gray),
  minimumSize: const Size(0, 48),
  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
    side: BorderSide(color: _historyColor(context, _line)),
  ),
);

String transactionHistoryFormattedTimestamp(
  BuildContext context,
  int milliseconds,
) {
  final date = DateTime.fromMillisecondsSinceEpoch(milliseconds);
  final localizations = MaterialLocalizations.of(context);
  final dateText = localizations.formatCompactDate(date);
  final timeText = localizations.formatTimeOfDay(
    TimeOfDay.fromDateTime(date),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return '$dateText $timeText';
}

String transactionHistorySignedAmount(TransactionRecord record) {
  final formatted = compactCryptoText(record.amount).trim();
  final unsigned = formatted.startsWith('-') || formatted.startsWith('+')
      ? formatted.substring(1)
      : formatted;
  return '${record.isSend ? '-' : '+'}$unsigned';
}

String transactionHistoryDisplayAmount(TransactionRecord record) {
  return '${transactionHistorySignedAmount(record)} ${record.displaySymbol}';
}

String transactionHistoryNetworkName(TransactionRecord record) {
  final chain = record.chain.trim();
  if (chain.isNotEmpty) return chain;
  return record.network.trim();
}

String transactionHistoryFeeSymbol(TransactionRecord record) {
  if (!record.isContract) return record.displaySymbol;
  return walletNativeSymbolForChain(record.chain);
}

String? _assetIcon(String chain, String symbol) {
  final token = symbol.trim().toLowerCase();
  final value = '$chain $symbol'.toLowerCase();
  if (token == 'arb_eth' || value.contains('arbitrum')) {
    return 'assets/native_wallet/eth_icon.png';
  }
  if (token == 'jst') {
    return 'https://cdn.jsdelivr.net/gh/trustwallet/assets@master/blockchains/tron/assets/TCFLL5dx5ZJdKnWuesXxi1VPwjLVmWZZy9/logo.png';
  }
  if (token == 'btt') {
    return 'https://cdn.jsdelivr.net/gh/trustwallet/assets@master/blockchains/tron/assets/TAFjULxiVgT4qWk6UZwjqwZXTSaGaqnVp4/logo.png';
  }
  final file = switch (value) {
    String _ when token == 'trx' => 'trx_icon.png',
    String _ when token == 'eth' => 'eth_icon.png',
    String _ when token == 'bnb' => 'bnb_icon.png',
    String _ when token == 'btc' => 'btc_icon.png',
    String _ when token == 'xrp' => 'xrp_network_icon.png',
    String text when text.contains('sol') => 'sol_icon.png',
    String text when text.contains('bitcoin') || text.contains('btc') =>
      'btc_icon.png',
    String text when text.contains('ethereum') || text.contains('eth') =>
      'eth_icon.png',
    String text when text.contains('tron') || text.contains('trx') =>
      'trx_icon.png',
    String text when text.contains('bnb') || text.contains('bsc') =>
      'bnb_icon.png',
    String text when text.contains('xrp') || text.contains('ripple') =>
      'xrp_network_icon.png',
    String text when text.contains('sui') => 'sui_icon.png',
    String text when text.contains('polygon') || text.contains(' pol') =>
      'pol_6000_new.png',
    String text when text.contains('usdt') => 'usdt_icon.png',
    String text when text.contains('usdc') => 'usdc_icon.png',
    String text when text.contains('fractal') || text.contains(' fb') =>
      'fb_icon.png',
    _ => null,
  };
  return file == null ? null : 'assets/native_wallet/$file';
}

String? _contractAssetIcon(String symbol) =>
    switch (symbol.trim().toUpperCase()) {
      'USDT' => 'assets/native_wallet/usdt_icon.png',
      'USDC' => 'assets/native_wallet/usdc_icon.png',
      'JST' => _assetIcon('', 'JST'),
      'BTT' => _assetIcon('', 'BTT'),
      _ => null,
    };

String? _networkIcon(TransactionRecord record) {
  if (!record.isContract) return null;
  final chain = record.chain.toLowerCase();
  final file = switch (chain) {
    'tron' => 'trx_icon.png',
    'ethereum' => 'eth_icon.png',
    String value when value.contains('bsc') || value.contains('binance') =>
      'bnb_icon.png',
    'solana' => 'sol_icon.png',
    String value when value.contains('arbitrum') => 'https://raw.githubusercontent.com/trustwallet/assets/master/blockchains/arbitrum/info/logo.png',
    _ => null,
  };
  if (file == null) return null;
  return file.startsWith('http') ? file : 'assets/native_wallet/$file';
}

String? _networkSymbol(TransactionRecord record) {
  if (!record.isContract) return null;
  return walletNativeSymbolForChain(record.chain);
}

String? transactionExplorerUrl(TransactionRecord record) {
  final txid = record.txid;
  final mainnet = record.network == 'mainnet';
  return switch (record.chain.toLowerCase()) {
    'ethereum' =>
      mainnet
          ? 'https://etherscan.io/tx/$txid'
          : 'https://sepolia.etherscan.io/tx/$txid',
    'fractal bitcoin' =>
      mainnet
          ? 'https://mempool.fractalbitcoin.io/tx/$txid'
          : 'https://mempool-testnet.fractalbitcoin.io/tx/$txid',
    'bitcoin' =>
      mainnet
          ? 'https://mempool.space/tx/$txid'
          : 'https://mempool.space/testnet4/tx/$txid',
    'tron' =>
      mainnet
          ? 'https://tronscan.org/#/transaction/$txid'
          : 'https://nile.tronscan.org/#/transaction/$txid',
    'solana' =>
      mainnet
          ? 'https://solscan.io/tx/$txid'
          : 'https://solscan.io/tx/$txid?cluster=devnet',
    'xrp' || 'ripple' =>
      mainnet
          ? 'https://livenet.xrpl.org/transactions/$txid'
          : 'https://testnet.xrpl.org/transactions/$txid',
    _ => null,
  };
}
