import 'dart:io';
import 'dart:typed_data';

import 'package:qwold/shared/widgets/native_token_icon_asset.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class WalletTokenIcon extends StatelessWidget {
  const WalletTokenIcon({
    this.primaryUrl,
    this.secondaryUrl,
    this.primaryAsset,
    this.secondaryAsset,
    this.primarySymbol,
    this.secondarySymbol,
    this.size = 32,
    this.secondarySize,
    super.key,
  });

  final String? primaryUrl;
  final String? secondaryUrl;
  final String? primaryAsset;
  final String? secondaryAsset;
  final String? primarySymbol;
  final String? secondarySymbol;
  final double size;
  final double? secondarySize;

  @override
  Widget build(BuildContext context) {
    final resolvedSecondarySize = secondarySize ?? size * 0.34;
    final secondaryBadgeSize = size * 0.42;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          _TokenImage(
            url: primaryUrl,
            asset: primaryAsset,
            symbol: primarySymbol,
            size: size,
          ),
          if (_hasSecondary)
            Positioned(
              right: 0,
              bottom: 0,
              child: SizedBox.square(
                key: const Key('wallet-token-network-badge'),
                dimension: secondaryBadgeSize,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: _TokenImage(
                      url: secondaryUrl,
                      asset: secondaryAsset,
                      symbol: secondarySymbol,
                      size: resolvedSecondarySize,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  bool get _hasSecondary =>
      (secondaryUrl?.isNotEmpty ?? false) ||
      (secondaryAsset?.isNotEmpty ?? false) ||
      (secondarySymbol?.isNotEmpty ?? false);
}

class _TokenImage extends StatelessWidget {
  const _TokenImage({
    required this.url,
    required this.asset,
    required this.symbol,
    required this.size,
  });

  final String? url;
  final String? asset;
  final String? symbol;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = _TokenSymbolFallback(symbol: symbol, size: size);
    final assetSource = url?.trim().isNotEmpty == true
        ? null
        : (asset?.startsWith('assets/') ?? false)
        ? asset
        : nativeTokenIconAsset(symbol ?? '', asset ?? '');
    if (assetSource != null && assetSource.isNotEmpty) {
      return ClipOval(
        child: _isSvg(assetSource)
            ? SvgPicture.asset(
                assetSource,
                width: size,
                height: size,
                fit: BoxFit.cover,
                placeholderBuilder: (_) => fallback,
                errorBuilder: (_, _, _) => fallback,
              )
            : Image.asset(
                assetSource,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              ),
      );
    }
    final source = url;
    if (source == null || source.isEmpty) {
      return fallback;
    }
    return ClipOval(
      child: _isSvg(source)
          ? SvgPicture.network(
              source,
              width: size,
              height: size,
              fit: BoxFit.cover,
              placeholderBuilder: (_) => fallback,
              errorBuilder: (_, _, _) => fallback,
            )
          : _PersistentNetworkImage(
              source: source,
              size: size,
              fallback: fallback,
            ),
    );
  }

  bool _isSvg(String source) =>
      source.split('?').first.toLowerCase().endsWith('.svg');
}

class _PersistentNetworkImage extends StatefulWidget {
  const _PersistentNetworkImage({
    required this.source,
    required this.size,
    required this.fallback,
  });

  final String source;
  final double size;
  final Widget fallback;

  @override
  State<_PersistentNetworkImage> createState() =>
      _PersistentNetworkImageState();
}

class _PersistentNetworkImageState extends State<_PersistentNetworkImage> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _PersistentNetworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      _bytes = null;
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final bytes = await _TokenImageCache.load(widget.source);
      if (mounted && widget.source == bytes.source) {
        setState(() => _bytes = bytes.data);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) return widget.fallback;
    return Image.memory(
      bytes,
      width: widget.size,
      height: widget.size,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => widget.fallback,
    );
  }
}

class _CachedTokenImage {
  const _CachedTokenImage(this.source, this.data);

  final String source;
  final Uint8List data;
}

class _TokenImageCache {
  static final Map<String, Future<_CachedTokenImage>> _pending = {};

  static Future<_CachedTokenImage> load(String source) {
    final existing = _pending[source];
    if (existing != null) return existing;
    final request = _readOrDownload(source);
    _pending[source] = request;
    request.then(
      (_) => _removePending(source, request),
      onError: (_, _) => _removePending(source, request),
    );
    return request;
  }

  static void _removePending(String source, Future<_CachedTokenImage> request) {
    if (identical(_pending[source], request)) _pending.remove(source);
  }

  static Future<_CachedTokenImage> _readOrDownload(String source) async {
    final directory = Directory(
      '${Directory.systemTemp.path}/wallet_token_icons',
    );
    final file = File('${directory.path}/${sha1.convert(source.codeUnits)}');
    if (await file.exists()) {
      final data = await file.readAsBytes();
      if (data.isNotEmpty) return _CachedTokenImage(source, data);
    }
    final client = HttpClient();
    try {
      final response = await (await client.getUrl(Uri.parse(source))).close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'Token icon request failed',
          uri: Uri.parse(source),
        );
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response) {
        builder.add(chunk);
      }
      final data = builder.takeBytes();
      if (data.isEmpty) throw const FormatException('Empty token icon');
      await directory.create(recursive: true);
      await file.writeAsBytes(data, flush: true);
      return _CachedTokenImage(source, data);
    } finally {
      client.close(force: true);
    }
  }
}

class _TokenSymbolFallback extends StatelessWidget {
  const _TokenSymbolFallback({required this.symbol, required this.size});

  final String? symbol;
  final double size;

  @override
  Widget build(BuildContext context) {
    final normalized = symbol?.trim() ?? '';
    final label = _firstAlphaNumeric(normalized);
    final colors = <Color>[
      const Color(0xFF356859),
      const Color(0xFF3D5A80),
      const Color(0xFF8F4E55),
      const Color(0xFF596B3C),
      const Color(0xFF6B5796),
      const Color(0xFF397A8A),
    ];
    final color = colors[_javaHash(normalized.toUpperCase()) % colors.length];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: Text(
        label,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * .58,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  String _firstAlphaNumeric(String value) {
    for (final rune in value.runes) {
      final character = String.fromCharCode(rune);
      if (RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(character)) {
        return character.toUpperCase();
      }
    }
    return '?';
  }

  int _javaHash(String value) {
    var hash = 0;
    for (final codeUnit in value.codeUnits) {
      hash = (31 * hash + codeUnit) & 0xFFFFFFFF;
    }
    final signed = hash >= 0x80000000 ? hash - 0x100000000 : hash;
    return signed % 6;
  }
}
