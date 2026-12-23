import 'dart:async';
import 'dart:io';

import 'package:qwold/features/wallet/presentation/wallet_assets_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('classifies connectivity failures separately from server failures', () {
    expect(
      isWalletBalanceConnectivityError(
        const SocketException('Failed host lookup'),
      ),
      isTrue,
    );
    expect(
      isWalletBalanceConnectivityError(TimeoutException('request timed out')),
      isTrue,
    );
    expect(
      isWalletBalanceConnectivityError(
        const HttpException('503 Service Unavailable'),
      ),
      isFalse,
    );
  });
}
