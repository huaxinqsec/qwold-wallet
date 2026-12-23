import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:qwold/features/earn/domain/earn_token_icons.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:flutter/material.dart';

class EarnPositionIcon extends StatelessWidget {
  const EarnPositionIcon({required this.position, super.key});
  final EarnPosition position;
  @override
  Widget build(BuildContext context) {
    final local = earnTokenIconAsset(
      position.asset.networkId,
      position.asset.address,
    );
    return SizedBox.square(
      dimension: 42,
      child: Stack(
        children: [
          WalletTokenIcon(
            primarySymbol: position.asset.symbol,
            primaryAsset: local,
            primaryUrl: local == null ? position.asset.imageUrl : null,
            size: 38,
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: assetColor(context, 0xFF181818),
                shape: BoxShape.circle,
                border: Border.all(color: assetColor(context, 0xFF3A3A3A)),
              ),
              child: ClipOval(
                child: Image.asset(
                  'assets/earn_tokens/aave.png',
                  width: 12,
                  height: 12,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
