import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/application/earn_positions_provider.dart';
import 'package:qwold/features/earn/domain/earn_activity.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final earnActivityRefreshProvider = Provider.autoDispose<Object>(
  (ref) => Object(),
);

final earnActivityPageLoaderProvider =
    Provider<Future<EarnActivityPage> Function(String, int)>((ref) {
      return (walletId, offset) async {
        final generation = ref.read(walletSessionProvider).generation;
        if (ref.read(walletNetworkProvider) != WalletNetwork.mainnet) {
          throw StateError('Aave activity is available on mainnet');
        }
        final wallets = await ref.read(walletRepositoryProvider.future);
        if ((await wallets.getCurrent())?.id != walletId) {
          throw StateError('Wallet changed');
        }
        final data = await ref
            .read(earnPositionsClientProvider)
            .activity(walletId, 'mainnet', offset);
        if (generation != ref.read(walletSessionProvider).generation ||
            (await wallets.getCurrent())?.id != walletId ||
            ref.read(walletNetworkProvider) != WalletNetwork.mainnet) {
          throw StateError('Wallet context changed');
        }
        return EarnActivityPage.fromJson(data);
      };
    });
