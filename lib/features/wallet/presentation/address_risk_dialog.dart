import 'package:flutter/material.dart';

import '../../../l10n/app_text.dart';
import 'asset_flow_theme.dart';

Future<bool> confirmAddressRisk(
  BuildContext context, {
  required String address,
  required List<String> risks,
}) async {
  String text(String zh, String en, String tw) =>
      walletText(context, zh: zh, en: en, zhTw: tw);
  const labels = <String, (String, String, String)>{
    'phishing_activities': ('钓鱼活动', 'Phishing activity', '釣魚活動'),
    'stealing_attack': ('盗币攻击', 'Theft activity', '盜幣攻擊'),
    'money_laundering': ('洗钱标签', 'Money laundering', '洗錢標籤'),
    'blackmail_activities': ('勒索活动', 'Extortion activity', '勒索活動'),
    'sanctioned': ('制裁标签', 'Sanctions label', '制裁標籤'),
    'mixer': ('混币器', 'Mixer', '混幣器'),
    'cybercrime': ('网络犯罪', 'Cybercrime', '網路犯罪'),
    'financial_crime': ('金融犯罪', 'Financial crime', '金融犯罪'),
    'darkweb_transactions': ('暗网交易', 'Darknet transactions', '暗網交易'),
    'blacklist_doubt': ('疑似恶意地址', 'Suspected malicious address', '疑似惡意地址'),
    'fake_kyc': ('虚假身份验证', 'Fake KYC', '虛假身分驗證'),
    'malicious_mining_activities': ('恶意挖矿', 'Malicious mining', '惡意挖礦'),
    'honeypot_related_address': ('蜜罐骗局关联', 'Honeypot association', '蜜罐騙局關聯'),
    'gas_abuse': ('Gas 滥用', 'Gas abuse', 'Gas 濫用'),
    'reinit': ('合约可重复部署', 'Redeployable contract', '合約可重複部署'),
    'fake_standard_interface': ('伪造标准接口', 'Fake standard interface', '偽造標準介面'),
    'fake_token': ('虚假代币', 'Fake token', '虛假代幣'),
    'malicious_contracts_created': (
      '曾创建恶意合约',
      'Malicious contracts created',
      '曾建立惡意合約',
    ),
  };
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: assetColor(context, 0xFF181818),
          surfaceTintColor: Colors.transparent,
          icon: Icon(
            Icons.warning_amber_rounded,
            color: assetColor(context, 0xFFF5F5F5),
            size: 36,
          ),
          title: Text(
            text('收款地址存在风险', 'Recipient address risk', '收款地址存在風險'),
            style: TextStyle(color: assetColor(context, 0xFFF5F5F5)),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  address,
                  style: TextStyle(
                    color: assetColor(context, 0xFFA4A4A4),
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 16),
                ...risks.map((risk) {
                  final label = labels[risk];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      '• ${label == null ? text('其他风险标签', 'Other risk label', '其他風險標籤') : text(label.$1, label.$2, label.$3)}',
                      style: TextStyle(color: assetColor(context, 0xFFF5F5F5)),
                    ),
                  );
                }),
                const SizedBox(height: 8),
                Text(
                  text(
                    '数据来源：GoPlus。风险标签可能存在误报。转账后通常无法追回，请确认收款人身份。继续即表示您已了解上述风险。',
                    'Source: GoPlus. Labels may be inaccurate. Transfers are usually irreversible. Verify the recipient. Continuing confirms that you understand these risks.',
                    '資料來源：GoPlus。風險標籤可能存在誤報。轉帳後通常無法追回，請確認收款人身分。繼續即表示您已了解上述風險。',
                  ),
                  style: TextStyle(
                    color: assetColor(context, 0xFFA4A4A4),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(
                text('取消转账', 'Cancel transfer', '取消轉帳'),
                style: TextStyle(color: assetColor(context, 0xFFF5F5F5)),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(
                text('了解风险，仍要继续', 'Understand risks, continue', '了解風險，仍要繼續'),
                style: TextStyle(color: assetColor(context, 0xFFF5F5F5)),
              ),
            ),
          ],
        ),
      ) ??
      false;
}
