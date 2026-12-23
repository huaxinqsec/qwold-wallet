import 'dart:math' as math;

import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/presentation/earn_screen.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ExploreScreen extends ConsumerWidget {
  const ExploreScreen({required this.onOpenSwap, super.key});

  final VoidCallback onOpenSwap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final light = ref.watch(appThemeProvider) == AppThemeChoice.light;
    final background = light
        ? const Color(0xFFF4F4F4)
        : const Color(0xFF0B0B0B);
    final surface = light ? Colors.white : const Color(0xFF181818);
    final border = light ? const Color(0xFFE3E3E3) : const Color(0xFF292929);
    final primary = light ? const Color(0xFF000000) : const Color(0xFFF5F5F5);
    final secondary = light ? const Color(0xFF525252) : const Color(0xFFA4A4A4);

    return ColoredBox(
      color: background,
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      walletText(
                        context,
                        zh: '链上应用',
                        en: 'ON-CHAIN APPS',
                        zhTw: '鏈上應用',
                      ),
                      style: TextStyle(
                        color: secondary,
                        fontSize: 10,
                        letterSpacing: 1.5,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      walletText(context, zh: '探索', en: 'Explore', zhTw: '探索'),
                      style: TextStyle(
                        color: primary,
                        fontSize: 24,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ExploreIntro(
                      surface: surface,
                      border: border,
                      primary: primary,
                      secondary: secondary,
                    ),
                    const SizedBox(height: 28),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            walletText(
                              context,
                              zh: '应用服务',
                              en: 'SERVICES',
                              zhTw: '應用服務',
                            ),
                            style: TextStyle(
                              color: secondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ),
                        Text(
                          '02',
                          style: TextStyle(
                            color: secondary,
                            fontSize: 12,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final textScale =
                            MediaQuery.textScalerOf(context).scale(16) / 16;
                        final columnWidth = (constraints.maxWidth - 12) / 2;
                        // Use card width after page padding. Mild system font
                        // scaling must not turn normal phones into a single column.
                        final twoColumns =
                            columnWidth >= 128 && textScale <= 1.25;
                        final side = twoColumns
                            ? (constraints.maxWidth - 12) / 2
                            : constraints.maxWidth;
                        // Narrow cards need room for the icon, labels and footer;
                        // keep the square proportions when the width allows it.
                        final tileHeight = math.max(side, 160 * textScale);
                        return Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            SizedBox(
                              width: side,
                              height: tileHeight,
                              child: _ExploreAppTile(
                                key: const Key('explore-swap-tile'),
                                title: walletText(
                                  context,
                                  zh: 'Swap',
                                  en: 'Swap',
                                  zhTw: 'Swap',
                                ),
                                subtitle: walletText(
                                  context,
                                  zh: '跨链兑换',
                                  en: 'Token swap',
                                  zhTw: '跨鏈兌換',
                                ),
                                detail: walletText(
                                  context,
                                  zh: '多网络资产互换',
                                  en: 'Exchange across networks',
                                  zhTw: '多網絡資產互換',
                                ),
                                tag: walletText(
                                  context,
                                  zh: '交易',
                                  en: 'TRADE',
                                  zhTw: '交易',
                                ),
                                icon: Icons.swap_horiz_rounded,
                                marker: '01',
                                surface: surface,
                                border: border,
                                primary: primary,
                                secondary: secondary,
                                onTap: onOpenSwap,
                              ),
                            ),
                            SizedBox(
                              width: side,
                              height: tileHeight,
                              child: _ExploreAppTile(
                                key: const Key('explore-earn-tile'),
                                title: walletText(
                                  context,
                                  zh: '存币生息',
                                  en: 'Earn',
                                  zhTw: '存幣生息',
                                ),
                                subtitle: walletText(
                                  context,
                                  zh: 'Aave 存币收益',
                                  en: 'Supply with Aave',
                                  zhTw: 'Aave 存幣收益',
                                ),
                                detail: walletText(
                                  context,
                                  zh: '提供资产，获取协议收益',
                                  en: 'Supply assets to earn protocol yield',
                                  zhTw: '提供資產，獲取協議收益',
                                ),
                                tag: walletText(
                                  context,
                                  zh: '收益',
                                  en: 'YIELD',
                                  zhTw: '收益',
                                ),
                                icon: Icons.trending_up_rounded,
                                marker: '02',
                                surface: surface,
                                border: border,
                                primary: primary,
                                secondary: secondary,
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const EarnScreen(),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExploreIntro extends StatelessWidget {
  const _ExploreIntro({
    required this.surface,
    required this.border,
    required this.primary,
    required this.secondary,
  });

  final Color surface;
  final Color border;
  final Color primary;
  final Color secondary;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: surface,
      border: Border.all(color: border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: primary.computeLuminance() > .5
                ? const Color(0xFF222222)
                : const Color(0xFFF4F4F4),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(Icons.security_rounded, color: primary, size: 24),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                walletText(
                  context,
                  zh: '自托管金融',
                  en: 'SELF-CUSTODY FINANCE',
                  zhTw: '自託管金融',
                ),
                style: TextStyle(
                  color: primary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                walletText(
                  context,
                  zh: '由你的钱包卡掌控每一次链上操作',
                  en: 'On-chain actions secured by your wallet card',
                  zhTw: '由你的錢包卡掌控每一次鏈上操作',
                ),
                maxLines: 2,
                style: TextStyle(color: secondary, fontSize: 12, height: 1.35),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ExploreAppTile extends StatefulWidget {
  const _ExploreAppTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.surface,
    required this.border,
    required this.primary,
    required this.secondary,
    required this.marker,
    required this.detail,
    required this.tag,
    this.onTap,
    super.key,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color surface;
  final Color border;
  final Color primary;
  final Color secondary;
  final String marker;
  final String detail;
  final String tag;
  final VoidCallback? onTap;

  @override
  State<_ExploreAppTile> createState() => _ExploreAppTileState();
}

class _ExploreAppTileState extends State<_ExploreAppTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Material(
      color: widget.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: widget.onTap,
        onHighlightChanged: (pressed) {
          if (pressed && !reduceMotion) _controller.forward(from: 0);
        },
        borderRadius: BorderRadius.circular(16),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final phase = reduceMotion
                ? 1.0
                : Curves.easeOutCubic.transform(_controller.value);
            return Ink(
              decoration: BoxDecoration(
                border: Border.all(color: widget.border),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: widget.primary.computeLuminance() > .5
                                ? const Color(0xFF222222)
                                : const Color(0xFFF4F4F4),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Transform.translate(
                            offset: Offset(0, (1 - phase) * 4),
                            child: Icon(
                              widget.icon,
                              size: 21,
                              color: widget.primary,
                            ),
                          ),
                        ),
                        Text(
                          widget.marker,
                          style: TextStyle(
                            color: widget.secondary,
                            fontSize: 11,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: widget.primary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: widget.secondary),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      widget.detail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.3,
                        color: widget.secondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: widget.secondary.withValues(
                              alpha: .55 + phase * .35,
                            ),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            widget.tag,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: widget.secondary,
                              fontSize: 9,
                              fontWeight: FontWeight.w600,
                              letterSpacing: .8,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 16,
                          color: widget.secondary,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
