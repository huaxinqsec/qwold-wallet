String solFromLamports(String value) {
  final amount = BigInt.parse(value);
  if (amount.isNegative) throw const FormatException('Negative lamports');
  final digits = amount.toString().padLeft(10, '0');
  final fraction = digits
      .substring(digits.length - 9)
      .replaceFirst(RegExp(r'0+$'), '');
  return '${digits.substring(0, digits.length - 9)}${fraction.isEmpty ? '' : '.$fraction'}';
}

BigInt solToLamports(String value) {
  if (!RegExp(r'^(0|[1-9][0-9]*)(\.[0-9]{1,9})?$').hasMatch(value)) {
    throw const FormatException('Invalid SOL precision');
  }
  final parts = value.split('.');
  return BigInt.parse(parts[0]) * BigInt.from(1000000000) +
      BigInt.parse((parts.length > 1 ? parts[1] : '').padRight(9, '0'));
}

String shortSolAddress(String value) => value.length < 14
    ? value
    : '${value.substring(0, 6)}…${value.substring(value.length - 6)}';

class SolanaStakingWallet {
  const SolanaStakingWallet({
    required this.walletId,
    required this.network,
    required this.owner,
  });
  final String walletId, network, owner;
  String get pendingKey => 'solana_stake:v1:$walletId:$network:$owner';
  bool sameWallet(SolanaStakingWallet other) =>
      walletId == other.walletId &&
      network == other.network &&
      owner == other.owner;
}

class SolanaStakePosition {
  SolanaStakePosition.fromJson(Map<String, dynamic> json)
    : account = json['stakeAccount'] as String,
      voteAccount = json['voteAccount'] as String?,
      state = json['state'] as String,
      canDeactivate = json['canDeactivate'] == true,
      balanceLamports = json['balanceLamports'] as String,
      stakeLamports = json['stakeLamports'] as String,
      rentLamports = json['rentLamports'] as String,
      lastRewardLamports = json['lastEpochRewardLamports'] as String?;
  final String account, state, balanceLamports, stakeLamports, rentLamports;
  final String? voteAccount, lastRewardLamports;
  final bool canDeactivate;
  bool get canUnstake =>
      canDeactivate && ['staking', 'activating'].contains(state);
  bool get canWithdraw => state == 'withdrawable';
}

class SolanaStakeValidator {
  SolanaStakeValidator.fromJson(Map<String, dynamic> json)
    : voteAccount = json['voteAccount'] as String,
      commission = (json['commission'] as num).toInt(),
      estimatedApr = (json['estimatedApr'] as num?)?.toDouble();
  final String voteAccount;
  final int commission;
  final double? estimatedApr;
}

class SolanaStakingSnapshot {
  SolanaStakingSnapshot.fromJson(Map<String, dynamic> json)
    : raw = Map<String, dynamic>.from(json),
      owner = json['owner'] as String,
      network = json['network'] as String,
      balanceLamports = json['balanceLamports'] as String,
      epoch = (json['epoch'] as num).toInt(),
      positions = (json['positions'] as List)
          .map(
            (p) => SolanaStakePosition.fromJson(
              Map<String, dynamic>.from(p as Map),
            ),
          )
          .toList(),
      catalog = json['catalog'] == null
          ? null
          : Map<String, dynamic>.from(json['catalog'] as Map);
  final Map<String, dynamic> raw;
  SolanaStakingSnapshot withCatalog(Map<String, Object?>? value) =>
      SolanaStakingSnapshot.fromJson({...raw, 'catalog': value});
  final String owner, network, balanceLamports;
  final int epoch;
  final List<SolanaStakePosition> positions;
  final Map<String, dynamic>? catalog;
  List<SolanaStakeValidator> get validators =>
      (catalog?['validators'] as List? ?? [])
          .map(
            (v) => SolanaStakeValidator.fromJson(
              Map<String, dynamic>.from(v as Map),
            ),
          )
          .toList();
  String? get rentLamports => catalog?['rentLamports'] as String?;
  String? get minimumLamports => catalog?['minimumLamports'] as String?;
  int? get epochRemainingSeconds =>
      (catalog?['epochRemainingSeconds'] as num?)?.toInt();
  String get totalStaked => solFromLamports(
    positions
        .fold<BigInt>(BigInt.zero, (n, p) => n + BigInt.parse(p.stakeLamports))
        .toString(),
  );
}
