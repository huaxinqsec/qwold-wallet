enum WalletCardType { singleNonce }

enum WalletNetwork { mainnet, testnet }

enum AddressType {
  defaultAddress,
  nativeSegwit,
  nestedSegwit,
  taproot,
  legacy,
  contract,
}

enum RecoveryOperationKind { creation, recovery, pinChange }

enum RecoveryOperationStatus {
  pending,
  applying,
  verificationRequired,
  completed,
  rolledBack,
}

class WalletRecord {
  const WalletRecord({
    required this.id,
    required this.cardType,
    required this.publicKeyHex,
    required this.createdAt,
    this.isCurrent = false,
    this.name = '',
    this.isReady = true,
    this.isDeleting = false,
  });

  final String id;
  final WalletCardType cardType;
  final String publicKeyHex;
  final DateTime createdAt;
  final bool isCurrent;
  final String name;
  final bool isReady, isDeleting;

  WalletRecord copyWith({bool? isCurrent, String? name}) => WalletRecord(
    id: id,
    cardType: cardType,
    publicKeyHex: publicKeyHex,
    createdAt: createdAt,
    isCurrent: isCurrent ?? this.isCurrent,
    name: name ?? this.name,
    isReady: isReady,
    isDeleting: isDeleting,
  );
}

class WalletAssetBalanceRecord {
  const WalletAssetBalanceRecord({
    required this.chainCode,
    required this.network,
    required this.address,
    required this.assetType,
    required this.symbol,
    required this.balance,
    required this.status,
    this.name,
    this.contractAddress,
    this.chainId,
    this.rpcUrl,
    this.isUtxo,
    this.tokenType,
    this.decimals,
    this.rawBalance,
    this.icon,
    this.lastSuccessTime,
  });

  factory WalletAssetBalanceRecord.fromJson(Map<String, Object?> json) {
    return WalletAssetBalanceRecord(
      chainCode: json['chainCode']?.toString() ?? '',
      network: json['network']?.toString() ?? '',
      address: json['address']?.toString() ?? '',
      assetType: json['assetType']?.toString() ?? '',
      symbol: json['symbol']?.toString() ?? '',
      balance: json['balance']?.toString() ?? '0',
      status: json['status']?.toString() ?? '',
      name: json['name']?.toString(),
      contractAddress: json['contractAddress']?.toString(),
      chainId: json['chainId']?.toString(),
      rpcUrl: json['rpcUrl']?.toString(),
      isUtxo: switch (json['isUtxo']) {
        bool value => value,
        num value => value != 0,
        String value => value.toLowerCase() == 'true' || value == '1',
        _ => null,
      },
      tokenType: json['tokenType']?.toString(),
      decimals: (json['decimals'] as num?)?.toInt(),
      rawBalance: json['rawBalance']?.toString(),
      icon: json['icon']?.toString(),
      lastSuccessTime: (json['lastSuccessTime'] as num?)?.toInt(),
    );
  }

  final String chainCode, network, address, assetType, symbol, balance, status;
  final String? name,
      contractAddress,
      chainId,
      rpcUrl,
      tokenType,
      rawBalance,
      icon;
  final bool? isUtxo;
  final int? decimals, lastSuccessTime;
}

class TokenRecord {
  const TokenRecord({
    this.id,
    required this.code,
    required this.name,
    required this.network,
    this.usd = 0,
    this.usd24hChange = 0,
  });

  final int? id;
  final String code;
  final String name;
  final WalletNetwork network;
  final double usd;
  final double usd24hChange;
}

class AddressRecord {
  const AddressRecord({
    this.id,
    required this.walletId,
    required this.tokenCode,
    required this.network,
    required this.address,
    required this.addressType,
    this.publicKey,
    this.compressedPublicKey,
    this.balance = 0,
    this.name = '',
    this.symbol = '',
    this.usd = 0,
    this.usd24hChange = 0,
    this.precision = 8,
    this.logoUrl = '',
    this.contractAddress = '',
  });

  final int? id;
  final String walletId;
  final String tokenCode;
  final WalletNetwork network;
  final String address;
  final AddressType addressType;
  final String? publicKey;
  final String? compressedPublicKey;
  final double balance;
  final String name;
  final String symbol;
  final double usd;
  final double usd24hChange;
  final int precision;
  final String logoUrl;
  final String contractAddress;

  AddressRecord copyWith({
    int? id,
    String? walletId,
    String? tokenCode,
    WalletNetwork? network,
    String? address,
    AddressType? addressType,
    String? publicKey,
    String? compressedPublicKey,
    double? balance,
    String? name,
    String? symbol,
    double? usd,
    double? usd24hChange,
    int? precision,
    String? logoUrl,
    String? contractAddress,
  }) => AddressRecord(
    id: id ?? this.id,
    walletId: walletId ?? this.walletId,
    tokenCode: tokenCode ?? this.tokenCode,
    network: network ?? this.network,
    address: address ?? this.address,
    addressType: addressType ?? this.addressType,
    publicKey: publicKey ?? this.publicKey,
    compressedPublicKey: compressedPublicKey ?? this.compressedPublicKey,
    balance: balance ?? this.balance,
    name: name ?? this.name,
    symbol: symbol ?? this.symbol,
    usd: usd ?? this.usd,
    usd24hChange: usd24hChange ?? this.usd24hChange,
    precision: precision ?? this.precision,
    logoUrl: logoUrl ?? this.logoUrl,
    contractAddress: contractAddress ?? this.contractAddress,
  );
}

class RecoveryOperationRecord {
  const RecoveryOperationRecord({
    required this.id,
    required this.kind,
    required this.status,
    required this.nextStep,
    required this.updatedAt,
    this.walletId,
    this.completedCardIndexes = const [],
    this.lastErrorCode,
  });

  final String id;
  final RecoveryOperationKind kind;
  final RecoveryOperationStatus status;
  final int nextStep;
  final String? walletId;
  final List<int> completedCardIndexes;
  final String? lastErrorCode;
  final DateTime updatedAt;

  bool get isTerminal =>
      status == RecoveryOperationStatus.completed ||
      status == RecoveryOperationStatus.rolledBack;
}
