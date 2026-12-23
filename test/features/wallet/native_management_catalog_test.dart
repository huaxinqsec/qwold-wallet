import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/features/wallet/data/asset_selection_repository.dart';
import 'package:qwold/features/wallet/data/native_management_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('asset selection ids normalize chain aliases and native ids', () {
    expect(assetSelectionId('APT', 'apt'), 'APTOS|APT');
    expect(assetSelectionId('aptos', 'APT'), 'APTOS|APT');
    expect(assetSelectionId('EVM:137', 'POL'), '137|POL');
    expect(assetSelectionId('Polygon', 'pol'), '137|POL');
    expect(normalizeAssetSelectionId('Aptos-APT'), 'APTOS|APT');
    expect(normalizeAssetSelectionId('Tron-TRX'), 'TRON|TRX');
    expect(assetSelectionId('XLM', 'XLM'), 'STELLAR|XLM');
    expect(normalizeAssetSelectionId('Stellar-XLM'), 'STELLAR|XLM');
  });

  test('selected testnet catalog coins remain asset-list candidates', () {
    const aptosAddress = AddressRecord(
      walletId: 'wallet',
      tokenCode: 'APTOS',
      network: WalletNetwork.testnet,
      address: '0xaptos',
      addressType: AddressType.defaultAddress,
      balance: 0,
    );
    final tokens = mergeAddressBackedTokens(
      const [],
      const [aptosAddress],
      const [],
      WalletNetwork.testnet,
    );

    expect(tokens, hasLength(1));
    expect(tokens.single.code, 'APTOS');
    expect(tokens.single.name, 'Aptos');
    expect(
      assetSelectionId(tokens.single.code, 'APT'),
      assetSelectionId('APTOS', 'APT'),
    );
  });

  test('airdrop native chains are available on both networks', () {
    for (final network in WalletNetwork.values) {
      final catalog = mergeNativeManagementCatalog([], network);
      expect(
        nativeManagementCoinForChain(catalog, 'STELLAR')?['symbol'],
        'XLM',
      );
      expect(nativeManagementCoinForChain(catalog, 'XLM')?['symbol'], 'XLM');
      expect(nativeManagementCoinForChain(catalog, 'XRP')?['symbol'], 'XRP');
      expect(nativeManagementCoinForChain(catalog, 'FLOW')?['symbol'], 'FLOW');
    }
  });

  test('contract catalog metadata replaces Tron address placeholders', () {
    const walletAddress = 'TAEEr9NQiypGnHLWSNjDjmaFUKooq6mmaL';
    const contractAddress = 'TNuoKL1ni8aoshfFL1ASca1Gou9RXwAzfn';
    final addresses = reconcileContractTokenMetadata(
      const [
        AddressRecord(
          walletId: 'wallet',
          tokenCode: 'TRON',
          network: WalletNetwork.testnet,
          address: walletAddress,
          addressType: AddressType.contract,
          symbol: 'BTT',
          balance: 9999895.48,
        ),
        AddressRecord(
          walletId: 'wallet',
          tokenCode: 'TRON',
          network: WalletNetwork.testnet,
          address: walletAddress,
          addressType: AddressType.contract,
          symbol: 'TNuoKL...Azfn',
          balance: 9999895.48,
          contractAddress: contractAddress,
        ),
      ],
      const [
        {
          'chainId': 'tron',
          'address': contractAddress,
          'symbol': 'BTT',
          'name': 'BitTorrent',
          'icon': 'https://example.com/btt.png',
        },
      ],
    );

    expect(addresses, hasLength(1));
    expect(addresses.single.symbol, 'BTT');
    expect(addresses.single.name, 'BitTorrent');
    expect(addresses.single.contractAddress, contractAddress);
  });

  test('deduplicates Tron contracts stored under symbol and chain codes', () {
    const walletAddress = 'TAEEr9NQiypGnHLWSNjDjmaFUKooq6mmaL';
    const contractAddress = 'TNuoKL1ni8aoshfFL1ASca1Gou9RXwAzfn';
    final addresses = reconcileContractTokenMetadata(
      const [
        AddressRecord(
          walletId: 'wallet',
          tokenCode: 'BTT',
          network: WalletNetwork.testnet,
          address: walletAddress,
          addressType: AddressType.contract,
          symbol: 'BTT',
          balance: 9999895.48,
          contractAddress: contractAddress,
        ),
        AddressRecord(
          walletId: 'wallet',
          tokenCode: 'TRON',
          network: WalletNetwork.testnet,
          address: walletAddress,
          addressType: AddressType.contract,
          symbol: 'TNuoKL...Azfn',
          balance: 9999895.48,
          contractAddress: contractAddress,
        ),
      ],
      const [
        {
          'chainId': 'tron',
          'address': contractAddress,
          'symbol': 'BTT',
          'name': 'BitTorrent',
        },
      ],
    );

    expect(addresses, hasLength(1));
    expect(addresses.single.tokenCode, 'TRON');
    expect(addresses.single.symbol, 'BTT');
    expect(addresses.single.balance, 9999895.48);
  });

  test('removes legacy BTT placeholder without a contract address', () {
    const walletAddress = 'TAEEr9NQiypGnHLWSNjDjmaFUKooq6mmaL';
    const contractAddress = 'TNuoKL1ni8aoshfFL1ASca1Gou9RXwAzfn';
    final addresses = reconcileContractTokenMetadata(
      const [
        AddressRecord(
          walletId: 'wallet',
          tokenCode: 'BTT',
          network: WalletNetwork.testnet,
          address: walletAddress,
          addressType: AddressType.contract,
          symbol: 'BTT',
          balance: 425131.782,
        ),
        AddressRecord(
          walletId: 'wallet',
          tokenCode: 'TRON',
          network: WalletNetwork.testnet,
          address: walletAddress,
          addressType: AddressType.contract,
          symbol: 'BTT',
          balance: 425131.782,
          contractAddress: contractAddress,
        ),
      ],
      const [
        {
          'chainId': 'tron',
          'address': contractAddress,
          'symbol': 'BTT',
          'name': 'BitTorrent',
        },
      ],
    );

    expect(addresses, hasLength(1));
    expect(addresses.single.tokenCode, 'TRON');
    expect(addresses.single.contractAddress, contractAddress);
  });

  test('removes a contract token placeholder without metadata', () {
    final addresses = reconcileContractTokenMetadata(const [
      AddressRecord(
        walletId: 'wallet',
        tokenCode: 'BTT',
        network: WalletNetwork.testnet,
        address: 'TAEEr9NQiypGnHLWSNjDjmaFUKooq6mmaL',
        addressType: AddressType.contract,
        symbol: 'BTT',
        balance: 121546.817,
      ),
    ], const []);

    expect(addresses, isEmpty);
  });

  test('stale contract placeholder metadata cannot replace BTT metadata', () {
    const contractAddress = 'TNuoKL1ni8aoshfFL1ASca1Gou9RXwAzfn';
    final addresses = reconcileContractTokenMetadata(
      const [
        AddressRecord(
          walletId: 'wallet',
          tokenCode: 'TRON',
          network: WalletNetwork.testnet,
          address: 'TAEEr9NQiypGnHLWSNjDjmaFUKooq6mmaL',
          addressType: AddressType.contract,
          symbol: 'BTT',
          name: 'BitTorrent',
          balance: 121546.817,
          contractAddress: contractAddress,
        ),
      ],
      const [
        {
          'chainId': 'tron',
          'address': contractAddress,
          'symbol': 'BTT',
          'name': 'BitTorrent',
        },
        {
          'chainId': 'TRON',
          'address': contractAddress,
          'symbol': 'TNuoKL...Azfn',
          'name': 'TNuoKL...Azfn',
        },
      ],
    );

    expect(addresses, hasLength(1));
    expect(addresses.single.symbol, 'BTT');
    expect(addresses.single.name, 'BitTorrent');
    expect(addresses.single.contractAddress, contractAddress);
  });

  test('catalog artwork is retained when balances omit it on every chain', () {
    for (final chain in ['TRON', 'SOLANA', 'SUI', 'EVM:1', 'BSC']) {
      final result = reconcileContractTokenMetadata(
        [
          AddressRecord(
            walletId: 'wallet',
            tokenCode: chain,
            network: WalletNetwork.mainnet,
            address: 'owner',
            addressType: AddressType.contract,
            symbol: 'TOKEN',
            contractAddress: 'Contract',
          ),
        ],
        [
          {
            'chainId': chain,
            'address': 'Contract',
            'symbol': 'TOKEN',
            'icon': 'https://example.com/token.png',
          },
          {
            'chainId': chain,
            'address': 'Contract',
            'symbol': 'TOKEN',
            'icon': '',
          },
        ],
      );
      expect(result.single.logoUrl, 'https://example.com/token.png');
    }
  });

  test('blank balance artwork does not erase contract artwork', () {
    const contract = 'TF17BgPaZYbz8oxbjhriubPDsA7ArKoLX3';
    final result = reconcileContractTokenMetadata(
      const [
        AddressRecord(
          walletId: 'wallet',
          tokenCode: 'TRON',
          network: WalletNetwork.testnet,
          address: 'owner',
          addressType: AddressType.contract,
          symbol: 'JST',
          contractAddress: contract,
        ),
      ],
      const [
        {'chainId': 'TRON', 'address': contract, 'symbol': 'JST', 'icon': null},
      ],
    );
    expect(
      result.single.logoUrl,
      contains('/TCFLL5dx5ZJdKnWuesXxi1VPwjLVmWZZy9/logo.png'),
    );
  });

  test('contract artwork cannot cross chains, networks or base58 case', () {
    const contract = 'TF17BgPaZYbz8oxbjhriubPDsA7ArKoLX3';
    for (final chain in ['SUI', 'TRON']) {
      final result = reconcileContractTokenMetadata([
        AddressRecord(
          walletId: 'wallet',
          tokenCode: chain,
          network: WalletNetwork.mainnet,
          address: 'owner',
          addressType: AddressType.contract,
          symbol: 'JST',
          contractAddress: contract,
        ),
      ], const []);
      expect(result.single.logoUrl, isEmpty);
    }
    final result = reconcileContractTokenMetadata(
      const [
        AddressRecord(
          walletId: 'wallet',
          tokenCode: 'SOLANA',
          network: WalletNetwork.mainnet,
          address: 'owner',
          addressType: AddressType.contract,
          symbol: 'TEST',
          contractAddress: 'Abc',
        ),
      ],
      const [
        {
          'chainId': 'SUI',
          'address': 'Abc',
          'symbol': 'TEST',
          'icon': 'wrong-chain.png',
        },
        {
          'chainId': 'SOLANA',
          'address': 'abc',
          'symbol': 'TEST',
          'icon': 'wrong-case.png',
        },
      ],
    );
    expect(result.single.logoUrl, isEmpty);
  });

  test('known Tron contracts resolve symbols and icons without a catalog', () {
    const walletAddress = 'TAEEr9NQiypGnHLWSNjDjmaFUKooq6mmaL';
    final addresses = reconcileContractTokenMetadata(const [
      AddressRecord(
        walletId: 'wallet',
        tokenCode: 'TRON',
        network: WalletNetwork.testnet,
        address: walletAddress,
        addressType: AddressType.contract,
        symbol: 'TNuoKL...Azfn',
        name: 'TNuoKL...Azfn',
        contractAddress: 'TNuoKL1ni8aoshfFL1ASca1Gou9RXwAzfn',
      ),
      AddressRecord(
        walletId: 'wallet',
        tokenCode: 'TRON',
        network: WalletNetwork.testnet,
        address: walletAddress,
        addressType: AddressType.contract,
        symbol: 'TF17Bg...oLX3',
        name: 'TF17Bg...oLX3',
        contractAddress: 'TF17BgPaZYbz8oxbjhriubPDsA7ArKoLX3',
      ),
    ], const []);

    expect(addresses.map((item) => item.symbol).toSet(), {'BTT', 'JST'});
    expect(addresses.every((item) => item.precision == 18), isTrue);
    expect(
      addresses.every((item) => item.logoUrl.startsWith('https://')),
      isTrue,
    );
  });

  test('contract network metadata comes from the same catalog coin as native assets', () {
    final catalog = [
      {
        'chainId': 'APTOS',
        'chainName': 'Aptos',
        'symbol': 'APT',
        'address': null,
      },
      {
        'chainId': 'BELL',
        'chainName': 'Bell',
        'symbol': 'BEL',
        'address': null,
      },
      {
        'chainId': 'CARDANO',
        'chainName': 'Cardano',
        'symbol': 'ADA',
        'address': null,
      },
      {
        'chainId': 'ethereum',
        'chainName': 'Ethereum',
        'symbol': 'ETH',
        'address': null,
      },
      {
        'chainId': '8453',
        'chainName': 'Base',
        'symbol': 'ETH',
        'address': null,
      },
    ];
    for (final code in ['APTOS', 'BELL', 'CARDANO']) {
      final coin = nativeManagementCoinForChain(
        catalog,
        ' ${code.toLowerCase()} ',
      );
      expect(coin, same(catalog.firstWhere((coin) => coin['chainId'] == code)));
    }
    expect(
      nativeManagementCoinForChain(catalog, 'ETH')?['chainName'],
      'Ethereum',
    );
    expect(
      nativeManagementCoinForChain(catalog, 'EVM:8453')?['chainName'],
      'Base',
    );
    expect(nativeManagementCoinForChain(catalog, 'UNKNOWN'), isNull);
  });

  test(
    'native defaults use currency symbols rather than chain identifiers',
    () {
      final catalog = mergeNativeManagementCatalog([], WalletNetwork.mainnet);
      final symbols = catalog.map((record) => record['symbol']).toSet();
      expect(
        symbols,
        containsAll(['BNB', 'SOL', 'TRX', 'ETH', 'BTC', 'STX', 'ADA']),
      );
      expect(symbols, isNot(contains('BSC')));
      expect(symbols, isNot(contains('EVM')));
      expect(
        catalog.where((record) => record['chainId'] == '8453').single['symbol'],
        'ETH',
      );
    },
  );

  test(
    'catalog metadata is retained and contracts do not replace native coins',
    () {
      final coin = {
        'chainId': 'BSC',
        'chainName': 'BNB Chain',
        'name': 'BNB',
        'symbol': 'BNB',
        'address': null,
        'icon': 'https://example.com/bnb.png',
      };
      final token = {
        'chainId': 'BSC',
        'chainName': 'BNB Chain',
        'name': 'Tether',
        'symbol': 'USDT',
        'address': 'contract',
      };
      final catalog = mergeNativeManagementCatalog([
        coin,
        token,
      ], WalletNetwork.mainnet);
      expect(catalog.where((record) => record['chainId'] == 'BSC').toList(), [
        coin,
        token,
      ]);
    },
  );

  test(
    'testnet defaults and initial selected IDs match native definitions',
    () {
      final catalog = mergeNativeManagementCatalog([], WalletNetwork.testnet);
      expect(catalog.any((record) => record['symbol'] == 'ADA'), isTrue);
      expect(catalog.any((record) => record['chainId'] == '8453'), isFalse);
      expect(
        nativeManagementDefaultIds(WalletNetwork.testnet),
        isNot(contains('Cardano-ADA')),
      );
      expect(
        nativeManagementDefaultIds(WalletNetwork.mainnet),
        contains('Cardano-ADA'),
      );
      expect(
        nativeManagementDefaultIds(WalletNetwork.mainnet),
        isNot(contains('Base-ETH')),
      );
    },
  );

  test(
    'contract tokens use network metadata icons with coin icon fallback',
    () {
      final arbitrum = {
        'chainId': '42161',
        'chainName': 'Arbitrum',
        'symbol': 'ETH',
        'icon': 'https://example.com/arbitrum-coin.png',
      };
      final avalanche = {
        'chainId': '43114',
        'chainName': 'Avalanche',
        'symbol': 'AVAX',
        'icon': 'https://example.com/avalanche-coin.png',
      };
      expect(
        nativeManagementNetworkIcon(
          [
            {
              'code': 'EVM',
              'chainId': '42161',
              'icon': 'https://example.com/arbitrum-network.png',
            },
          ],
          arbitrum,
          '42161',
        ),
        'https://example.com/arbitrum-network.png',
      );
      expect(
        nativeManagementNetworkIcon(const [], avalanche, '43114'),
        'https://example.com/avalanche-coin.png',
      );
    },
  );

  test('unadded symbol group names are sorted by ASCII value', () {
    expect(sortNativeManagementGroupNames(['U', 'B', '#', 'S', 'A', 'E']), [
      '#',
      'A',
      'B',
      'E',
      'S',
      'U',
    ]);
  });

  test('positive token balances are selected like native coin ids', () {
    final addresses = [
      const AddressRecord(
        walletId: 'wallet',
        tokenCode: 'TRX',
        network: WalletNetwork.mainnet,
        address: 'tron-address',
        addressType: AddressType.contract,
        balance: 1,
        symbol: 'USDT',
      ),
      const AddressRecord(
        walletId: 'wallet',
        tokenCode: 'SUI',
        network: WalletNetwork.mainnet,
        address: 'sui-address',
        addressType: AddressType.contract,
        balance: 2,
        symbol: 'USDC',
      ),
      const AddressRecord(
        walletId: 'wallet',
        tokenCode: 'EVM:8453',
        network: WalletNetwork.mainnet,
        address: 'base-address',
        addressType: AddressType.contract,
        balance: 3,
        symbol: 'TOKEN',
      ),
      const AddressRecord(
        walletId: 'wallet',
        tokenCode: 'SOLANA',
        network: WalletNetwork.mainnet,
        address: 'solana-address',
        addressType: AddressType.contract,
        symbol: 'ZERO',
      ),
    ];

    expect(
      balancedAssetSelectionIds(addresses, const [], WalletNetwork.mainnet),
      {'TRON|USDT', 'SUI|USDC', '8453|TOKEN'},
    );
  });
}
