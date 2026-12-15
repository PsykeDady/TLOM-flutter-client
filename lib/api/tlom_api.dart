import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/models.dart';

/// API failure carrying the server error `code` (e.g. `INSUFFICIENT_FUNDS`).
class ApiException implements Exception {
  const ApiException(this.code);
  final String code;

  static const requestFailed = 'API_REQUEST_FAILED';
  static const networkError = 'NETWORK_ERROR';

  @override
  String toString() => 'ApiException($code)';
}

/// Error code of any thrown object, for `feature.error.<CODE>` lookups.
String errorCode(Object error) =>
    error is ApiException ? error.code : ApiException.requestFailed;

/// REST client for `/api/v1`.
///
/// The Player is always resolved server-side from the bearer token: no client-supplied player id.
class TlomApi {
  TlomApi({required String baseUrl, http.Client? client})
    : baseUrl = baseUrl.replaceFirst(RegExp(r'/+$'), ''),
      _client = client ?? http.Client();

  final String baseUrl;
  final http.Client _client;
  final Map<String, ({String? etag, Object? data})> _cache = {};
  String? _accessToken;

  static const _timeout = Duration(seconds: 30);
  static const _jsonBody = {'Content-Type': 'application/json'};

  void setAccessToken(String? token) {
    _accessToken = token == null || token.isEmpty ? null : token;
    _cache.clear();
  }

  void close() => _client.close();

