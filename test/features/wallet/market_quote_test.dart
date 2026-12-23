import 'package:qwold/features/wallet/domain/market_quote.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('TON native uses the renamed GRAM market for price and change', () {
    const quotes = {
      'gram': {'usd': 1.2349, 'usd_24h_change': 2.47},
      'ton': {'usd': 999},
    };
    for (final symbol in ['TON', 'TONCOIN', 'GRAM']) {
      final quote = walletAssetMarketQuote(
        quotes,
        symbol: symbol,
        isToken: false,
        chainCode: 'TON',
      );
      expect(quote?['usd'], 1.2349);
      expect(quote?['usd_24h_change'], 2.47);
    }
    expect(
      walletAssetMarketQuote(
        quotes,
        symbol: 'GRAM',
        isToken: true,
        chainCode: 'TON',
        contractAddress: 'unrelated-jetton',
      ),
      isNull,
    );
    expect(
      walletAssetMarketQuote(
        quotes,
        symbol: 'TON',
        isToken: false,
        chainCode: 'OTHER',
      )?['usd'],
      999,
    );
  });

  test(
    'canonical WSOL uses SOL price and change without renaming the asset',
    () {
      const quotes = {
        'sol': {'usd': 100, 'usd_24h_change': 2.5},
        'wsol': {'usd': 999},
      };
      for (final chain in ['SOL', 'SOLANA', ' solana ']) {
        final quote = walletAssetMarketQuote(
          quotes,
          symbol: 'WSOL',
          isToken: true,
          chainCode: chain,
          contractAddress: 'So11111111111111111111111111111111111111112',
        );
        expect(quote?['usd'], 100);
        expect(quote?['usd_24h_change'], 2.5);
        expect(0.05110784 * (quote!['usd'] as num), closeTo(5.110784, 1e-10));
      }
    },
  );

  test('SOL valuation requires the correct chain and exact WSOL mint', () {
    for (final identity in [
      ('SOLANA', 'another-mint'),
      ('EVM:1', 'So11111111111111111111111111111111111111112'),
      ('SOLANA', 'so11111111111111111111111111111111111111112'),
      ('SOLANA', ''),
    ]) {
      expect(
        walletAssetMarketQuote(
          const {
            'sol': {'usd': 100},
          },
          symbol: 'WSOL',
          isToken: true,
          nativeSymbol: 'SOL',
          chainCode: identity.$1,
          contractAddress: identity.$2,
        ),
        isNull,
      );
    }
    expect(
      walletAssetMarketQuote(
        const {},
        symbol: 'WSOL',
        isToken: true,
        chainCode: 'SOLANA',
        contractAddress: 'So11111111111111111111111111111111111111112',
      ),
      isNull,
    );
  });

  test('new tokens match symbol quotes without contract bindings', () {
    const quotes = {
      'pepe': {'usd': 0.000004093, 'usd_24h_change': 5.4},
      'new': {'usd': 2},
      'eth': {'usd': 2435.49},
    };
    expect(
      walletAssetMarketQuote(quotes, symbol: ' PEPE ', isToken: true)?['usd'],
      0.000004093,
    );
    expect(
      walletAssetMarketQuote(
        quotes,
        symbol: 'PEPE',
        isToken: true,
      )?['usd_24h_change'],
      5.4,
    );
    expect(
      walletAssetMarketQuote(quotes, symbol: 'NEW', isToken: true)?['usd'],
      2,
    );
  });

  test('missing token quotes never use the native chain price', () {
    expect(
      walletAssetMarketQuote(
        const {
          'eth': {'usd': 2435.49},
        },
        symbol: 'MISSING',
        isToken: true,
        nativeSymbol: 'ETH',
      ),
      isNull,
    );
    for (final price in [0, -1, double.nan, double.infinity]) {
      expect(
        walletAssetMarketQuote(
          {
            'pepe': {'usd': price},
          },
          symbol: 'PEPE',
          isToken: true,
        ),
        isNull,
      );
    }
  });

  test('uses live symbol quote instead of zero stored price', () {
    final usd = walletUsdPrice(
      quotes: const {
        'eth': {'usd': 3250.5},
      },
      symbol: 'ETH',
      fallback: 0,
    );

    expect(usd, 3250.5);
  });

  test('matches market quote keys case-insensitively', () {
    final usd = walletUsdPrice(
      quotes: const {
        'USDT': {'usd': '1.0'},
      },
      symbol: 'usdt',
      fallback: 0,
    );

    expect(usd, 1);
  });

  test('uses the native BNB market alias', () {
    final usd = walletUsdPrice(
      quotes: const {
        'binancecoin': {'usd': 610.25},
      },
      symbol: 'BNB',
      fallback: 0,
    );

    expect(usd, 610.25);
  });

  test('keeps stored price until a live quote arrives', () {
    final usd = walletUsdPrice(
      quotes: const {},
      symbol: 'SOL',
      fallback: 145.75,
    );

    expect(usd, 145.75);
  });
}
