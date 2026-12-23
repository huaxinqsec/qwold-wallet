import 'dart:typed_data';

import 'package:qwold/core/nfc/protocol/hex_codec.dart';

abstract final class WalletCardIssuerConfig {
  static const productionIssuerKeyId = 0x10;

  static final Map<int, Uint8List> productionTrustedIssuerKeys =
      Map.unmodifiable({
        productionIssuerKeyId: hexToBytes(
          '04c163534d8003f51352de772defca4e26759848742cb316d9e295dc3127ecb349c400ec7764ef883776669a36ef839e6ed5f947f0ae06dd2c079525fa7bf98f56',
        ),
      });

  static final Map<int, Uint8List> trustedIssuerKeys =
      productionTrustedIssuerKeys;
}
