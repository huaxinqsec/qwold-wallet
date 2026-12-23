import 'package:qwold/core/di/providers.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class _FaqColors {
  const _FaqColors(this.dark);
  final bool dark;
  Color get background =>
      dark ? const Color(0xFF0B0B0B) : const Color(0xFFF4F4F4);
  Color get surface => dark ? const Color(0xFF181818) : Colors.white;
  Color get button => dark ? const Color(0xFF1A1A1A) : const Color(0xFFF0F0F0);
  Color get border => dark ? const Color(0xFF292929) : const Color(0xFFE3E3E3);
  Color get primary => dark ? const Color(0xFFF5F5F5) : Colors.black;
  Color get secondary =>
      dark ? const Color(0xFFA4A4A4) : const Color(0xFF525252);
  Color get tertiary => dark ? const Color(0xFF626262) : secondary;
  Color get accent => dark ? primary : const Color(0xFF000000);
  Color get row => dark ? const Color(0xFF111111) : Colors.white;
  Color get expandedBorder =>
      dark ? const Color(0xFF3A3A3A) : const Color(0xFFBDBDBD);
}

class FaqScreen extends ConsumerStatefulWidget {
  const FaqScreen({super.key});

  @override
  ConsumerState<FaqScreen> createState() => _FaqScreenState();
}

