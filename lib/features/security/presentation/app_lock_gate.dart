import 'dart:async';

import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/core/security/app_lock_controller.dart';
import 'package:qwold/features/onboarding/application/recovery_finalization.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String lockText(BuildContext context, String zh, String en, String zhTw) =>
    walletText(context, zh: zh, en: en, zhTw: zhTw);

String lockReason(BuildContext context) => lockText(
  context,
  '验证身份以访问 Qwold 钱包',
  'Authenticate to access your Qwold wallet',
  '驗證身分以存取 Qwold 錢包',
);

class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({required this.protected, required this.child, super.key});
  final bool protected;
  final Widget child;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate>
    with WidgetsBindingObserver {
  late final AppLockController _controller;
  bool _autoAttempted = false;
  bool _childAdmitted = false;

  @override
  void initState() {
    super.initState();
    _controller = ref.read(appLockProvider);
    WidgetsBinding.instance.addObserver(this);
    AppLockController.channel.setMethodCallHandler((call) async {
      if (call.method == 'deviceLocked') _controller.deviceLocked();
    });
    unawaited(_controller.initialize());
  }

  @override
  void didUpdateWidget(covariant AppLockGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.protected && !widget.protected) {
      _autoAttempted = false;
      // Leaving the wallet flow must not retain an unlocked session.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.protected) _controller.endSession();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _controller.lifecycle(state);
    if (state == AppLifecycleState.resumed) {
      unawaited(_controller.refreshCapabilities());
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        try {
          await AppLockController.channel.invokeMethod<void>('privacyReady');
        } catch (_) {
          // Native cover is only installed on mobile platforms.
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppLockController.channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final creation = ref.watch(creationFinalizationProvider);
    final recovery = ref.watch(recoveryFinalizationProvider);
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        Widget? cover;
        final finalizing =
            widget.protected &&
            (creation == RecoveryFinalizationStatus.running ||
                recovery == RecoveryFinalizationStatus.running);
        final finalizationFailed =
            widget.protected &&
            (creation == RecoveryFinalizationStatus.failed ||
                recovery == RecoveryFinalizationStatus.failed);
        if (!_controller.ready) {
          cover = LockSurface(
            title: lockText(context, '安全检查', 'Security check', '安全檢查'),
            description: lockText(
              context,
              '正在读取安全设置',
              'Loading security settings',
              '正在讀取安全設定',
            ),
            busy: _controller.issue == null,
            issue: _controller.issue,
            action: _controller.issue == null
                ? null
                : () => _controller.initialize(),
            actionLabel: lockText(context, '重试', 'Retry', '重試'),
          );
        } else if (finalizing || finalizationFailed) {
          cover = LockSurface(
            title: lockText(
              context,
              '正在准备钱包',
              'Preparing your wallet',
              '正在準備錢包',
            ),
            description: lockText(
              context,
              '完成本机数据保存后即可继续',
              'Continue after your wallet is saved on this device',
              '完成本機資料儲存後即可繼續',
            ),
            busy: finalizing,
            actionLabel: lockText(context, '重试', 'Retry', '重試'),
            action: finalizing
                ? null
                : () {
                    ref.read(creationFinalizationProvider.notifier).retry();
                    ref.read(recoveryFinalizationProvider.notifier).retry();
                  },
          );
        } else if (widget.protected && !_controller.configured) {
          cover = const AppLockPanel(setup: true);
        } else if (_controller.enabled && !_controller.unlocked) {
          cover = LockSurface(
            title: lockText(context, '钱包已锁定', 'Wallet locked', '錢包已鎖定'),
            description: lockText(
              context,
              '使用生物识别或手机锁屏密码解锁',
              'Unlock with biometrics or your device screen lock',
              '使用生物辨識或手機鎖定密碼解鎖',
            ),
            issue: _controller.issue,
            busy: _controller.busy,
            actionLabel: lockText(context, '解锁钱包', 'Unlock wallet', '解鎖錢包'),
            action: () => _controller.unlock(lockReason(context)),
            extra: _controller.issue == AppLockIssue.unavailable
                ? TextButton(
                    onPressed: _controller.busy
                        ? null
                        : _controller.openSettings,
                    child: Text(
                      lockText(
                        context,
                        '前往系统设置',
                        'Open device settings',
                        '前往系統設定',
                      ),
                    ),
                  )
                : null,
          );
          if (!_autoAttempted && !_controller.obscured) {
            _autoAttempted = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && !_controller.unlocked && _controller.enabled) {
                unawaited(_controller.unlock(lockReason(context)));
              }
            });
          }
        } else {
          _autoAttempted = false;
        }
        if (_controller.obscured) {
          cover = const LockSurface(
            title: 'Qwold',
            description: '',
            busy: false,
          );
        }
        // Never mount protected content before the first successful unlock.
        // Once admitted, keep the navigator mounted so a lock preserves the page.
        if (cover == null) _childAdmitted = true;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (_childAdmitted || !widget.protected)
              ExcludeFocus(
                excluding: cover != null,
                child: TickerMode(
                  enabled: cover == null,
                  child: Offstage(offstage: cover != null, child: widget.child),
                ),
              ),
            if (cover != null) Theme(data: AppTheme.dark, child: cover),
          ],
        );
      },
    );
  }
}

