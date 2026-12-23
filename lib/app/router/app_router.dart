import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/onboarding/domain/wallet_setup_flow.dart';
import 'package:qwold/features/onboarding/presentation/launch_screen.dart';
import 'package:qwold/features/onboarding/presentation/privacy_screen.dart';
import 'package:qwold/features/onboarding/presentation/terms_screen.dart';
import 'package:qwold/features/onboarding/presentation/wallet_setup_screen.dart';
import 'package:qwold/features/onboarding/presentation/welcome_screen.dart';
import 'package:qwold/features/wallet/presentation/receive_address_list_screen.dart';
import 'package:qwold/features/wallet/presentation/send_token_list_screen.dart';
import 'package:qwold/features/wallet/presentation/transfer_form_screen.dart';
import 'package:qwold/features/wallet/presentation/wallet_management_screen.dart';
import 'package:qwold/features/wallet/presentation/wallet_shell_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

abstract final class AppRoutes {
  static const wallets = '/wallets';
  static const launch = '/';
  static const terms = '/terms';
  static const privacy = '/privacy';
  static const welcome = '/welcome';
  static const createWallet = '/wallet/create';
  static const recoverWallet = '/wallet/recover';
  static const wallet = '/wallet';
  static const receive = '/wallet/receive';
  static const transferForm = '/wallet/send/form';
  static const send = '/wallet/send';
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final session = ref.watch(
    walletSessionProvider.select((s) => (s.generation, s.signedOut)),
  );
  final router = GoRouter(
    initialLocation: session.$1 == 0
        ? AppRoutes.launch
        : session.$2
        ? AppRoutes.welcome
        : AppRoutes.wallet,
    routes: [
      GoRoute(
        path: AppRoutes.wallets,
        builder: (context, state) => const WalletManagementScreen(),
      ),
      GoRoute(
        path: AppRoutes.launch,
        builder: (context, state) => const LaunchScreen(),
      ),
      GoRoute(
        path: AppRoutes.terms,
        builder: (context, state) => const TermsScreen(),
      ),
      GoRoute(
        path: AppRoutes.privacy,
        builder: (context, state) => const PrivacyScreen(),
      ),
      GoRoute(
        path: AppRoutes.welcome,
        builder: (context, state) => const WelcomeScreen(),
      ),
      GoRoute(
        path: AppRoutes.createWallet,
        builder: (context, state) =>
            const WalletSetupScreen(kind: WalletSetupKind.creation),
      ),
      GoRoute(
        path: AppRoutes.recoverWallet,
        builder: (context, state) =>
            const WalletSetupScreen(kind: WalletSetupKind.recovery),
      ),
      GoRoute(
        path: AppRoutes.wallet,
        builder: (context, state) =>
            WalletShellScreen(submittedSignal: state.extra),
      ),
      GoRoute(
        path: AppRoutes.receive,
        builder: (context, state) => const ReceiveAddressListScreen(),
      ),
      GoRoute(
        path: AppRoutes.send,
        builder: (context, state) => const SendTokenListScreen(),
      ),
      GoRoute(
        path: AppRoutes.transferForm,
        builder: (context, state) =>
            TransferFormScreen(asset: state.extra! as TransferFormAsset),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
