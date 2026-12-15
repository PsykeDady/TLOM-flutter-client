// End-to-end check of the real wire contract: OIDC sign-in (loopback flow, scripted Keycloak form) and the
// whole personal + Party + Challenge loop against a RUNNING TLOM server. Skipped unless TLOM_E2E=1.
//
//   TLOM_E2E=1 flutter test test/e2e/live_server_test.dart
//
// Optional: TLOM_E2E_API (default http://127.0.0.1:18080/api/v1), TLOM_E2E_AUTHORITY
// (default http://127.0.0.1:8180/realms/tlom), TLOM_E2E_USER / TLOM_E2E_PASSWORD (default psyke / psyke).
// It ends with DELETE /me (account reset): run it only against a development server.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tlom_client/api/tlom_api.dart';
import 'package:tlom_client/auth/login_flow.dart';
import 'package:tlom_client/auth/oidc_client.dart';
import 'package:tlom_client/domain/avatar_service.dart';
import 'package:tlom_client/domain/journey_service.dart';
import 'package:tlom_client/models/models.dart';
import 'package:tlom_client/state/goals_controller.dart';
import 'package:tlom_client/state/packages_controller.dart';
import 'package:tlom_client/state/player_controller.dart';

String env(String name, String fallback) =>
    Platform.environment[name] ?? fallback;

/// Plays the browser: follows the authorization URL, submits the Keycloak login form, follows the redirect
/// back to the app's loopback listener.
Future<void> scriptedBrowser(
  Uri authorization,
  String user,
  String password,
) async {
  final client = HttpClient()..autoUncompress = true;
  final cookies = <String, String>{};
  Future<HttpClientResponse> send(
    String method,
    Uri url, [
    Map<String, String>? form,
  ]) async {
    final request = await client.openUrl(method, url);
    request.followRedirects = false;
    if (cookies.isNotEmpty)
      request.headers.set(
        'cookie',
        cookies.entries
            .map((cookie) => '${cookie.key}=${cookie.value}')
            .join('; '),
      );
    if (form != null) {
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
      );
      request.write(Uri(queryParameters: form).query);
    }
    final response = await request.close();
    for (final cookie in response.cookies) {
      cookies[cookie.name] = cookie.value;
    }
    return response;
  }

  final page = await (await send(
    'GET',
    authorization,
  )).transform(utf8.decoder).join();
  final action = RegExp(r'action="([^"]+)"')
      .firstMatch(page)?[1]
      ?.replaceAll('&amp;', '&');
  if (action == null) throw StateError('Keycloak login form not found');
  var response = await send('POST', Uri.parse(action), {
    'username': user,
    'password': password,
    'credentialId': '',
  });
  await response.drain<void>();
  // `isRedirect` is false for a redirected POST, so follow by status code.
  for (var hops = 0; response.statusCode ~/ 100 == 3 && hops < 5; hops++) {
    response = await send(
      'GET',
      authorization.resolve(response.headers.value('location')!),
    );
    await response.drain<void>();
  }
  client.close(force: true);
  if (response.statusCode != 200)
    throw StateError('sign-in did not reach the app (${response.statusCode})');
}

