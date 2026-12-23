import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:flutter/material.dart';

class WalletTopBar extends StatelessWidget {
  const WalletTopBar({
    required this.title,
    required this.onBack,
    this.backgroundColor = const Color(0xFF0B0B0B),
    this.titleColor = const Color(0xFFF5F5F5),
    this.navigationContainerColor = Colors.transparent,
    this.navigationIconColor = const Color(0xFFA4A4A4),
    this.titleFontSize = 17,
    this.navigationVisualSize = 40,
    this.navigationIconSize = 24,
    this.barHeight = 64,
    this.navigationLeft = 12,
    this.showBackButton = true,
    super.key,
  });

  const WalletTopBar.compact({
    required this.title,
    required this.onBack,
    super.key,
  }) : backgroundColor = const Color(0xFF0B0B0B),
       titleColor = const Color(0xFFF5F5F5),
       navigationContainerColor = Colors.transparent,
       navigationIconColor = const Color(0xFFA4A4A4),
       titleFontSize = 17,
       navigationVisualSize = 40,
       navigationIconSize = 24,
       barHeight = 64,
       navigationLeft = 12,
       showBackButton = true;

  final String title;
  final VoidCallback onBack;
  final Color backgroundColor;
  final Color titleColor;
  final Color navigationContainerColor;
  final Color navigationIconColor;
  final double titleFontSize;
  final double navigationVisualSize;
  final double navigationIconSize;
  final double barHeight;
  final double navigationLeft;
  final bool showBackButton;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: barHeight,
      width: double.infinity,
      child: ColoredBox(
        color: assetScopedColor(context, backgroundColor),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (showBackButton)
              Positioned(
                left: navigationLeft,
                child: SizedBox.square(
                  dimension: 48,
                  child: WalletBackButton(
                    onPressed: onBack,
                    containerColor: navigationContainerColor,
                    iconColor: navigationIconColor,
                    buttonKey: const Key('walletBackButton'),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 84),
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: assetScopedColor(context, titleColor),
                  fontSize: titleFontSize,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class WalletBackButton extends StatelessWidget {
  const WalletBackButton({
    required this.onPressed,
    this.containerColor = Colors.white,
    this.iconColor = const Color(0xFF4F46E5),
    this.buttonKey,
    super.key,
  });

  final VoidCallback onPressed;
  final Color containerColor;
  final Color iconColor;
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) => IconButton(
    key: buttonKey,
    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
    onPressed: onPressed,
    padding: const EdgeInsets.all(4),
    icon: Icon(Icons.arrow_back, size: 22, color: iconColor),
  );
}
