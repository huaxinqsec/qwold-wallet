import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:qwold/core/nfc/protocol/apdu.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_card_client.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/nfc_scan_bottom_sheet.dart';
import 'package:qwold/shared/widgets/wallet_page_scaffold.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:qwold/shared/widgets/wallet_top_tip.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class _PasswordColors {
  const _PasswordColors(this.dark);
  final bool dark;
  Color get background =>
      dark ? const Color(0xFF0B0B0B) : const Color(0xFFF4F4F4);
  Color get surface => dark ? const Color(0xFF181818) : Colors.white;
  Color get button => dark ? const Color(0xFF1A1A1A) : const Color(0xFF000000);
  Color get line => dark ? const Color(0xFF292929) : const Color(0xFFE3E3E3);
  Color get primary => dark ? const Color(0xFFF5F5F5) : Colors.black;
  Color get secondary =>
      dark ? const Color(0xFFA4A4A4) : const Color(0xFF525252);
  Color get accent => dark ? primary : const Color(0xFF000000);
  Color get onAccent => dark ? background : Colors.white;
  Color get muted => dark ? button : const Color(0xFFF0F0F0);
  Color get disabled =>
      dark ? const Color(0xFF3A3A3A) : const Color(0xFFBDBDBD);
  Color get hint => dark ? const Color(0xFF626262) : secondary;
}

class ChangeCardPasswordScreen extends ConsumerStatefulWidget {
  const ChangeCardPasswordScreen({super.key});

  @override
  ConsumerState<ChangeCardPasswordScreen> createState() =>
      _ChangeCardPasswordScreenState();
}

