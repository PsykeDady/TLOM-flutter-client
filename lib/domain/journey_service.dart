/// Pure goal / mission / campaign / store / wallet logic.
library;

import '../models/models.dart';

const xpCurrencyId = 'tlom::currency::xp';

typedef GoalOccurrenceItem = ({Goal goal, GoalOccurrence occurrence});

// ---------- goals ----------

List<GoalOccurrenceItem> getGoalOccurrenceItems(
  List<Goal> goals,
  List<GoalOccurrence> occurrences, [
  String? goalType,
]) {
  final goalsById = {for (final goal in goals) goal.id: goal};
  return [
    for (final occurrence in occurrences)
      if (goalsById[occurrence.goalId] case final goal?
          when goalType == null || goal.goalType == goalType)
        (goal: goal, occurrence: occurrence),
  ];
}

List<GoalOccurrenceItem> getActionableGoalOccurrences(
  List<Goal> goals,
  List<GoalOccurrence> occurrences, [
  DateTime? now,
]) {
  final moment = now ?? DateTime.now();
  return getGoalOccurrenceItems(goals, occurrences)
      .where(
        (item) =>
            item.occurrence.pending &&
            !(item.occurrence.remindAt?.isAfter(moment) ?? false),
      )
      .toList();
}

class GoalCompletion {
  const GoalCompletion({
    required this.goalId,
    required this.occurrenceId,
    required this.goalName,
    required this.rewards,
  });
  final String goalId;
  final String occurrenceId;
  final String goalName;
  final List<Reward> rewards;

  int get experience => rewards
      .where(
        (reward) => reward.type == RewardType.experience && reward.amount > 0,
      )
      .fold(0, (total, reward) => total + reward.amount);
}

List<GoalOccurrence> _replace(
  List<GoalOccurrence> occurrences,
  String id,
  GoalOccurrence Function(GoalOccurrence) change,
) => [for (final item in occurrences) item.id == id ? change(item) : item];

GoalOccurrence? _pending(List<GoalOccurrence> occurrences, String id) {
  for (final item in occurrences) {
    if (item.id == id) return item.pending ? item : null;
  }
  return null;
}

/// Completes a pending occurrence; anything else is a no-op with a `null` completion.
({List<GoalOccurrence> occurrences, GoalCompletion? completion})
completeGoalOccurrence(
  List<Goal> goals,
  List<GoalOccurrence> occurrences,
  String occurrenceId,
) {
  final occurrence = _pending(occurrences, occurrenceId);
  final goal = occurrence == null
      ? null
      : goals.where((item) => item.id == occurrence.goalId).firstOrNull;
  if (occurrence == null || goal == null)
    return (occurrences: occurrences, completion: null);
  return (
    occurrences: _replace(
      occurrences,
      occurrenceId,
      (item) => item.copyWith(status: OccurrenceStatus.completed),
    ),
    completion: GoalCompletion(
      goalId: goal.id,
      occurrenceId: occurrence.id,
      goalName: goal.name,
      rewards: goal.rewards,
    ),
  );
}

({List<GoalOccurrence> occurrences, GoalOccurrence? skippedOccurrence})
skipGoalOccurrence(List<GoalOccurrence> occurrences, String occurrenceId) {
  final occurrence = _pending(occurrences, occurrenceId);
  if (occurrence == null)
    return (occurrences: occurrences, skippedOccurrence: null);
  return (
    occurrences: _replace(
      occurrences,
      occurrenceId,
      (item) => item.copyWith(status: OccurrenceStatus.skipped),
    ),
    skippedOccurrence: occurrence,
  );
}

({List<GoalOccurrence> occurrences, GoalOccurrence? postponedOccurrence})
postponeGoalOccurrence(
  List<GoalOccurrence> occurrences,
  String occurrenceId,
  DateTime remindAt,
) {
  final occurrence = _pending(occurrences, occurrenceId);
  if (occurrence == null)
    return (occurrences: occurrences, postponedOccurrence: null);
  return (
    occurrences: _replace(
      occurrences,
      occurrenceId,
      (item) => item.copyWith(remindAt: remindAt),
    ),
    postponedOccurrence: occurrence.copyWith(remindAt: remindAt),
  );
}

// ---------- economy (Ledger = source of truth, Wallet = projection) ----------

int _nextLedgerEntryId = 0;

({List<LedgerEntry> ledgerEntries, List<LedgerEntry> createdEntries})
accountGoalOccurrenceRewards(
  List<LedgerEntry> ledgerEntries,
  GoalCompletion? completion,
  DateTime createdAt,
) {
  if (completion == null)
    return (ledgerEntries: ledgerEntries, createdEntries: const []);
  final existing = {for (final entry in ledgerEntries) entry.sourceKey};
  final created = <LedgerEntry>[
    for (final reward in completion.rewards)
      if (reward.id.isNotEmpty &&
          reward.type == RewardType.currency &&
          reward.currencyId != null &&
          reward.amount != 0 &&
          !existing.contains(
            'GOAL_OCCURRENCE:${completion.occurrenceId}:${reward.id}',
          ))
        LedgerEntry(
          id: 'ledger-entry-${_nextLedgerEntryId++}',
          currencyId: reward.currencyId!,
          amount: reward.amount,
          sourceType: 'GOAL_OCCURRENCE',
          sourceId: completion.occurrenceId,
          sourceKey: 'GOAL_OCCURRENCE:${completion.occurrenceId}:${reward.id}',
          reason: 'Completed ${completion.goalName}',
          createdAt: createdAt,
        ),
  ];
  return (
    ledgerEntries: [...ledgerEntries, ...created],
    createdEntries: created,
  );
}

