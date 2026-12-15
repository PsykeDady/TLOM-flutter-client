/// Translation catalogs and locale helpers.
///
/// `assets/i18n/*.json` are the canonical translation sources for this client;
/// keys that belong only to the native client live in [nativeMessages].
library;

import 'dart:convert';

import 'package:flutter/services.dart';

const supportedLocales = ['it', 'en'];
const defaultLocale = 'en';

typedef Translate = String Function(String key, [Map<String, Object?> values]);

/// Native-only strings (server settings and the system-browser sign-in), kept out of the JSON catalogs.
const nativeMessages = <String, Map<String, String>>{
  'en': {
    'login.waiting':
        'Complete the sign-in in your browser, then come back here.',
    'login.cancel': 'Cancel sign-in',
    'login.portBusy': 'The local sign-in port is busy. Close other TLOM windows and try again.',
    'packages.configurationInvalid':
        'Choose a whole number within the allowed range.',
    'server.title': 'Server',
    'server.hint':
        'Where this app finds your TLOM server and its sign-in service.',
    'server.apiUrl': 'API address',
    'server.authority': 'Sign-in service (OIDC issuer)',
    'server.clientId': 'Client ID',
    'server.save': 'Save',
    'server.reset': 'Restore defaults',
    'server.invalid': 'Enter complete http(s) addresses.',
    'server.open': 'Server settings',
    'api.error.NETWORK_ERROR': 'The server cannot be reached. Check the connection and the server settings.',
  },
  'it': {
    'login.waiting': 'Completa l\'accesso nel browser, poi torna qui.',
    'login.cancel': 'Annulla accesso',
    'login.portBusy': 'La porta locale per l\'accesso è occupata. Chiudi le altre finestre di TLOM e riprova.',
    'packages.configurationInvalid':
        'Scegli un numero intero nell\'intervallo consentito.',
    'server.title': 'Server',
    'server.hint':
        'Dove questa app trova il tuo server TLOM e il servizio di accesso.',
    'server.apiUrl': 'Indirizzo API',
    'server.authority': 'Servizio di accesso (issuer OIDC)',
    'server.clientId': 'Client ID',
    'server.save': 'Salva',
    'server.reset': 'Ripristina predefiniti',
    'server.invalid': 'Inserisci indirizzi http(s) completi.',
    'server.open': 'Impostazioni server',
    'api.error.NETWORK_ERROR': 'Il server non è raggiungibile. Controlla la connessione e le impostazioni del server.',
  },
};

/// Loaded catalogs by locale. Filled once at startup by [loadMessages] (or directly by tests).
final Map<String, Map<String, String>> messages = {};

Future<void> loadMessages([AssetBundle? bundle]) async {
  final source = bundle ?? rootBundle;
  for (final locale in supportedLocales) {
    final decoded = jsonDecode(
      await source.loadString('assets/i18n/$locale.json'),
    ) as Map<String, dynamic>;
    messages[locale] = {
      for (final MapEntry(:key, :value) in decoded.entries)
        key: value.toString(),
      ...?nativeMessages[locale],
    };
  }
}

String? normalizeLocale(Object? value) {
  if (value is! String) return null;
  final lower = value.trim().toLowerCase().replaceAll('_', '-');
  if (lower.isEmpty) return null;
  final base = lower.split('-').first;
  return supportedLocales.contains(base) ? base : null;
}

/// First supported locale among the preferred ones, else [defaultLocale].
String detectLocale(Iterable<String> preferred) {
  for (final candidate in preferred) {
    final locale = normalizeLocale(candidate);
    if (locale != null) return locale;
  }
  return defaultLocale;
}

final _placeholder = RegExp(r'\{(\w+)\}');

/// Replaces `{name}` placeholders; unknown or null values keep the placeholder visible.
String interpolate(String? template, [Map<String, Object?> values = const {}]) {
  if (template == null) return '';
  return template.replaceAllMapped(
    _placeholder,
    (match) => values[match[1]]?.toString() ?? match[0]!,
  );
}

/// Translation with fallback to the default locale and finally to the key itself.
String translate(
  String? locale,
  String key, [
  Map<String, Object?> values = const {},
]) {
  final catalog =
      messages[normalizeLocale(locale) ?? defaultLocale] ??
      messages[defaultLocale];
  return interpolate(
    catalog?[key] ?? messages[defaultLocale]?[key] ?? key,
    values,
  );
}

/// `auto` unless [stored] is a supported locale.
String readLocalePreference(String? stored) =>
    stored == null || stored.isEmpty || stored == 'auto'
    ? 'auto'
    : normalizeLocale(stored) ?? 'auto';

String resolveLocale(String preference, Iterable<String> deviceLanguages) =>
    (preference == 'auto' ? null : normalizeLocale(preference)) ??
    detectLocale(deviceLanguages);