Future<void> eventually(bool Function() condition, String what) async {
  for (var i = 0; i < 100; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  fail('timed out waiting for: $what');
}

void main() {
  final enabled = Platform.environment['TLOM_E2E'] == '1';
  final apiUrl = env('TLOM_E2E_API', 'http://127.0.0.1:18080/api/v1');
  final authority = env(
    'TLOM_E2E_AUTHORITY',
    'http://127.0.0.1:8180/realms/tlom',
  );
  final user = env('TLOM_E2E_USER', 'psyke');

  late OidcClient oidc;
  late TlomApi api;
  late TokenSet tokens;

  setUpAll(() async {
    if (!enabled) return;
    oidc = OidcClient(
      authority: authority,
      clientId: env('TLOM_E2E_CLIENT', 'tlom-flutter'),
    );
    api = TlomApi(baseUrl: apiUrl);
    tokens = await LoopbackLoginFlow(
      oidc,
      openBrowser: (url) =>
          scriptedBrowser(url, user, env('TLOM_E2E_PASSWORD', 'psyke')),
    ).run();
    api.setAccessToken(tokens.accessToken);
    await api.resetAccount(); // known starting point
  });

  tearDownAll(() async {
    if (!enabled) return;
    await api.resetAccount();
    await oidc.logout(tokens.refreshToken);
    api.close();
    oidc.close();
  });

  group(
    'live server',
    skip: enabled ? false : 'set TLOM_E2E=1 with a running development server',
    () {
      test('sign-in yields a usable session that can be refreshed', () async {
        expect(tokens.username, user);
        expect(tokens.refreshToken, isNotNull);
        final refreshed = await oidc.refresh(tokens.refreshToken!);
        expect(refreshed.accessToken, isNotEmpty);
        tokens = refreshed;
        api.setAccessToken(refreshed.accessToken);
      });

      test('unauthenticated calls are rejected, public ones are not', () async {
        final anonymous = TlomApi(baseUrl: apiUrl);
        await expectLater(anonymous.journey(), throwsA(isA<ApiException>()));
        expect(await anonymous.packages(), isNotEmpty);
        expect((await anonymous.localization('it'))['labels'], isA<Map>());
        anonymous.close();
      });

      test(
        'profile and avatar: catalog renders, a selection is saved and reset',
        () async {
          final player = PlayerController(api)..load();
          await eventually(
            () => player.avatarReady,
            'profile + avatar catalog',
          );
          expect(player.profile!.id, startsWith('player-'));
          expect(player.profile!.displayName, isNotEmpty);
          expect(
            player.avatarAssets.every(
              (asset) => asset.svg != null && asset.svg!.contains('<svg'),
            ),
            isTrue,
          );
          await player.resetAvatar();
          expect(
            getAvatarLayers(player.profile!.avatar, player.avatarAssets),
            isNotEmpty,
          );
          expect(
            isAvatarSelectionConforming(
              player.profile!.avatar,
              player.avatarAssets,
            ),
            isTrue,
          );

          final eyes = player.avatarAssets.firstWhere(
            (asset) =>
                asset.slot == AvatarSlot.eyes &&
                asset.id != player.profile!.avatar[AvatarSlot.eyes],
          );
          await player.selectAvatarAsset(AvatarSlot.eyes, eyes.id);
          expect(player.profile!.avatar[AvatarSlot.eyes], eyes.id);
          expect(
            playerProfileFromJson(await api.me()).avatar[AvatarSlot.eyes],
            eyes.id,
          );
          await player.resetAvatar();
          player.dispose();
        },
      );

      test(
        'personal loop: install → complete → earn → spend → uninstall',
        () async {
          final packages = PackagesController(api)..load();
          final goals = GoalsController(api, packages)..load();
          await eventually(
            () => packages.catalog.isNotEmpty,
            'package catalog',
          );

          final configurable = packages.catalog.firstWhere(
            (item) => item.parameters.isNotEmpty,
          );
          final parameter = configurable.parameters.first;
          expect(
            await packages.installPackage(configurable.id, {
              parameter.id: parameter.max ?? 1,
            }),
            isEmpty,
          );
          expect(
            packages.installationOf(configurable)!.configuration[parameter.id],
            parameter.max ?? 1,
          );
          for (final definition in packages.catalog.where(
            (item) => item.parameters.isEmpty,
          )) {
            expect(await packages.installPackage(definition.id), isEmpty);
          }
          expect(packages.missions, isNotEmpty);
          expect(packages.campaigns, isNotEmpty);
          expect(packages.stores, isNotEmpty);

          final pending = getGoalOccurrenceItems(
            goals.goals,
            goals.occurrences,
          ).where((item) => item.occurrence.pending).toList();
          expect(pending, isNotEmpty);
          for (final item in pending) {
            await goals.completeGoalOccurrence(item.occurrence.id);
            expect(goals.lastCompletion?.goalName, item.goal.name);
          }
          expect(
            goals.occurrences.every(
              (occurrence) => occurrence.status == OccurrenceStatus.completed,
            ),
            isTrue,
          );
          final split = splitWalletBalances(goals.walletBalances);
          expect(split.experienceBalance, greaterThan(0));
          expect(split.coins.any((coin) => coin.balance > 0), isTrue);
          // Activity-completion missions count their one-shot goals only (same rule as the web client).
          final activityMissions = packages.missions
              .where(
                (mission) => getMissionSupportingGoals(
                  mission,
                  goals.goals,
                ).any((goal) => goal.goalType == GoalType.oneshots),
              )
              .toList();
          expect(activityMissions, isNotEmpty);
          expect(
            activityMissions.every(
              (mission) => getMissionProgress(
                mission,
                goals.goals,
                goals.occurrences,
              ).completed,
            ),
            isTrue,
          );

          // Completing again is idempotent: no double reward.
          final before = goals.walletBalances
              .map((item) => item.balance)
              .toList();
          await goals.completeGoalOccurrence(pending.first.occurrence.id);
          expect(
            goals.walletBalances.map((item) => item.balance).toList(),
            before,
          );

          final balances = {
            for (final item in goals.walletBalances)
              item.currency.id: item.balance,
          };
          final store = goals.stores.firstWhere(
            (store) => getStoreItems(store, goals.storeItems).any(
              (item) =>
                  (balances[item.price.currencyId] ?? 0) >= item.price.amount,
            ),
          );
          final item = getStoreItems(store, goals.storeItems).firstWhere(
            (item) =>
                (balances[item.price.currencyId] ?? 0) >= item.price.amount,
          );
          await goals.purchaseStoreItem(store.id, item.id);
          expect(goals.lastPurchase?.purchase?.storeItemId, item.id);
          await eventually(
            () => goals.purchases.length == 1,
            'purchase history',
          );
          expect(goals.purchases.single.purchasedAt, isNotNull);
          final after = {
            for (final balance in goals.walletBalances)
              balance.currency.id: balance.balance,
          };
          expect(
            after[item.price.currencyId],
            balances[item.price.currencyId]! - item.price.amount,
          );

          // Spend what is left of that currency, then one more: the server refuses to overspend.
          for (
            var left = after[item.price.currencyId]!;
            left >= item.price.amount;
            left -= item.price.amount
          ) {
            await goals.purchaseStoreItem(store.id, item.id);
          }
          await goals.purchaseStoreItem(store.id, item.id);
          expect(goals.lastPurchase?.error, 'INSUFFICIENT_FUNDS');

          expect(await packages.uninstallPackage(configurable.id), isEmpty);
          expect(packages.isInstalled(configurable), isFalse);
          expect(await packages.uninstallPackage(configurable.id), [
            'PACKAGE_NOT_INSTALLED',
          ]);
          goals.dispose();
          packages.dispose();
        },
      );

      test('challenge run: create, configure checkpoint, break', () async {
        final created = await api.createChallenge('E2E run', 3600, 50);
        expect(created.checkpointSeconds, 3600);
        expect(created.checkpointRewardXp, 50);
        expect(DateTime.tryParse(created.startedAt), isNotNull);
        expect(
          (await api.challenges()).map((item) => item.id),
          contains(created.id),
        );

        final updated = await api.setChallengeCheckpoint(created.id, null, 0);
        expect(updated.checkpointSeconds, isNull);
        await expectLater(
          api.claimChallengeCheckpoint(created.id),
          throwsA(
            isA<ApiException>().having(
              (e) => e.code,
              'code',
              'CHALLENGE_CHECKPOINT_NOT_CONFIGURED',
            ),
          ),
        );

        final broken = await api.breakChallenge(created.id);
        expect(broken['endedRunSeconds'], isA<int>());
        expect(broken['newHighScore'], isA<bool>());
        expect(broken['checkpointAwardedXp'], 0);
        expect(
          Challenge.fromJson(
            (broken['challenge'] as Map).cast<String, dynamic>(),
          ).id,
          created.id,
        );
      });

      test(
        'party: create, shared campaign, rewarded goal, party-only economy',
        () async {
          final personalBefore = (await api.wallet())
              .map((item) => '${item.currency.id}=${item.balance}')
              .toList();
          final party = await api.createParty('E2E party');
          final partyId = party['id'] as String;
          expect(party['joinCode'], isA<String>());
          expect(party['isCreator'], isTrue);
          expect((party['members'] as List).single['displayName'], isNotEmpty);
          expect(
            (await api.myParties()).map((item) => item['id']),
            contains(partyId),
          );
          expect(
            (await api.joinParty(party['joinCode'] as String))['id'],
            partyId,
          );
          await expectLater(
            api.joinParty('not-a-code'),
            throwsA(
              isA<ApiException>().having(
                (e) => e.code,
                'code',
                'INVALID_JOIN_CODE',
              ),
            ),
          );

          await api.createPartyCampaign(partyId, 'E2E campaign');
          final campaignId =
              (await api.partyCampaigns(partyId)).single['id'] as String;
          final campaign = await api.createPartyMission(
            partyId,
            campaignId,
            'E2E mission',
            [
              {'name': 'Shared goal', 'rewardAmount': 5},
            ],
          );
          final goal =
              ((campaign['missions'] as List).single['goals'] as List).single
                  as Map;
          expect(goal['rewardAmount'], 5);
          final occurrence = (goal['occurrences'] as List).single as Map;
          expect(occurrence['status'], OccurrenceStatus.pending);

          final completed = await api.completePartyOccurrence(
            partyId,
            campaignId,
            occurrence['id'] as String,
          );
          expect(
            (((completed['missions'] as List).single['goals'] as List)
                        .single['occurrences']
                    as List)
                .single['status'],
            OccurrenceStatus.completed,
          );
          expect(
            ((await api.partyWallet(partyId))['balances'] as List)
                .single['balance'],
            5,
          );

          final catalog = await api.partyStores(partyId);
          final store = (catalog['stores'] as List).first as Map;
          final items = (catalog['storeItems'] as List).cast<Map>();
          final cheap = items.firstWhere(
            (item) => (item['price'] as Map)['amount'] as int <= 5,
          );
          final requestId = createRequestId('party-purchase');
          final purchase = await api.purchasePartyItem(
            partyId,
            store['id'] as String,
            cheap['id'] as String,
            requestId,
          );
          final left = 5 - ((cheap['price'] as Map)['amount'] as int);
          expect(
            ((purchase['wallet'] as Map)['balances'] as List).single['balance'],
            left,
          );
          // Same request id = same purchase, no second debit.
          final retried = await api.purchasePartyItem(
            partyId,
            store['id'] as String,
            cheap['id'] as String,
            requestId,
          );
          expect(
            ((retried['wallet'] as Map)['balances'] as List).single['balance'],
            left,
          );

          // The Party economy never touches the Personal wallet.
          expect(
            (await api.wallet())
                .map((item) => '${item.currency.id}=${item.balance}')
                .toList(),
            personalBefore,
          );
        },
      );
    },
  );
}
