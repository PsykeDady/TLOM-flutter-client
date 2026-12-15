import 'package:material_ui/material_ui.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'i18n/messages.dart';
import 'state/localization_controller.dart';
import 'state/session_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Future.wait([loadMessages(), initializeDateFormatting()]);
  final localization = LocalizationController(
    preference: await LocalizationController.loadPreference(),
  );
  final session = SessionController();
  runApp(TlomApp(session: session, localization: localization));
  await session.init();
}
