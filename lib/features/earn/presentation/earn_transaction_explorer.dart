import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/wallet_page_scaffold.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Mainnet explorer origins from https://chainid.network/chains.json, checked
/// 2026-10-26. Only an exact supported chain ID and transaction hash form a URL.
Uri? earnTransactionExplorerUrl(int chainId, String txid) {
  if (!RegExp(r'^0x[0-9a-fA-F]{64}$').hasMatch(txid)) return null;
  const origins = {
    1: 'https://etherscan.io',
    10: 'https://optimistic.etherscan.io',
    56: 'https://bscscan.com',
    100: 'https://gnosisscan.io',
    137: 'https://polygonscan.com',
    146: 'https://sonicscan.org',
    324: 'https://explorer.zksync.io',
    1088: 'https://andromeda-explorer.metis.io',
    1868: 'https://soneium.blockscout.com',
    8453: 'https://basescan.org',
    9745: 'https://plasmascan.to',
    42161: 'https://arbiscan.io',
    42220: 'https://celoscan.io',
    43114: 'https://snowscan.xyz',
    59144: 'https://lineascan.build',
    534352: 'https://scrollscan.com',
  };
  final origin = origins[chainId];
  return origin == null ? null : Uri.parse('$origin/tx/$txid');
}

class EarnTransactionExplorerScreen extends StatefulWidget {
  const EarnTransactionExplorerScreen({required this.url, super.key});
  final Uri url;
  @override
  State<EarnTransactionExplorerScreen> createState() => _ExplorerState();
}

class _ExplorerState extends State<EarnTransactionExplorerScreen> {
  late final WebViewController _controller;
  int _progress = 0;
  bool _failed = false;
  Uri? _mainUri;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) =>
              Uri.tryParse(request.url)?.scheme == 'https'
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
          onPageStarted: (url) {
            if (mounted) {
              setState(() {
                _mainUri = Uri.tryParse(url);
                _failed = false;
                _progress = 0;
              });
            }
          },
          onProgress: (value) {
            if (mounted) setState(() => _progress = value);
          },
          onWebResourceError: (error) {
            if (mounted && error.isForMainFrame == true) {
              setState(() => _failed = true);
            }
          },
          onHttpError: (error) {
            if (mounted && error.request?.uri == (_mainUri ?? widget.url)) {
              setState(() => _failed = true);
            }
          },
        ),
      )
      ..loadRequest(widget.url);
  }

  @override
  Widget build(BuildContext context) => AssetFlowTheme(
    child: Builder(
      builder: (context) {
        String t(String zh, String en, String tw) =>
            walletText(context, zh: zh, en: en, zhTw: tw);
        final secondary = assetColor(context, 0xFFA4A4A4);
        return WalletPageScaffold(
          backgroundColor: assetColor(context, 0xFF0B0B0B),
          topBar: WalletTopBar(
            title: widget.url.host,
            onBack: () => Navigator.maybePop(context),
            backgroundColor: assetColor(context, 0xFF0B0B0B),
            titleColor: assetColor(context, 0xFFF5F5F5),
            navigationIconColor: secondary,
          ),
          body: Column(
            children: [
              if (!_failed && _progress < 100)
                LinearProgressIndicator(
                  value: _progress / 100,
                  color: secondary,
                  backgroundColor: assetColor(context, 0xFF292929),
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
                              Text(
                                t(
                                  '暂时无法加载区块浏览器',
                                  'Unable to load explorer',
                                  '暫時無法載入區塊瀏覽器',
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 16),
                              TextButton.icon(
                                onPressed: () {
                                  setState(() {
                                    _failed = false;
                                    _progress = 0;
                                  });
                                  _controller.loadRequest(widget.url);
                                },
                                icon: const Icon(Icons.refresh),
                                label: Text(t('重试', 'Retry', '重試')),
                              ),
                            ],
                          ),
                        ),
                      )
                    : WebViewWidget(controller: _controller),
              ),
            ],
          ),
        );
      },
    ),
  );
}
