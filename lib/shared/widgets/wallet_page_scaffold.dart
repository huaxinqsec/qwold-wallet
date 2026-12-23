import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';

class WalletPageScaffold extends StatelessWidget {
  const WalletPageScaffold({
    required this.body,
    this.title,
    this.onBack,
    this.backgroundColor = Colors.white,
    this.bottomBar,
    this.topBar,
    super.key,
  });

  final Widget body;
  final String? title;
  final VoidCallback? onBack;
  final Color backgroundColor;
  final Widget? bottomBar;
  final Widget? topBar;

  @override
  Widget build(BuildContext context) {
    assert(topBar != null || title == null || onBack != null);
    final header =
        topBar ??
        (title == null ? null : WalletTopBar(title: title!, onBack: onBack!));
    return Scaffold(
      backgroundColor: backgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            ?header,
            Expanded(child: body),
          ],
        ),
      ),
      bottomNavigationBar: bottomBar,
    );
  }
}
