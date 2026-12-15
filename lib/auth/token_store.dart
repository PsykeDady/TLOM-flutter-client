import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Keeps the refresh token in the platform keystore (Keychain, Keystore, libsecret, Windows credentials),
/// so the Player stays signed in across launches. Every failure degrades to a session-only login.
class TokenStore {
  TokenStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const _timeout = Duration(seconds: 5);

  static String _key(String authority, String clientId) =>
      'tlom.refresh_token|$authority|$clientId';

  Future<String?> read(String authority, String clientId) async {
    try {
      return await _storage
          .read(key: _key(authority, clientId))
          .timeout(_timeout);
    } catch (_) {
      return null;
    }
  }

  Future<void> write(
    String authority,
    String clientId,
    String? refreshToken,
  ) async {
    try {
      final key = _key(authority, clientId);
      await (refreshToken == null
              ? _storage.delete(key: key)
              : _storage.write(key: key, value: refreshToken))
          .timeout(_timeout);
    } catch (_) {
      // No keystore available (e.g. Linux without a secret service): stay signed in for this run only.
    }
  }
}
