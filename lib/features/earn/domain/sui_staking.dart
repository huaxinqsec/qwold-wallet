String suiFromMist(String value) {
  final n = BigInt.parse(value);
  if (n.isNegative) throw const FormatException('Negative SUI');
  final fraction = (n % BigInt.from(1000000000))
      .toString()
      .padLeft(9, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return '${n ~/ BigInt.from(1000000000)}${fraction.isEmpty ? '' : '.$fraction'}';
}

BigInt suiToMist(String value) {
  if (!RegExp(r'^(0|[1-9][0-9]*)(\.[0-9]{1,9})?$').hasMatch(value)) {
    throw const FormatException('Invalid SUI precision');
  }
  final parts = value.split('.');
  return BigInt.parse(parts[0]) * BigInt.from(1000000000) +
      BigInt.parse((parts.length > 1 ? parts[1] : '').padRight(9, '0'));
}

String shortSuiAddress(String v) =>
    v.length < 16 ? v : '${v.substring(0, 6)}…${v.substring(v.length - 6)}';

class SuiStakingWallet {
  const SuiStakingWallet({
    required this.walletId,
    required this.network,
    required this.owner,
  });
  final String walletId, network, owner;
  String get pendingKey => 'sui_stake:v1:$walletId:$network:$owner';
}

class SuiStakePosition {
  SuiStakePosition.fromJson(Map<String, dynamic> j)
    : objectId = j['stakeObjectId'] as String,
      poolId = j['poolId'] as String,
      state = j['state'] as String,
      principalMist = j['principalMist'] as String,
      activationEpoch = (j['activationEpoch'] as num).toInt(),
      estimatedRewardMist = j['estimatedRewardMist'] as String?,
      validatorName = j['validatorName'] as String?,
      validatorAddress = j['validatorAddress'] as String?;
  final String objectId, poolId, state, principalMist;
  final String? estimatedRewardMist, validatorName, validatorAddress;
  final int activationEpoch;
}

class SuiStakeValidator {
  SuiStakeValidator.fromJson(Map<String, dynamic> j)
    : address = j['validatorAddress'] as String,
      name = j['name'] as String,
      commission = (j['commission'] as num).toDouble(),
      estimatedApy = (j['estimatedApy'] as num?)?.toDouble();
  final String address, name;
  final double commission;
  final double? estimatedApy;
}

class SuiStakingSnapshot {
  SuiStakingSnapshot.fromJson(Map<String, dynamic> j)
    : raw = Map<String, dynamic>.from(j),
      owner = j['owner'] as String,
      network = j['network'] as String,
      balanceMist = j['balanceMist'] as String,
      epoch = (j['epoch'] as num).toInt(),
      positions = (j['positions'] as List)
          .map(
            (p) =>
                SuiStakePosition.fromJson(Map<String, dynamic>.from(p as Map)),
          )
          .toList(),
      catalog = j['catalog'] == null
          ? null
          : Map<String, dynamic>.from(j['catalog'] as Map);
  final Map<String, dynamic> raw;
  final String owner, network, balanceMist;
  final int epoch;
  final List<SuiStakePosition> positions;
  final Map<String, dynamic>? catalog;
  SuiStakingSnapshot withCatalog(Map<String, Object?>? c) =>
      SuiStakingSnapshot.fromJson({...raw, 'catalog': c});
  List<SuiStakeValidator> get validators =>
      (catalog?['validators'] as List? ?? [])
          .map(
            (v) =>
                SuiStakeValidator.fromJson(Map<String, dynamic>.from(v as Map)),
          )
          .toList();
  String get totalStaked => suiFromMist(
    positions
        .fold<BigInt>(BigInt.zero, (n, p) => n + BigInt.parse(p.principalMist))
        .toString(),
  );
}
