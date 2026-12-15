import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tlom_client/i18n/messages.dart';

Map<String, String> catalog(String locale) => {
  ...(jsonDecode(File('assets/i18n/$locale.json').readAsStringSync()) as Map)
      .cast<String, String>(),
  ...?nativeMessages[locale],
};

void main() {
  setUpAll(() {
    for (final locale in supportedLocales) {
      messages[locale] = catalog(locale);
    }
  });

  test('every key exists in both locales (synced catalogs and native-only strings)', () {
    expect(messages['it']!.keys.toSet(), messages['en']!.keys.toSet());
    expect(
      nativeMessages['it']!.keys.toSet(),
      nativeMessages['en']!.keys.toSet(),
    );
  });

  test('placeholders match between locales', () {
    final placeholder = RegExp(r'\{(\w+)\}');
    Set<String> names(String text) =>
        placeholder.allMatches(text).map((match) => match[1]!).toSet();
    for (final key in messages['en']!.keys) {
      expect(
        names(messages['it']![key]!),
        names(messages['en']![key]!),
        reason: key,
      );
    }
  });

  test('locale normalization and detection', () {
    expect(normalizeLocale('it-IT'), 'it');
    expect(normalizeLocale('EN_us'), 'en');
    expect(normalizeLocale('fr'), isNull);
    expect(normalizeLocale(null), isNull);
    expect(detectLocale(['fr-FR', 'it-IT', 'en']), 'it');
    expect(detectLocale(['de']), defaultLocale);
    expect(detectLocale(const []), defaultLocale);
  });

  test('preference: auto follows the device, an explicit locale wins', () {
    expect(readLocalePreference(null), 'auto');
    expect(readLocalePreference('klingon'), 'auto');
    expect(readLocalePreference('it-IT'), 'it');
    expect(resolveLocale('auto', ['it-IT']), 'it');
    expect(resolveLocale('en', ['it-IT']), 'en');
  });

  test('translate interpolates and falls back to English, then to the key', () {
    expect(translate('it', 'player.xpValue', {'amount': 12}), '12 XP');
    expect(translate('fr', 'nav.today'), messages['en']!['nav.today']);
    expect(translate('it', 'missing.key'), 'missing.key');
    expect(interpolate('{a} and {b}', {'a': 1}), '1 and {b}');
    expect(interpolate(null), '');
  });
}