class _ChangeCardPasswordScreenState
    extends WalletBoundState<ChangeCardPasswordScreen> {
  @override
  bool get locksWalletSession => true;

  _PasswordColors get colors =>
      _PasswordColors(ref.read(appThemeProvider) == AppThemeChoice.dark);

  final _old = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  final _updated = <int>{};
  bool _started = false;
  bool _verified = false;
  bool _complete = false;
  int? _sourceVersion;
  int? _targetVersion;

  @override
  void dispose() {
    _old.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  String _t(BuildContext context, String zh, String en, String tw) =>
      walletText(context, zh: zh, en: en, zhTw: tw);

  bool _valid(String value) =>
      value.length >= 6 &&
      value.length <= 16 &&
      value.codeUnits.every((code) => code >= 0x21 && code <= 0x7e);

  Future<void> _submit() async {
    if (!_valid(_old.text) || !_valid(_new.text)) {
      WalletTopTip.showError(
        context,
        _t(
          context,
          '卡片密码必须为 6 至 16 位字母、数字或特殊字符。',
          'Card password must contain 6–16 letters, numbers, or special characters.',
          '卡片密碼必須為 6 至 16 位字母、數字或特殊字符。',
        ),
      );
      return;
    }
    if (_new.text != _confirm.text) {
      WalletTopTip.showError(
        context,
        _t(
          context,
          '输入的新卡片密码不匹配。请重试。',
          'The new card passwords do not match. Please try again.',
          '輸入的新卡片密碼不匹配。請重試。',
        ),
      );
      return;
    }
    if (_old.text == _new.text) {
      WalletTopTip.showError(
        context,
        _t(
          context,
          '新密码不能与当前密码相同。',
          'The new password must be different from the current password.',
          '新密碼不能與目前密碼相同。',
        ),
      );
      return;
    }
    setState(() => _started = true);
  }

  Future<void> _scan({required bool verify}) async {
    Object? failure;
    var cancelled = false;
    SingleNonceCardClient? client;
    final scanStarted = await showNfcScanBottomSheet(
      context: context,
      title: _t(context, '修改密码', 'Change Password', '修改密碼'),
      hint: _t(
        context,
        verify
            ? '请将一张尚未更新密码的卡贴近手机，验证当前密码并写入新密码。'
            : '请将第 ${_updated.length + 1} 张卡贴近手机以更新密码。',
        verify
            ? 'Hold an unupdated card against the phone to verify the current password and write the new password.'
            : 'Hold card ${_updated.length + 1} against the phone to update its password.',
        verify
            ? '請將一張尚未更新密碼的卡貼近手機，驗證目前密碼並寫入新密碼。'
            : '請將第 ${_updated.length + 1} 張卡貼近手機以更新密碼。',
      ),
      cancelLabel: _t(context, '取消', 'Cancel', '取消'),
      operationSucceeded: () => failure == null && !cancelled,
      onCancel: () async {
        cancelled = true;
        await client?.close();
      },
      operation: (detected) async {
        if (cancelled) return;
        client = SingleNonceCardClient(ref.read(walletNfcPlatformProvider));
        try {
          await client!.connectAndSelect(onCardDetected: detected);
          final info = await client!.getWalletInfo();
          final wallet = await walletSession.wallet;
          if (!mounted) return;
          walletSession.check();
          if (wallet == null ||
              info.publicKey
                      .map((v) => v.toRadixString(16).padLeft(2, '0'))
                      .join()
                      .toLowerCase() !=
                  wallet.publicKeyHex.toLowerCase()) {
            throw StateError(
              _t(
                context,
                '此卡不属于当前钱包。',
                'This card belongs to a different wallet.',
                '此卡不屬於目前錢包。',
              ),
            );
          }
          if (_updated.contains(info.cardIndex)) {
            throw StateError(
              _t(
                context,
                '此卡已经更新，请刷另一张卡。',
                'This card has already been updated. Scan another card.',
                '此卡已經更新，請刷另一張卡。',
              ),
            );
          }
          final status = await client!.getPinStatus();
          if (!mounted) return;
          walletSession.check();
          if (status.blocked) {
            throw StateError(
              _t(
                context,
                '此卡已冻结，请先解冻再修改密码。',
                'This card is frozen. Unfreeze it before changing the password.',
                '此卡已凍結，請先解凍再修改密碼。',
              ),
            );
          }
          _sourceVersion ??= status.version;
          _targetVersion ??= status.version + 1;
          if (status.version != _sourceVersion &&
              status.version != _targetVersion) {
            throw StateError(
              _t(
                context,
                '此卡的密码版本与本次修改不一致。',
                'The password version on this card does not match this update.',
                '此卡的密碼版本與本次修改不一致。',
              ),
            );
          }
          if (verify) {
            await client!.verifyPin(_old.text);
            await client!.changePin(_new.text, _targetVersion!);
          } else if (status.version == _sourceVersion) {
            await client!.verifyPin(_old.text);
            await client!.changePin(_new.text, _targetVersion!);
          } else {
            await client!.verifyPin(_new.text);
          }
          _updated.add(info.cardIndex);
          if (verify) _verified = true;
        } catch (error) {
          failure = error;
        } finally {
          await client?.close();
        }
      },
    );
    if (!mounted) return;
    if (!scanStarted || cancelled || isWalletNfcUserCancellation(failure)) {
      return;
    }
    if (failure case CardStatusException(:final statusWord)
        when statusWord.toUpperCase().startsWith('63C')) {
      final retries = int.tryParse(statusWord.substring(3), radix: 16) ?? 0;
      WalletTopTip.showError(
        context,
        _t(
          context,
          '卡片原密码错误，还可尝试 $retries 次。',
          'The current card password is incorrect. $retries attempt(s) remaining.',
          '卡片原密碼錯誤，還可嘗試 $retries 次。',
        ),
      );
    } else if (failure != null) {
      WalletTopTip.showError(
        context,
        failure.toString().replaceFirst('Bad state: ', ''),
      );
    } else if (verify) {
      setState(() {});
    } else if (_updated.length == 3) {
      setState(() => _complete = true);
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = ref.watch(appThemeProvider) == AppThemeChoice.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: colors.background,
            systemNavigationBarIconBrightness: dark
                ? Brightness.light
                : Brightness.dark,
          ),
      child: Theme(
        data: Theme.of(context).copyWith(
          brightness: dark ? Brightness.dark : Brightness.light,
          textSelectionTheme: TextSelectionThemeData(
            cursorColor: colors.accent,
            selectionColor: colors.accent.withValues(alpha: .2),
            selectionHandleColor: colors.accent,
          ),
        ),
        child: _buildPage(context),
      ),
    );
  }

  Widget _buildPage(BuildContext context) {
    final title = _t(context, '修改密码', 'Change Password', '修改密碼');
    if (_complete) {
      return WalletPageScaffold(
        topBar: _topBar(title, showBackButton: false),
        backgroundColor: colors.background,
        bottomBar: SafeArea(
          child: ColoredBox(
            color: colors.background,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: _button(
                label: _t(context, '确定', 'Done', '確定'),
                enabled: true,
                onTap: () => Navigator.pop(context),
              ),
            ),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    color: colors.primary,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.check_rounded,
                    color: colors.background,
                    size: 48,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  _t(
                    context,
                    '三张卡的密码均已更新。',
                    'Password updated on all three cards.',
                    '三張卡的密碼均已更新。',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colors.primary,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final stageBody = !_started
        ? SingleChildScrollView(child: _form())
        : _verificationBody();
    return WalletPageScaffold(
      topBar: _topBar(title),
      backgroundColor: colors.background,
      bottomBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: _button(
            label: !_started
                ? _t(context, '继续', 'Continue', '繼續')
                : (!_verified
                      ? _t(context, '刷卡并验证', 'Scan card and verify', '刷卡並驗證')
                      : _t(
                          context,
                          '刷第 ${_updated.length + 1} 张卡',
                          'Scan card ${_updated.length + 1}',
                          '刷第 ${_updated.length + 1} 張卡',
                        )),
            enabled:
                _started ||
                (_old.text.length >= 6 &&
                    _new.text.length >= 6 &&
                    _confirm.text.length >= 6),
            onTap: !_started ? _submit : () => _scan(verify: !_verified),
          ),
        ),
      ),
      body: Column(children: [Expanded(child: stageBody)]),
    );
  }

  Widget _verificationBody() => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _stageRail(),
          const SizedBox(height: 28),
          _PasswordHero(colors: colors),
          const SizedBox(height: 28),
          Text(
            _verified
                ? _t(
                    context,
                    '将新密码同步到全部卡片',
                    'Sync the new password to all cards',
                    '將新密碼同步到全部卡片',
                  )
                : _t(context, '验证当前密码', 'Verify current password', '驗證目前密碼'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.primary,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _verified
                ? _t(
                    context,
                    '已更新 ${_updated.length}/3 张卡片',
                    '${_updated.length} of 3 cards updated',
                    '已更新 ${_updated.length}/3 張卡片',
                  )
                : _t(
                    context,
                    '请刷一张卡验证当前密码并写入新密码。',
                    'Scan one card to verify the current password and write the new password.',
                    '請刷一張卡驗證目前密碼並寫入新密碼。',
                  ),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.secondary,
              fontSize: _verified ? 15 : 14,
              height: _verified ? null : 20 / 14,
            ),
          ),
          if (_verified) ...[
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                3,
                (index) => Padding(
                  padding: EdgeInsets.only(left: index == 0 ? 0 : 16),
                  child: SizedBox.square(
                    dimension: 48,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: index < _updated.length
                            ? colors.primary
                            : colors.surface,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: index < _updated.length
                            ? Icon(
                                Icons.check,
                                color: colors.background,
                                size: 22,
                              )
                            : Text(
                                '${index + 1}',
                                style: TextStyle(
                                  color: colors.primary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              _t(
                context,
                '三张卡全部更新前请保留新旧密码。本地卡片密码仅在第三张卡更新成功后修改。',
                'Keep both passwords available until all three cards are updated. The local card password changes only after the third card succeeds.',
                '三張卡全部更新前請保留新舊密碼。本機卡片密碼僅在第三張卡更新成功後修改。',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.secondary,
                fontSize: 13,
                height: 19 / 13,
              ),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _stageRail() {
    final active = !_verified ? 0 : (_updated.length >= 3 ? 2 : 1);
    final labels = [
      _t(context, '验证', 'Verify', '驗證'),
      _t(context, '同步', 'Sync', '同步'),
      _t(context, '完成', 'Done', '完成'),
    ];
    return Row(
      children: List.generate(5, (index) {
        if (index.isOdd) {
          return Expanded(
            child: Container(
              height: 1,
              color: index ~/ 2 < active ? colors.primary : colors.line,
            ),
          );
        }
        final step = index ~/ 2;
        final done = step < active;
        final current = step == active;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: current ? 30 : 24,
              height: current ? 30 : 24,
              decoration: BoxDecoration(
                color: done || current ? colors.primary : colors.surface,
                shape: BoxShape.circle,
                border: Border.all(
                  color: done || current ? colors.primary : colors.line,
                ),
              ),
              alignment: Alignment.center,
              child: done
                  ? Icon(Icons.check, size: 14, color: colors.background)
                  : Text(
                      '${step + 1}',
                      style: TextStyle(
                        color: current ? colors.background : colors.secondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
            const SizedBox(height: 7),
            Text(
              labels[step],
              style: TextStyle(
                color: current || done ? colors.primary : colors.secondary,
                fontSize: 11,
                fontWeight: current ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        );
      }),
    );
  }

  Widget _topBar(String title, {bool showBackButton = true}) => WalletTopBar(
    title: title,
    onBack: () => Navigator.pop(context),
    backgroundColor: colors.background,
    titleColor: colors.primary,
    navigationIconColor: colors.secondary,
    showBackButton: showBackButton,
  );

  Widget _form() => ListView(
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
    shrinkWrap: true,
    children: [
      _PasswordHero(colors: colors),
      const SizedBox(height: 8),
      Text(
        _t(
          context,
          '6–16 位字符，将同步至三张卡。',
          '6–16 characters. Synced to all three cards.',
          '6–16 位字符，將同步至三張卡。',
        ),
        textAlign: TextAlign.center,
        style: TextStyle(
          color: colors.secondary,
          fontSize: 14,
          height: 20 / 14,
        ),
      ),
      const SizedBox(height: 24),
      _formProgress(),
      const SizedBox(height: 24),
      _field(
        _t(context, '当前密码', 'Current Password', '目前密碼'),
        _t(context, '6–16 位字符', '6–16 characters', '6–16 位字符'),
        _old,
        onChanged: (_) => setState(() {}),
      ),
      _field(
        _t(context, '新密码', 'New Password', '新密碼'),
        _t(context, '6–16 位字符', '6–16 characters', '6–16 位字符'),
        _new,
        onChanged: (_) => setState(() {}),
      ),
      _field(
        _t(context, '确认密码', 'Confirm Password', '確認密碼'),
        _t(context, '再次输入', 'Re-enter password', '再次輸入'),
        _confirm,
        onChanged: (_) => setState(() {}),
      ),
      Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: colors.surface,
          border: Border.all(color: colors.line),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: colors.muted,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(Icons.security, color: colors.primary, size: 30),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _t(context, '密码要求', 'Password rules', '密碼要求'),
                    style: TextStyle(
                      color: colors.primary,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _t(
                      context,
                      '6–16 位字符，支持字母、数字和符号。',
                      '6–16 characters: letters, numbers, or symbols.',
                      '6–16 位字符，支援字母、數字和符號。',
                    ),
                    style: TextStyle(
                      color: colors.secondary,
                      fontSize: 12,
                      height: 17 / 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _formProgress() => Row(
    children: [
      Expanded(child: _progressSegment(_valid(_old.text))),
      const SizedBox(width: 6),
      Expanded(child: _progressSegment(_valid(_new.text))),
      const SizedBox(width: 6),
      Expanded(
        child: _progressSegment(
          _valid(_confirm.text) && _new.text == _confirm.text,
        ),
      ),
    ],
  );

  Widget _progressSegment(bool complete) => AnimatedContainer(
    duration: const Duration(milliseconds: 180),
    height: 3,
    decoration: BoxDecoration(
      color: complete ? colors.accent : colors.line,
      borderRadius: BorderRadius.circular(2),
    ),
  );

  Widget _field(
    String label,
    String hint,
    TextEditingController controller, {
    required ValueChanged<String> onChanged,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: _NativePasswordField(
      colors: colors,
      label: label,
      hint: hint,
      controller: controller,
      onChanged: onChanged,
    ),
  );

  Widget _button({
    required String label,
    required VoidCallback onTap,
    required bool enabled,
  }) => SizedBox(
    width: double.infinity,
    height: 52,
    child: Material(
      color: enabled
          ? colors.button
          : (colors.dark ? colors.surface : colors.disabled),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(12),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: enabled
                  ? (colors.dark ? colors.primary : Colors.white)
                  : colors.hint,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    ),
  );
}

class _PasswordHero extends StatelessWidget {
  const _PasswordHero({required this.colors});
  final _PasswordColors colors;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: reduceMotion ? 1 : .92, end: 1),
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.scale(scale: value, child: child),
      ),
      child: SizedBox.square(
        dimension: 112,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: Size.square(112),
              painter: _PasswordHeroPainter(colors),
            ),
            Icon(Icons.security, color: colors.secondary, size: 72),
            Icon(Icons.lock, color: colors.primary, size: 32),
          ],
        ),
      ),
    );
  }
}

class _PasswordHeroPainter extends CustomPainter {
  const _PasswordHeroPainter(this.colors);
  final _PasswordColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final minDimension = size.shortestSide;
    final fill = Paint()..color = colors.surface;
    final innerRing = Paint()
      ..color = colors.line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final outerRing = Paint()
      ..color = colors.dark ? const Color(0xFF3A3A3A) : const Color(0xFFBDBDBD)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final node = Paint()..color = colors.secondary.withValues(alpha: .4);

    canvas.drawCircle(center, minDimension * 0.49, fill);
    canvas.drawCircle(center, minDimension * 0.39, innerRing);
    canvas.drawCircle(center, minDimension * 0.49, outerRing);

    for (final point in const [
      (0.13, 0.18),
      (0.85, 0.22),
      (0.87, 0.73),
      (0.18, 0.67),
    ]) {
      canvas.drawCircle(
        Offset(size.width * point.$1, size.height * point.$2),
        3.7,
        node,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PasswordHeroPainter oldDelegate) =>
      oldDelegate.colors.dark != colors.dark;
}

class _NativePasswordField extends StatefulWidget {
  const _NativePasswordField({
    required this.colors,
    required this.label,
    required this.hint,
    required this.controller,
    required this.onChanged,
  });

  final _PasswordColors colors;
  final String label;
  final String hint;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  State<_NativePasswordField> createState() => _NativePasswordFieldState();
}

class _NativePasswordFieldState extends State<_NativePasswordField> {
  bool _visible = false;
  _PasswordColors get colors => widget.colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.label,
          style: TextStyle(
            color: colors.primary,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 48,
          child: TextField(
            controller: widget.controller,
            keyboardAppearance: colors.dark
                ? Brightness.dark
                : Brightness.light,
            obscureText: !_visible,
            maxLength: 16,
            onChanged: widget.onChanged,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[\x21-\x7e]')),
            ],
            style: TextStyle(fontSize: 13, color: colors.primary),
            decoration: InputDecoration(
              hintText: widget.hint,
              hintStyle: TextStyle(color: colors.hint, fontSize: 13),
              counterText: '',
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              filled: true,
              fillColor: colors.surface,
              suffixIcon: IconButton(
                onPressed: () => setState(() => _visible = !_visible),
                padding: EdgeInsets.zero,
                icon: Icon(
                  _visible ? Icons.visibility_off : Icons.visibility,
                  color: colors.secondary,
                  size: 20,
                ),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: colors.line),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: colors.line),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: colors.accent),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
