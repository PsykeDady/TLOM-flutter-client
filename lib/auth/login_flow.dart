import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_appauth/flutter_appauth.dart';

import '../config/app_config.dart';
import 'oidc_client.dart';

/// One interactive sign-in. [cancel] abandons it (the pending [run] then throws [LoginCancelledException]).
abstract class LoginFlow {
  /// Linux/Windows: system browser + loopback redirect (RFC 8252). Android/iOS/macOS: AppAuth.
  factory LoginFlow(OidcClient oidc) =>
      isDesktopPlatform ? LoopbackLoginFlow(oidc) : AppAuthLoginFlow(oidc);

  Future<TokenSet> run();
  void cancel();
}

class LoopbackPortBusyException implements Exception {
  const LoopbackPortBusyException();
}

Future<void> openInSystemBrowser(Uri url) async {
  final (command, arguments) = switch (Platform.operatingSystem) {
    'windows' => ('rundll32', ['url.dll,FileProtocolHandler', url.toString()]),
    'macos' => ('open', [url.toString()]),
    _ => ('xdg-open', [url.toString()]),
  };
  await Process.start(command, arguments, mode: ProcessStartMode.detached);
}

/// Authorization Code + PKCE with the system browser; the issuer redirects back to a short-lived
/// HTTP listener on 127.0.0.1. No embedded web view and no native plugin involved.
class LoopbackLoginFlow implements LoginFlow {
  LoopbackLoginFlow(
    this.oidc, {
    this.port = BuildConfig.loopbackPort,
    this.openBrowser = openInSystemBrowser,
    this.timeout = const Duration(minutes: 5),
  });

  final OidcClient oidc;
  final int port;
  final Future<void> Function(Uri url) openBrowser;
  final Duration timeout;
  HttpServer? _server;
  bool _cancelled = false;

  static const _page =
      '<!doctype html><html><head><meta charset="utf-8"><title>The Legend of Myself</title>'
      '<meta name="viewport" content="width=device-width, initial-scale=1"></head>'
      '<body style="margin:0;min-height:100vh;display:grid;place-items:center;background:#191a2a;color:#f8f8f2;'
      'font-family:Georgia,serif;text-align:center"><main><h1 style="color:#bd93f9">The Legend of Myself</h1>'
      '<p>MESSAGE</p></main></body></html>';

  @override
  void cancel() {
    _cancelled = true;
    _server?.close(force: true);
  }

  @override
  Future<TokenSet> run() async {
    final HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    } on SocketException {
      throw const LoopbackPortBusyException();
    }
    _server = server;
    try {
      final redirectUri = 'http://127.0.0.1:${server.port}/callback';
      final state = randomUrlSafe(16);
      final codeVerifier = randomUrlSafe(48);
      final url = await oidc.authorizationUrl(
        redirectUri: redirectUri,
        state: state,
        codeVerifier: codeVerifier,
      );
      // Listen before the browser opens, so even an instant redirect is served.
      final callback = _waitForCode(server, state);
      try {
        await openBrowser(url);
      } catch (_) {
        callback.ignore();
        rethrow;
      }
      final code = await callback.timeout(
        timeout,
        onTimeout: () => throw const LoginCancelledException(),
      );
      return await oidc.exchangeCode(
        code: code,
        redirectUri: redirectUri,
        codeVerifier: codeVerifier,
      );
    } finally {
      _server = null;
      await server.close(force: true);
    }
  }

  Future<String> _waitForCode(HttpServer server, String state) async {
    await for (final request in server) {
      final query = request.uri.queryParameters;
      if (request.uri.path != '/callback' || query['state'] != state) {
        await _respond(request, HttpStatus.notFound, 'Not found.');
        continue;
      }
      final code = query['code'];
      if (code == null || code.isEmpty) {
        await _respond(
          request,
          HttpStatus.badRequest,
          'Sign-in failed. Return to TLOM and try again.<br>Accesso non riuscito. Torna a TLOM e riprova.',
        );
        throw OidcException(query['error'] ?? 'missing authorization code');
      }
      await _respond(
        request,
        HttpStatus.ok,
        'Signed in. You can close this page and return to TLOM.<br>'
        'Accesso completato. Puoi chiudere questa pagina e tornare a TLOM.',
      );
      return code;
    }
    // The listener was closed before a callback arrived.
    throw _cancelled
        ? const LoginCancelledException()
        : const OidcException('sign-in listener closed');
  }

  static Future<void> _respond(
    HttpRequest request,
    int status,
    String message,
  ) async {
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.html
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
      ..write(_page.replaceFirst('MESSAGE', message));
    await request.response.close();
  }
}

/// Android / iOS / macOS: AppAuth drives the system browser tab and the private-scheme redirect.
class AppAuthLoginFlow implements LoginFlow {
  AppAuthLoginFlow(
    this.oidc, {
    this.redirectUri = BuildConfig.mobileRedirectUri,
  });

  final OidcClient oidc;
  final String redirectUri;

  @override
  void cancel() {
    // The system browser tab owns the flow; dismissing it reports a user cancellation.
  }

  @override
  Future<TokenSet> run() async {
    try {
      final response = await const FlutterAppAuth().authorizeAndExchangeCode(
        AuthorizationTokenRequest(
          oidc.clientId,
          redirectUri,
          issuer: oidc.authority,
          scopes: OidcClient.scopes,
          // Development issuers are plain http; production ones are https and unaffected.
          allowInsecureConnections: oidc.authority.startsWith('http://'),
        ),
      );
      final accessToken = response.accessToken;
      if (accessToken == null || accessToken.isEmpty)
        throw const OidcException('missing access_token');
      return TokenSet(
        accessToken: accessToken,
        refreshToken: response.refreshToken,
        idToken: response.idToken,
        expiresAt: response.accessTokenExpirationDateTime,
      );
    } on FlutterAppAuthUserCancelledException {
      throw const LoginCancelledException();
    } on PlatformException catch (error) {
      throw OidcException(error.message ?? error.code);
    }
  }
}
