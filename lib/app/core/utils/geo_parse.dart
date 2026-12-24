/// Parses GPS values stored as decimals or field strings such as `12.9783°S`.
double? parseCoordinate(dynamic raw) {
  if (raw == null) return null;
  if (raw is num) return raw.toDouble();

  final text = raw.toString().trim();
  if (text.isEmpty) return null;

  final direct = double.tryParse(text);
  if (direct != null) return direct;

  final match = RegExp(
    r'([+-]?\d+(?:\.\d+)?)\s*°?\s*([NSEW])?',
    caseSensitive: false,
  ).firstMatch(text);
  if (match == null) return null;

  final value = double.tryParse(match.group(1)!);
  if (value == null) return null;

  final hemi = match.group(2)?.toUpperCase();
  if (hemi == 'S' || hemi == 'W') return -value.abs();
  if (hemi == 'N' || hemi == 'E') return value.abs();
  return value;
}

/// Extracts the first numeric amount from strings such as `$25 / kg`.
double parseEstimateAmount(String? raw) {
  if (raw == null || raw.isEmpty) return 0;
  final match = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(raw.replaceAll(',', ''));
  if (match == null) return 0;
  return double.tryParse(match.group(1)!) ?? 0;
}
