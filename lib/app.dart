import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'i18n/messages.dart';
import 'state/localization_controller.dart';
import 'state/session_controller.dart';
import 'ui/home.dart';
import 'ui/login_screen.dart';
import 'ui/theme.dart';

/// Application root: Login while signed out, Home once the session is ready.
class TlomApp extends StatefulWidget {
  const TlomApp({super.key, required this.session, required this.localization});

  final SessionController session;
  final LocalizationController localization;

  @override
  State<TlomApp> createState() => _TlomAppState();
}

class _TlomAppState extends State<TlomApp> with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();
  late int _epoch = widget.session.epoch;
  late bool _logged = widget.session.logged;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.session.addListener(_onSession);
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSession);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeLocales(List<Locale>? locales) =>
      widget.localization.deviceLocaleChanged();

  /// Signing in/out or reloading swaps the whole Player scope: close any dialog that belonged to the old one.
  void _onSession() {
    final session = widget.session;
    if (session.ready) widget.localization.attach(session.api);
    if (session.epoch == _epoch && session.logged == _logged) return;
    _epoch = session.epoch;
    _logged = session.logged;
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      ChangeNotifierProvider<SessionController>.value(value: widget.session),
      ChangeNotifierProvider<LocalizationController>.value(
        value: widget.localization,
      ),
    ],
    builder: (context, _) {
      final session = context.watch<SessionController>();
      final localization = context.watch<LocalizationController>();
      final scopeKey = ValueKey('${session.epoch}');
      return MaterialApp(
        navigatorKey: _navigatorKey,
        title: localization.t('app.name'),
        debugShowCheckedModeBanner: false,
        theme: buildTlomTheme(),
        locale: Locale(localization.locale),
        supportedLocales: [
          for (final locale in supportedLocales) Locale(locale),
        ],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => session.ready && session.logged
            ? HomeScope(key: scopeKey, api: session.api, child: child!)
            : child!,
        home: !session.ready
            ? const ColoredBox(color: TlomColors.background)
            : session.logged
            ? HomeScreen(key: scopeKey)
            : const LoginScreen(),
      );
    },
  );
}
