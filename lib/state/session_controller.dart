import 'dart:async';

import 'package:flutter/widgets.dart';

import '../api/tlom_api.dart';
import '../auth/login_flow.dart';
import '../auth/oidc_client.dart';
import '../auth/token_store.dart';
import '../config/app_config.dart';

enum LoginError { failed, portBusy }

/// OIDC session: owns the tokens, keeps the API client's
/// bearer token fresh and exposes login / logout. The server resolves the Player solely from that token.
class SessionController extends ChangeNotifier with WidgetsBindingObserver {
  SessionController({
    TokenStore? tokenStore,
    LoginFlow Function(OidcClient oidc)? loginFlowFactory,
    TlomApi Function(ServerConfig config)? apiFactory,
    OidcClient Function(ServerConfig config)? oidcFactory,
  }) : _tokenStore = tokenStore ?? TokenStore(),
       _loginFlowFactory = loginFlowFactory ?? LoginFlow.new,
       _apiFactory =
           apiFactory ?? ((config) => TlomApi(baseUrl: config.apiUrl)),
       _oidcFactory =
           oidcFactory ??
           ((config) => OidcClient(
             authority: config.oidcAuthority,
             clientId: config.oidcClientId,
           ));

  final TokenStore _tokenStore;
  final LoginFlow Function(OidcClient oidc) _loginFlowFactory;
  final TlomApi Function(ServerConfig config) _apiFactory;
  final OidcClient Function(ServerConfig config) _oidcFactory;

  late ServerConfig config;
  late TlomApi api;
  late OidcClient _oidc;

  TokenSet? _tokens;
  LoginFlow? _loginFlow;
  Timer? _refreshTimer;
  Future<bool>? _refreshing;

  /// False until the stored session has been checked (the app shows a blank screen meanwhile).
  bool ready = false;
  bool loggingIn = false;
  LoginError? loginError;

  /// Bumped to remount every Player-scoped controller (the native equivalent of a page reload).
  int epoch = 0;

  bool get logged => _tokens != null;
  String get loggedUser => _tokens?.username ?? '';

  /// Whether the pending sign-in waits for the system browser and can be cancelled from the app.
  bool get canCancelLogin => loggingIn && isDesktopPlatform;

  Future<void> init({ServerConfig? initialConfig}) async {
    WidgetsBinding.instance.addObserver(this);
    _configure(initialConfig ?? await ServerConfig.load());
    final refreshToken = await _tokenStore.read(
      config.oidcAuthority,
      config.oidcClientId,
    );
    if (refreshToken != null) {
      try {
        _apply(await _oidc.refresh(refreshToken));
      } on OidcException {
        // The stored session expired or was revoked: forget it.
        await _tokenStore.write(
          config.oidcAuthority,
          config.oidcClientId,
          null,
        );
      } catch (_) {
        // Issuer unreachable: keep the stored token for the next launch, stay signed out for now.
      }
    }
    ready = true;
    notifyListeners();
  }

  void _configure(ServerConfig next) {
    config = next;
    api = _apiFactory(next);
    _oidc = _oidcFactory(next);
  }

  /// Applies new server settings. Only meaningful while signed out (the login screen is the only caller).
  Future<void> updateConfig(ServerConfig next) async {
    final normalized = next.normalized();
    if (!normalized.valid || normalized == config) return;
    cancelLogin();
    _clear();
    api.close();
    _oidc.close();
    _configure(normalized);
    await normalized.save();
    loginError = null;
    notifyListeners();
  }

  void _apply(TokenSet tokens) {
    _tokens = tokens;
    api.setAccessToken(tokens.accessToken);
    _refreshTimer?.cancel();
    final expiresAt = tokens.expiresAt;
    if (expiresAt != null) {
      final delay =
          expiresAt.difference(DateTime.now()) - const Duration(seconds: 30);
      _refreshTimer = Timer(delay.isNegative ? Duration.zero : delay, _refresh);
    }
  }

  void _clear() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _tokens = null;
    api.setAccessToken(null);
  }

  /// Renews the access token; a rejected refresh token ends the session (like an expired web session).
  Future<bool> _refresh() =>
      _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<bool> _doRefresh() async {
    final refreshToken = _tokens?.refreshToken;
    if (refreshToken == null) {
      if (_tokens?.expiresWithin(Duration.zero) ?? false) _expire();
      return false;
    }
    try {
      final tokens = await _oidc.refresh(refreshToken);
      if (_tokens == null) return false;
      _apply(tokens);
      unawaited(
        _tokenStore.write(
          config.oidcAuthority,
          config.oidcClientId,
          tokens.refreshToken,
        ),
      );
      notifyListeners();
      return true;
    } on OidcException {
      _expire();
      return false;
    } catch (_) {
      // Network hiccup: retry shortly while the current token may still be valid.
      if (_tokens?.expiresWithin(Duration.zero) ?? true) {
        _expire();
      } else {
        _refreshTimer = Timer(const Duration(seconds: 15), _refresh);
      }
      return false;
    }
  }

  void _expire() {
    if (_tokens == null) return;
    _clear();
    unawaited(
      _tokenStore.write(config.oidcAuthority, config.oidcClientId, null),
    );
    notifyListeners();
  }

  /// Timers do not run while a mobile app is suspended: renew as soon as it comes back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        (_tokens?.expiresWithin(const Duration(seconds: 30)) ?? false))
      _refresh();
  }

  Future<void> login() async {
    if (loggingIn) return;
    loggingIn = true;
    loginError = null;
    notifyListeners();
    final flow = _loginFlow = _loginFlowFactory(_oidc);
    try {
      final tokens = await flow.run();
      _apply(tokens);
      unawaited(
        _tokenStore.write(
          config.oidcAuthority,
          config.oidcClientId,
          tokens.refreshToken,
        ),
      );
    } on LoginCancelledException {
      // Nothing to report.
    } on LoopbackPortBusyException {
      loginError = LoginError.portBusy;
    } catch (_) {
      loginError = LoginError.failed;
    } finally {
      _loginFlow = null;
      loggingIn = false;
      notifyListeners();
    }
  }

  void cancelLogin() => _loginFlow?.cancel();

  Future<void> logout() async {
    final refreshToken = _tokens?.refreshToken;
    _clear();
    notifyListeners();
    await _tokenStore.write(config.oidcAuthority, config.oidcClientId, null);
    await _oidc.logout(refreshToken);
  }

  /// After a destructive reset every cached controller is stale: remount them all and re-read the server.
  void reloadApp() {
    api.setAccessToken(_tokens?.accessToken);
    epoch++;
    notifyListeners();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();
    cancelLogin();
    super.dispose();
  }
}
