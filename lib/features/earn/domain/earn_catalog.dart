import 'earn_asset_priority.dart';

class EarnNetwork {
  const EarnNetwork({required this.id, required this.name});
  final int id;
  final String name;

  factory EarnNetwork.fromJson(Map<String, dynamic> json) => EarnNetwork(
    id: (json['chainId'] as num).toInt(),
    name: json['name'] as String,
  );

  Map<String, dynamic> toJson() => {'chainId': id, 'name': name};
}

class EarnAsset {
  const EarnAsset({
    required this.networkId,
    required this.market,
    required this.marketAddress,
    required this.address,
    required this.symbol,
    required this.name,
    required this.imageUrl,
    required this.apy,
    required this.paused,
    required this.frozen,
  });

  final int networkId;
  final String market;
  final String marketAddress;
  final String address;
  final String symbol;
  final String name;
  final String imageUrl;

  /// A ratio: 0.03 means 3%, not 0.03%.
  final double apy;
  final bool paused;
  final bool frozen;

  String get id => '$networkId:$marketAddress:$address';
  String get apyLabel {
    final percent = apy * 100;
    if (percent > 0 && percent < .01) return '<0.01%';
    return '${percent.toStringAsFixed(2)}%';
  }

  factory EarnAsset.fromJson(Map<String, dynamic> json) {
    final apy = double.parse(json['apy'].toString());
    if (!apy.isFinite || apy < 0) {
      throw const FormatException('Invalid Aave supply APY');
    }
    return EarnAsset(
      networkId: (json['networkId'] as num).toInt(),
      market: json['market'] as String,
      marketAddress: json['marketAddress'] as String,
      address: json['address'] as String,
      symbol: json['symbol'] as String,
      name: json['name'] as String,
      imageUrl: json['imageUrl'] as String,
      apy: apy,
      paused: json['paused'] as bool,
      frozen: json['frozen'] as bool,
    );
  }

  Map<String, dynamic> toJson() => {
    'networkId': networkId,
    'market': market,
    'marketAddress': marketAddress,
    'address': address,
    'symbol': symbol,
    'name': name,
    'imageUrl': imageUrl,
    'apy': apy.toString(),
    'paused': paused,
    'frozen': frozen,
  };
}

class EarnCatalog {
  const EarnCatalog({
    required this.networks,
    required this.assets,
    required this.updatedAt,
  });

  static const cacheDuration = Duration(minutes: 5);
  final List<EarnNetwork> networks;
  final List<EarnAsset> assets;
  final DateTime updatedAt;

  bool isFresh(DateTime now) {
    final age = now.difference(updatedAt);
    return !age.isNegative && age < cacheDuration;
  }

  factory EarnCatalog.fromJson(Map<String, dynamic> json) => EarnCatalog(
    networks: (json['networks'] as List)
        .map(
          (value) =>
              EarnNetwork.fromJson(Map<String, dynamic>.from(value as Map)),
        )
        .toList(growable: false),
    assets: (json['assets'] as List)
        .map(
          (value) =>
              EarnAsset.fromJson(Map<String, dynamic>.from(value as Map)),
        )
        .toList(growable: false),
    updatedAt: DateTime.parse(json['updatedAt'] as String),
  );

  Map<String, dynamic> toJson() => {
    'networks': networks.map((value) => value.toJson()).toList(),
    'assets': assets.map((value) => value.toJson()).toList(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  List<EarnAsset> filter({int? networkId, String query = ''}) {
    final term = query.trim().toLowerCase();
    final result = assets
        .where((asset) {
          return (networkId == null || asset.networkId == networkId) &&
              asset.apy >= .0001 &&
              (!asset.paused && !asset.frozen) &&
              (term.isEmpty ||
                  asset.symbol.toLowerCase().contains(term) ||
                  asset.name.toLowerCase().contains(term) ||
                  asset.address.toLowerCase() == term);
        })
        .toList(growable: false);
    result.sort((a, b) {
      int priority(EarnAsset asset) =>
          earnAssetPriority['${asset.networkId}:${asset.address.trim().toLowerCase()}'] ??
          8;
      var comparison = priority(a).compareTo(priority(b));
      if (comparison != 0) return comparison;
      comparison = a.symbol.toLowerCase().compareTo(b.symbol.toLowerCase());
      if (comparison != 0) return comparison;
      comparison = b.apy.compareTo(a.apy);
      if (comparison != 0) return comparison;
      comparison = a.networkId.compareTo(b.networkId);
      if (comparison != 0) return comparison;
      return a.id.toLowerCase().compareTo(b.id.toLowerCase());
    });
    return result;
  }

  List<EarnAssetGroup> groups({String query = ''}) {
    final grouped = <String, List<EarnAsset>>{};
    for (final asset in filter()) {
      (grouped[asset.symbol.trim().toLowerCase()] ??= []).add(asset);
    }
    final term = query.trim().toLowerCase();
    final result = grouped.values
        .where(
          (assets) =>
              term.isEmpty ||
              assets.any(
                (asset) =>
                    asset.symbol.toLowerCase().contains(term) ||
                    asset.name.toLowerCase().contains(term) ||
                    asset.address.toLowerCase() == term,
              ),
        )
        .map((assets) {
          assets.sort((a, b) {
            final apy = b.apy.compareTo(a.apy);
            return apy != 0
                ? apy
                : a.id.toLowerCase().compareTo(b.id.toLowerCase());
          });
          return EarnAssetGroup(List.unmodifiable(assets));
        })
        .toList(growable: false);
    result.sort((a, b) {
      final apy = b.best.apy.compareTo(a.best.apy);
      return apy != 0
          ? apy
          : a.symbol.toLowerCase().compareTo(b.symbol.toLowerCase());
    });
    return result;
  }
}

/// A display grouping only: contracts and market records remain independent.
class EarnAssetGroup {
  const EarnAssetGroup(this.assets);
  final List<EarnAsset> assets;
  EarnAsset get best => assets.first;
  String get symbol => best.symbol;
  int get networkCount => assets.map((a) => a.networkId).toSet().length;
  String get imageUrl =>
      assets.where((a) => a.imageUrl.isNotEmpty).firstOrNull?.imageUrl ?? '';
}
