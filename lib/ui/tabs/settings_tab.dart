import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../api/tlom_api.dart';
import '../../config/app_config.dart';
import '../../state/localization_controller.dart';
import '../../state/player_controller.dart';
import '../../state/session_controller.dart';
import '../avatar.dart';
import '../theme.dart';
import '../widgets.dart';

const _localeLabels = {
  'auto': 'settings.languageAuto',
  'it': 'settings.languageIt',
  'en': 'settings.languageEn',
};

/// Player settings: profile/avatar, language, appearance, sign out and the destructive resets.
class SettingsTab extends StatefulWidget {
  const SettingsTab({super.key});

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  bool _busy = false;
  PageFeedback? _feedback;

  Future<void> _reset({required bool database}) async {
    final t = context.tr;
    final api = context.read<TlomApi>();
    final session = context.read<SessionController>();
    final kind = database ? 'resetDatabase' : 'resetAccount';
    final confirmed = await showConfirmDialog(
      context,
      title: t('settings.${kind}Confirm'),
      message: t('settings.${kind}Hint'),
      warning: t('settings.${kind}Warning'),
      confirmLabel: t('settings.${kind}Action'),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await (database ? api.resetDatabase() : api.resetAccount());
      session.reloadApp();
    } catch (error) {
      if (!mounted) return;
      final code = errorCode(error);
      final text = [
        t('settings.error.$code'),
        t('api.error.$code'),
      ].where((text) => !text.endsWith('.error.$code')).firstOrNull;
      setState(() {
        _busy = false;
        _feedback = (warning: true, text: text ?? code);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final player = context.watch<PlayerController>();
    final localization = context.watch<LocalizationController>();
    final session = context.read<SessionController>();
    final name = player.profile?.displayName ?? 'Player';

    Widget dangerZone({
      required String title,
      required String badge,
      required BadgeTone tone,
      required String hint,
      required String action,
      required bool database,
    }) => GameCard(
      danger: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Space.s2,
        children: [
          SplitLine(
            start: CardTitle(title),
            end: StatusBadge(badge, tone: tone),
          ),
          Text(hint, style: TlomText.muted),
          TaskActions(
            children: [
              GameButton.danger(
                label: action,
                compact: true,
                onPressed: _busy ? null : () => _reset(database: database),
              ),
            ],
          ),
        ],
      ),
    );

    return GamePage(
      eyebrow: t('settings.eyebrow'),
      heading: t('settings.title'),
      children: [
        if (_feedback != null) Notice.feedback(_feedback!),
        Stacked(
          children: [
            GameCard(
              child: Row(
                spacing: Space.s4,
                children: [
                  PlayerAvatar(
                    avatar: player.profile?.avatar,
                    assets: player.avatarAssets,
                    label: '$name avatar',
                    variant: AvatarVariant.profile,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: Space.s2,
                      children: [
                        CardTitle(name),
                        Text(t('settings.profileHint'), style: TlomText.muted),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            GameCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: Space.s2,
                children: [
                  CardTitle(t('settings.language')),
                  Text(t('settings.languageHint'), style: TlomText.muted),
                  Semantics(
                    label: t('settings.language'),
                    child: OptionGroup<String>(
                      options: ['auto', ...localization.availableLocales],
                      selected: localization.preference,
                      labelOf: (option) => t(_localeLabels[option] ?? option),
                      onSelected: localization.setPreference,
                    ),
                  ),
                ],
              ),
            ),
            GameCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: Space.s3,
                children: [
                  CardTitle(t('settings.appearance')),
                  GameButton.secondary(
                    label: t('settings.avatarEdit'),
                    onPressed: () => showAvatarEditor(context),
                  ),
                ],
              ),
            ),
            GameCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: Space.s3,
                children: [
                  CardTitle(t('settings.account')),
                  GameButton.secondary(
                    label: t('settings.signOut'),
                    onPressed: session.logout,
                  ),
                ],
              ),
            ),
            dangerZone(
              title: t('settings.dangerZone'),
              badge: t('settings.dangerBadge'),
              tone: BadgeTone.skipped,
              hint: t('settings.resetAccountHint'),
              action: t('settings.resetAccount'),
              database: false,
            ),
            if (BuildConfig.devToolsEnabled)
              dangerZone(
                title: t('settings.devZone'),
                badge: t('settings.devBadge'),
                tone: BadgeTone.reminder,
                hint: t('settings.resetDatabaseHint'),
                action: t('settings.resetDatabase'),
                database: true,
              ),
          ],
        ),
      ],
    );
  }
}
