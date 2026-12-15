import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/tlom_api.dart';
import '../i18n/messages.dart';

/// Locale preference + merged labels:
/// device detection, persisted preference (`tlom.locale`, `auto` option) and server labels over the local catalog.
class LocalizationController extends ChangeNotifier {
  LocalizationController({this.deviceLanguages, String preference = 'auto'})
    : _preference = readLocalePreference(preference);

  static const storageKey = 'tlom.locale';

  /// Overrides the platform languages (tests).
  final Iterable<String>? deviceLanguages;
  String _preference;
  Map<String, String> _serverLabels = const {};
  TlomApi? _api;
  int _request = 0;

  static Future<String> loadPreference() async {
    try {
      return readLocalePreference(
        (await SharedPreferences.getInstance()).getString(storageKey),
      );
    } catch (_) {
      return 'auto';
    }
  }

  String get preference => _preference;
  List<String> get availableLocales => supportedLocales;

  String get locale => resolveLocale(
    _preference,
    deviceLanguages ??
        WidgetsBinding.instance.platformDispatcher.locales.map(
          (locale) => locale.toLanguageTag(),
        ),
  );

  /// `t(key, values)`: server label, else local catalog, else the key itself.
  String t(String key, [Map<String, Object?> values = const {}]) =>
      interpolate(_serverLabels[key] ?? translate(locale, key), values);

  /// A key that may not exist: returns [fallback] instead of echoing the key.
  String tOr(
    String key,
    String fallback, [
    Map<String, Object?> values = const {},
  ]) {
    final text = t(key, values);
    return text == key ? fallback : text;
  }

  /// Points the controller at the current API client and (re)loads the server labels.
  void attach(TlomApi api) {
    if (identical(api, _api)) return;
    _api = api;
    _loadServerLabels();
  }

  void setPreference(String next) {
    final normalized = readLocalePreference(next);
    if (normalized == _preference) return;
    _preference = normalized;
    notifyListeners();
    _loadServerLabels();
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setString(storageKey, normalized))
        .catchError((_) => false);
  }

  /// The device language changed while the preference is `auto`.
  void deviceLocaleChanged() {
    if (_preference != 'auto') return;
    notifyListeners();
    _loadServerLabels();
  }

  Future<void> _loadServerLabels() async {
    final api = _api;
    final request = ++_request;
    if (_serverLabels.isNotEmpty) {
      _serverLabels = const {};
      notifyListeners();
    }
    if (api == null) return;
    try {
      final resource = await api.localization(locale);
      final labels = resource['labels'];
      if (request != _request || labels is! Map) return;
      _serverLabels = {
        for (final MapEntry(:key, :value) in labels.entries)
          key.toString(): value.toString(),
      };
      notifyListeners();
    } catch (_) {
      // Offline or signed-out server: the bundled catalog is complete on its own.
    }
  }
}
