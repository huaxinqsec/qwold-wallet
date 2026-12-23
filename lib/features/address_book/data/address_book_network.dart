import 'package:qwold/core/data/models/wallet_chain_codes.dart';

const addressBookChains = <String, String>{
  'EVM:1': 'Ethereum',
  'BTC': 'Bitcoin',
  'TRON': 'Tron',
  'SOLANA': 'Solana',
  'EVM:56': 'BNB Chain',
  'EVM:42161': 'Arbitrum',
  'EVM:8453': 'Base',
  'EVM:10': 'Optimism',
  'EVM:137': 'Polygon',
  'EVM:43114': 'Avalanche C-Chain',
  'SUI': 'Sui',
  'APTOS': 'Aptos',
  'TON': 'TON',
  'XRP': 'XRP Ledger',
  'STELLAR': 'Stellar',
  'LTC': 'Litecoin',
  'DOGE': 'Dogecoin',
  'NEAR': 'NEAR',
  'COSMOS': 'Cosmos',
  'STACKS': 'Stacks',
  'CARDANO': 'Cardano',
  'BCH': 'Bitcoin Cash',
  'BSV': 'Bitcoin SV',
  'FB': 'Fractal Bitcoin',
  'BELL': 'Bellscoin',
  'ETC': 'Ethereum Classic',
  'EVM:5000': 'Mantle',
  'EVM:324': 'zkSync Era',
  'EVM:59144': 'Linea',
  'EVM:534352': 'Scroll',
  'EVM:81457': 'Blast',
  'EVM:204': 'opBNB',
  'EVM:1101': 'Polygon zkEVM',
  'EVM:169': 'Manta Pacific',
};

// Test chain IDs map to their named network; different EVM networks stay separate.
const _addressBookTestChainIds = <String, String>{
  '11155111': '1', // Ethereum Sepolia
  '97': '56', // BNB Chain testnet
  '421614': '42161', // Arbitrum Sepolia
  '84532': '8453', // Base Sepolia
  '11155420': '10', // Optimism Sepolia
  '80002': '137', // Polygon Amoy
  '43113': '43114', // Avalanche Fuji
  '5003': '5000', // Mantle Sepolia
  '300': '324', // zkSync Sepolia
  '59141': '59144', // Linea Sepolia
  '534351': '534352', // Scroll Sepolia
  '168587773': '81457', // Blast Sepolia
  '5611': '204', // opBNB testnet
  '2442': '1101', // Polygon zkEVM Cardona
  '3441006': '169', // Manta Sepolia
};
String _evmAddressBookIdentity(BigInt? id) {
  if (id == null || id <= BigInt.zero) return '';
  return 'EVM:${_addressBookTestChainIds['$id'] ?? '$id'}';
}

/// Chain identity only, independent of mainnet/testnet address validation.
String addressBookNetworkIdentity(String code, {String chainId = ''}) {
  if (code.trim().toUpperCase() == 'EVM') {
    final id = BigInt.tryParse(chainId.trim());
    return _evmAddressBookIdentity(id);
  }
  final canonical = canonicalWalletChainCode(code);
  if (canonical.startsWith('EVM:')) {
    final id = BigInt.tryParse(canonical.substring(4));
    return _evmAddressBookIdentity(id);
  }
  return switch (canonical) {
    'BSC' => 'EVM:56',
    'AVAX' => 'EVM:43114',
    'MNT' => 'EVM:5000',
    _ => canonical,
  };
}
