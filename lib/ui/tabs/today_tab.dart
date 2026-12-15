import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../domain/journey_service.dart';
import '../../models/models.dart';
import '../../state/goals_controller.dart';
import '../home.dart';
import '../theme.dart';
import '../widgets.dart';

class TodayTab extends StatelessWidget {
  const TodayTab({super.key, required this.onNavigate});
  final ValueChanged<String> onNavigate;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final goals = context.watch<GoalsController>();
    final items = getGoalOccurrenceItems(goals.goals, goals.occurrences);
    // Stable partition: pending occurrences first, resolved ones after, original order kept inside each group.
    final occurrences = [
      ...items.where((item) => item.occurrence.pending),
      ...items.where((item) => !item.occurrence.pending),
    ];
    final completion = goals.lastCompletion;

    return GamePage(
      eyebrow: t('today.eyebrow'),
      heading: t('today.title'),
      intro: t('today.intro'),
      children: [
        if (completion != null)
          Notice(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SplitLine(
                  start: Text(
                    t('today.completed', {'name': completion.goalName}),
                    style: TlomText.strong,
                  ),
                  end: GameButton.secondary(
                    label: t('common.close'),
                    onPressed: goals.dismissCompletion,
                  ),
                ),
                RewardBadges(
                  rewards: completion.rewards,
                  currencies: goals.currencies,
                ),
              ],
            ),
          ),
        if (occurrences.isEmpty)
          EmptyState(t('today.empty'))
        else
          CardGrid(
            children: [
              for (final (:goal, :occurrence) in occurrences)
                GameCard(
                  key: ValueKey(occurrence.id),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          TypeBadge(
                            goal.goalType == GoalType.routines
                                ? t('goal.type.routine')
                                : t('goal.type.oneshot'),
                          ),
                          OccurrenceStatusBadge(occurrence),
                        ],
                      ),
                      const SizedBox(height: Space.s3),
                      CardTitle(goal.name),
                      if (goal.description.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: Space.s2),
                          child: Text(goal.description, style: TlomText.muted),
                        ),
                      RewardBadges(
                        rewards: goal.rewards,
                        currencies: goals.currencies,
                      ),
                      if (occurrence.pending)
                        TaskActions(
                          children: [
                            GameButton(
                              label: t('common.complete'),
                              compact: true,
                              onPressed: () =>
                                  goals.completeGoalOccurrence(occurrence.id),
                            ),
                            GameButton.secondary(
                              label: t('common.skip'),
                              compact: true,
                              onPressed: () =>
                                  goals.skipGoalOccurrence(occurrence.id),
                            ),
                            GameButton.secondary(
                              label: t('common.remind'),
                              compact: true,
                              onPressed: () =>
                                  goals.postponeGoalOccurrence(occurrence.id),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
            ],
          ),
        const SizedBox(height: Space.s4),
        Row(
          spacing: Space.s2,
          children: [
            Expanded(
              child: GameButton.secondary(
                label: t('today.allRoutines'),
                onPressed: () => onNavigate(Tabs.routines),
              ),
            ),
            Expanded(
              child: GameButton.secondary(
                label: t('today.allOneshots'),
                onPressed: () => onNavigate(Tabs.oneshots),
              ),
            ),
            const Spacer(),
          ],
        ),
      ],
    );
  }
}
