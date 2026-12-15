import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Build-time defaults (`--dart-define=NAME=value`).
abstract final class BuildConfig {
  static const apiUrl = String.fromEnvironment('TLOM_API_URL');
  static const oidcAuthority = String.fromEnvironment('TLOM_OIDC_AUTHORITY');
  static const oidcClientId = String.fromEnvironment(
    'TLOM_OIDC_CLIENT_ID',
    defaultValue: 'tlom-flutter',
  );

  /// Desktop sign-in listens on `http://127.0.0.1:<port>/callback`; the port must match the Keycloak client.
  static const loopbackPort = int.fromEnvironment(
    'TLOM_OIDC_LOOPBACK_PORT',
    defaultValue: 18081,
  );

  /// Mobile/macOS sign-in returns through this private-use URI scheme (registered per platform).
  static const mobileRedirectUri = String.fromEnvironment(
    'TLOM_OIDC_MOBILE_REDIRECT',
    defaultValue: 'it.tlom.client:/oauthredirect',
  );

  static const _devTools = String.fromEnvironment('TLOM_DEV_TOOLS');

  /// Development tools (database reset): explicit `TLOM_DEV_TOOLS=true`, otherwise hidden from release builds.
  /// Remove together with the `it.tlom.dev` backend package.
  static const devToolsEnabled =
      _devTools == 'true' || (_devTools != 'false' && !kReleaseMode);
}

bool get isDesktopPlatform =>
    !kIsWeb && (Platform.isLinux || Platform.isWindows);

/// The Android emulator reaches the development machine through 10.0.2.2, not localhost.
String get _devHost => !kIsWeb && Platform.isAndroid ? '10.0.2.2' : 'localhost';

/// Where the app finds the TLOM server and its OIDC issuer. Editable at runtime from the login screen,
/// because a native app (unlike a web client) is not served by the backend it talks to.
@immutable
class ServerConfig {
  const ServerConfig({
    required this.apiUrl,
    required this.oidcAuthority,
    required this.oidcClientId,
  });

  /// Defaults, by precedence: desktop environment variable (`TLOM_API_URL`, `TLOM_OIDC_AUTHORITY`,
  /// `TLOM_OIDC_CLIENT_ID`), then the `--dart-define` of the same name, then the local development server.
  factory ServerConfig.defaults() => ServerConfig(
    apiUrl: _setting(
      'TLOM_API_URL',
      BuildConfig.apiUrl,
      'http://$_devHost:8080/api/v1',
    ),
    oidcAuthority: _setting(
      'TLOM_OIDC_AUTHORITY',
      BuildConfig.oidcAuthority,
      'http://$_devHost:8180/realms/tlom',
    ),
    oidcClientId: _setting('TLOM_OIDC_CLIENT_ID', '', BuildConfig.oidcClientId),
  ).normalized();

  static String _setting(String name, String buildValue, String fallback) {
    final fromEnvironment = isDesktopPlatform || (!kIsWeb && Platform.isMacOS)
        ? Platform.environment[name]?.trim()
        : null;
    if (fromEnvironment != null && fromEnvironment.isNotEmpty)
      return fromEnvironment;
    return buildValue.isNotEmpty ? buildValue : fallback;
  }

  final String apiUrl;
  final String oidcAuthority;
  final String oidcClientId;

  static const _apiKey = 'tlom.server.apiUrl';
  static const _authorityKey = 'tlom.server.oidcAuthority';
  static const _clientKey = 'tlom.server.oidcClientId';

  static String _clean(String value) =>
      value.trim().replaceFirst(RegExp(r'/+$'), '');

  static bool _isHttpUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  bool get valid =>
      _isHttpUrl(apiUrl) &&
      _isHttpUrl(oidcAuthority) &&
      oidcClientId.isNotEmpty;

  ServerConfig normalized() => ServerConfig(
    apiUrl: _clean(apiUrl),
    oidcAuthority: _clean(oidcAuthority),
    oidcClientId: oidcClientId.trim(),
  );

  static Future<ServerConfig> load() async {
    final defaults = ServerConfig.defaults();
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = ServerConfig(
        apiUrl: prefs.getString(_apiKey) ?? defaults.apiUrl,
        oidcAuthority: prefs.getString(_authorityKey) ?? defaults.oidcAuthority,
        oidcClientId: prefs.getString(_clientKey) ?? defaults.oidcClientId,
      ).normalized();
      return stored.valid ? stored : defaults;
    } catch (_) {
      return defaults;
    }
  }

  /// Persists only what differs from the build defaults, so new defaults reach untouched installs.
  Future<void> save() async {
    final defaults = ServerConfig.defaults();
    try {
      final prefs = await SharedPreferences.getInstance();
      Future<void> put(String key, String value, String fallback) =>
          value == fallback ? prefs.remove(key) : prefs.setString(key, value);
      await put(_apiKey, apiUrl, defaults.apiUrl);
      await put(_authorityKey, oidcAuthority, defaults.oidcAuthority);
      await put(_clientKey, oidcClientId, defaults.oidcClientId);
    } catch (_) {
      // Preferences can be unavailable: the configuration simply does not persist.
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ServerConfig &&
      other.apiUrl == apiUrl &&
      other.oidcAuthority == oidcAuthority &&
      other.oidcClientId == oidcClientId;

  @override
  int get hashCode => Object.hash(apiUrl, oidcAuthority, oidcClientId);
}
