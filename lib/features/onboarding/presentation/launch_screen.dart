import 'package:qwold/app/router/app_router.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/onboarding/domain/launch_destination.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class LaunchScreen extends ConsumerStatefulWidget {
  const LaunchScreen({super.key});

  @override
  ConsumerState<LaunchScreen> createState() => _LaunchScreenState();
}

class _LaunchScreenState extends ConsumerState<LaunchScreen> {
  bool _navigated = false;

  @override
  Widget build(BuildContext context) {
    final destination = ref.watch(launchDestinationProvider);
    destination.whenData(_navigate);
    return Scaffold(
      backgroundColor: const Color(0xFF0B0B0B),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Image.asset(
              'assets/images/launch_branding.png',
              width: 300,
              height: 220,
              fit: BoxFit.contain,
              gaplessPlayback: true,
            ),
          ),
          if (destination.hasError)
            Center(
              child: _LaunchError(
                onRetry: () => ref.invalidate(launchDestinationProvider),
              ),
            ),
        ],
      ),
    );
  }

  void _navigate(LaunchDestination destination) {
    if (_navigated) return;
    _navigated = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.go(switch (destination) {
        LaunchDestination.terms => AppRoutes.terms,
        LaunchDestination.privacy => AppRoutes.privacy,
        LaunchDestination.welcome => AppRoutes.welcome,
        LaunchDestination.wallet => AppRoutes.wallet,
      });
    });
  }
}

class _LaunchError extends StatelessWidget {
  const _LaunchError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            strings.startupFailed,
            style: const TextStyle(color: Color(0xFFA4A4A4)),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: onRetry,
            style: FilledButton.styleFrom(
              foregroundColor: const Color(0xFFF5F5F5),
              backgroundColor: const Color(0xFF1A1A1A),
              minimumSize: const Size(120, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: Color(0xFF292929)),
              ),
            ),
            child: Text(strings.retry),
          ),
        ],
      ),
    );
  }
}
