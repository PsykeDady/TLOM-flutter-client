import 'dart:math';

import 'package:flutter/foundation.dart';

import '../api/tlom_api.dart';
import '../domain/journey_service.dart';
import '../domain/journey_service.dart' as domain;
import '../models/models.dart';
import 'packages_controller.dart';

String createRequestId(String prefix) {
  final random = Random.secure();
  return '$prefix-${List.generate(4, (_) => random.nextInt(1 << 32).toRadixString(36)).join()}';
}

class PurchaseOutcome {
  const PurchaseOutcome({this.purchase, this.error});
  final Purchase? purchase;
  final String? error;
}

/// Goals, occurrences, wallet and purchases.
///
/// Server occurrences are authoritative. Player-created activities, skips and reminders are not
/// persisted by the backend yet, so they live here for the session and are layered over the server state.
class GoalsController extends ChangeNotifier {
  GoalsController(this._api, this._packages) {
    _packages.addListener(notifyListeners);
  }

  final TlomApi _api;
  final PackagesController _packages;
  bool _disposed = false;
  int _nextLocalId = 0;

  final List<Goal> _customGoals = [];
  List<GoalOccurrence> _localOccurrences = [];
  final Map<String, GoalOccurrence> _overrides = {};
  List<LedgerEntry> _ledgerEntries = const [];
  List<WalletBalance> _serverWallet = const [];

  List<Purchase> purchases = const [];
  GoalCompletion? lastCompletion;
  PurchaseOutcome? lastPurchase;

  List<Goal> get goals => [..._packages.goals, ..._customGoals];
  List<Currency> get currencies => _packages.currencies;
  List<Store> get stores => _packages.stores;
  List<StoreItem> get storeItems => _packages.storeItems;

  List<GoalOccurrence> get occurrences => [
    for (final occurrence in _packages.occurrences)
      occurrence.pending ? _overrides[occurrence.id] ?? occurrence : occurrence,
    ..._localOccurrences,
  ];

  List<WalletBalance> get walletBalances => _serverWallet.isNotEmpty
      ? _serverWallet
      : getWalletBalances(_ledgerEntries, currencies);

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void load() {
    _api
        .wallet()
        .then((value) {
          _serverWallet = value;
          _notify();
        })
        .catchError((_) {});
    _api
        .purchases()
        .then((value) {
          purchases = value;
          _notify();
        })
        .catchError((_) {});
  }

  void _addGoal(
    String goalType,
    String name,
    String description,
    DateTime date,
  ) {
    final goal = Goal(
      id: 'local-goal-${_nextLocalId++}',
      name: name,
      description: description,
      goalType: goalType,
      scheduledAt: date,
    );
    _customGoals.add(goal);
    _localOccurrences = [
      ..._localOccurrences,
      GoalOccurrence(
        id: 'occurrence-${_nextLocalId++}',
        goalId: goal.id,
        occursAt: date,
      ),
    ];
    _notify();
  }

  void addOneshot(String name, String description, DateTime date) =>
      _addGoal(GoalType.oneshots, name, description, date);
  void addRoutine(String name, String description, DateTime date) =>
      _addGoal(GoalType.routines, name, description, date);

  bool _isLocal(String occurrenceId) =>
      _localOccurrences.any((item) => item.id == occurrenceId);

  Future<void> completeGoalOccurrence(String occurrenceId) async {
    if (_isLocal(occurrenceId)) {
      final result = domain.completeGoalOccurrence(
        goals,
        _localOccurrences,
        occurrenceId,
      );
      _localOccurrences = result.occurrences;
      _ledgerEntries = accountGoalOccurrenceRewards(
        _ledgerEntries,
        result.completion,
        DateTime.now(),
      ).ledgerEntries;
      lastCompletion = result.completion;
      _notify();
      return;
    }
    try {
      final result = await _api.completeOccurrence(occurrenceId);
      _overrides.remove(occurrenceId);
      _serverWallet = result.wallet;
      final occurrence = result.journey.occurrences
          .where((item) => item.id == occurrenceId)
          .firstOrNull;
      final goal = goals
          .where((item) => item.id == occurrence?.goalId)
          .firstOrNull;
      lastCompletion = goal == null
          ? null
          : GoalCompletion(
              goalId: goal.id,
              occurrenceId: occurrenceId,
              goalName: goal.name,
              rewards: goal.rewards,
            );
      _packages.applyJourney(result.journey);
      _notify();
    } catch (_) {
      // Completion failed (offline, already resolved elsewhere): the card simply stays pending.
    }
  }

  void _change(
    String occurrenceId,
    List<GoalOccurrence> Function(List<GoalOccurrence>) change,
  ) {
    if (_isLocal(occurrenceId)) {
      _localOccurrences = change(_localOccurrences);
    } else {
      final changed = change(occurrences)
          .where((item) => item.id == occurrenceId)
          .firstOrNull;
      if (changed != null) _overrides[occurrenceId] = changed;
    }
    _notify();
  }

  void skipGoalOccurrence(String occurrenceId) => _change(
    occurrenceId,
    (items) => domain.skipGoalOccurrence(items, occurrenceId).occurrences,
  );

  void postponeGoalOccurrence(String occurrenceId) => _change(
    occurrenceId,
    (items) => domain
        .postponeGoalOccurrence(
          items,
          occurrenceId,
          DateTime.now().add(const Duration(hours: 1)),
        )
        .occurrences,
  );

  Future<void> purchaseStoreItem(String storeId, String storeItemId) async {
    try {
      final result = await _api.purchase(
        storeId,
        storeItemId,
        createRequestId('purchase'),
      );
      _serverWallet = result.wallet;
      lastPurchase = PurchaseOutcome(purchase: result.purchase);
    } catch (error) {
      lastPurchase = PurchaseOutcome(error: errorCode(error));
      _notify();
      return;
    }
    _notify();
    try {
      purchases = await _api.purchases();
      _notify();
    } catch (_) {
      // The purchase itself succeeded; the history refreshes on the next load.
    }
  }

  void dismissCompletion() {
    lastCompletion = null;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _packages.removeListener(notifyListeners);
    super.dispose();
  }
}
