String compactCryptoValue(double value, {int maxFractionDigits = 8}) {
  if (!value.isFinite || maxFractionDigits < 0) return '0';
  final rounded = value.toStringAsFixed(maxFractionDigits);
  final compact = rounded
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
  if (compact != '0' && compact != '-0') return compact;
  if (value == 0) return '0';
  final minimum = maxFractionDigits == 0
      ? '1'
      : '0.${'0' * (maxFractionDigits - 1)}1';
  return value.isNegative ? '>-$minimum' : '<$minimum';
}

String compactCryptoText(String value, {int maxFractionDigits = 8}) {
  final parsed = double.tryParse(value.trim());
  if (parsed == null || !parsed.isFinite) return value;
  return compactCryptoValue(parsed, maxFractionDigits: maxFractionDigits);
}
