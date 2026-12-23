import 'package:qwold/core/data/models/wallet_chain_codes.dart';
import 'package:qwold/core/data/models/wallet_models.dart';

Map<String, dynamic>? nativeManagementCoinForChain(
  List<Map<String, dynamic>> catalog,
  String chainCode,
) {
  String canonical(String value) {
    final code = canonicalWalletChainCode(value);
    return code.startsWith('EVM:') ? code.substring(4) : code;
  }

  return catalog
      .where(
        (coin) =>
            (coin['address']?.toString() ?? '').isEmpty &&
            canonical(coin['chainId'].toString()) == canonical(chainCode),
      )
      .firstOrNull;
}

String nativeManagementNetworkIcon(
  List<Map<String, dynamic>> networkCatalog,
  Map<String, dynamic> coin,
  String chainCode,
) {
  final network = networkCatalog
      .where(
        (item) =>
            _canonicalManagementChainCode(item['code']?.toString() ?? '') ==
                _canonicalManagementChainCode(chainCode) ||
            (item['chainId'] != null &&
                item['chainId'].toString() == coin['chainId'].toString()),
      )
      .firstOrNull;
  final networkIcon = network?['icon']?.toString().trim() ?? '';
  return networkIcon.isNotEmpty
      ? networkIcon
      : coin['icon']?.toString().trim() ?? '';
}

String _canonicalManagementChainCode(String value) =>
    canonicalWalletChainCode(value).startsWith('EVM:')
    ? canonicalWalletChainCode(value).substring(4)
    : canonicalWalletChainCode(value);

String nativeManagementCatalogChainCode(String code) =>
    switch (code.toLowerCase()) {
      'bitcoin' => 'BTC',
      'ethereum' => 'ETH',
      'tron' => 'TRON',
      'sol' || 'solana' => 'SOLANA',
      'xlm' || 'stellar' => 'STELLAR',
      'fractalbitcoin' => 'FB',
      final value => value.toUpperCase(),
    };

List<Map<String, dynamic>> mergeNativeManagementCatalog(
  List<Map<String, dynamic>> catalog,
  WalletNetwork network,
) {
  final defaults = [
    ('BSC', 'BNB Chain', 'BNB'),
    ('SOLANA', 'Solana', 'SOL'),
    ('tron', 'Tron', 'TRX'),
    ('ethereum', 'Ethereum', 'ETH'),
    ('SUI', 'Sui', 'SUI'),
    ('TON', 'Ton', 'TON'),
    ('CARDANO', 'Cardano', 'ADA'),
    ('APTOS', 'Aptos', 'APT'),
    ('STELLAR', 'Stellar', 'XLM'),
    ('XRP', 'XRP', 'XRP'),
    ('FLOW', 'Flow', 'FLOW'),
    ('COSMOS', 'Cosmos', 'ATOM'),
    ('BCH', 'Bitcoin Cash', 'BCH'),
    ('BSV', 'Bitcoin SV', 'BSV'),
    ('BELL', 'Bell', 'BELL'),
    ('bitcoin', 'Bitcoin', 'BTC'),
    if (network == WalletNetwork.mainnet) ...[
      ('DOGE', 'Dogecoin', 'DOGE'),
      ('LTC', 'Litecoin', 'LTC'),
      ('STACKS', 'Stacks', 'STX'),
      ('137', 'Polygon', 'POL'),
      ('42161', 'Arbitrum', 'ETH'),
      ('10', 'Optimism', 'ETH'),
      ('8453', 'Base', 'ETH'),
      ('59144', 'Linea', 'ETH'),
      ('534352', 'Scroll', 'ETH'),
      ('324', 'zkSync Era', 'ETH'),
      ('5000', 'Mantle', 'MNT'),
      ('81457', 'Blast', 'ETH'),
      ('204', 'opBNB', 'BNB'),
      ('1101', 'Polygon zkEVM', 'ETH'),
      ('1088', 'Metis Andromeda', 'METIS'),
      ('34443', 'Mode', 'ETH'),
      ('7777777', 'Zora', 'ETH'),
      ('169', 'Manta Pacific', 'ETH'),
    ],
    ('NEAR', 'Near', 'NEAR'),
  ];
  return [
    ...catalog,
    for (final item in defaults)
      if (!catalog.any(
        (record) =>
            record['chainId'].toString().toLowerCase() ==
                item.$1.toLowerCase() &&
            (record['address']?.toString() ?? '').isEmpty,
      ))
        {
          'chainId': item.$1,
          'chainName': item.$2,
          'name': item.$2,
          'symbol': item.$3,
          'address': null,
        },
  ];
}