  Map<String, String> authHeaders([Map<String, String> extra = const {}]) => {
    'Accept': 'application/json',
    if (_accessToken != null) 'Authorization': 'Bearer $_accessToken',
    ...extra,
  };

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, String> headers = const {},
    Object? body,
    Duration timeout = _timeout,
  }) async {
    final request = http.Request(method, Uri.parse('$baseUrl$path'))
      ..headers.addAll(authHeaders(headers));
    if (body != null) request.body = jsonEncode(body);
    try {
      return await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
    } on ApiException {
      rethrow;
    } catch (_) {
      throw const ApiException(ApiException.networkError);
    }
  }

  static Object? _decode(http.Response response) {
    if (response.statusCode == 204 || response.bodyBytes.isEmpty) return null;
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  Future<Object?> _request(
    String path, {
    String method = 'GET',
    Map<String, String> headers = const {},
    Object? body,
    Duration timeout = _timeout,
  }) async {
    final response = await _send(
      method,
      path,
      headers: {if (body != null) ..._jsonBody, ...headers},
      body: body,
      timeout: timeout,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      String? code;
      try {
        final decoded = _decode(response);
        if (decoded is Map && decoded['code'] is String)
          code = decoded['code'] as String;
      } catch (_) {
        // Non-JSON error body: fall back to the generic code.
      }
      throw ApiException(code ?? ApiException.requestFailed);
    }
    try {
      return _decode(response);
    } catch (_) {
      throw const ApiException(ApiException.requestFailed);
    }
  }

  /// GET with an in-memory ETag cache (revalidates with `If-None-Match`).
  Future<Object?> getCached(String path) async {
    final cached = _cache[path];
    final response = await _send(
      'GET',
      path,
      headers: {if (cached?.etag != null) 'If-None-Match': cached!.etag!},
    );
    if (response.statusCode == 304 && cached != null) return cached.data;
    if (response.statusCode < 200 || response.statusCode >= 300)
      throw const ApiException(ApiException.requestFailed);
    try {
      final data = _decode(response);
      _cache[path] = (etag: response.headers['etag'], data: data);
      return data;
    } catch (_) {
      throw const ApiException(ApiException.requestFailed);
    }
  }

  static Json _object(Object? value) =>
      value is Map ? value.cast<String, dynamic>() : <String, dynamic>{};
  static List<Json> _objects(Object? value) => value is List
      ? value
            .whereType<Map>()
            .map((item) => item.cast<String, dynamic>())
            .toList()
      : <Json>[];

  /// Path-segment encoding; `:` stays literal (runtime ids look like `package::type::id`).
  static String _enc(String value) =>
      Uri.encodeComponent(value).replaceAll('%3A', ':');

  // ---------- player ----------
  Future<Json> me() async => _object(await getCached('/me'));
  Future<Json> avatarCatalog() async =>
      _object(await getCached('/avatar/catalog'));
  String avatarAssetUrl(String assetId) =>
      '$baseUrl/avatar/assets/${_enc(assetId)}.svg';

  /// Aborts after 10s so a stalled response cannot lock the avatar editor.
  Future<Json> updateAvatar(Json avatar) async => _object(
    await _request(
      '/me/avatar',
      method: 'PUT',
      body: {'avatar': avatar},
      timeout: const Duration(seconds: 10),
    ),
  );
  Future<void> resetAccount() => _request('/me', method: 'DELETE');
  Future<void> resetDatabase() =>
      _request('/dev/database/reset', method: 'POST');

  // ---------- localization / packages / journey ----------
  Future<Json> localization(String locale) async =>
      _object(await getCached('/localization/${_enc(locale)}'));
  Future<List<PackageDefinition>> packages() async =>
      _objects(await getCached('/packages'))
          .map(PackageDefinition.fromJson)
          .toList();
  Future<Journey> journey() async =>
      Journey.fromJson(_object(await _request('/me/journey')));
  Future<List<WalletBalance>> wallet() async =>
      walletBalancesFromJson(await _request('/me/wallet'));
  Future<StoreCatalog> stores() async =>
      StoreCatalog.fromJson(_object(await getCached('/me/stores')));
  Future<List<Purchase>> purchases() async =>
      _objects(await _request('/me/purchases')).map(Purchase.fromJson).toList();
  Future<void> installPackage(
    String packageId, [
    Map<String, int> values = const {},
  ]) => _request(
    '/packages/${_enc(packageId)}/install',
    method: 'POST',
    body: {'values': values},
  );
  Future<void> uninstallPackage(String packageId) =>
      _request('/packages/${_enc(packageId)}', method: 'DELETE');

  Future<({Journey journey, List<WalletBalance> wallet})> completeOccurrence(
    String occurrenceId,
  ) async {
    final result = _object(
      await _request(
        '/goal-occurrences/${_enc(occurrenceId)}/complete',
        method: 'POST',
        headers: {'X-Request-Id': 'complete-$occurrenceId'},
      ),
    );
    return (
      journey: Journey.fromJson(_object(result['journey'])),
      wallet: walletBalancesFromJson(result['wallet']),
    );
  }

  Future<({Purchase purchase, List<WalletBalance> wallet})> purchase(
    String storeId,
    String storeItemId,
    String requestId,
  ) async {
    final result = _object(
      await _request(
        '/stores/${_enc(storeId)}/purchases',
        method: 'POST',
        body: {'storeItemId': storeItemId, 'requestId': requestId},
      ),
    );
    return (
      purchase: Purchase.fromJson(_object(result['purchase'])),
      wallet: walletBalancesFromJson(result['wallet']),
    );
  }

  // ---------- party (payloads stay as JSON: the UI only displays them) ----------
  Future<List<Json>> myParties() async =>
      _objects(await _request('/me/parties'));
  Future<Json> partyDetails(String partyId) async =>
      _object(await _request('/parties/${_enc(partyId)}'));
  Future<Json> createParty(String name) async =>
      _object(await _request('/parties', method: 'POST', body: {'name': name}));
  Future<Json> joinParty(String code) async => _object(
    await _request('/parties/join', method: 'POST', body: {'code': code}),
  );
  Future<List<Json>> partyCampaigns(String partyId) async =>
      _objects(await _request('/parties/${_enc(partyId)}/campaigns'));
  Future<Json> partyCampaignDetails(String partyId, String campaignId) async =>
      _object(
        await _request(
          '/parties/${_enc(partyId)}/campaigns/${_enc(campaignId)}',
        ),
      );
  Future<void> createPartyCampaign(String partyId, String name) => _request(
    '/parties/${_enc(partyId)}/campaigns',
    method: 'POST',
    body: {'name': name},
  );
  Future<Json> createPartyMission(
    String partyId,
    String campaignId,
    String name,
    List<Json> goals,
  ) async => _object(
    await _request(
      '/parties/${_enc(partyId)}/campaigns/${_enc(campaignId)}/missions',
      method: 'POST',
      body: {'name': name, 'goals': goals},
    ),
  );
  Future<Json> completePartyOccurrence(
    String partyId,
    String campaignId,
    String occurrenceId,
  ) async => _object(
    await _request(
      '/parties/${_enc(partyId)}/campaigns/${_enc(campaignId)}/occurrences/${_enc(occurrenceId)}/complete',
      method: 'POST',
      headers: {'X-Request-Id': 'complete-party-$occurrenceId'},
    ),
  );
  Future<Json> partyWallet(String partyId) async =>
      _object(await _request('/parties/${_enc(partyId)}/wallet'));
  Future<Json> partyStores(String partyId) async =>
      _object(await _request('/parties/${_enc(partyId)}/stores'));
  Future<Json> purchasePartyItem(
    String partyId,
    String storeId,
    String storeItemId,
    String requestId,
  ) async => _object(
    await _request(
      '/parties/${_enc(partyId)}/stores/${_enc(storeId)}/purchases',
      method: 'POST',
      body: {'storeItemId': storeItemId, 'requestId': requestId},
    ),
  );

  // ---------- challenge runs ----------
  Future<List<Challenge>> challenges() async =>
      _objects(await _request('/me/challenges'))
          .map(Challenge.fromJson)
          .toList();
  Future<Challenge> createChallenge(
    String name, [
    int? checkpointSeconds,
    int checkpointRewardXp = 0,
  ]) async => Challenge.fromJson(
    _object(
      await _request(
        '/challenges',
        method: 'POST',
        body: {
          'name': name,
          'checkpointSeconds': checkpointSeconds,
          'checkpointRewardXp': checkpointRewardXp,
        },
      ),
    ),
  );
  Future<Json> breakChallenge(String challengeId) async => _object(
    await _request('/challenges/${_enc(challengeId)}/break', method: 'POST'),
  );
  Future<Json> claimChallengeCheckpoint(String challengeId) async => _object(
    await _request(
      '/challenges/${_enc(challengeId)}/checkpoint/claim',
      method: 'POST',
    ),
  );
  Future<Challenge> setChallengeCheckpoint(
    String challengeId,
    int? checkpointSeconds,
    int checkpointRewardXp,
  ) async => Challenge.fromJson(
    _object(
      await _request(
        '/challenges/${_enc(challengeId)}/checkpoint',
        method: 'PUT',
        body: {
          'checkpointSeconds': checkpointSeconds,
          'checkpointRewardXp': checkpointRewardXp,
        },
      ),
    ),
  );
}
