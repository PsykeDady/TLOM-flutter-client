import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../domain/datetime_service.dart';
import '../../domain/journey_service.dart';
import '../../models/models.dart';
import '../../state/goals_controller.dart';
import '../theme.dart';
import '../widgets.dart';

/// Routines and one-shot activities share one page.
class TasksTab extends StatelessWidget {
  const TasksTab.routines({super.key})
    : goalType = GoalType.routines,
      _prefix = 'routines';
  const TasksTab.oneshots({super.key})
    : goalType = GoalType.oneshots,
      _prefix = 'oneshots';

  final String goalType;
  final String _prefix;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final locale = context.locale;
    final goals = context.watch<GoalsController>();
    final tasks = getGoalOccurrenceItems(
      goals.goals,
      goals.occurrences,
      goalType,
    );
    final scheduled = goalType == GoalType.oneshots;

    return GamePage(
      eyebrow: t('$_prefix.eyebrow'),
      heading: t('$_prefix.title'),
      intro: t('$_prefix.intro'),
      children: [
        if (tasks.isEmpty)
          EmptyState(t('$_prefix.empty'))
        else
          CardGrid(
            gap: Space.s2,
            children: [
              for (final (:goal, :occurrence) in tasks)
                GameCard(
                  key: ValueKey(occurrence.id),
                  flat: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SplitLine(
                        start: CardTitle(goal.name),
                        end: OccurrenceStatusBadge(occurrence),
                      ),
                      if (goal.description.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: Space.s2),
                          child: Text(goal.description, style: TlomText.muted),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(top: Space.s1),
                        child: Text.rich(
                          TextSpan(
                            text: '${t('task.when')}: ',
                            style: TlomText.mutedSmall,
                            children: [
                              TextSpan(
                                text:
                                    formatDateTime(
                                      occurrence.occursAt,
                                      locale,
                                    ) ??
                                    t('common.notScheduled'),
                                style: TlomText.strong,
                              ),
                            ],
                          ),
                        ),
                      ),
                      RewardBadges(
                        rewards: goal.rewards,
                        currencies: goals.currencies,
                      ),
                      if (occurrence.pending)
                        TaskActions(
                          children: [
                            GameButton(
                              label: '✓ ${t('common.complete')}',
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
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 144),
            child: GameButton(
              label: '+ ${t('$_prefix.add')}',
              onPressed: () => showGameModal<void>(
                context,
                builder: (_) => AddTaskForm(
                  title: t('$_prefix.addTitle'),
                  scheduled: scheduled,
                  onAdd: scheduled ? goals.addOneshot : goals.addRoutine,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// New activity form. One-shots pick a date, defaulting to the next quarter hour.
class AddTaskForm extends StatefulWidget {
  const AddTaskForm({
    super.key,
    required this.title,
    required this.scheduled,
    required this.onAdd,
  });
  final String title;
  final bool scheduled;
  final void Function(String name, String description, DateTime date) onAdd;

  @override
  State<AddTaskForm> createState() => _AddTaskFormState();
}

class _AddTaskFormState extends State<AddTaskForm> {
  final _name = TextEditingController();
  final _description = TextEditingController();
  DateTime _scheduledAt = nextQuarterHour();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _scheduledAt,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 10),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_scheduledAt),
    );
    if (time == null || !mounted) return;
    setState(
      () => _scheduledAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  void _add(String nameRequired) {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = nameRequired);
      return;
    }
    widget.onAdd(
      name,
      _description.text.trim(),
      widget.scheduled ? _scheduledAt : DateTime.now(),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final locale = context.locale;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.s3,
      children: [
        ModalHeader(widget.title),
        LabeledField(
          label: t('addtask.name'),
          child: GameTextField(
            controller: _name,
            hint: t('addtask.namePlaceholder'),
          ),
        ),
        LabeledField(
          label: t('addtask.description'),
          child: GameTextField(
            controller: _description,
            hint: t('addtask.descriptionPlaceholder'),
            minLines: 3,
            maxLines: 5,
          ),
        ),
        if (widget.scheduled)
          LabeledField(
            label: t('addtask.when'),
            child: GameButton.secondary(
              icon: Icons.event,
              label: formatDateTime(_scheduledAt, locale) ?? '',
              onPressed: _pickDate,
            ),
          ),
        if (_error != null)
          Text(
            _error!,
            style: const TextStyle(
              color: TlomColors.warning,
              fontSize: 13.6,
              fontWeight: FontWeight.w700,
            ),
          ),
        Row(
          spacing: Space.s2,
          children: [
            Expanded(
              child: GameButton.secondary(
                label: t('common.cancel'),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            Expanded(
              child: GameButton(
                label: t('common.add'),
                onPressed: () => _add(t('addtask.nameRequired')),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