int getWalletBalance(List<LedgerEntry> ledgerEntries, String currencyId) =>
    ledgerEntries
        .where((entry) => entry.currencyId == currencyId)
        .fold(0, (balance, entry) => balance + entry.amount);

List<WalletBalance> getWalletBalances(
  List<LedgerEntry> ledgerEntries,
  List<Currency> currencies,
) => [
  for (final currency in currencies)
    WalletBalance(
      currency: currency,
      balance: getWalletBalance(ledgerEntries, currency.id),
    ),
];

// ---------- wallet: coins and experience are different things ----------

bool isExperienceCurrency(String? currencyId) => currencyId == xpCurrencyId;

({List<WalletBalance> coins, int experienceBalance}) splitWalletBalances(
  List<WalletBalance> walletBalances,
) => (
  coins: walletBalances
      .where((item) => !isExperienceCurrency(item.currency.id))
      .toList(),
  experienceBalance:
      walletBalances
          .where((item) => isExperienceCurrency(item.currency.id))
          .firstOrNull
          ?.balance ??
      0,
);

// ---------- missions / campaigns ----------

class MissionProgress {
  const MissionProgress({required this.current, required this.target});
  final num current;
  final num target;

  double get ratio => target == 0 ? 0 : current / target;
  int get percentage => (ratio * 100).round();
  bool get completed => target > 0 && current == target;
}

MissionProgress _boundedProgress(num? current, num? target) {
  final safeTarget = target != null && target.isFinite && target > 0
      ? target
      : 0;
  final safeCurrent = current != null && current.isFinite && current > 0
      ? current
      : 0;
  return MissionProgress(
    current: safeTarget == 0
        ? 0
        : (safeCurrent < safeTarget ? safeCurrent : safeTarget),
    target: safeTarget,
  );
}

List<Goal> getMissionSupportingGoals(Mission mission, List<Goal> goals) {
  final goalsById = {for (final goal in goals) goal.id: goal};
  return [for (final id in mission.goalIds) ?goalsById[id]];
}

MissionProgress getMissionProgress(
  Mission mission,
  List<Goal> goals,
  List<GoalOccurrence> occurrences,
) {
  if (mission.progressStrategy != MissionProgressStrategy.activityCompletion) {
    return _boundedProgress(mission.progress.current, mission.progress.target);
  }
  final associated = mission.goalIds.toSet();
  final activities = goals
      .where(
        (goal) =>
            associated.contains(goal.id) && goal.goalType == GoalType.oneshots,
      )
      .toList();
  final completedGoalIds = {
    for (final occurrence in occurrences)
      if (occurrence.status == OccurrenceStatus.completed) occurrence.goalId,
  };
  return _boundedProgress(
    activities.where((goal) => completedGoalIds.contains(goal.id)).length,
    activities.length,
  );
}

/// Mission payout as regular reward badges: experience first, then every currency its goals pay.
List<Reward> getMissionRewardBadges(Mission mission, List<Goal> goals) {
  var experience = 0;
  final currencies = <String, int>{};
  for (final goal in getMissionSupportingGoals(mission, goals)) {
    for (final reward in goal.rewards) {
      if (reward.amount <= 0) continue;
      if (reward.type == RewardType.experience) {
        experience += reward.amount;
      } else if (reward.type == RewardType.currency &&
          reward.currencyId != null) {
        currencies.update(
          reward.currencyId!,
          (amount) => amount + reward.amount,
          ifAbsent: () => reward.amount,
        );
      }
    }
  }
  return [
    if (experience > 0)
      Reward(
        id: 'mission-${mission.id}-xp',
        type: RewardType.experience,
        amount: experience,
      ),
    for (final MapEntry(key: currencyId, value: amount) in currencies.entries)
      Reward(
        id: 'mission-${mission.id}-$currencyId',
        type: RewardType.currency,
        currencyId: currencyId,
        amount: amount,
      ),
  ];
}

List<Mission> getCampaignMissions(Campaign campaign, List<Mission> missions) {
  final ids = campaign.missionIds.toSet();
  return missions.where((mission) => ids.contains(mission.id)).toList();
}

// ---------- store ----------

List<StoreItem> getStoreItems(Store store, List<StoreItem> storeItems) {
  final ids = store.itemIds.toSet();
  return storeItems.where((item) => ids.contains(item.id)).toList();
}