class AppLockSettingsScreen extends StatelessWidget {
  const AppLockSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.dark,
    child: Scaffold(
      backgroundColor: const Color(0xFF0B0B0B),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0B0B),
        title: Text(lockText(context, 'App 安全锁', 'App lock', 'App 安全鎖')),
      ),
      body: const AppLockPanel(setup: false),
    ),
  );
}

class AppLockPanel extends ConsumerStatefulWidget {
  const AppLockPanel({required this.setup, super.key});
  final bool setup;

  @override
  ConsumerState<AppLockPanel> createState() => _AppLockPanelState();
}

class _AppLockPanelState extends ConsumerState<AppLockPanel> {
  @override
  void initState() {
    super.initState();
    unawaited(ref.read(appLockProvider).refreshCapabilities());
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.read(appLockProvider);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final enabled = controller.enabled;
        return LockSurface(
          title: widget.setup
              ? lockText(context, '保护你的钱包', 'Protect your wallet', '保護你的錢包')
              : lockText(
                  context,
                  enabled ? '安全锁已开启' : '安全锁未开启',
                  enabled ? 'App lock is on' : 'App lock is off',
                  enabled ? '安全鎖已開啟' : '安全鎖未開啟',
                ),
          description: lockText(
            context,
            '开启后，打开 App、手机锁屏或离开超过 30 秒后，需要验证身份。支持生物识别，也可使用手机锁屏密码。卡片密码仍用于卡片操作。',
            'Authenticate when opening the app, after locking your device, or after 30 seconds away. Use biometrics or your device screen lock. Your card password still protects card operations.',
            '開啟後，打開 App、手機鎖定或離開超過 30 秒後，需要驗證身分。支援生物辨識，也可使用手機鎖定密碼。卡片密碼仍用於卡片操作。',
          ),
          issue: controller.issue,
          busy: controller.busy,
          actionLabel: lockText(
            context,
            enabled ? '关闭安全锁' : '开启安全锁',
            enabled ? 'Turn off app lock' : 'Turn on app lock',
            enabled ? '關閉安全鎖' : '開啟安全鎖',
          ),
          action: () => controller.setEnabled(!enabled, lockReason(context)),
          blockBack: widget.setup,
          extra: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!controller.biometrics) ...[
                const SizedBox(height: 24),
                Text(
                  lockText(
                    context,
                    '尚未检测到可用的生物识别。你可以在手机系统设置中添加指纹或面容；不支持或不想添加，也可以不添加。iPhone 请在系统设置中进入“面容 ID／触控 ID 与密码”。',
                    'No usable biometrics detected. You may add a fingerprint or face in device settings, or leave it unset. On iPhone, open Face ID / Touch ID & Passcode in Settings.',
                    '尚未偵測到可用的生物辨識。你可以在手機系統設定中加入指紋或面容；不支援或不想加入，也可以不加入。iPhone 請在系統設定中進入「Face ID／Touch ID 與密碼」。',
                  ),
                  style: const TextStyle(
                    color: Color(0xFFA4A4A4),
                    fontSize: 13,
                    height: 1.6,
                  ),
                ),
                TextButton(
                  onPressed: controller.busy ? null : controller.openSettings,
                  child: Text(
                    lockText(
                      context,
                      '前往系统设置',
                      'Open device settings',
                      '前往系統設定',
                    ),
                  ),
                ),
              ],
              if (widget.setup)
                TextButton(
                  key: const Key('appLockSkip'),
                  onPressed: controller.busy ? null : controller.skipSetup,
                  child: Text(lockText(context, '暂不开启', 'Not now', '暫不開啟')),
                ),
            ],
          ),
        );
      },
    );
  }
}

