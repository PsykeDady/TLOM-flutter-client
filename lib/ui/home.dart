import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/tlom_api.dart';
import '../state/goals_controller.dart';
import '../state/packages_controller.dart';
import '../state/player_controller.dart';
import 'shell.dart';
import 'tabs/campaigns_tab.dart';
import 'tabs/challenges_tab.dart';
import 'tabs/manual_tab.dart';
import 'tabs/missions_tab.dart';
import 'tabs/packages_tab.dart';
import 'tabs/parties_tab.dart';
import 'tabs/settings_tab.dart';
import 'tabs/store_tab.dart';
import 'tabs/tasks_tab.dart';
import 'tabs/today_tab.dart';

abstract final class Tabs {
  static const today = 'TODAY';
  static const routines = 'ROUTINES';
  static const challenges = 'CHALLENGES';
  static const campaigns = 'CAMPAIGNS';
  static const missions = 'MISSIONS';
  static const oneshots = 'ONESHOTS';
  static const store = 'STORE';
  static const packages = 'PACKAGES';
  static const party = 'PARTY';
  static const manual = 'MANUAL';
  static const settings = 'SETTINGS';
}

/// Navigation order: Today, Runs, Missions, Campaigns, Store, Packages, Party, Manual (+ hidden Settings).
const sections = [
  NavSection(name: Tabs.today, labelKey: 'nav.today', icon: Icons.auto_awesome),
  NavSection(
    name: Tabs.challenges,
    labelKey: 'nav.runs',
    icon: Icons.local_fire_department,
  ),
  NavSection(name: Tabs.missions, labelKey: 'nav.missions', icon: Icons.adjust),
  NavSection(name: Tabs.campaigns, labelKey: 'nav.campaigns', icon: Icons.flag),
  NavSection(
    name: Tabs.store,
    labelKey: 'nav.store',
    icon: Icons.diamond_outlined,
  ),
  NavSection(
    name: Tabs.packages,
    labelKey: 'nav.packages',
    icon: Icons.view_list,
  ),
  NavSection(name: Tabs.party, labelKey: 'nav.party', icon: Icons.groups),
  NavSection(
    name: Tabs.manual,
    labelKey: 'nav.manual',
    icon: Icons.help_outline,
  ),
  NavSection(
    name: Tabs.settings,
    labelKey: 'nav.settings',
    icon: Icons.person,
    hidden: true,
  ),
];

/// Player-scoped state for a signed-in session.
/// It sits above the Navigator so dialogs and sheets see the same controllers; remounting it (new key)
/// re-reads everything from the server.
class HomeScope extends StatefulWidget {
  const HomeScope({super.key, required this.api, required this.child});
  final TlomApi api;
  final Widget child;

  @override
  State<HomeScope> createState() => _HomeScopeState();
}

class _HomeScopeState extends State<HomeScope> {
  late final PlayerController _player = PlayerController(widget.api)..load();
  late final PackagesController _packages = PackagesController(widget.api)
    ..load();
  late final GoalsController _goals = GoalsController(widget.api, _packages)
    ..load();

  @override
  void dispose() {
    _goals.dispose();
    _packages.dispose();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      Provider<TlomApi>.value(value: widget.api),
      ChangeNotifierProvider<PlayerController>.value(value: _player),
      ChangeNotifierProvider<PackagesController>.value(value: _packages),
      ChangeNotifierProvider<GoalsController>.value(value: _goals),
    ],
    child: widget.child,
  );
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _selected = Tabs.today;

  void _select(String tab) => setState(() => _selected = tab);

  Widget _tab() => switch (_selected) {
    Tabs.today => TodayTab(onNavigate: _select),
    Tabs.challenges => const ChallengesTab(),
    Tabs.routines => const TasksTab.routines(),
    Tabs.oneshots => const TasksTab.oneshots(),
    Tabs.campaigns => const CampaignsTab(),
    Tabs.missions => const MissionsTab(),
    Tabs.store => const StoreTab(),
    Tabs.packages => const PackagesTab(),
    Tabs.party => const PartiesTab(),
    Tabs.manual => const ManualTab(),
    _ => const SettingsTab(),
  };

  @override
  Widget build(BuildContext context) => PopScope(
    // System back (Android) returns to Today before leaving the app.
    canPop: _selected == Tabs.today,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _select(Tabs.today);
    },
    child: GameShell(
      sections: sections,
      selected: _selected,
      onSelect: _select,
      onOpenSettings: () => _select(Tabs.settings),
      child: KeyedSubtree(key: ValueKey(_selected), child: _tab()),
    ),
  );
}
