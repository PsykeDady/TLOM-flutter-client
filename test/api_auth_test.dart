import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tlom_client/api/tlom_api.dart';
import 'package:tlom_client/auth/login_flow.dart';
import 'package:tlom_client/auth/oidc_client.dart';

http.Response json(
  Object body, [
  int status = 200,
  Map<String, String> headers = const {},
]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json', ...headers},
);

void main() {
  group('TlomApi', () {
    test('sends the bearer token and never a player id', () async {
      late http.Request seen;
      final api = TlomApi(
        baseUrl: 'http://server/api/v1/',
        client: MockClient((request) async {
          seen = request;
          return json({'balances': []});
        }),
      )..setAccessToken('token-1');
      await api.wallet();
      expect(seen.url.toString(), 'http://server/api/v1/me/wallet');
      expect(seen.headers['Authorization'], 'Bearer token-1');
      expect(
        seen.headers.keys.map((key) => key.toLowerCase()),
        isNot(contains('x-player-id')),
      );
    });

    test(
      'maps the server error code and falls back to a generic one',
      () async {
        final api = TlomApi(
          baseUrl: 'http://server',
          client: MockClient(
            (request) async => request.url.path.endsWith('purchases')
                ? json({'code': 'INSUFFICIENT_FUNDS'}, 409)
                : http.Response('boom', 500),
          ),
        );
        await expectLater(
          api.purchase('s', 'i', 'r'),
          throwsA(
            isA<ApiException>().having(
              (e) => e.code,
              'code',
              'INSUFFICIENT_FUNDS',
            ),
          ),
        );
        await expectLater(
          api.journey(),
          throwsA(
            isA<ApiException>().having(
              (e) => e.code,
              'code',
              ApiException.requestFailed,
            ),
          ),
        );
      },
    );

    test('network failures become NETWORK_ERROR', () async {
      final api = TlomApi(
        baseUrl: 'http://server',
        client: MockClient((_) async => throw const SocketException('down')),
      );
      await expectLater(
        api.myParties(),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            ApiException.networkError,
          ),
        ),
      );
    });

    test('cached GET revalidates with the ETag and the cache is dropped with the token', () async {
      final seen = <String?>[];
      final api = TlomApi(
        baseUrl: 'http://server',
        client: MockClient((request) async {
          seen.add(request.headers['If-None-Match']);
          return request.headers['If-None-Match'] == '"v1"'
              ? http.Response('', 304)
              : json(
                  [
                    {'id': 'p', 'version': '1', 'name': 'Pack'},
                  ],
                  200,
                  {'etag': '"v1"'},
                );
        }),
      );
      expect((await api.packages()).single.name, 'Pack');
      expect((await api.packages()).single.name, 'Pack');
      api.setAccessToken('other');
      await api.packages();
      expect(seen, [null, '"v1"', null]);
    });

    test('mutations send the idempotency headers and JSON bodies', () async {
      final requests = <http.Request>[];
      final api = TlomApi(
        baseUrl: 'http://server',
        client: MockClient((request) async {
          requests.add(request);
          return request.method == 'DELETE'
              ? http.Response('', 204)
              : json({
                  'journey': {},
                  'wallet': {'balances': []},
                });
        }),
      );
      await api.completeOccurrence('pkg::occurrence::1');
      await api.installPackage('healthy-lifestyle', {'walk-reward': 3});
      await api.uninstallPackage('healthy-lifestyle');
      expect(
        requests[0].headers['X-Request-Id'],
        'complete-pkg::occurrence::1',
      );
      expect(
        requests[0].url.path,
        '/goal-occurrences/pkg::occurrence::1/complete',
      );
      expect(jsonDecode(requests[1].body), {
        'values': {'walk-reward': 3},
      });
      expect(
        requests[1].headers['Content-Type'],
        startsWith('application/json'),
      );
      expect(requests[2].method, 'DELETE');
    });
  });

  group('OIDC', () {
    test('PKCE S256 matches the RFC 7636 test vector', () {
      expect(
        codeChallengeS256('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
        'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
      );
      expect(randomUrlSafe(48), matches(RegExp(r'^[A-Za-z0-9_-]{64}$')));
    });

    test('claims come from the tokens for display only', () {
      String jwt(Map<String, Object> claims) =>
          'h.${base64Url.encode(utf8.encode(jsonEncode(claims))).replaceAll('=', '')}.s';
      final tokens = TokenSet(
        accessToken: jwt({'sub': 'abc'}),
        idToken: jwt({'preferred_username': 'psyke'}),
      );
      expect(tokens.username, 'psyke');
      expect(TokenSet(accessToken: jwt({'sub': 'abc'})).username, 'abc');
      expect(const TokenSet(accessToken: 'opaque').username, '');
    });

    http.Client issuer(List<http.Request> tokenRequests) =>
        MockClient((request) async {
          if (request.url.path.endsWith('/.well-known/openid-configuration')) {
            return json({
              'authorization_endpoint': 'http://issuer/realms/tlom/auth',
              'token_endpoint': 'http://issuer/realms/tlom/token',
              'end_session_endpoint': 'http://issuer/realms/tlom/logout',
            });
          }
          tokenRequests.add(request);
          return request.bodyFields['refresh_token'] == 'revoked'
              ? json({'error': 'invalid_grant'}, 400)
              : json({
                  'access_token': 'access',
                  'refresh_token': 'refresh-2',
                  'expires_in': 300,
                });
        });

    test('refresh keeps the session and a rejected refresh token is an OidcException', () async {
      final requests = <http.Request>[];
      final oidc = OidcClient(
        authority: 'http://issuer/realms/tlom/',
        clientId: 'tlom-flutter',
        client: issuer(requests),
      );
      final tokens = await oidc.refresh('refresh-1');
      expect(tokens.refreshToken, 'refresh-2');
      expect(tokens.expiresWithin(const Duration(minutes: 10)), isTrue);
      expect(tokens.expiresWithin(const Duration(seconds: 30)), isFalse);
      expect(requests.single.bodyFields, {
        'client_id': 'tlom-flutter',
        'grant_type': 'refresh_token',
        'refresh_token': 'refresh-1',
      });
      await expectLater(oidc.refresh('revoked'), throwsA(isA<OidcException>()));
    });

    test('loopback flow: browser redirect with code + state is exchanged using the PKCE verifier', () async {
      final requests = <http.Request>[];
      final oidc = OidcClient(
        authority: 'http://issuer/realms/tlom',
        clientId: 'tlom-flutter',
        client: issuer(requests),
      );
      late Uri authorization;
      final flow = LoopbackLoginFlow(
        oidc,
        port: 0,
        openBrowser: (url) async {
          authorization = url;
          final redirect = Uri.parse(url.queryParameters['redirect_uri']!);
          final browser = HttpClient();
          // A forged callback (wrong state) must be ignored, the genuine one accepted.
          for (final state in ['forged', url.queryParameters['state']!]) {
            final response = await (await browser.getUrl(
              redirect.replace(
                queryParameters: {'code': 'the-code', 'state': state},
              ),
            )).close();
            await response.drain<void>();
          }
          browser.close();
        },
      );
      final tokens = await flow.run();
      expect(tokens.accessToken, 'access');
      final query = authorization.queryParameters;
      expect(query['response_type'], 'code');
      expect(query['client_id'], 'tlom-flutter');
      expect(query['scope'], 'openid profile');
      expect(query['code_challenge_method'], 'S256');
      expect(
        query['redirect_uri'],
        matches(RegExp(r'^http://127\.0\.0\.1:\d+/callback$')),
      );
      final exchange = requests.single.bodyFields;
      expect(exchange['code'], 'the-code');
      expect(exchange['redirect_uri'], query['redirect_uri']);
      expect(
        codeChallengeS256(exchange['code_verifier']!),
        query['code_challenge'],
      );
    });

    test(
      'loopback flow can be cancelled while waiting for the browser',
      () async {
        final oidc = OidcClient(
          authority: 'http://issuer/realms/tlom',
          clientId: 'tlom-flutter',
          client: issuer([]),
        );
        late LoopbackLoginFlow flow;
        flow = LoopbackLoginFlow(
          oidc,
          port: 0,
          openBrowser: (_) async => flow.cancel(),
        );
        await expectLater(flow.run(), throwsA(isA<LoginCancelledException>()));
      },
    );
  });
}
