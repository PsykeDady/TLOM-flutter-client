import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../domain/datetime_service.dart';
import '../domain/journey_service.dart';
import '../state/goals_controller.dart';
import '../state/player_controller.dart';
import 'avatar.dart';
import 'theme.dart';
import 'widgets.dart';

class NavSection {
  const NavSection({
    required this.name,
    required this.labelKey,
    required this.icon,
    this.hidden = false,
  });
  final String name;
  final String labelKey;
  final IconData icon;

  /// Reachable from elsewhere (avatar → settings), not listed in the navigation.
  final bool hidden;
}

/// Responsive application frame: ONE layout tree, phone-first.
/// Phones/tablets get a top bar plus a drawer; from 64rem the same navigation is a permanent sidebar.
class GameShell extends StatelessWidget {
  const GameShell({
    super.key,
    required this.sections,
    required this.selected,
    required this.onSelect,
    required this.onOpenSettings,
    required this.child,
  });

  final List<NavSection> sections;
  final String selected;
  final ValueChanged<String> onSelect;
  final VoidCallback onOpenSettings;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final persistentNav = ScreenClass.of(context) == ScreenClass.desktop;
    final content = Column(
      children: [
        Builder(
          builder: (context) => PlayerStatus(
            persistentNav: persistentNav,
            onOpenMenu: () => Scaffold.of(context).openDrawer(),
            onOpenSettings: onOpenSettings,
            onOpenWallet: () => showGameModal<void>(
              context,
              builder: (_) => const WalletModal(),
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      drawer: persistentNav
          ? null
          : Drawer(
              width: (width * 0.84).clamp(0.0, 304.0),
              backgroundColor: TlomColors.surfaceElevated,
              shape: const Border(right: BorderSide(color: TlomColors.border)),
              child: NavPanel(
                sections: sections,
                selected: selected,
                onSelect: onSelect,
                persistent: false,
              ),
            ),
      body: persistentNav
          ? Row(
              children: [
                SizedBox(
                  width: 256,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      color: TlomColors.surface,
                      border: Border(
                        right: BorderSide(color: TlomColors.border),
                      ),
                    ),
                    child: NavPanel(
                      sections: sections,
                      selected: selected,
                      onSelect: onSelect,
                      persistent: true,
                    ),
                  ),
                ),
                Expanded(child: content),
              ],
            )
          : content,
    );
  }
}

/// Top bar: menu (phones only) → avatar + name + XP bar → wallet. The avatar opens the Player settings.
class PlayerStatus extends StatelessWidget {
  const PlayerStatus({
    super.key,
    required this.persistentNav,
    required this.onOpenMenu,
    required this.onOpenSettings,
    required this.onOpenWallet,
  });

  final bool persistentNav;
  final VoidCallback onOpenMenu;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenWallet;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final player = context.watch<PlayerController>();
    final experience = splitWalletBalances(
      context.watch<GoalsController>().walletBalances,
    ).experienceBalance;
    final name = player.profile?.displayName ?? 'Player';
    final screen = ScreenClass.of(context);

