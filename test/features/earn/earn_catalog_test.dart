import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/features/earn/data/aave_earn_repository.dart';
import 'package:qwold/features/earn/domain/earn_catalog.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

EarnCatalog fixture(DateTime time) => EarnCatalog(
  updatedAt: time,
  networks: const [
    EarnNetwork(id: 1, name: 'Ethereum'),
    EarnNetwork(id: 56, name: 'BSC'),
  ],
  assets: [
    for (final chain in [1, 56])
      EarnAsset(
        networkId: chain,
        market: chain == 1 ? 'AaveV3Ethereum' : 'AaveV3BNB',
        marketAddress: '0xpool$chain',
        address: '0xtoken$chain',
        symbol: 'USDC',
        name: 'USD Coin',
        imageUrl: '',
        apy: chain == 1 ? .0387 : .0329,
        paused: false,
        frozen: false,
      ),
    const EarnAsset(
      networkId: 1,
      market: 'AaveV3Ethereum',
      marketAddress: '0xpool1',
      address: '0xweth',
      symbol: 'WETH',
      name: 'Wrapped Ether',
      imageUrl: '',
      apy: .013,
      paused: false,
      frozen: false,
    ),
  ],
);

void main() {
  final now = DateTime.utc(2026, 10, 22, 8);
  test(
    'recommended order verifies addresses and groups symbols before APY',
    () {
      EarnAsset token(
        String symbol,
        String address,
        double apy, {
        int chain = 1,
        String market = 'pool',
      }) => EarnAsset.fromJson({
        ...fixture(now).assets.first.toJson(),
        'symbol': symbol,
        'address': address,
        'networkId': chain,
        'marketAddress': market,
        'apy': apy,
      });
      final assets = [
        token('ZZZ', '0xunknown', .9),
        token('WETH', '0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2', .02),
        token('WBTC', '0x2260FAC5E5542a773Aa44fBCfeDf7C193bc2C599', .01),
        token('DAI', '0x6B175474E89094C44Da98b954EedeAC495271d0F', .03),
        token('USDC', '0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48', .04),
        token('USDT', '0xdAC17F958D2ee523a2206206994597C13D831ec7', .03),
        token(
          'USDC',
          '0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48',
          .06,
          market: 'pool2',
        ),
        token('USDT', '0xfake', .99),
        token(
          'USDT',
          '0xdAC17F958D2ee523a2206206994597C13D831ec7',
          .99,
          chain: 999,
        ),
        token('AAA', '0xother', .001),
      ];
      final catalog = EarnCatalog(
        networks: fixture(now).networks,
        assets: assets,
        updatedAt: now,
      );
      final sorted = catalog.filter();
      expect(sorted.map((a) => a.symbol), [
        'USDT',
        'USDC',
        'USDC',
        'DAI',
        'WBTC',
        'WETH',
        'AAA',
        'USDT',
        'USDT',
        'ZZZ',
      ]);
      expect(sorted[1].apy, .06);
      expect(sorted[2].apy, .04);
      expect(catalog.assets.first.symbol, 'ZZZ');
      expect(catalog.filter(query: 'USDC').map((a) => a.apy), [.06, .04]);
      expect(catalog.filter().map((a) => a.id), sorted.map((a) => a.id));
    },
  );
  test(
    'visibility filters use raw APY and combine with network and search',
    () {
      final base = fixture(now);
      final assets = [
        for (final entry in [
          ('ZERO', 0.0, false, false),
          ('TINY', 0.000001, false, false),
          ('BOUNDARY', .0001, false, false),
          ('BELOW', .00009999, false, false),
          ('PAUSED', .02, true, false),
          ('FROZEN', .03, false, true),
          ('BOTH', 0.0, false, true),
        ])
          EarnAsset.fromJson({
            ...base.assets.first.toJson(),
            'symbol': entry.$1,
            'address': '0x${entry.$1}',
            'apy': entry.$2,
            'paused': entry.$3,
            'frozen': entry.$4,
          }),
      ];
      final catalog = EarnCatalog(
        networks: base.networks,
        assets: assets,
        updatedAt: now,
      );
      expect(catalog.filter().map((a) => a.symbol), ['BOUNDARY']);
      expect(catalog.filter().single.apyLabel, '0.01%');
      expect(catalog.filter(query: 'BOTH'), isEmpty);
      expect(catalog.filter(query: '0xboth'), isEmpty);
      expect(catalog.filter(networkId: 56), isEmpty);
      expect(catalog.assets.length, 7);
    },
  );
  test('symbol grouping preserves network and market records and searches full groups', () {
    final base = fixture(now);
    final extra = EarnAsset.fromJson({
      ...base.assets.first.toJson(),
      'symbol': 'usdc',
      'marketAddress': '0xanotherPool',
      'apy': '.08',
    });
    final catalog = EarnCatalog(
      networks: base.networks,
      assets: [...base.assets, extra],
      updatedAt: now,
    );
    final group = catalog.groups(query: '0xtoken56').single;
    expect(group.assets.length, 3);
    expect(group.networkCount, 2);
    expect(group.best.apy, .08);
    expect(catalog.groups().length, 2);
    expect(group.assets.map((a) => a.apy), [.08, .0387, .0329]);
    expect(catalog.assets.length, 4);
    expect(catalog.groups(query: 'missing'), isEmpty);
  });

  test('symbol groups sort by highest APY with alphabetical ties', () {
    final base = fixture(now);
    final catalog = EarnCatalog(
      networks: base.networks,
      updatedAt: now,
      assets: [
        for (final entry in [
          ('USDC', .03),
          ('ZZZ', .09),
          ('AAA', .09),
          ('USDC', .12),
        ])
          EarnAsset.fromJson({
            ...base.assets.first.toJson(),
            'symbol': entry.$1,
            'address': '0x${entry.$1}${entry.$2}',
            'apy': entry.$2,
          }),
      ],
    );
    expect(catalog.groups().map((g) => g.symbol), ['USDC', 'AAA', 'ZZZ']);
    expect(catalog.groups().map((g) => g.best.apy), [.12, .09, .09]);
    expect(catalog.groups(query: 'ZZ').single.symbol, 'ZZZ');
    expect(catalog.assets.first.apy, .03);
  });
  test('filters without merging markets, formats APY ratios and expires at 5 minutes', () {
    final catalog = EarnCatalog.fromJson(fixture(now).toJson());
    expect(catalog.filter().length, 3);
    expect(catalog.filter(networkId: 56, query: 'usdc').single.networkId, 56);
    expect(catalog.filter(query: 'wrapped').single.symbol, 'WETH');
    expect(catalog.filter(query: '0xtoken56').single.networkId, 56);
    expect(catalog.assets.first.apyLabel, '3.87%');
    expect(catalog.isFresh(now.add(const Duration(minutes: 4))), isTrue);
    expect(catalog.isFresh(now.add(const Duration(minutes: 5))), isFalse);
    expect(catalog.isFresh(now.subtract(const Duration(seconds: 1))), isFalse);
  });

  test('disk cache avoids API calls; force refresh coalesces and persists complete supply data', () async {
    var disk = jsonEncode(fixture(now).toJson());
    var writes = 0;
    final gate = Completer<void>();
    var loaded = 0;
    var serverCalls = 0;
    final repository = AaveEarnRepository(
      now: () => now,
      readCache: () async => disk,
      writeCache: (value) async {
        writes++;
        disk = value;
      },
      catalogLoader: () async {
        serverCalls++;
        await gate.future;
        loaded++;
        return EarnCatalog(
          networks: const [EarnNetwork(id: 1, name: 'Ethereum')],
          assets: [
            EarnAsset(
              networkId: 1,
              market: 'AaveV3Ethereum',
              marketAddress: '0xpool',
              address: '0xtoken',
              symbol: 'USDC',
              name: 'USD Coin',
              imageUrl: '',
              apy: .04,
              paused: false,
              frozen: false,
            ),
          ],
          updatedAt: now,
        ).toJson();
      },
    );
    expect((await repository.load()).assets.length, 3);
    expect(serverCalls, 0);
    final first = repository.load(force: true);
    final second = repository.load(force: true);
    gate.complete();
    final result = await Future.wait([first, second]);
    expect(serverCalls, 1);
    expect(writes, 1);
    expect(result.first.assets.single.apyLabel, '4.00%');
    expect(loaded, 1);
    expect(identical(result.first, result.last), isTrue);
  });

  test('expired cache refresh failure remains explicit and preserves old timestamp', () async {
    final old = fixture(now.subtract(const Duration(minutes: 6)));
    var calls = 0;
    final repository = AaveEarnRepository(
      now: () => now,
      readCache: () async => jsonEncode(old.toJson()),
      writeCache: (_) async => fail('must not persist failed requests'),
      catalogLoader: () async {
        calls++;
        throw TimeoutException('offline');
      },
    );
    await expectLater(repository.load(), throwsA(isA<TimeoutException>()));
    expect((await repository.readCached())!.updatedAt, old.updatedAt);
    await expectLater(repository.load(), throwsA(isA<TimeoutException>()));
    expect(calls, 2);
  });

  test('server request uses the existing timestamp signature and decodes its catalog', () async {
    final catalog = fixture(now);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final received = Completer<HttpRequest>();
    server.listen((request) async {
      received.complete(request);
      final timestamp = request.uri.queryParameters['timestamp']!;
      const key = r'9$kP7sR2vBn5@zXqLgT8mDf3&cJwYhN0aU6';
      final expected = sha1
          .convert(utf8.encode(base64Encode(utf8.encode('$timestamp$key'))))
          .toString();
      expect(request.uri.path, '/nova-earn/aave/catalog');
      expect(request.method, 'GET');
      expect(request.headers.value('token'), expected);
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'code': 200, 'data': catalog.toJson()}));
      await request.response.close();
    });
    final config = AppConfig(
      environment: AppEnvironment.development,
      apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
      network: 'mainnet',
    );
    final result = await AaveEarnRepository.fetchCatalog(config);
    expect((await received.future).uri.path, '/nova-earn/aave/catalog');
    expect(EarnCatalog.fromJson(result).assets.length, 3);
  });
}
