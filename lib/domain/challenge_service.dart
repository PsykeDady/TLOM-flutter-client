/// Pure Challenge Run helpers. Time is always derived from the persisted `startedAt`
/// (server-authoritative); nothing here is a ticking counter.
library;

import '../i18n/messages.dart';

const secondsPerDay = 86400;
const durationUnits = ['minutes', 'hours', 'days'];
const _unitSeconds = {'minutes': 60, 'hours': 3600, 'days': secondsPerDay};

num? _number(Object? value) {
  if (value is num) return value.isFinite ? value : null;
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return 0;
    final parsed = num.tryParse(trimmed);
    return parsed != null && parsed.isFinite ? parsed : null;
  }
  return null;
}

int _wholeSeconds(Object? seconds) {
  final value = _number(seconds) ?? 0;
  return value <= 0 ? 0 : value.floor();
}

/// Seconds elapsed since [startedAt] (ISO string, epoch milliseconds or [DateTime]); never negative.
int elapsedSeconds(Object? startedAt, [DateTime? now]) {
  final start = switch (startedAt) {
    DateTime value => value,
    int value => DateTime.fromMillisecondsSinceEpoch(value),
    String value => DateTime.tryParse(value),
    _ => null,
  };
  if (start == null) return 0;
  final seconds = (now ?? DateTime.now()).difference(start).inSeconds;
  return seconds < 0 ? 0 : seconds;
}

bool isRecordBeaten(num currentRunSeconds, num? highScoreSeconds) =>
    currentRunSeconds > (highScoreSeconds ?? 0);

class CheckpointView {
  const CheckpointView({
    required this.configured,
    required this.reached,
    required this.rewardXp,
    required this.claimable,
    required this.awarded,
  });
  final bool configured;
  final bool reached;
  final int rewardXp;
  final bool claimable;
  final bool awarded;
}

CheckpointView checkpointView({
  required num currentRunSeconds,
  num? checkpointSeconds,
  num? checkpointRewardXp,
  bool checkpointAwarded = false,
}) {
  final configured =
      checkpointSeconds != null &&
      checkpointSeconds.isFinite &&
      checkpointSeconds > 0;
  final reached = configured && currentRunSeconds >= checkpointSeconds;
  final rewardXp = (checkpointRewardXp ?? 0).toInt();
  return CheckpointView(
    configured: configured,
    reached: reached,
    rewardXp: rewardXp,
    claimable: reached && !checkpointAwarded && rewardXp > 0,
    awarded: checkpointAwarded,
  );
}

/// Converts a typed amount into seconds; `null` when it is not a positive whole amount.
int? durationToSeconds(Object? amount, [String unit = 'days']) {
  final value = _number(amount);
  final factor = _unitSeconds[unit];
  if (value == null || factor == null || value.floor() < 1) return null;
  return value.floor() * factor;
}

/// Splits seconds into the largest unit that divides them exactly (minutes when nothing fits).
({int amount, String unit}) splitDuration(Object? seconds) {
  final total = _wholeSeconds(seconds);
  if (total == 0) return (amount: 0, unit: 'minutes');
  if (total % secondsPerDay == 0)
    return (amount: total ~/ secondsPerDay, unit: 'days');
  if (total % 3600 == 0) return (amount: total ~/ 3600, unit: 'hours');
  final minutes = (total / 60).round();
  return (amount: minutes < 1 ? 1 : minutes, unit: 'minutes');
}

/// Localized duration in its largest whole unit (e.g. "2 d", "3 h"). Never a progress value.
String durationText(Object? seconds, Translate t) {
  final total = _wholeSeconds(seconds);
  final days = total ~/ secondsPerDay;
  if (days >= 1) return t('duration.days', {'count': days});
  final hours = total ~/ 3600;
  if (hours >= 1) return t('duration.hours', {'count': hours});
  final minutes = total ~/ 60;
  if (minutes >= 1) return t('duration.minutes', {'count': minutes});
  return t('duration.seconds', {'count': total});
}
