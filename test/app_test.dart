import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tlom_client/app.dart';
import 'package:tlom_client/i18n/messages.dart';
import 'package:tlom_client/state/localization_controller.dart';
import 'package:tlom_client/state/session_controller.dart';
import 'package:tlom_client/ui/avatar.dart';
import 'package:tlom_client/ui/shell.dart';
import 'package:tlom_client/ui/widgets.dart';

import 'support/fake_backend.dart';

const phone = Size(390, 844);
const tablet = Size(820, 1100);
const desktop = Size(1440, 900);

/// Set `TLOM_SHOTS=dir` to also write a PNG of every visited screen (visual review, not a regression baseline).
final shotsDir = Platform.environment['TLOM_SHOTS'];

void main() {
  late FakeBackend backend;
  late SessionController session;
  late LocalizationController localization;

  setUpAll(() async {
    await loadTestFonts();
    await initializeDateFormatting();
    for (final locale in supportedLocales) {
      messages[locale] = {
        ...(jsonDecode(
          File('assets/i18n/$locale.json').readAsStringSync(),
        ) as Map).cast<String, String>(),
        ...?nativeMessages[locale],
      };
    }
  });

  Future<void> start(
    WidgetTester tester,
    Size size, {
    String language = 'en',
    bool signIn = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    backend = FakeBackend();
    session = fakeSession(backend);
    localization = LocalizationController(deviceLanguages: [language]);
    await tester.pumpWidget(
      TlomApp(session: session, localization: localization),
    );
    await session.init(initialConfig: testConfig);
    await tester.pumpAndSettle();
    if (signIn) {
      await tester.tap(find.text(translate(language, 'login.signIn')));
      await tester.pumpAndSettle();
    }
  }

  Future<void> shot(WidgetTester tester, String name) async {
    expect(
      tester.takeException(),
      isNull,
      reason: 'layout/runtime error on $name',
    );
    if (shotsDir == null) return;
    await expectLater(
      find.byType(TlomApp),
      matchesGoldenFile('$shotsDir/$name.png'),
    );
  }

  Future<void> open(
    WidgetTester tester,
    String labelKey, {
    String language = 'en',
  }) async {
    final menu = find.byIcon(Icons.menu);
    if (menu.evaluate().isNotEmpty) {
      await tester.tap(menu);
      await tester.pumpAndSettle();
    }
    await tester.tap(
      find.descendant(
        of: find.byType(NavPanel),
        matching: find.text(translate(language, labelKey)),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Unmounts the app so periodic timers (Runs tab) are cancelled before the test ends.
  Future<void> stop(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  }

  const navigation = {
    'nav.today': 'today.title',
    'nav.runs': 'challenges.title',
    'nav.missions': 'missions.title',
    'nav.campaigns': 'campaigns.title',
    'nav.store': 'store.title',
    'nav.packages': 'packages.title',
    'nav.party': 'party.title',
    'nav.manual': 'manual.title',
  };

  for (final (name, size) in [
    ('phone', phone),
    ('tablet', tablet),
    ('desktop', desktop),
  ]) {
    for (final language in supportedLocales) {
      testWidgets(
        'every section renders without layout errors: $name / $language',
        (tester) async {
          await start(tester, size, language: language, signIn: false);
          expect(find.text(translate(language, 'login.title')), findsOneWidget);
          await shot(tester, '$name-$language-login');
          await tester.tap(find.text(translate(language, 'login.signIn')));
          await tester.pumpAndSettle();

          // Desktop keeps the navigation permanently visible; smaller screens use the drawer.
          expect(
            find.byIcon(Icons.menu),
            name == 'desktop' ? findsNothing : findsOneWidget,
          );
          expect(
            find.byType(NavPanel),
            name == 'desktop' ? findsOneWidget : findsNothing,
          );

          for (final MapEntry(key: nav, value: title) in navigation.entries) {
            await open(tester, nav, language: language);
            expect(
              find.text(translate(language, title)),
              findsWidgets,
              reason: nav,
            );
            await shot(tester, '$name-$language-${nav.split('.').last}');
          }

          // Party details: wallet, store, campaign hierarchy.
          await open(tester, 'nav.party', language: language);
          await tester.tap(find.text('The Fellowship'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Spring cleaning'));
          await tester.tap(find.text('Spring cleaning'));
          await tester.pumpAndSettle();
          expect(find.text('Clean the fridge'), findsOneWidget);
          expect(
            find.text(translate(language, 'party.occurrence.completed')),
            findsOneWidget,
          );
          await shot(tester, '$name-$language-party-details');

          // Settings via the avatar, then the avatar editor and the wallet.
          await tester.tap(find.byType(PlayerAvatar).first);
          await tester.pumpAndSettle();
          expect(
            find.text(translate(language, 'settings.title')),
            findsOneWidget,
          );
          await shot(tester, '$name-$language-settings');
          await tester.tap(
            find.text(translate(language, 'settings.avatarEdit')),
          );
          await tester.pumpAndSettle();
          expect(find.byType(AvatarEditorDialog), findsOneWidget);
          await shot(tester, '$name-$language-avatar-editor');
          await tester.tap(
            find.descendant(
              of: find.byType(AvatarEditorDialog),
              matching: find.byIcon(Icons.close),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(
            find.text(translate(language, 'wallet.open').toUpperCase()),
          );
          await tester.pumpAndSettle();
          expect(
            find.text(translate(language, 'wallet.title')),
            findsOneWidget,
          );
          expect(find.text('Gaming break'), findsOneWidget); // purchase history
          await shot(tester, '$name-$language-wallet');
          await stop(tester);
        },
      );
    }
  }

  testWidgets(
    'today: completing a goal pays its rewards and updates the experience',
    (tester) async {
      await start(tester, phone);
      expect(find.text('psyke'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(PlayerStatus),
          matching: find.text('5 XP'),
        ),
        findsOneWidget,
      );
      expect(find.text('Daily walk'), findsOneWidget);

      await tester.tap(find.text('Complete'));
      await tester.pumpAndSettle();
      expect(
        backend.calls,
        contains(
          'POST /goal-occurrences/healthy-lifestyle::goal::daily-walk::occurrence::initial/complete',
        ),
      );
      expect(
        find.text(translate('en', 'today.completed', {'name': 'Daily walk'})),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(PlayerStatus),
          matching: find.text('10 XP'),
        ),
        findsOneWidget,
      );
      expect(find.text('Complete'), findsNothing);
      await shot(tester, 'flow-today-completed');

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(
        find.text(translate('en', 'today.completed', {'name': 'Daily walk'})),
        findsNothing,
      );
      await stop(tester);
    },
  );

  testWidgets(
    'today: skip and remind are local and one-shot activities can be added',
    (tester) async {
      await start(tester, phone);
      await tester.tap(find.text('Remind later'));
      await tester.pumpAndSettle();
      expect(find.text(translate('en', 'status.reminder')), findsOneWidget);
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(find.text(translate('en', 'status.skipped')), findsOneWidget);
      expect(backend.calls.where((call) => call.startsWith('POST')), isEmpty);

      await tester.ensureVisible(
        find.text(translate('en', 'today.allOneshots')),
      );
      await tester.tap(find.text(translate('en', 'today.allOneshots')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.text('+ ${translate('en', 'oneshots.add')}'),
      );
      await tester.tap(find.text('+ ${translate('en', 'oneshots.add')}'));
      await tester.pumpAndSettle();
      await shot(tester, 'flow-add-task');

      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(
        find.text(translate('en', 'addtask.nameRequired')),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField).first, 'Call grandma');
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(find.text('Call grandma'), findsOneWidget);

      // System back returns to Today instead of leaving the app.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(translate('en', 'today.title')), findsOneWidget);
      expect(find.text('Call grandma'), findsOneWidget);
      await stop(tester);
    },
  );

  testWidgets('store: buying debits the wallet and overspending is refused', (
    tester,
  ) async {
    await start(tester, tablet);
    await open(tester, 'nav.today');
    await tester.tap(find.text('Complete'));
    await tester.pumpAndSettle();
    await open(tester, 'nav.store');

    Future<void> buy(String item) async {
      final button = find.descendant(
        of: find
            .ancestor(of: find.text(item), matching: find.byType(GameCard))
            .first,
        matching: find.text(translate('en', 'store.buy')),
      );
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    await buy('Pizza');
    expect(
      find.text(translate('en', 'store.purchased', {'name': 'Pizza'})),
      findsOneWidget,
    );
    await buy(
      'Gaming break',
    ); // the study token was already spent in the fixture
    expect(find.text(translate('en', 'store.insufficient')), findsOneWidget);
    await shot(tester, 'flow-store-insufficient');
    await stop(tester);
  });

  testWidgets('packages: search, uninstall with confirmation', (tester) async {
    await start(tester, phone);
    await open(tester, 'nav.packages');
    expect(find.text(translate('en', 'packages.installed')), findsNWidgets(2));

    await tester.enterText(find.byType(TextField), 'stùdy');
    await tester.pumpAndSettle();
    expect(find.text('Study Focus'), findsOneWidget);
    expect(find.text('Healthy Lifestyle'), findsNothing);

    await tester.tap(find.text(translate('en', 'packages.uninstall')));
    await tester.pumpAndSettle();
    await shot(tester, 'flow-uninstall-confirm');
    await tester.tap(find.text(translate('en', 'common.cancel')));
    await tester.pumpAndSettle();
    expect(backend.calls, isNot(contains('DELETE /packages/study-focus')));

    await tester.tap(find.text(translate('en', 'packages.uninstall')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(translate('en', 'packages.uninstallAction')));
    await tester.pumpAndSettle();
    expect(backend.calls, contains('DELETE /packages/study-focus'));
    expect(
      find.text(
        translate('en', 'packages.uninstalledNotice', {'name': 'Study Focus'}),
      ),
      findsOneWidget,
    );
    expect(find.text(translate('en', 'packages.install')), findsOneWidget);
    await stop(tester);
  });

  testWidgets(
    'runs: checkpoint is never rendered as progress; a run can be started',
    (tester) async {
      await start(tester, phone);
      await open(tester, 'nav.runs');
      expect(find.text('No sugar'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.textContaining('%'), findsNothing);
      expect(find.text('+100 XP'), findsOneWidget);

      final name = find.widgetWithText(
        TextField,
        translate('en', 'challenges.namePlaceholder'),
      );
      await tester.ensureVisible(name);
      await tester.enterText(name, 'Read daily');
      await tester.ensureVisible(
        find.text(translate('en', 'challenges.start')),
      );
      await tester.tap(find.text(translate('en', 'challenges.start')));
      await tester.pumpAndSettle();
      expect(backend.calls, contains('POST /challenges'));
      expect(
        find.text(
          translate('en', 'challenges.started', {'name': 'Read daily'}),
        ),
        findsOneWidget,
      );
      await stop(tester);
    },
  );

  testWidgets(
    'settings: language switch, avatar selection, reset reloads, sign out',
    (tester) async {
      await start(tester, phone);
      await tester.tap(find.byType(PlayerAvatar).first);
      await tester.pumpAndSettle();

      await tester.tap(find.text(translate('en', 'settings.languageIt')));
      await tester.pumpAndSettle();
      expect(find.text(translate('it', 'settings.title')), findsOneWidget);
      expect(localization.locale, 'it');
      expect(
        (await SharedPreferences.getInstance()).getString(
          LocalizationController.storageKey,
        ),
        'it',
      );

      await tester.tap(find.text(translate('it', 'settings.avatarEdit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(translate('it', 'avatar.asset.eyes-green')));
      await tester.pumpAndSettle();
      expect(backend.calls, contains('PUT /me/avatar'));
      expect((backend.state['GET /me'] as Map)['avatar']['eyes'], 'eyes-green');
      await tester.tap(
        find.descendant(
          of: find.byType(AvatarEditorDialog),
          matching: find.byIcon(Icons.close),
        ),
      );
      await tester.pumpAndSettle();

      final reset = find.text(translate('it', 'settings.resetAccount'));
      await tester.ensureVisible(reset);
      await tester.tap(reset);
      await tester.pumpAndSettle();
      await tester.tap(
        find.text(translate('it', 'settings.resetAccountAction')),
      );
      await tester.pumpAndSettle();
      expect(backend.calls, contains('DELETE /me'));
      expect(
        find.text(translate('it', 'today.title')),
        findsOneWidget,
      ); // remounted on Today, like a page reload
      expect(
        backend.calls.where((call) => call == 'GET /me/journey').length,
        2,
      );

      await tester.tap(find.byType(PlayerAvatar).first);
      await tester.pumpAndSettle();
      final signOut = find.text(translate('it', 'settings.signOut'));
      await tester.ensureVisible(signOut);
      await tester.tap(signOut);
      await tester.pumpAndSettle();
      expect(find.text(translate('it', 'login.title')), findsOneWidget);
      expect(session.logged, isFalse);
      await stop(tester);
    },
  );

  testWidgets(
    'a stored session signs in silently; server settings are editable while signed out',
    (tester) async {
      tester.view.physicalSize = phone;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      backend = FakeBackend();
      session = fakeSession(backend);
      localization = LocalizationController(deviceLanguages: const ['en']);
      await tester.pumpWidget(
        TlomApp(session: session, localization: localization),
      );
      await session.init(initialConfig: testConfig);
      await tester.pumpAndSettle();

      await tester.tap(find.text(translate('en', 'server.open')));
      await tester.pumpAndSettle();
      await shot(tester, 'flow-server-settings');
      await tester.enterText(find.byType(TextField).first, 'not a url');
      await tester.tap(find.text(translate('en', 'server.save')));
      await tester.pumpAndSettle();
      expect(find.text(translate('en', 'server.invalid')), findsOneWidget);
      await tester.enterText(
        find.byType(TextField).first,
        'https://tlom.example/api/v1/',
      );
      await tester.tap(find.text(translate('en', 'server.save')));
      await tester.pumpAndSettle();
      expect(session.config.apiUrl, 'https://tlom.example/api/v1');
      expect(session.api.baseUrl, 'https://tlom.example/api/v1');
      expect(
        (await SharedPreferences.getInstance()).getString('tlom.server.apiUrl'),
        'https://tlom.example/api/v1',
      );
      await stop(tester);
    },
  );
}