List<TokenRecord> mergeAddressBackedTokens(
  List<TokenRecord> tokens,
  List<AddressRecord> addresses,
  List<Map<String, dynamic>> rawCatalog,
  WalletNetwork network,
) {
  final result = tokens.toList();
  final catalog = mergeNativeManagementCatalog(rawCatalog, network);
  for (final address in addresses.where(
    (item) =>
        item.addressType != AddressType.contract && item.address.isNotEmpty,
  )) {
    if (result.any(
      (token) =>
          canonicalWalletChainCode(token.code) ==
          canonicalWalletChainCode(address.tokenCode),
    )) {
      continue;
    }
    final coin = nativeManagementCoinForChain(catalog, address.tokenCode);
    if (coin == null) continue;
    result.add(
      TokenRecord(
        code: address.tokenCode,
        name:
            coin['chainName']?.toString() ??
            coin['name']?.toString() ??
            address.tokenCode,
        network: network,
      ),
    );
  }
  return result;
}

List<AddressRecord> reconcileContractTokenMetadata(
  List<AddressRecord> addresses,
  List<Map<String, dynamic>> catalog,
) {
  final contractMetadata = <String, Map<String, dynamic>>{};
  String identity(String chain, String contract) {
    final code = canonicalWalletChainCode(
      nativeManagementCatalogChainCode(chain),
    );
    // Base58 and Move identifiers are case sensitive; only EVM is case insensitive.
    final address = code.startsWith('EVM:') || code == 'BSC'
        ? contract.trim().toLowerCase()
        : contract.trim();
    return '$code|$address';
  }

  void merge(String key, Map<String, dynamic> candidate) {
    final existing = contractMetadata[key];
    if (_preferContractMetadata(existing, candidate)) {
      contractMetadata[key] = candidate;
    } else if ((existing?['icon']?.toString().trim() ?? '').isEmpty &&
        (candidate['icon']?.toString().trim() ?? '').isNotEmpty) {
      contractMetadata[key] = {...existing!, 'icon': candidate['icon']};
    }
  }

  for (final coin in catalog) {
    final contractAddress = coin['address']?.toString().trim() ?? '';
    if (contractAddress.isEmpty) continue;
    final chainCode = nativeManagementCatalogChainCode(
      coin['chainId']?.toString() ?? '',
    );
    merge(identity(chainCode, contractAddress), coin);
  }
  for (final address in addresses) {
    final known = _knownTronTokenMetadata(address.contractAddress);
    if (known == null) continue;
    final chain = canonicalWalletChainCode(address.tokenCode);
    // Old records used the token symbol as their chain; repair only known contracts.
    if (chain != 'TRON' && chain != known['symbol']) continue;
    final isNile =
        address.contractAddress == 'TNuoKL1ni8aoshfFL1ASca1Gou9RXwAzfn' ||
        address.contractAddress == 'TF17BgPaZYbz8oxbjhriubPDsA7ArKoLX3';
    if (isNile != (address.network == WalletNetwork.testnet)) continue;
    merge(identity('TRON', address.contractAddress), known);
  }

  final reconciled = addresses
      .map((address) {
        final contractAddress = address.contractAddress.trim();
        if (address.addressType != AddressType.contract ||
            contractAddress.isEmpty) {
          return address;
        }
        final chainCode = nativeManagementCatalogChainCode(address.tokenCode);
        final known = _knownTronTokenMetadata(contractAddress);
        final resolvedChain = known != null && chainCode == known['symbol']
            ? 'TRON'
            : chainCode;
        final metadata =
            contractMetadata[identity(resolvedChain, contractAddress)];
        final metadataSymbol = metadata?['symbol']?.toString().trim() ?? '';
        final placeholderMetadata = _isContractPlaceholderSymbol(
          metadataSymbol,
          contractAddress,
        );
        final symbol = placeholderMetadata ? address.symbol : metadataSymbol;
        if (metadata == null || symbol.isEmpty) return address;
        final metadataChainCode = nativeManagementCatalogChainCode(
          metadata['chainId']?.toString() ?? chainCode,
        );
        final name = placeholderMetadata
            ? address.name
            : metadata['name']?.toString().trim() ?? '';
        final icon = metadata['icon']?.toString().trim() ?? '';
        final decimals = int.tryParse(metadata['decimals']?.toString() ?? '');
        return AddressRecord(
          id: address.id,
          walletId: address.walletId,
          tokenCode: metadataChainCode,
          network: address.network,
          address: address.address,
          addressType: address.addressType,
          publicKey: address.publicKey,
          compressedPublicKey: address.compressedPublicKey,
          balance: address.balance,
          name: name.isEmpty ? address.name : name,
          symbol: symbol,
          usd: address.usd,
          usd24hChange: address.usd24hChange,
          precision: decimals ?? address.precision,
          logoUrl: icon.isEmpty ? address.logoUrl : icon,
          contractAddress: contractAddress,
        );
      })
      .toList(growable: false);

  final withoutSymbolPlaceholders = reconciled
      .where(
        (address) =>
            address.addressType != AddressType.contract ||
            address.contractAddress.trim().isNotEmpty,
      )
      .toList(growable: false);
  final uniqueContracts = <String, AddressRecord>{};
  final result = <AddressRecord>[];
  for (final address in withoutSymbolPlaceholders) {
    final contractAddress = address.contractAddress.trim();
    if (address.addressType != AddressType.contract ||
        contractAddress.isEmpty) {
      result.add(address);
      continue;
    }
    final identity =
        '${address.walletId}|${address.network.name}|'
        '${nativeManagementCatalogChainCode(address.tokenCode).toUpperCase()}|'
        '${address.address.trim().toLowerCase()}|${contractAddress.toLowerCase()}';
    final existing = uniqueContracts[identity];
    if (existing == null || address.balance > existing.balance) {
      uniqueContracts[identity] = address;
    }
  }
  result.addAll(uniqueContracts.values);
  return result;
}

