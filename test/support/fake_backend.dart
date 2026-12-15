import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tlom_client/api/tlom_api.dart';
import 'package:tlom_client/auth/login_flow.dart';
import 'package:tlom_client/auth/oidc_client.dart';
import 'package:tlom_client/auth/token_store.dart';
import 'package:tlom_client/config/app_config.dart';
import 'package:tlom_client/state/session_controller.dart';

/// In-memory TLOM backend seeded with responses captured from a real server (`test/fixtures/server.json`):
/// two installed packages, one completed goal, one purchase, two Challenge Runs and a Party with a campaign.
class FakeBackend {
  FakeBackend()
    : state = (jsonDecode(
        File('test/fixtures/server.json').readAsStringSync(),
      ) as Map).cast<String, dynamic>();

  final Map<String, dynamic> state;
  final List<String> calls = [];

  http.Client get client => MockClient(_handle);

  static http.Response _json(Object? body, [int status = 200]) =>
      http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        status,
        headers: {'content-type': 'application/json'},
      );

  Map<String, dynamic> get _journey =>
      state['GET /me/journey'] as Map<String, dynamic>;
  Map<String, dynamic> get _wallet =>
      state['GET /me/wallet'] as Map<String, dynamic>;

  Future<http.Response> _handle(http.Request request) async {
    final path = request.url.path.replaceFirst('/api/v1', '');
    final key = '${request.method} $path';
    calls.add(key);
    if (request.headers['Authorization'] == null &&
        !path.startsWith('/localization') &&
        path != '/packages') {
      return _json({'code': 'UNAUTHORIZED'}, 401);
    }
    final body = request.body.isEmpty
        ? const <String, dynamic>{}
        : (jsonDecode(request.body) as Map).cast<String, dynamic>();

    if (request.method == 'GET') {
      return state.containsKey(key)
          ? _json(state[key])
          : _json({'code': 'NOT_FOUND'}, 404);
    }
    final complete = RegExp(r'^/goal-occurrences/(.+)/complete$')
        .firstMatch(path);
    if (complete != null) {
      final occurrence = (_journey['occurrences'] as List).firstWhere(
        (item) => item['id'] == complete[1],
      ) as Map;
      if (occurrence['status'] == 'PENDING') {
        occurrence['status'] = 'COMPLETED';
        final goal = (_journey['goals'] as List).firstWhere(
          (item) => item['id'] == occurrence['goalId'],
        ) as Map;
        for (final reward in goal['rewards'] as List) {
          final currencyId = reward['type'] == 'EXPERIENCE'
              ? 'tlom::currency::xp'
              : reward['currencyId'];
          final balance = (_wallet['balances'] as List).firstWhere(
            (item) => item['currencyId'] == currencyId,
          ) as Map;
          balance['balance'] =
              (balance['balance'] as int) + (reward['amount'] as int);
        }
      }
      return _json({'journey': _journey, 'wallet': _wallet});
    }
    final purchase = RegExp(r'^/stores/(.+)/purchases$').firstMatch(path);
    if (purchase != null) {
      final item =
          ((state['GET /me/stores'] as Map)['storeItems'] as List).firstWhere(
            (item) => item['id'] == body['storeItemId'],
          ) as Map;
      final price = item['price'] as Map;
      final balance = (_wallet['balances'] as List).firstWhere(
        (entry) => entry['currencyId'] == price['currencyId'],
      ) as Map;
      if ((balance['balance'] as int) < (price['amount'] as int))
        return _json({'code': 'INSUFFICIENT_FUNDS'}, 409);
      balance['balance'] =
          (balance['balance'] as int) - (price['amount'] as int);
      final record = {
        'id': body['requestId'],
        'requestId': body['requestId'],
        'storeId': purchase[1],
        'storeItemId': item['id'],
        'price': price,
        'purchasedAt': '2026-12-14T10:00:00Z',
      };
      (state['GET /me/purchases'] as List).add(record);
      return _json({'purchase': record, 'wallet': _wallet});
    }
    if (key == 'PUT /me/avatar') {
      (state['GET /me'] as Map)['avatar'] = body['avatar'];
      return _json(state['GET /me']);
    }
    if (request.method == 'DELETE' && path.startsWith('/packages/')) {
      final packageId = path.split('/').last;
      (_journey['installations'] as List).removeWhere(
        (item) => item['packageId'] == packageId,
      );
      return http.Response('', 204);
    }
    if (key == 'POST /challenges') {
      final created = {
        'id': 'challenge-new',
        'name': body['name'],
        'startedAt': DateTime.now().toUtc().toIso8601String(),
        'currentRunSeconds': 0,
        'highScoreSeconds': 0,
        'checkpointSeconds': body['checkpointSeconds'],
        'checkpointRewardXp': body['checkpointRewardXp'],
        'checkpointAwarded': false,
      };
      (state['GET /me/challenges'] as List).add(created);
      return _json(created, 201);
    }
    if (key == 'DELETE /me') return http.Response('', 204);
    return _json({'code': 'NOT_FOUND'}, 404);
  }
}

class FakeTokenStore implements TokenStore {
  String? stored;

  @override
  Future<String?> read(String authority, String clientId) async => stored;

  @override
  Future<void> write(
    String authority,
    String clientId,
    String? refreshToken,
  ) async => stored = refreshToken;
}

class FakeLoginFlow implements LoginFlow {
  @override
  void cancel() {}

  @override
  Future<TokenSet> run() async {
    final claims = base64Url
        .encode(utf8.encode(jsonEncode({'preferred_username': 'psyke'})))
        .replaceAll('=', '');
    return TokenSet(
      accessToken: 'header.$claims.signature',
      refreshToken: 'refresh',
    );
  }
}

/// A session wired to the fake backend: no plugins, no network, sign-in succeeds immediately.
SessionController fakeSession(
  FakeBackend backend, {
  FakeTokenStore? tokenStore,
}) => SessionController(
  tokenStore: tokenStore ?? FakeTokenStore(),
  loginFlowFactory: (_) => FakeLoginFlow(),
  apiFactory: (config) =>
      TlomApi(baseUrl: config.apiUrl, client: backend.client),
  oidcFactory: (config) => OidcClient(
    authority: config.oidcAuthority,
    clientId: config.oidcClientId,
    client: MockClient((_) async => http.Response('{}', 400)),
  ),
);

const testConfig = ServerConfig(
  apiUrl: 'http://tlom.test/api/v1',
  oidcAuthority: 'http://tlom.test/realms/tlom',
  oidcClientId: 'tlom-flutter',
);

/// Real fonts from the Flutter SDK, so text is measured like in the app (the default test font is far wider).
Future<void> loadTestFonts() async {
  final fonts =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(
        File('$fonts/$file')
            .readAsBytes()
            .then((bytes) => ByteData.sublistView(bytes)),
      );
    }
    await loader.load();
  }

  await load('Georgia', ['Roboto-Regular.ttf', 'Roboto-Bold.ttf']);
  await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
}