class LockSurface extends StatelessWidget {
  const LockSurface({
    required this.title,
    required this.description,
    required this.busy,
    this.issue,
    this.actionLabel,
    this.action,
    this.extra,
    this.blockBack = true,
    super.key,
  });
  final String title;
  final String description;
  final bool busy;
  final AppLockIssue? issue;
  final String? actionLabel;
  final VoidCallback? action;
  final Widget? extra;
  final bool blockBack;

  String _issueText(BuildContext context) => switch (issue!) {
    AppLockIssue.cancelled => lockText(
      context,
      '验证已取消，请重新解锁',
      'Authentication cancelled. Try again.',
      '驗證已取消，請重新解鎖',
    ),
    AppLockIssue.unavailable => lockText(
      context,
      '系统认证不可用。请先在手机设置中配置锁屏密码或生物识别；已开启的安全锁不会自动关闭。',
      'System authentication unavailable. Set up a device screen lock or biometrics in Settings. App lock stays enabled.',
      '系統驗證不可用。請先在手機設定中配置鎖定密碼或生物辨識；已開啟的安全鎖不會自動關閉。',
    ),
    AppLockIssue.lockedOut => lockText(
      context,
      '生物识别暂时锁定，请使用系统锁屏密码或稍后重试',
      'Biometrics locked. Use your device screen lock or try again later.',
      '生物辨識暫時鎖定，請使用系統鎖定密碼或稍後重試',
    ),
    AppLockIssue.storage => lockText(
      context,
      '无法读取或保存安全设置，请重试',
      'Unable to read or save security settings. Try again.',
      '無法讀取或儲存安全設定，請重試',
    ),
    AppLockIssue.failed => lockText(
      context,
      '验证未完成，请重试',
      'Authentication incomplete. Try again.',
      '驗證未完成，請重試',
    ),
  };

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !blockBack,
    child: Material(
      color: const Color(0xFF0B0B0B),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 64).clamp(
                  0,
                  double.infinity,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 88,
                      height: 88,
                      decoration: BoxDecoration(
                        color: const Color(0xFF181818),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: const Color(0xFF292929)),
                      ),
                      child: const Icon(
                        Icons.lock_outline_rounded,
                        size: 38,
                        color: Color(0xFFF5F5F5),
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                  const Text(
                    'Qwold',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFF626262),
                      fontSize: 11,
                      letterSpacing: 2.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFF5F5F5),
                      fontSize: 26,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    description,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFA4A4A4),
                      fontSize: 14,
                      height: 1.7,
                    ),
                  ),
                  if (issue != null) ...[
                    const SizedBox(height: 20),
                    Text(
                      _issueText(context),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFA4A4A4),
                        height: 1.5,
                      ),
                    ),
                  ],
                  const SizedBox(height: 32),
                  if (busy)
                    const Center(
                      child: SizedBox.square(
                        dimension: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.5,
                          color: Color(0xFFA4A4A4),
                        ),
                      ),
                    )
                  else if (action != null)
                    FilledButton(
                      key: const Key('appLockAction'),
                      onPressed: action,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        backgroundColor: const Color(0xFF1A1A1A),
                        foregroundColor: const Color(0xFFF5F5F5),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: const BorderSide(color: Color(0xFF292929)),
                        ),
                      ),
                      child: Text(actionLabel ?? ''),
                    ),
                  ?extra,
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