Map<String, dynamic>? _knownTronTokenMetadata(String contractAddress) {
  final contract = contractAddress.trim();
  return switch (contract) {
    'TAFjULxiVgT4qWk6UZwjqwZXTSaGaqnVp4' ||
    'TNuoKL1ni8aoshfFL1ASca1Gou9RXwAzfn' => {
      'chainId': 'tron',
      'address': contract,
      'symbol': 'BTT',
      'name': 'BitTorrent',
      'decimals': 18,
      'icon': 'https://cdn.jsdelivr.net/gh/trustwallet/assets@master/blockchains/tron/assets/TAFjULxiVgT4qWk6UZwjqwZXTSaGaqnVp4/logo.png',
    },
    'TCFLL5dx5ZJdKnWuesXxi1VPwjLVmWZZy9' ||
    'TF17BgPaZYbz8oxbjhriubPDsA7ArKoLX3' => {
      'chainId': 'tron',
      'address': contract,
      'symbol': 'JST',
      'name': 'JUST GOV v1.0',
      'decimals': 18,
      'icon': 'https://cdn.jsdelivr.net/gh/trustwallet/assets@master/blockchains/tron/assets/TCFLL5dx5ZJdKnWuesXxi1VPwjLVmWZZy9/logo.png',
    },
    _ => null,
  };
}

bool _preferContractMetadata(
  Map<String, dynamic>? existing,
  Map<String, dynamic> candidate,
) {
  if (existing == null) return true;
  final contractAddress = candidate['address']?.toString().trim() ?? '';
  final existingSymbol = existing['symbol']?.toString().trim() ?? '';
  final candidateSymbol = candidate['symbol']?.toString().trim() ?? '';
  return _isContractPlaceholderSymbol(existingSymbol, contractAddress) &&
      !_isContractPlaceholderSymbol(candidateSymbol, contractAddress);
}

bool _isContractPlaceholderSymbol(String symbol, String contractAddress) {
  final normalizedSymbol = symbol.trim().toLowerCase();
  final normalizedContract = contractAddress.trim().toLowerCase();
  if (normalizedSymbol.isEmpty || normalizedContract.isEmpty) return true;
  if (normalizedSymbol == normalizedContract) return true;
  if (normalizedContract.length < 10) return false;
  final prefix = normalizedContract.substring(0, 6);
  final suffix = normalizedContract.substring(normalizedContract.length - 4);
  return normalizedSymbol == prefix || normalizedSymbol == '$prefix...$suffix';
}

Set<String> nativeManagementDefaultIds(WalletNetwork network) => {
  'BNB Chain-BNB',
  'Solana-SOL',
  'Tron-TRX',
  'Stellar-XLM',
  'Flow-FLOW',
  'Cosmos-ATOM',
  'XRP-XRP',
  'Ethereum-ETH',
  'Sui-SUI',
  'Ton-TON',
  'Bitcoin-BTC',
  'USDG-USDG',
  'USDT-USDT',
  'USDC-USDC',
  if (network == WalletNetwork.mainnet) ...{
    'Aptos-APT',
    'Dogecoin-DOGE',
    'Litecoin-LTC',
    'Near-NEAR',
    'Stacks-STX',
    'Cardano-ADA',
    'XRP-XRP',
    'Polygon-POL',
  },
};

List<String> sortNativeManagementGroupNames(Iterable<String> names) =>
    names.toList()..sort((left, right) => left.compareTo(right));
