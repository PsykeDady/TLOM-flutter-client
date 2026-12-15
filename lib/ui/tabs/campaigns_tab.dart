import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../domain/journey_service.dart';
import '../../state/goals_controller.dart';
import '../../state/packages_controller.dart';
import '../theme.dart';
import '../widgets.dart';

class CampaignsTab extends StatelessWidget {
  const CampaignsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final packages = context.watch<PackagesController>();
    final goals = context.watch<GoalsController>();

    return GamePage(
      eyebrow: t('campaigns.eyebrow'),
      heading: t('campaigns.title'),
      intro: t('campaigns.intro'),
      children: [
        if (packages.campaigns.isEmpty) EmptyState(t('campaigns.empty')),
        CardGrid(
          children: [
            for (final campaign in packages.campaigns)
              () {
                final missions = getCampaignMissions(
                  campaign,
                  packages.missions,
                );
                return GameCard(
                  key: ValueKey(campaign.id),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: Space.s2,
                    children: [
                      SplitLine(
                        start: CardTitle(campaign.name),
                        end: TypeBadge(t('campaigns.personal')),
                      ),
                      if (campaign.description.isNotEmpty)
                        Text(campaign.description, style: TlomText.muted),
                      Eyebrow(
                        t('campaigns.missions', {'count': missions.length}),
                      ),
                      for (final mission in missions)
                        Padding(
                          padding: const EdgeInsets.only(top: Space.s2),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: Space.s2,
                            children: [
                              Text(mission.name, style: TlomText.strong),
                              ProgressDisplay(
                                progress: getMissionProgress(
                                  mission,
                                  goals.goals,
                                  goals.occurrences,
                                ),
                                label: '${mission.name} progress',
                              ),
                              RewardBadges(
                                rewards: getMissionRewardBadges(
                                  mission,
                                  goals.goals,
                                ),
                                currencies: goals.currencies,
                              ),
                            ],
                          ),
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
