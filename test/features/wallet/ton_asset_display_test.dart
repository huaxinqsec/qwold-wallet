import 'package:qwold/features/wallet/data/transaction_history_repository.dart';
import 'package:qwold/features/wallet/domain/asset_display.dart';
import 'package:qwold/features/wallet/presentation/transfer_confirm_screen.dart';
import 'package:qwold/features/wallet/presentation/transfer_form_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('legacy TON transfer keeps signing identity while displaying GRAM', () {
    const asset = TransferFormAsset(
      symbol: 'TON',
      chainCode: 'TON',
      networkName: 'Ton',
      networkSymbol: 'TON',
      senderAddress: 'ton-address',
      balance: 1,
      decimals: 9,
    );
    expect(asset.displaySymbol, 'GRAM');
    expect(asset.displayFeeSymbol, 'GRAM');
    expect(transferConfirmNetworkName(asset), 'TON');
    expect(asset.symbol, 'TON');
    expect(asset.chainCode, 'TON');
    expect(asset.decimals, 9);
  });

  test('only TON native coins are renamed, including legacy history', () {
    for (final symbol in ['TON', 'TONCOIN', 'GRAM']) {
      expect(
        walletAssetDisplaySymbol(
          chainCode: 'TON',
          symbol: symbol,
          isToken: false,
        ),
        'GRAM',
      );
    }
    expect(
      walletAssetDisplaySymbol(chainCode: 'TON', symbol: 'TON', isToken: true),
      'TON',
    );
    expect(
      walletAssetDisplaySymbol(
        chainCode: 'EVM:1',
        symbol: 'TON',
        isToken: false,
      ),
      'TON',
    );
    final history = TransactionRecord.fromJson({
      'chain': 'TON',
      'symbol': 'TON',
    });
    expect(history.displaySymbol, 'GRAM');
    expect(history.symbol, 'TON');
    final token = TransactionRecord.fromJson({
      'chain': 'TON',
      'symbol': 'TON',
      'contractAddress': 'jetton-master',
    });
    expect(token.displaySymbol, 'TON');
  });
}
