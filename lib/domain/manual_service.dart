import '../models/models.dart';

const _diacritics = {
  'a': 'àáâãäåā',
  'c': 'çćč',
  'e': 'èéêëēėę',
  'i': 'ìíîïī',
  'n': 'ñń',
  'o': 'òóôõöōø',
  'u': 'ùúûüū',
  'y': 'ýÿ',
  's': 'śš',
  'z': 'žźż',
};
final _foldMap = {
  for (final MapEntry(key: plain, value: accented) in _diacritics.entries)
    for (final rune in accented.runes) String.fromCharCode(rune): plain,
};

/// Lower-cases, strips accents and collapses whitespace, so search is accent/case-insensitive.
String normalizeSearchText(Object? value) {
  final lower = (value ?? '').toString().toLowerCase();
  final folded = StringBuffer();
  for (final rune in lower.runes) {
    if (rune >= 0x0300 && rune <= 0x036f) continue;
    final char = String.fromCharCode(rune);
    folded.write(_foldMap[char] ?? char);
  }
  return folded.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

String localized(Object? field, String locale) {
  if (field is! Map) return '';
  return (field[locale] ?? field['en'] ?? '').toString();
}

List<Json> manualEntries(Json section) =>
    (section['entries'] as List? ?? const [])
        .whereType<Map>()
        .map((entry) => entry.cast<String, dynamic>())
        .toList();

/// Sections filtered to the entries matching every token of [query]; empty sections are dropped.
List<Json> searchManual(
  List<Json> sections,
  String query, [
  String locale = 'en',
]) {
  final tokens = normalizeSearchText(query)
      .split(' ')
      .where((token) => token.isNotEmpty)
      .toList();
  if (tokens.isEmpty) return sections;
  final result = <Json>[];
  for (final section in sections) {
    final sectionText = normalizeSearchText(
      '${localized(section['title'], locale)} ${section['id']}',
    );
    final entries = manualEntries(section).where((entry) {
      final entryText = normalizeSearchText(
        '${localized(entry['title'], locale)} ${localized(entry['body'], locale)}',
      );
      final text = '$sectionText $entryText';
      return tokens.every(text.contains);
    }).toList();
    if (entries.isNotEmpty) result.add({...section, 'entries': entries});
  }
  return result;
}

int countManualEntries(List<Json> sections) =>
    sections.fold(0, (total, section) => total + manualEntries(section).length);
