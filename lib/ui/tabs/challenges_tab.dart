import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../api/tlom_api.dart';
import '../../domain/challenge_service.dart';
import '../../i18n/messages.dart';
import '../../models/models.dart';
import '../../state/goals_controller.dart';
import '../theme.dart';
import '../widgets.dart';

int _wholeXp(String text) => int.tryParse(text.trim()) ?? 0;

/// "Runs": Player-owned Challenge Runs. The duration is always derived from the server's `startedAt`;
/// the 60s refresh below only redraws it. A checkpoint is never shown as progress (no bar, no countdown).
class ChallengesTab extends StatefulWidget {
  const ChallengesTab({super.key});

  @override
  State<ChallengesTab> createState() => _ChallengesTabState();
}

class _ChallengesTabState extends State<ChallengesTab> {
  final _name = TextEditingController();
  final _checkpointAmount = TextEditingController();
  final _rewardXp = TextEditingController(text: '100');
  String _checkpointUnit = 'days';
  List<Challenge> _challenges = const [];
  PageFeedback? _feedback;
  bool _busy = false;
  Timer? _timer;

  late final TlomApi _api = context.read<TlomApi>();
  late Translate _t;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _name.dispose();
    _checkpointAmount.dispose();
    _rewardXp.dispose();
    super.dispose();
  }

  String _friendlyError(Object error) {
    final code = errorCode(error);
    for (final key in ['challenges.error.$code', 'api.error.$code']) {
      final text = _t(key);
      if (text != key) return text;
    }
    return code;
  }

  void _show(String text, {bool warning = false}) {
    if (mounted) setState(() => _feedback = (warning: warning, text: text));
  }

  void _apply(Challenge updated) {
    if (mounted)
      setState(
        () => _challenges = [
          for (final item in _challenges)
            item.id == updated.id ? updated : item,
        ],
      );
  }

  /// A checkpoint XP reward lands in the Personal wallet: refresh the top-bar experience.
  void _reloadWallet() => context.read<GoalsController>().load();

  Future<void> _guarded(
    Future<void> Function() action, {
    bool busy = true,
  }) async {
    if (busy) setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      _show(_friendlyError(error), warning: true);
    } finally {
      if (busy && mounted) setState(() => _busy = false);
    }
  }

  Future<void> _claim(Challenge challenge) => _guarded(busy: false, () async {
    final result = await _api.claimChallengeCheckpoint(challenge.id);
    if (!mounted) return;
    _apply(
      Challenge.fromJson((result['challenge'] as Map).cast<String, dynamic>()),
    );
    if (result['awarded'] == true) {
      _show(_t('challenges.claimed', {'amount': result['rewardXp']}));
      _reloadWallet();
    }
  });

  Future<void> _refresh() => _guarded(busy: false, () async {
    final list = await _api.challenges();
    if (!mounted) return;
    setState(() => _challenges = list);
    final due = list
        .where((item) => _checkpointOf(item, item.currentRunSeconds).claimable)
        .firstOrNull;
    if (due != null) await _claim(due);
  });

  static CheckpointView _checkpointOf(
    Challenge challenge,
    int currentRunSeconds,
  ) => checkpointView(
    currentRunSeconds: currentRunSeconds,
    checkpointSeconds: challenge.checkpointSeconds,
    checkpointRewardXp: challenge.checkpointRewardXp,
    checkpointAwarded: challenge.checkpointAwarded,
  );

  /// `null` seconds = no checkpoint; `false` = the typed amount is not a valid duration.
  (bool valid, int? seconds) _parseCheckpoint(String amount, String unit) {
    if (amount.trim().isEmpty) return (true, null);
    final seconds = durationToSeconds(amount, unit);
    if (seconds == null)
      _show(_t('challenges.invalidCheckpoint'), warning: true);
    return (seconds != null, seconds);
  }

  Future<void> _create() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final (valid, seconds) = _parseCheckpoint(
      _checkpointAmount.text,
      _checkpointUnit,
    );
    if (!valid) return;
    await _guarded(() async {
      final created = await _api.createChallenge(
        name,
        seconds,
        seconds == null ? 0 : _wholeXp(_rewardXp.text),
      );
      if (!mounted) return;
      _name.clear();
      _checkpointAmount.clear();
      _rewardXp.text = '100';
      setState(() => _challenges = [..._challenges, created]);
      _show(_t('challenges.started', {'name': created.name}));
    });
  }

  Future<void> _break(Challenge challenge) => _guarded(() async {
    final result = await _api.breakChallenge(challenge.id);
    if (!mounted) return;
    final updated = Challenge.fromJson(
      (result['challenge'] as Map).cast<String, dynamic>(),
    );
    _apply(updated);
    final score = durationText(result['endedRunSeconds'], _t);
    final record = result['newHighScore'] == true
        ? _t('challenges.breakRecord', {'score': score})
        : _t('challenges.breakNoRecord', {
            'score': durationText(updated.highScoreSeconds, _t),
          });
    final awarded = result['checkpointAwardedXp'];
    final checkpoint = awarded is num && awarded > 0
        ? ' ${_t('challenges.breakCheckpoint', {'amount': awarded})}'
        : '';
    _show(
      '${_t('challenges.breakIntro', {'score': score})} $record$checkpoint',
    );
    if (checkpoint.isNotEmpty) _reloadWallet();
  });

  Future<void> _saveCheckpoint(
    Challenge challenge,
    String amount,
    String unit,
    String rewardXp,
  ) async {
    final (valid, seconds) = _parseCheckpoint(amount, unit);
    if (!valid) return;
    await _guarded(() async {
      _apply(
        await _api.setChallengeCheckpoint(
          challenge.id,
          seconds,
          seconds == null ? 0 : _wholeXp(rewardXp),
        ),
      );
      _show(
        seconds == null
            ? _t('challenges.checkpointRemoved')
            : _t('challenges.checkpointSet', {
                'duration': durationText(seconds, _t),
              }),
      );
    });
  }

  Widget _line(
    IconData icon,
    String label,
    String value, {
    required bool last,
  }) => Container(
    padding: const EdgeInsets.symmetric(vertical: Space.s2),
    decoration: BoxDecoration(
      border: last
          ? null
          : const Border(bottom: BorderSide(color: TlomColors.border)),
    ),
    child: Row(
      spacing: Space.s2,
      children: [
        Icon(icon, size: 18, color: TlomColors.warning),
        Expanded(child: Text(label)),
        Text(value, style: TlomText.strong),
      ],
    ),
  );

  Widget _card(Challenge challenge, DateTime now) {
    final t = _t;
    final currentSeconds = elapsedSeconds(challenge.startedAt, now);
    final checkpoint = _checkpointOf(challenge, currentSeconds);
    return GameCard(
      key: ValueKey(challenge.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SplitLine(
            start: CardTitle(challenge.name),
            end: isRecordBeaten(currentSeconds, challenge.highScoreSeconds)
                ? StatusBadge(
                    t('challenges.recordBeaten'),
                    tone: BadgeTone.completed,
                  )
                : null,
          ),
          const SizedBox(height: Space.s3),
          GameCard(
            flat: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  spacing: Space.s1,
                  children: [
                    const Icon(
                      Icons.local_fire_department,
                      size: 16,
                      color: TlomColors.accent,
                    ),
                    Text(
                      t('challenges.currentRun').toUpperCase(),
                      style: const TextStyle(
                        color: TlomColors.muted,
                        fontSize: 12,
                        letterSpacing: 1,
                      ),
                    ),
                  ],
                ),
                Text(
                  durationText(currentSeconds, t),
                  style: const TextStyle(
                    color: TlomColors.primary,
                    fontSize: 28.8,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.s2),
          _line(
            Icons.emoji_events,
            t('challenges.highScore'),
            durationText(challenge.highScoreSeconds, t),
            last: !checkpoint.configured,
          ),
          if (checkpoint.configured)
            _line(
              Icons.flag,
              '${t('challenges.checkpoint')} · ${durationText(challenge.checkpointSeconds, t)}',
              checkpoint.rewardXp > 0
                  ? '+${checkpoint.rewardXp} XP'
                  : t('challenges.noReward'),
              last: true,
            ),
          if (checkpoint.claimable) ...[
            const SizedBox(height: Space.s2),
            GameButton(
              label: t('challenges.claim', {'amount': checkpoint.rewardXp}),
              onPressed: _busy ? null : () => _claim(challenge),
            ),
          ],
          if (checkpoint.configured && checkpoint.awarded)
            Padding(
              padding: const EdgeInsets.only(top: Space.s2),
              child: Text(
                t('challenges.alreadyClaimed'),
                style: TlomText.muted,
              ),
            ),
          const SizedBox(height: Space.s2),
          GameButton.secondary(
            label: t('challenges.break'),
            onPressed: _busy ? null : () => _break(challenge),
          ),
          _CheckpointEditor(
            key: ValueKey(
              '${challenge.id}:${challenge.checkpointSeconds}:${challenge.checkpointRewardXp}',
            ),
            challenge: challenge,
            busy: _busy,
            onSave: _saveCheckpoint,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _t = context.t;
    final now = DateTime.now();
    return GamePage(
      eyebrow: t('challenges.eyebrow'),
      heading: t('challenges.title'),
      intro: t('challenges.intro'),
      children: [
        if (_feedback != null) Notice.feedback(_feedback!),
        if (_challenges.isEmpty)
          Text(t('challenges.empty'), style: TlomText.muted),
        CardGrid(
          wide: true,
          gap: Space.s4,
          children: [
            for (final challenge in _challenges) _card(challenge, now),
          ],
        ),
        const SizedBox(height: Space.s4),
        GameCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Space.s2,
            children: [
              CardTitle(t('challenges.startTitle')),
              Semantics(
                label: t('challenges.nameLabel'),
                child: GameTextField(
                  controller: _name,
                  hint: t('challenges.namePlaceholder'),
                ),
              ),
              DurationInput(
                label: t('challenges.checkpointLabel'),
                amount: _checkpointAmount,
                unit: _checkpointUnit,
                onUnitChanged: (unit) => setState(() => _checkpointUnit = unit),
                enabled: !_busy,
                allowEmpty: true,
              ),
              LabeledField(
                label: t('challenges.rewardLabel'),
                child: GameTextField(controller: _rewardXp, numeric: true),
              ),
              GameButton(
                label: t('challenges.start'),
                onPressed: _busy ? null : _create,
              ),
              Text(
                t('challenges.noCheckpointHint'),
                style: TlomText.muted.copyWith(fontSize: 13.6),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CheckpointEditor extends StatefulWidget {
  const _CheckpointEditor({
    super.key,
    required this.challenge,
    required this.busy,
    required this.onSave,
  });
  final Challenge challenge;
  final bool busy;
  final Future<void> Function(
    Challenge challenge,
    String amount,
    String unit,
    String rewardXp,
  )
  onSave;

  @override
  State<_CheckpointEditor> createState() => _CheckpointEditorState();
}

class _CheckpointEditorState extends State<_CheckpointEditor> {
  late final _initial = splitDuration(widget.challenge.checkpointSeconds);
  late final _amount = TextEditingController(
    text: widget.challenge.checkpointSeconds == null
        ? ''
        : '${_initial.amount}',
  );
  late final _rewardXp = TextEditingController(
    text: '${widget.challenge.checkpointRewardXp}',
  );
  late String _unit = widget.challenge.checkpointSeconds == null
      ? 'days'
      : _initial.unit;

  @override
  void dispose() {
    _amount.dispose();
    _rewardXp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final challenge = widget.challenge;
    final highScore = splitDuration(challenge.highScoreSeconds);
    VoidCallback? action(VoidCallback callback) =>
        widget.busy ? null : callback;

    return Container(
      margin: const EdgeInsets.only(top: Space.s3),
      padding: const EdgeInsets.only(top: Space.s3),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: TlomColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Space.s2,
        children: [
          DurationInput(
            label: t('challenges.checkpointLabel'),
            amount: _amount,
            unit: _unit,
            onUnitChanged: (unit) => setState(() => _unit = unit),
            enabled: !widget.busy,
            allowEmpty: true,
          ),
          LabeledField(
            label: t('challenges.rewardLabel'),
            child: GameTextField(
              controller: _rewardXp,
              numeric: true,
              enabled: !widget.busy,
            ),
          ),
          Wrap(
            spacing: Space.s1,
            runSpacing: Space.s1,
            children: [
              GameButton.secondary(
                label: t('challenges.saveCheckpoint'),
                compact: true,
                onPressed: action(
                  () => widget.onSave(
                    challenge,
                    _amount.text,
                    _unit,
                    _rewardXp.text,
                  ),
                ),
              ),
              if (challenge.highScoreSeconds > 0)
                GameButton.secondary(
                  label: t('challenges.useHighScore', {
                    'duration': durationText(challenge.highScoreSeconds, t),
                  }),
                  compact: true,
                  onPressed: action(
                    () => setState(() {
                      _amount.text = '${highScore.amount}';
                      _unit = highScore.unit;
                    }),
                  ),
                ),
              if ((challenge.checkpointSeconds ?? 0) > 0)
                GameButton.secondary(
                  label: t('challenges.removeCheckpoint'),
                  compact: true,
                  onPressed: action(
                    () => widget.onSave(challenge, '', _unit, '0'),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
