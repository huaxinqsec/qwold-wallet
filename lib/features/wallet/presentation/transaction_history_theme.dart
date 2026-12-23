part of 'transaction_history_screen.dart';

/// Each route listens directly so captured modal themes stay in sync.
class _HistoryThemeScope extends ConsumerWidget {
  const _HistoryThemeScope({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final light = ref.watch(appThemeProvider) == AppThemeChoice.light;
    final theme = AppTheme.buttonAppearance(Theme.of(context), light: light);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: light ? Brightness.dark : Brightness.light,
        statusBarBrightness: light ? Brightness.light : Brightness.dark,
      ),
      child: Theme(
        data: light
            ? theme.copyWith(
                brightness: Brightness.light,
                colorScheme: AppTheme.light.colorScheme.copyWith(
                  brightness: Brightness.light,
                  primary: const Color(0xFF000000),
                  onPrimary: Colors.white,
                  surface: Colors.white,
                  onSurface: Colors.black,
                  onSurfaceVariant: const Color(0xFF525252),
                ),
                textSelectionTheme: const TextSelectionThemeData(
                  cursorColor: Color(0xFF000000),
                  selectionColor: Color(0x66BDBDBD),
                  selectionHandleColor: Color(0xFF000000),
                ),
                splashColor: const Color(0x33BDBDBD),
                highlightColor: const Color(0x66F0F0F0),
              )
            : theme,
        child: _HistoryAppearance(light: light, child: child),
      ),
    );
  }
}

class _HistoryAppearance extends InheritedWidget {
  const _HistoryAppearance({required this.light, required super.child});
  final bool light;
  @override
  bool updateShouldNotify(_HistoryAppearance oldWidget) =>
      light != oldWidget.light;
}

bool _historyLight(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<_HistoryAppearance>()!.light;

Color _historyColor(BuildContext context, Color dark) =>
    _historyColorValue(_historyLight(context), dark);

Color _historyColorValue(bool light, Color dark) {
  if (!light) return dark;
  return switch (dark.toARGB32()) {
    0xFF0B0B0B => const Color(0xFFF4F4F4),
    0xFF181818 => Colors.white,
    0xFF292929 || 0xFF202020 => const Color(0xFFE3E3E3),
    0xFFF5F5F5 => Colors.black,
    0xFFA4A4A4 || 0xFF626262 => const Color(0xFF525252),
    0xFF111111 || 0xFF1A1A1A => const Color(0xFFF0F0F0),
    _ => dark,
  };
}