class _FaqScreenState extends ConsumerState<FaqScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  String? _expandedQuestion;

  List<_FaqItem> _visibleItems(BuildContext context) {
    final items = walletText(context, zh: 'zh', en: 'en') == 'en'
        ? _faqItemsEn
        : _faqItems;
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return items;
    return items
        .where(
          (item) =>
              item.question.toLowerCase().contains(query) ||
              item.answer.toLowerCase().contains(query),
        )
        .toList(growable: false);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = _FaqColors(
      ref.watch(appThemeProvider) == AppThemeChoice.dark,
    );
    final items = _visibleItems(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value:
          (colors.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
              .copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: colors.background,
                systemNavigationBarIconBrightness: colors.dark
                    ? Brightness.light
                    : Brightness.dark,
              ),
      child: Scaffold(
        backgroundColor: colors.background,
        body: SafeArea(
          child: Column(
            children: [
              WalletTopBar(
                title: walletText(context, zh: '常见问题', en: 'FAQ', zhTw: '常見問題'),
                onBack: () => Navigator.of(context).pop(),
                backgroundColor: colors.background,
                titleColor: colors.primary,
                navigationIconColor: colors.secondary,
              ),
              Expanded(
                child: CustomScrollView(
                  key: const PageStorageKey('faqScroll'),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverToBoxAdapter(child: _FaqHero(colors: colors)),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                      sliver: SliverList(
                        delegate: SliverChildListDelegate([
                          _FaqSearch(
                            colors: colors,
                            controller: _searchController,
                            query: _query,
                            onChanged: (value) => setState(() {
                              _query = value;
                              _expandedQuestion = null;
                            }),
                            onClear: _clearSearch,
                            hint: walletText(
                              context,
                              zh: '搜索问题或关键词',
                              en: 'Search questions or keywords',
                              zhTw: '搜尋問題或關鍵字',
                            ),
                          ),
                          const SizedBox(height: 16),
                          const SizedBox(height: 28),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            spacing: 16,
                            runSpacing: 8,
                            children: [
                              Text(
                                walletText(
                                  context,
                                  zh: '知识库',
                                  en: 'KNOWLEDGE BASE',
                                  zhTw: '知識庫',
                                ),
                                style: TextStyle(
                                  color: colors.tertiary,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 1.5,
                                ),
                              ),
                              Text(
                                '${items.length} ${walletText(context, zh: '篇内容', en: 'articles', zhTw: '篇內容')}',
                                style: TextStyle(
                                  color: colors.tertiary,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (items.isEmpty)
                            _FaqEmpty(colors: colors, onClear: _clearSearch)
                          else
                            for (var i = 0; i < items.length; i++)
                              Padding(
                                padding: EdgeInsets.only(
                                  bottom: i == items.length - 1 ? 0 : 10,
                                ),
                                child: _FaqRow(
                                  colors: colors,
                                  key: ValueKey(items[i].question),
                                  item: items[i],
                                  expanded:
                                      _expandedQuestion == items[i].question,
                                  onTap: () => _toggle(items[i].question),
                                  reduceMotion: reduceMotion,
                                ),
                              ),
                        ]),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _clearSearch() {
    _searchController.clear();
    FocusScope.of(context).unfocus();
    setState(() {
      _query = '';
      _expandedQuestion = null;
    });
  }

  void _toggle(String question) => setState(() {
    _expandedQuestion = _expandedQuestion == question ? null : question;
  });
}

class _FaqHero extends StatelessWidget {
  final _FaqColors colors;
  const _FaqHero({required this.colors});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Stack(
      children: [
        Positioned(right: -28, top: 8, child: _OrbitMark(colors: colors)),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 12),
              Text(
                walletText(
                  context,
                  zh: 'Qwold / FAQ',
                  en: 'Qwold / FAQ',
                  zhTw: 'Qwold / FAQ',
                ),
                style: TextStyle(
                  color: colors.tertiary,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.8,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                walletText(
                  context,
                  zh: '常见问题',
                  en: 'Frequently asked questions',
                  zhTw: '常見問題',
                ),
                style: TextStyle(
                  color: colors.primary,
                  fontSize: 28,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -.5,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                walletText(
                  context,
                  zh: '找到关于 Qwold 安全、卡片和日常使用的答案。',
                  en: 'Clear answers for using Qwold safely.',
                  zhTw: '找到關於 Qwold 安全、卡片和日常使用的答案。',
                ),
                style: TextStyle(
                  color: colors.secondary,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _OrbitMark extends StatelessWidget {
  final _FaqColors colors;
  const _OrbitMark({required this.colors});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 150,
    height: 150,
    child: CustomPaint(painter: _OrbitPainter(colors)),
  );
}

class _OrbitPainter extends CustomPainter {
  _OrbitPainter(this.colors);
  final _FaqColors colors;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final c = size.center(Offset.zero);
    for (var i = 0; i < 3; i++) {
      p.color = colors.primary.withValues(alpha: .08 - i * .018);
      canvas.drawCircle(c, 30.0 + i * 18, p);
    }
    p.color = colors.tertiary;
    p.strokeWidth = 1.5;
    canvas.drawArc(Rect.fromCircle(center: c, radius: 48), -.7, 1.3, false, p);
    canvas.drawCircle(
      Offset(size.width * .68, size.height * .22),
      2,
      Paint()..color = colors.primary,
    );
  }

  @override
  bool shouldRepaint(covariant _OrbitPainter oldDelegate) =>
      oldDelegate.colors.dark != colors.dark;
}

class _FaqSearch extends StatelessWidget {
  final _FaqColors colors;
  const _FaqSearch({
    required this.colors,
    required this.controller,
    required this.query,
    required this.onChanged,
    required this.onClear,
    required this.hint,
  });
  final TextEditingController controller;
  final String query;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final String hint;
  @override
  Widget build(BuildContext context) => TextField(
    key: const Key('faqSearchField'),
    controller: controller,
    onChanged: onChanged,
    textInputAction: TextInputAction.search,
    style: TextStyle(color: colors.primary, fontSize: 15),
    cursorColor: colors.accent,
    keyboardAppearance: colors.dark ? Brightness.dark : Brightness.light,
    decoration: InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: colors.tertiary),
      prefixIcon: Icon(Icons.search_rounded, color: colors.secondary, size: 21),
      suffixIcon: query.isEmpty
          ? null
          : IconButton(
              key: const Key('faqClearSearch'),
              tooltip: walletText(context, zh: '清除', en: 'Clear', zhTw: '清除'),
              onPressed: onClear,
              icon: Icon(
                Icons.close_rounded,
                color: colors.secondary,
                size: 20,
              ),
            ),
      filled: true,
      fillColor: colors.surface,
      contentPadding: const EdgeInsets.symmetric(vertical: 15, horizontal: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colors.accent),
      ),
    ),
  );
}

class _SecurityNotice extends StatelessWidget {
  final _FaqColors colors;
  const _SecurityNotice({required this.colors, required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: colors.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: colors.border),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.button,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(Icons.shield_outlined, color: colors.primary, size: 17),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: colors.secondary,
              fontSize: 12.5,
              height: 1.45,
            ),
          ),
        ),
      ],
    ),
  );
}

class _FaqEmpty extends StatelessWidget {
  final _FaqColors colors;
  const _FaqEmpty({required this.colors, required this.onClear});
  final VoidCallback onClear;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
    decoration: BoxDecoration(
      color: colors.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: colors.border),
    ),
    child: Column(
      children: [
        Icon(Icons.search_off_rounded, color: colors.tertiary, size: 30),
        const SizedBox(height: 12),
        Text(
          walletText(
            context,
            zh: '没有找到相关问题',
            en: 'No matching questions',
            zhTw: '沒有找到相關問題',
          ),
          style: TextStyle(
            color: colors.primary,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          walletText(
            context,
            zh: '试试更短的关键词。',
            en: 'Try a shorter keyword.',
            zhTw: '試試更短的關鍵字。',
          ),
          style: TextStyle(color: colors.secondary, fontSize: 13),
        ),
        const SizedBox(height: 16),
        TextButton(
          onPressed: onClear,
          child: Text(
            walletText(context, zh: '清除搜索', en: 'Clear search', zhTw: '清除搜尋'),
            style: TextStyle(color: colors.primary),
          ),
        ),
      ],
    ),
  );
}

class _FaqRow extends StatelessWidget {
  final _FaqColors colors;
  const _FaqRow({
    required this.colors,
    required this.item,
    required this.expanded,
    required this.onTap,
    required this.reduceMotion,
    super.key,
  });
  final _FaqItem item;
  final bool expanded;
  final VoidCallback onTap;
  final bool reduceMotion;
  @override
  Widget build(BuildContext context) {
    final content = Semantics(
      button: true,
      expanded: expanded,
      child: AnimatedContainer(
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: expanded ? colors.surface : colors.row,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: expanded ? colors.expandedBorder : colors.border,
          ),
        ),
        child: Column(
          children: [
            InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 15, 12, 15),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.question,
                        style: TextStyle(
                          color: colors.primary,
                          fontSize: 15,
                          height: 1.4,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    AnimatedRotation(
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      turns: expanded ? .125 : 0,
                      child: Icon(
                        Icons.add_rounded,
                        color: colors.secondary,
                        size: 22,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            AnimatedCrossFade(
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              crossFadeState: expanded
                  ? CrossFadeState.showSecond
                  : CrossFadeState.showFirst,
              firstChild: const SizedBox(width: double.infinity),
              secondChild: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 17),
                child: Column(
                  children: [
                    Divider(color: colors.border, height: 1),
                    const SizedBox(height: 14),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        item.answer,
                        style: TextStyle(
                          color: colors.secondary,
                          fontSize: 14,
                          height: 1.55,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (reduceMotion) return content;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 6 * (1 - value)),
          child: child,
        ),
      ),
      child: content,
    );
  }
}

class _FaqItem {
  const _FaqItem(this.question, this.answer);

  final String question;
  final String answer;
}

const _faqItems = <_FaqItem>[
  _FaqItem(
    '什么是冷钱包？它如何保护我的资产？',
    '冷钱包让用于授权交易的关键凭证远离普通联网存储。App 负责准备和广播交易，敏感签名操作需要钱包卡片参与。资产始终记录在区块链上，钱包保护的是转移资产的控制权。',
  ),
  _FaqItem(
    '为什么发送资产时需要刷卡？',
    '刷卡是交易授权步骤。刷卡前请在确认页核对资产、网络、金额、收款地址和预估网络费。发现任何信息不正确时，请关闭刷卡窗口并取消转账。',
  ),
  _FaqItem(
    '手机或钱包卡片丢失了怎么办？',
    '仅丢失手机无法完成受卡片保护的交易。请在可信的新手机上安装 App，并使用创建钱包时准备的恢复方式。卡片丢失后，应停止使用受影响的卡组，并尽快发起产品支持的补卡或恢复流程。',
  ),
  _FaqItem(
    '如何为钱包恢复做好准备？',
    '创建钱包时请完成所提供的备份或多卡设置，将备份卡和恢复资料分开存放在安全的物理位置。存入大额资产前，应先确认自己了解恢复步骤。不要把所有恢复要素放在同一处。',
  ),
  _FaqItem(
    '助记词和私钥保存在哪里？',
    '保存方式取决于钱包和卡片类型。敏感密钥材料受钱包恢复与卡片签名机制保护，不会作为普通云密码上传。如果 App 展示恢复资料，请离线抄写保存，切勿拍照、发送或上传。',
  ),
  _FaqItem(
    '为什么必须选择正确的区块链网络？',
    '同名代币可能存在于多个网络。发送方和接收方必须使用相同网络，例如 Ethereum、BNB Smart Chain 或 Tron。地址格式看似有效并不代表网络兼容，转账前请向接收平台确认网络。',
  ),
  _FaqItem(
    '为什么代币或最新余额没有显示？',
    '请下拉刷新，并检查所选网络和代币列表。刚收到的代币可能需要等待区块确认后才会显示；自定义或较少见的代币可能需要手动启用。您也可以通过对应网络的区块浏览器核对地址和交易。',
  ),
  _FaqItem(
    '为什么转账 USDC 等代币还需要 ETH？',
    '网络费使用所选网络的主币支付，而不是使用正在转出的代币。例如在 Ethereum 网络发送 USDC 需要 ETH，在 BNB Smart Chain 发送则需要 BNB。页面显示的是预估费用，可能随网络拥堵变化。',
  ),
  _FaqItem(
    '交易待确认或失败时应该怎么办？',
    '请先在区块浏览器查询交易哈希。网络拥堵时，待确认交易可能需要更长时间，请勿反复发送同一笔转账。链上执行失败不会转出资产，但网络仍可能收取处理该交易的费用。',
  ),
  _FaqItem(
    '怎样安全地接收资产？',
    '打开“接收”，选择目标资产和网络，再分享或扫描显示的地址。核对地址首尾字符并再次确认网络。首次向新地址或进行大额转账时，建议先发送一笔小额测试。',
  ),
  _FaqItem(
    'NFC 无法识别卡片怎么办？',
    '请开启 NFC，取下过厚或带磁性的手机壳，解锁手机后将卡片稳定贴近手机 NFC 天线位置数秒。不同手机的天线位置不同。若刷卡窗口已关闭，可再次点击确认；签名时不要移动卡片。',
  ),
  _FaqItem(
    '忘记钱包访问密码怎么办？',
    '访问密码用于保护本地钱包和敏感操作。请仅使用 App 针对当前钱包类型提供的恢复流程。界面提示尝试次数受限时，请勿继续猜测。客服无法找回或绕过您的秘密凭证。',
  ),
  _FaqItem(
    '没有网络时可以使用钱包吗？',
    '卡片授权用于隔离签名凭证，但 App 查询余额、估算费用和广播交易仍需要网络连接。不使用卡片时，可以让卡片始终保持离线。',
  ),
  _FaqItem(
    '如何识别诈骗和假客服？',
    '陌生私信、催促恢复钱包、未知二维码和承诺稳赚的项目都应视为可疑。不要泄露恢复资料，也不要签署自己无法理解的交易。请独立核实官方渠道，并在每次刷卡前检查交易内容。',
  ),
];

const _faqItemsEn = <_FaqItem>[
  _FaqItem(
    'What is a cold wallet, and how does it protect my assets?',
    'A cold wallet keeps transaction credentials away from ordinary online storage. The app prepares and broadcasts transactions, while sensitive signing requires your wallet card.',
  ),
  _FaqItem(
    'Why do I need to tap the card when sending assets?',
    'The card tap authorizes the transaction. Check the asset, network, amount, recipient and estimated fee before tapping.',
  ),
  _FaqItem(
    'What should I do if my phone or wallet card is lost?',
    'Install the app on a trusted replacement phone and use your wallet recovery method. Stop using an affected card set and start the supported recovery flow.',
  ),
  _FaqItem(
    'How should I prepare for wallet recovery?',
    'Complete the backup or multi-card setup and store recovery materials separately in secure physical locations.',
  ),
  _FaqItem(
    'Where are my recovery phrase and private key stored?',
    'Sensitive key material is protected by the wallet recovery and card-signing design. Record recovery information offline and never upload it.',
  ),
  _FaqItem(
    'Why must I choose the correct blockchain network?',
    'The same token may exist on several networks. Sender and receiver must use the same network.',
  ),
  _FaqItem(
    'Why is a token or its latest balance not displayed?',
    'Pull down to refresh and check the selected network and token list. Recent transfers may need blockchain confirmation.',
  ),
  _FaqItem(
    'Why do token transfers require ETH or another network coin?',
    'Network fees are paid in the selected network native coin, not the token being sent.',
  ),
  _FaqItem(
    'What should I do if a transaction is pending or fails?',
    'Check the transaction hash on the block explorer. Do not repeatedly send the same transfer.',
  ),
  _FaqItem(
    'How can I receive assets safely?',
    'Select the intended asset and network, then share or scan the displayed address. Confirm the network before receiving.',
  ),
  _FaqItem(
    'What can I do when the card is not detected by NFC?',
    'Enable NFC, remove thick or magnetic cases, unlock the phone and hold the card steadily near the NFC antenna.',
  ),
  _FaqItem(
    'What if I forget the wallet access code?',
    'Use only the recovery path provided by the app and wallet type. Support cannot retrieve or bypass secret credentials.',
  ),
  _FaqItem(
    'Can I use the wallet without an internet connection?',
    'The app still needs internet access to read balances, estimate fees and broadcast transactions.',
  ),
  _FaqItem(
    'How can I recognize scams and fake support?',
    'Treat unsolicited messages, urgent recovery requests and unknown QR codes as suspicious. Verify official channels independently.',
  ),
];
