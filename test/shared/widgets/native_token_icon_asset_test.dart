import 'package:qwold/shared/widgets/native_token_icon_asset.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'local artwork paths preserve absence, URLs and valid resource paths',
    () {
      expect(walletTokenLocalAsset(''), isNull);
      expect(walletTokenLocalAsset('  '), isNull);
      expect(walletTokenLocalAsset('https://example.com/jst.png'), isNull);
      expect(
        walletTokenLocalAsset('usdc_icon.png'),
        'assets/native_wallet/usdc_icon.png',
      );
      expect(walletTokenLocalAsset('assets/custom.svg'), 'assets/custom.svg');
    },
  );
  test('native OKX network URL mappings use bundled images', () {
    expect(
      nativeTokenIconAsset(
        'XLM',
        'https://www.okx.com/cdn/assets/imgs/221/981829683E838EC1.png?size=32',
      ),
      'assets/native_wallet/stellar_network_icon.png',
    );
    expect(
      nativeTokenIconAsset(
        'XRP',
        'https://www.okx.com/cdn/announce/20230419/1681875637926ca623341-1b36-4572-b1f7-8132abf5aa38.png',
      ),
      'assets/native_wallet/xrp_network_icon.png',
    );
  });

  test('native symbols prefer local icons over remote catalog URLs', () {
    for (final symbol in ['BNB', 'SOL', 'TRX', 'ETH']) {
      expect(
        nativeTokenIconAsset(
          ' ${symbol.toLowerCase()} ',
          'https://example.com/icon.png',
        ),
        'assets/native_wallet/${symbol.toLowerCase()}_icon.png',
      );
    }
  });

  test('remote images are not interpreted as local asset paths', () {
    for (final icon in [
      'https://example.com/token.png',
      'https://example.com/token.svg',
      'https://example.com/token.png?size=32',
    ]) {
      expect(nativeTokenIconAsset('TOKEN', icon), isNull);
    }
  });

  test('local paths and native aliases remain supported', () {
    expect(
      nativeTokenIconAsset('TOKEN', 'assets/images/token.png'),
      'assets/images/token.png',
    );
    expect(
      nativeTokenIconAsset('TOKEN', 'token.svg'),
      'assets/native_wallet/token.svg',
    );
    expect(nativeTokenIconAsset('TRON'), 'assets/native_wallet/trx_icon.png');
    expect(nativeTokenIconAsset('USDG'), 'assets/native_wallet/usdg_icon.png');
    expect(
      nativeTokenIconAsset('STELLAR'),
      'assets/native_wallet/stellar_network_icon.png',
    );
    expect(
      nativeTokenIconAsset('XLM'),
      'assets/native_wallet/stellar_network_icon.png',
    );
    expect(
      nativeTokenIconAsset('XRP'),
      'assets/native_wallet/xrp_network_icon.png',
    );
    expect(
      nativeTokenIconAsset('Ripple'),
      'assets/native_wallet/xrp_network_icon.png',
    );
    expect(
      nativeTokenIconAsset('POL'),
      'assets/native_wallet/pol_6000_new.png',
    );
    expect(
      nativeTokenIconAsset('COSMOS'),
      'assets/native_wallet/atom_icon.svg',
    );
    expect(nativeTokenIconAsset('ATOM'), 'assets/native_wallet/atom_icon.svg');
  });
}
