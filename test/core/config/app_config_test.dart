import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ignores saved testnet and starts on mainnet across restarts', () async {
    final selection = _SavedNetwork();
    for (var restart = 0; restart < 2; restart++) {
      final container = ProviderContainer(
        overrides: [
          networkSelectionRepositoryProvider.overrideWithValue(selection),
        ],
      );
      expect(container.read(walletNetworkProvider), WalletNetwork.mainnet);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(appConfigProvider).network, 'mainnet');
      expect(selection.readCount, 0);
      container.dispose();
    }
  });

  test('default configuration is valid and uses HTTPS', () {
    final config = AppConfig.fromEnvironment();

    expect(config.environment, AppEnvironment.development);
    expect(config.apiBaseUri.scheme, 'https');
    expect(config.network, 'mainnet');
    expect(config.isMainnet, isTrue);
    expect(config.isProduction, isFalse);
  });
}

class _SavedNetwork implements NetworkSelectionRepository {
  WalletNetwork network = WalletNetwork.testnet;
  int readCount = 0;

  @override
  Future<WalletNetwork> getCurrent() async {
    readCount++;
    return network;
  }

  @override
  Future<void> select(WalletNetwork selected) async => network = selected;
}