    final identity = Semantics(
      button: true,
      label: t('nav.settings'),
      child: InkWell(
        onTap: onOpenSettings,
        borderRadius: const BorderRadius.all(Radii.sm),
        child: Row(
          spacing: Space.s2,
          children: [
            PlayerAvatar(
              avatar: player.profile?.avatar,
              assets: player.avatarAssets,
              label: '$name avatar',
              variant: AvatarVariant.topbar,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                spacing: Space.s1,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  // No levels yet: the experience bar is intentionally always empty; the amount is shown beside it.
                  Semantics(
                    label: '${t('player.xp')}: $experience XP',
                    child: ExcludeSemantics(
                      child: Row(
                        spacing: Space.s2,
                        children: [
                          Expanded(
                            child: Tooltip(
                              message: t('player.levelSoon'),
                              child: Container(
                                height: 8,
                                decoration: BoxDecoration(
                                  color: TlomColors.track,
                                  border: Border.all(color: TlomColors.border),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                              ),
                            ),
                          ),
                          Text(
                            t('player.xpValue', {'amount': experience}),
                            style: const TextStyle(
                              color: TlomColors.cyan,
                              fontSize: 11.2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return Material(
      color: TlomColors.topbar,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: TlomColors.border)),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: persistentNav ? Space.s6 : Space.s3,
              vertical: Space.s2,
            ),
            child: Row(
              spacing: Space.s2,
              children: [
                if (!persistentNav)
                  IconSquareButton(
                    icon: Icons.menu,
                    tooltip: t('nav.menu'),
                    onPressed: onOpenMenu,
                    size: 44,
                  ),
                if (screen == ScreenClass.mobile)
                  Expanded(child: identity)
                else
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 366),
                        child: identity,
                      ),
                    ),
                  ),
                OutlinedButton(
                  onPressed: onOpenWallet,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: Space.s3),
                    foregroundColor: TlomColors.primary,
                    side: const BorderSide(color: TlomColors.primary),
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.all(Radii.sm),
                    ),
                    textStyle: Theme.of(context).textTheme.bodyMedium!.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                    ),
                  ),
                  child: Text(t('wallet.open').toUpperCase()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Navigation list, used both inside the drawer and as the desktop sidebar.
class NavPanel extends StatelessWidget {
  const NavPanel({
    super.key,
    required this.sections,
    required this.selected,
    required this.onSelect,
    required this.persistent,
  });

  final List<NavSection> sections;
  final String selected;
  final ValueChanged<String> onSelect;
  final bool persistent;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return SafeArea(
      right: false,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: Space.s3,
                vertical: persistent ? Space.s4 : Space.s3,
              ),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: TlomColors.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      t('nav.sections').toUpperCase(),
                      style: TlomText.eyebrow,
                    ),
                  ),
                  if (!persistent)
                    IconSquareButton(
                      icon: Icons.close,
                      tooltip: t('nav.close'),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Semantics(
                label: t('nav.sections'),
                explicitChildNodes: true,
                child: ListView(
                  padding: const EdgeInsets.all(Space.s2),
                  children: [
                    for (final section in sections.where(
                      (section) => !section.hidden,
                    ))
                      Semantics(
                        selected: section.name == selected,
                        button: true,
                        child: InkWell(
                          borderRadius: const BorderRadius.all(Radii.sm),
                          onTap: () {
                            if (!persistent) Navigator.of(context).pop();
                            onSelect(section.name);
                          },
                          child: Container(
                            constraints: BoxConstraints(
                              minHeight: persistent ? 44 : 48,
                            ),
                            padding: const EdgeInsets.all(Space.s2),
                            decoration: BoxDecoration(
                              color: section.name == selected
                                  ? TlomColors.selected
                                  : null,
                              borderRadius: const BorderRadius.all(Radii.sm),
                            ),
                            child: Row(
                              spacing: Space.s3,
                              children: [
                                SizedBox(
                                  width: 24,
                                  child: Icon(
                                    section.icon,
                                    size: 19,
                                    color: TlomColors.accent,
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    t(section.labelKey),
                                    style: const TextStyle(fontSize: 15.2),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.all(Space.s3),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: TlomColors.border)),
              ),
              child: Text(
                t('app.name'),
                style: const TextStyle(color: TlomColors.muted, fontSize: 11.2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Coins (every non-XP currency) and purchase history. Experience lives in the top bar, not here.
class WalletModal extends StatelessWidget {
  const WalletModal({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final locale = context.locale;
    final goals = context.watch<GoalsController>();
    final coins = splitWalletBalances(goals.walletBalances).coins;
    final itemsById = {for (final item in goals.storeItems) item.id: item};
    final symbols = {
      for (final currency in goals.currencies) currency.id: currency.symbol,
    };
    const value = TextStyle(
      color: TlomColors.warning,
      fontWeight: FontWeight.w700,
    );

    Widget subheading(String text) => Padding(
      padding: const EdgeInsets.only(top: Space.s4, bottom: Space.s2),
      child: Text(
        text.toUpperCase(),
        style: TlomText.eyebrow.copyWith(
          fontSize: 12,
          fontWeight: FontWeight.w400,
        ),
      ),
    );

    Widget line(List<Widget> children, {required bool last}) => Container(
      padding: const EdgeInsets.symmetric(vertical: Space.s2),
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(bottom: BorderSide(color: TlomColors.border)),
      ),
      child: Row(spacing: Space.s2, children: children),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModalHeader(t('wallet.title')),
        subheading(t('wallet.coins')),
        if (coins.isEmpty || coins.every((item) => item.balance == 0))
          Text(t('wallet.empty'), style: TlomText.muted)
        else
          for (final (index, item) in coins.indexed)
            line(last: index == coins.length - 1, [
              SizedBox(
                width: 26,
                child: Text(
                  item.currency.symbol,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: TlomColors.warning),
                ),
              ),
              Expanded(
                child: Text(
                  item.currency.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text('${item.balance} ${item.currency.symbol}', style: value),
            ]),
        Padding(
          padding: const EdgeInsets.only(top: Space.s3),
          child: Text(t('wallet.xpNote'), style: TlomText.mutedSmall),
        ),
        subheading(t('wallet.history')),
        if (goals.purchases.isEmpty)
          Text(t('wallet.historyEmpty'), style: TlomText.muted)
        else
          for (final (index, purchase) in goals.purchases.indexed)
            line(last: index == goals.purchases.length - 1, [
              Expanded(
                child: Text(
                  itemsById[purchase.storeItemId]?.name ?? purchase.storeItemId,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                formatDateOnly(
                      purchase.purchasedAt ?? DateTime.now(),
                      locale,
                    ) ??
                    '',
                style: TlomText.muted,
              ),
              Text(
                '${purchase.price.amount} ${symbols[purchase.price.currencyId] ?? purchase.price.currencyId}',
                style: value,
              ),
            ]),
      ],
    );
  }
}
