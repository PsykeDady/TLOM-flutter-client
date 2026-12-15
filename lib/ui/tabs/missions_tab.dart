import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../domain/journey_service.dart';
import '../../models/models.dart';
import '../../state/goals_controller.dart';
import '../../state/packages_controller.dart';
import '../theme.dart';
import '../widgets.dart';

class MissionsTab extends StatelessWidget {
  const MissionsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final missions = context.watch<PackagesController>().missions;
    final goals = context.watch<GoalsController>();

    return GamePage(
      eyebrow: t('missions.eyebrow'),
      heading: t('missions.title'),
      intro: t('missions.intro'),
      children: [
        if (missions.isEmpty) EmptyState(t('missions.empty')),
        CardGrid(
          children: [
            for (final mission in missions)
              () {
                final progress = getMissionProgress(
                  mission,
                  goals.goals,
                  goals.occurrences,
                );
                final supporting = getMissionSupportingGoals(
                  mission,
                  goals.goals,
                );
                return GameCard(
                  key: ValueKey(mission.id),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: Space.s2,
                    children: [
                      SplitLine(
                        start: CardTitle(mission.name),
                        end: StatusBadge(
                          progress.completed
                              ? t('missions.completed')
                              : t('missions.inProgress'),
                          tone: progress.completed
                              ? BadgeTone.completed
                              : BadgeTone.pending,
                        ),
                      ),
                      if (mission.description.isNotEmpty)
                        Text(mission.description, style: TlomText.muted),
                      Eyebrow(
                        mission.progressStrategy ==
                                MissionProgressStrategy.activityCompletion
                            ? t('missions.strategy.activity')
                            : t('missions.strategy.manual'),
                      ),
                      ProgressDisplay(
                        progress: progress,
                        label: '${mission.name} progress',
                      ),
                      RewardBadges(
                        rewards: getMissionRewardBadges(mission, goals.goals),
                        currencies: goals.currencies,
                      ),
                      if (supporting.isNotEmpty)
                        Text(
                          t('missions.supporting', {
                            'goals': supporting
                                .map((goal) => goal.name)
                                .join(', '),
                          }),
                          style: TlomText.muted,
                        ),
                    ],
                  ),
                );
              }(),
          ],
        ),
      ],
    );
  }
}
