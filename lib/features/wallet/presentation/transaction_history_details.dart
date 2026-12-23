part of 'transaction_history_screen.dart';

Future<void> _showTransactionDetails(
  BuildContext context,
  TransactionRecord record,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  barrierColor: const Color(0xB3000000),
  builder: (context) =>
      _HistoryThemeScope(child: _TransactionDetails(record: record)),
);

class _TransactionDetails extends StatefulWidget {
  const _TransactionDetails({required this.record});
  final TransactionRecord record;
  @override
  State<_TransactionDetails> createState() => _TransactionDetailsState();
}

class _TransactionDetailsState extends State<_TransactionDetails> {
  String? _copied;
  Timer? _copyTimer;
  @override
  void dispose() {
    _copyTimer?.cancel();
    super.dispose();
  }

  Future<void> _copy(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    _copyTimer?.cancel();
    setState(() => _copied = label);
    _copyTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final explorer = record.txid.trim().isEmpty
        ? null
        : transactionExplorerUrl(record);
    final from = walletText(context, zh: '发送地址', en: 'From', zhTw: '發送地址');
    final to = walletText(context, zh: '接收地址', en: 'To', zhTw: '接收地址');
    final hash = walletText(
      context,
      zh: '交易哈希',
      en: 'Transaction hash',
      zhTw: '交易雜湊',
    );
    final network = switch (record.network.trim().toLowerCase()) {
      'mainnet' => walletText(context, zh: '主网', en: 'Mainnet', zhTw: '主網'),
      'testnet' => walletText(context, zh: '测试网', en: 'Testnet', zhTw: '測試網'),
      _ => record.network.isEmpty ? '—' : record.network,
    };
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .92,
      ),
      child: Container(
        key: const Key('transactionDetailsSheet'),
        decoration: BoxDecoration(
          color: _historyColor(context, _surface),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(top: BorderSide(color: _historyColor(context, _line))),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        walletText(
                          context,
                          zh: '交易详情',
                          en: 'Transaction details',
                          zhTw: '交易詳情',
                        ),
                        style: TextStyle(
                          color: _historyColor(context, _white),
                          fontSize: 18,
                          height: 1.4,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('closeTransactionDetails'),
                      tooltip: MaterialLocalizations.of(context)
                          .closeButtonTooltip,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(
                        Icons.close,
                        size: 22,
                        color: _historyColor(context, _gray),
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  key: const Key('transactionDetailScroll'),
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(child: _RecordIcon(record: record)),
                      const SizedBox(height: 16),
                      Text(
                        _direction(context, record),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _historyColor(context, _gray),
                          fontSize: 12,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SelectableText(
                        '${record.isSend ? '-' : '+'}${record.amount.replaceFirst(RegExp(r'^[+-]'), '')} ${record.displaySymbol}',
                        key: const Key('transactionExactAmount'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _historyColor(context, _white),
                          fontSize: 28,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -.5,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Center(child: _StatusLabel(record: record)),
                      if (!record.successed) ...[
                        const SizedBox(height: 12),
                        Text(
                          walletText(
                            context,
                            zh: '该笔转账未成功，请以链上结果为准。',
                            en: 'This transfer failed. Check the on-chain result.',
                            zhTw: '此筆轉帳未成功，請以鏈上結果為準。',
                          ),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: _historyColor(context, _gray),
                            fontSize: 12,
                            height: 1.5,
                          ),
                        ),
                      ],
                      const SizedBox(height: 28),
                      _detailValue(
                        walletText(
                          context,
                          zh: '网络',
                          en: 'Network',
                          zhTw: '網路',
                        ),
                        '${transactionHistoryNetworkName(record)} · $network',
                      ),
                      _detailValue(
                        walletText(context, zh: '时间', en: 'Time', zhTw: '時間'),
                        transactionHistoryFormattedTimestamp(
                          context,
                          record.sendTime,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Divider(height: 1, color: _historyColor(context, _line)),
                      const SizedBox(height: 8),
                      _copyValue(
                        from,
                        record.sendAddress,
                        'copyTransactionSender',
                      ),
                      _copyValue(
                        to,
                        record.toAddress,
                        'copyTransactionRecipient',
                      ),
                      _copyValue(hash, record.txid, 'copyTransactionHash'),
                      if (record.isSend && record.gasFee.isNotEmpty) ...[
                        Divider(
                          height: 24,
                          color: _historyColor(context, _line),
                        ),
                        _detailValue(
                          walletText(
                            context,
                            zh: '网络费用',
                            en: 'Network fee',
                            zhTw: '網路費用',
                          ),
                          '${record.gasFee} ${transactionHistoryFeeSymbol(record)}',
                        ),
                        // A token transfer and its native gas fee have different units.
                        if (!record.isContract && record.totalAmount.isNotEmpty)
                          _detailValue(
                            walletText(
                              context,
                              zh: '总计',
                              en: 'Total',
                              zhTw: '總計',
                            ),
                            '${record.totalAmount} ${record.displaySymbol}',
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                child: FilledButton.icon(
                  key: const Key('openTransactionExplorer'),
                  onPressed: explorer == null
                      ? null
                      : () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => _HistoryThemeScope(
                              child: _ExplorerScreen(url: explorer),
                            ),
                          ),
                        ),
                  style: _actionStyle(context),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: Text(
                    walletText(
                      context,
                      zh: explorer == null ? '暂不支持区块浏览器' : '在区块浏览器查看',
                      en: explorer == null
                          ? 'Explorer unavailable'
                          : 'View in explorer',
                      zhTw: explorer == null ? '暫不支援區塊瀏覽器' : '在區塊瀏覽器查看',
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailValue(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.3;
        final caption = Text(
          label,
          style: TextStyle(
            color: _historyColor(context, _gray),
            fontSize: 12,
            height: 1.5,
          ),
        );
        final content = SelectableText(
          value,
          textAlign: stacked ? TextAlign.start : TextAlign.end,
          style: TextStyle(
            color: _historyColor(context, _white),
            fontSize: 13,
            height: 1.6,
          ),
        );
        return stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [caption, const SizedBox(height: 8), content],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: caption),
                  const SizedBox(width: 16),
                  Expanded(flex: 2, child: content),
                ],
              );
      },
    ),
  );

  Widget _copyValue(String label, String value, String key) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: TextStyle(
            color: _historyColor(context, _gray),
            fontSize: 12,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: SelectableText(
                  value.isEmpty ? '—' : value,
                  style: TextStyle(
                    color: _historyColor(context, _white),
                    fontSize: 12,
                    height: 1.6,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              key: Key(key),
              tooltip: _copied == label
                  ? walletText(context, zh: '已复制', en: 'Copied', zhTw: '已複製')
                  : walletText(context, zh: '复制', en: 'Copy', zhTw: '複製'),
              onPressed: value.isEmpty ? null : () => _copy(label, value),
              icon: Icon(
                _copied == label ? Icons.check : Icons.copy_outlined,
                size: 18,
                color: _historyColor(context, _gray),
              ),
            ),
          ],
        ),
        if (_copied == label)
          Semantics(
            liveRegion: true,
            child: Text(
              walletText(context, zh: '已复制', en: 'Copied', zhTw: '已複製'),
              style: TextStyle(
                color: _historyColor(context, _gray),
                fontSize: 11,
                height: 1.5,
              ),
            ),
          ),
      ],
    ),
  );
}

class _ExplorerScreen extends StatefulWidget {
  const _ExplorerScreen({required this.url});
  final String url;
  @override
  State<_ExplorerScreen> createState() => _ExplorerScreenState();
}

class _ExplorerScreenState extends State<_ExplorerScreen> {
  Color? _background;
  double _progress = 0;
  bool _failed = false;
  late final WebViewController _controller;
  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setBackgroundColor(_black)
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) {
              setState(() {
                _failed = false;
                _progress = 0;
              });
            }
          },
          onProgress: (value) {
            if (mounted) setState(() => _progress = value / 100);
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true && mounted) {
              setState(() => _failed = true);
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final background = _historyColor(context, _black);
    if (_background != background) {
      _background = background;
      unawaited(_controller.setBackgroundColor(background));
    }
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value:
        (_historyLight(context)
                ? SystemUiOverlayStyle.dark
                : SystemUiOverlayStyle.light)
            .copyWith(
              statusBarColor: Colors.transparent,
              statusBarBrightness: _historyLight(context)
                  ? Brightness.light
                  : Brightness.dark,
              systemNavigationBarIconBrightness: _historyLight(context)
                  ? Brightness.dark
                  : Brightness.light,
              systemNavigationBarColor: _historyColor(context, _black),
            ),
    child: Scaffold(
      backgroundColor: _historyColor(context, _black),
      appBar: AppBar(
        backgroundColor: _historyColor(context, _black),
        foregroundColor: _historyColor(context, _white),
        surfaceTintColor: Colors.transparent,
        title: Text(
          Uri.parse(widget.url).host,
          style: TextStyle(fontSize: 15, color: _historyColor(context, _gray)),
        ),
      ),
      body: Column(
        children: [
          if (!_failed && _progress < 1)
            LinearProgressIndicator(
              value: _progress,
              color: _historyColor(context, _gray),
              backgroundColor: _historyColor(context, _line),
              minHeight: 2,
            ),
          Expanded(
            child: _failed
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.cloud_off_outlined,
                            color: _historyColor(context, _gray),
                            size: 32,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            walletText(
                              context,
                              zh: '页面加载失败',
                              en: 'Could not load this page',
                              zhTw: '頁面載入失敗',
                            ),
                            style: TextStyle(
                              color: _historyColor(context, _white),
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: () {
                              setState(() {
                                _failed = false;
                                _progress = 0;
                              });
                              unawaited(_controller.reload());
                            },
                            style: _actionStyle(context),
                            child: Text(
                              walletText(
                                context,
                                zh: '重试',
                                en: 'Try again',
                                zhTw: '重試',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : WebViewWidget(controller: _controller),
          ),
        ],
      ),
    ),
  );
}
