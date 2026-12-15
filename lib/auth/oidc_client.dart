import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

class OidcException implements Exception {
  const OidcException(this.message);
  final String message;
  @override
  String toString() => 'OidcException($message)';
}

/// The user (or the app) abandoned the sign-in: not an error worth reporting.
class LoginCancelledException implements Exception {
  const LoginCancelledException();
}

class TokenSet {
  const TokenSet({
    required this.accessToken,
    this.refreshToken,
    this.idToken,
    this.expiresAt,
  });

  factory TokenSet.fromTokenResponse(
    Map<String, dynamic> json, {
    String? previousRefreshToken,
  }) {
    final accessToken = json['access_token'];
    if (accessToken is! String || accessToken.isEmpty)
      throw const OidcException('missing access_token');
    final expiresIn = json['expires_in'];
    return TokenSet(
      accessToken: accessToken,
      refreshToken: json['refresh_token'] as String? ?? previousRefreshToken,
      idToken: json['id_token'] as String?,
      expiresAt: expiresIn is num
          ? DateTime.now().add(Duration(seconds: expiresIn.toInt()))
          : null,
    );
  }

  final String accessToken;
  final String? refreshToken;
  final String? idToken;
  final DateTime? expiresAt;

  bool expiresWithin(Duration margin) =>
      expiresAt != null && DateTime.now().add(margin).isAfter(expiresAt!);

  /// Display-only claims (the server alone decides who the Player is, from the bearer token).
  Map<String, dynamic> get claims => {
    ...decodeJwtClaims(accessToken),
    ...decodeJwtClaims(idToken),
  };

  String get username =>
      (claims['preferred_username'] ?? claims['sub'] ?? '').toString();
}

Map<String, dynamic> decodeJwtClaims(String? jwt) {
  final parts = jwt?.split('.');
  if (parts == null || parts.length < 2) return const {};
  try {
    final decoded = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    return decoded is Map<String, dynamic> ? decoded : const {};
  } catch (_) {
    return const {};
  }
}

String randomUrlSafe([int bytes = 32]) {
  final random = Random.secure();
  return base64UrlEncode(List.generate(bytes, (_) => random.nextInt(256)))
      .replaceAll('=', '');
}

/// PKCE S256 challenge for a code verifier (RFC 7636).
String codeChallengeS256(String verifier) =>
    base64UrlEncode(sha256.convert(ascii.encode(verifier)).bytes)
        .replaceAll('=', '');

class OidcEndpoints {
  const OidcEndpoints({
    required this.authorization,
    required this.token,
    this.endSession,
  });
  final Uri authorization;
  final Uri token;
  final Uri? endSession;
}

/// Minimal public-client OIDC (Authorization Code + PKCE) over plain HTTP calls, shared by every platform:
/// discovery, code exchange, refresh and best-effort logout.
class OidcClient {
  OidcClient({
    required String authority,
    required this.clientId,
    http.Client? client,
  }) : authority = authority.replaceFirst(RegExp(r'/+$'), ''),
       _client = client ?? http.Client();

  final String authority;
  final String clientId;
  final http.Client _client;
  OidcEndpoints? _endpoints;

  static const scopes = ['openid', 'profile'];
  static const _timeout = Duration(seconds: 20);

  void close() => _client.close();

  Future<OidcEndpoints> discover() async {
    final known = _endpoints;
    if (known != null) return known;
    final response = await _client
        .get(Uri.parse('$authority/.well-known/openid-configuration'))
        .timeout(_timeout);
    if (response.statusCode != 200)
      throw OidcException('discovery failed (${response.statusCode})');
    final json =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final endSession = json['end_session_endpoint'];
    return _endpoints = OidcEndpoints(
      authorization: Uri.parse(json['authorization_endpoint'] as String),
      token: Uri.parse(json['token_endpoint'] as String),
      endSession: endSession is String ? Uri.parse(endSession) : null,
    );
  }

  Future<Uri> authorizationUrl({
    required String redirectUri,
    required String state,
    required String codeVerifier,
  }) async {
    final endpoints = await discover();
    return endpoints.authorization.replace(
      queryParameters: {
        ...endpoints.authorization.queryParameters,
        'response_type': 'code',
        'client_id': clientId,
        'redirect_uri': redirectUri,
        'scope': scopes.join(' '),
        'state': state,
        'code_challenge': codeChallengeS256(codeVerifier),
        'code_challenge_method': 'S256',
      },
    );
  }

  Future<TokenSet> _token(
    Map<String, String> form, {
    String? previousRefreshToken,
  }) async {
    final endpoints = await discover();
    final response = await _client
        .post(endpoints.token, body: {'client_id': clientId, ...form})
        .timeout(_timeout);
    if (response.statusCode != 200)
      throw OidcException('token request failed (${response.statusCode})');
    return TokenSet.fromTokenResponse(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      previousRefreshToken: previousRefreshToken,
    );
  }

  Future<TokenSet> exchangeCode({
    required String code,
    required String redirectUri,
    required String codeVerifier,
  }) => _token({
    'grant_type': 'authorization_code',
    'code': code,
    'redirect_uri': redirectUri,
    'code_verifier': codeVerifier,
  });

  Future<TokenSet> refresh(String refreshToken) => _token({
    'grant_type': 'refresh_token',
    'refresh_token': refreshToken,
  }, previousRefreshToken: refreshToken);

  /// Ends the server-side SSO session through the refresh token (Keycloak back-channel logout), so the next
  /// sign-in asks for credentials again. Best effort: the local session is cleared regardless.
  Future<void> logout(String? refreshToken) async {
    if (refreshToken == null) return;
    try {
      final endSession = (await discover()).endSession;
      if (endSession == null) return;
      await _client
          .post(
            endSession,
            body: {'client_id': clientId, 'refresh_token': refreshToken},
          )
          .timeout(_timeout);
    } catch (_) {
      // Offline or unsupported by the issuer: nothing else to do.
    }
  }
}
