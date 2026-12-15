/// Wire models of the TLOM API. Server payloads are the source of truth.
library;

typedef Json = Map<String, dynamic>;

int _int(Object? value, [int fallback = 0]) =>
    value is num ? value.toInt() : fallback;
int? _intOrNull(Object? value) => value is num ? value.toInt() : null;
String _str(Object? value, [String fallback = '']) =>
    value is String ? value : fallback;
List<String> _strings(Object? value) =>
    value is List ? value.whereType<String>().toList() : const [];
List<T> _list<T>(Object? value, T Function(Json) parse) => value is List
    ? value
          .whereType<Map>()
          .map((item) => parse(item.cast<String, dynamic>()))
          .toList()
    : <T>[];

abstract final class GoalType {
  static const routines = 'ROUTINES';
  static const oneshots = 'ONESHOTS';
}

abstract final class RewardType {
  static const experience = 'EXPERIENCE';
  static const currency = 'CURRENCY';
}

abstract final class OccurrenceStatus {
  static const pending = 'PENDING';
  static const completed = 'COMPLETED';
  static const skipped = 'SKIPPED';
}

abstract final class MissionProgressStrategy {
  static const activityCompletion = 'ACTIVITY_COMPLETION';
  static const manual = 'MANUAL';
}

class Currency {
  const Currency({required this.id, required this.name, required this.symbol});
  factory Currency.fromJson(Json json) => Currency(
    id: _str(json['id']),
    name: _str(json['name']),
    symbol: _str(json['symbol']),
  );
  final String id;
  final String name;
  final String symbol;
}

class Reward {
  const Reward({
    required this.id,
    required this.type,
    this.currencyId,
    required this.amount,
  });
  factory Reward.fromJson(Json json) => Reward(
    id: _str(json['id']),
    type: _str(json['type']),
    currencyId: json['currencyId'] as String?,
    amount: _int(json['amount']),
  );
  final String id;
  final String type;
  final String? currencyId;
  final int amount;
}

class Goal {
  const Goal({
    required this.id,
    required this.name,
    this.description = '',
    required this.goalType,
    this.rewards = const [],
    this.scheduledAt,
  });
  factory Goal.fromJson(Json json) => Goal(
    id: _str(json['id']),
    name: _str(json['name']),
    description: _str(json['description']),
    goalType: _str(json['goalType']),
    rewards: _list(json['rewards'], Reward.fromJson),
  );
  final String id;
  final String name;
  final String description;
  final String goalType;
  final List<Reward> rewards;
  final DateTime? scheduledAt;
}

class GoalOccurrence {
  const GoalOccurrence({
    required this.id,
    required this.goalId,
    this.occursAt,
    this.status = OccurrenceStatus.pending,
    this.remindAt,
  });
  factory GoalOccurrence.fromJson(Json json) => GoalOccurrence(
    id: _str(json['id']),
    goalId: _str(json['goalId']),
    occursAt: DateTime.tryParse(_str(json['occursAt'])),
    status: _str(json['status'], OccurrenceStatus.pending),
    remindAt: DateTime.tryParse(_str(json['remindAt'])),
  );
  final String id;
  final String goalId;
  final DateTime? occursAt;
  final String status;
  final DateTime? remindAt;

  bool get pending => status == OccurrenceStatus.pending;

  GoalOccurrence copyWith({String? status, DateTime? remindAt}) =>
      GoalOccurrence(
        id: id,
        goalId: goalId,
        occursAt: occursAt,
        status: status ?? this.status,
        remindAt: remindAt ?? this.remindAt,
      );
}

class MissionManualProgress {
  const MissionManualProgress({this.current = 0, this.target = 0});
  final num current;
  final num target;
}

class Mission {
  const Mission({
    required this.id,
    required this.name,
    this.description = '',
    this.goalIds = const [],
    this.progressStrategy = MissionProgressStrategy.manual,
    this.progress = const MissionManualProgress(),
  });
  factory Mission.fromJson(Json json) {
    final progress = json['progress'];
    return Mission(
      id: _str(json['id']),
      name: _str(json['name']),
      description: _str(json['description']),
      goalIds: _strings(json['goalIds']),
      progressStrategy: _str(
        json['progressStrategy'],
        MissionProgressStrategy.manual,
      ),
      progress: progress is Map
          ? MissionManualProgress(
              current: progress['current'] is num
                  ? progress['current'] as num
                  : 0,
              target: progress['target'] is num ? progress['target'] as num : 0,
            )
          : const MissionManualProgress(),
    );
  }
  final String id;
  final String name;
  final String description;
  final List<String> goalIds;
  final String progressStrategy;
  final MissionManualProgress progress;
}

class Campaign {
  const Campaign({
    required this.id,
    required this.name,
    this.description = '',
    this.missionIds = const [],
  });
  factory Campaign.fromJson(Json json) => Campaign(
    id: _str(json['id']),
    name: _str(json['name']),
    description: _str(json['description']),
    missionIds: _strings(json['missionIds']),
  );
  final String id;
  final String name;
  final String description;
  final List<String> missionIds;
}

class Price {
  const Price({required this.currencyId, required this.amount});
  factory Price.fromJson(Json json) =>
      Price(currencyId: _str(json['currencyId']), amount: _int(json['amount']));
  final String currencyId;
  final int amount;
}

class Store {
  const Store({required this.id, required this.name, this.itemIds = const []});
  factory Store.fromJson(Json json) => Store(
    id: _str(json['id']),
    name: _str(json['name']),
    itemIds: _strings(json['itemIds']),
  );
  final String id;
  final String name;
  final List<String> itemIds;
}

class StoreItem {
  const StoreItem({
    required this.id,
    required this.name,
    this.description = '',
    required this.price,
  });
  factory StoreItem.fromJson(Json json) => StoreItem(
    id: _str(json['id']),
    name: _str(json['name']),
    description: _str(json['description']),
    price: Price.fromJson(
      (json['price'] as Map? ?? const {}).cast<String, dynamic>(),
    ),
  );
  final String id;
  final String name;
  final String description;
  final Price price;
}

class Purchase {
  const Purchase({
    required this.id,
    required this.requestId,
    required this.storeId,
    required this.storeItemId,
    required this.price,
    this.purchasedAt,
  });
  factory Purchase.fromJson(Json json) => Purchase(
    id: _str(json['id']),
    requestId: _str(json['requestId']),
    storeId: _str(json['storeId']),
    storeItemId: _str(json['storeItemId']),
    price: Price.fromJson(
      (json['price'] as Map? ?? const {}).cast<String, dynamic>(),
    ),
    purchasedAt: DateTime.tryParse(_str(json['purchasedAt'])),
  );
  final String id;
  final String requestId;
  final String storeId;
  final String storeItemId;
  final Price price;
  final DateTime? purchasedAt;
}

class WalletBalance {
  const WalletBalance({required this.currency, required this.balance});
  factory WalletBalance.fromJson(Json json) => WalletBalance(
    currency: Currency(
      id: _str(json['currencyId']),
      name: _str(json['name']),
      symbol: _str(json['symbol']),
    ),
    balance: _int(json['balance']),
  );
  final Currency currency;
  final int balance;
}

class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.currencyId,
    required this.amount,
    required this.sourceType,
    required this.sourceId,
    required this.sourceKey,
    this.reason = '',
    this.createdAt,
  });
  final String id;
  final String currencyId;
  final int amount;
  final String sourceType;
  final String sourceId;
  final String sourceKey;
  final String reason;
  final DateTime? createdAt;
}

class PackageParameter {
  const PackageParameter({
    required this.id,
    required this.type,
    required this.label,
    this.description,
    this.defaultValue,
    this.min,
    this.max,
    this.step,
  });
  factory PackageParameter.fromJson(Json json) => PackageParameter(
    id: _str(json['id']),
    type: _str(json['type']),
    label: _str(json['label']),
    description: json['description'] as String?,
    defaultValue: _intOrNull(json['defaultValue']),
    min: _intOrNull(json['min']),
    max: _intOrNull(json['max']),
    step: _intOrNull(json['step']),
  );
  final String id;
  final String type;
  final String label;
  final String? description;
  final int? defaultValue;
  final int? min;
  final int? max;
  final int? step;
}

class PackageDefinition {
  const PackageDefinition({
    required this.id,
    required this.version,
    required this.name,
    this.description = '',
    this.parameters = const [],
  });
  factory PackageDefinition.fromJson(Json json) => PackageDefinition(
    id: _str(json['id']),
    version: _str(json['version']),
    name: _str(json['name']),
    description: _str(json['description']),
    parameters: _list(json['parameters'], PackageParameter.fromJson),
  );
  final String id;
  final String version;
  final String name;
  final String description;
  final List<PackageParameter> parameters;
}

class PackageInstallation {
  const PackageInstallation({
    required this.id,
    required this.packageId,
    required this.packageVersion,
    this.configuration = const {},
  });
  factory PackageInstallation.fromJson(Json json) => PackageInstallation(
    id: _str(json['id']),
    packageId: _str(json['packageId']),
    packageVersion: _str(json['packageVersion']),
    configuration: (json['configuration'] as Map? ?? const {})
        .cast<String, dynamic>(),
  );
  final String id;
  final String packageId;
  final String packageVersion;
  final Json configuration;
}

class Journey {
  const Journey({
    this.installations = const [],
    this.currencies = const [],
    this.campaigns = const [],
    this.missions = const [],
    this.goals = const [],
    this.occurrences = const [],
  });
  factory Journey.fromJson(Json json) => Journey(
    installations: _list(json['installations'], PackageInstallation.fromJson),
    currencies: _list(json['currencies'], Currency.fromJson),
    campaigns: _list(json['campaigns'], Campaign.fromJson),
    missions: _list(json['missions'], Mission.fromJson),
    goals: _list(json['goals'], Goal.fromJson),
    occurrences: _list(json['occurrences'], GoalOccurrence.fromJson),
  );
  final List<PackageInstallation> installations;
  final List<Currency> currencies;
  final List<Campaign> campaigns;
  final List<Mission> missions;
  final List<Goal> goals;
  final List<GoalOccurrence> occurrences;
}

class StoreCatalog {
  const StoreCatalog({this.stores = const [], this.storeItems = const []});
  factory StoreCatalog.fromJson(Json json) => StoreCatalog(
    stores: _list(json['stores'], Store.fromJson),
    storeItems: _list(json['storeItems'], StoreItem.fromJson),
  );
  final List<Store> stores;
  final List<StoreItem> storeItems;
}

List<WalletBalance> walletBalancesFromJson(Object? wallet) => wallet is Map
    ? _list(wallet['balances'], WalletBalance.fromJson)
    : const [];

class Challenge {
  const Challenge({
    required this.id,
    required this.name,
    required this.startedAt,
    this.currentRunSeconds = 0,
    this.highScoreSeconds = 0,
    this.checkpointSeconds,
    this.checkpointRewardXp = 0,
    this.checkpointAwarded = false,
  });
  factory Challenge.fromJson(Json json) => Challenge(
    id: _str(json['id']),
    name: _str(json['name']),
    startedAt: _str(json['startedAt']),
    currentRunSeconds: _int(json['currentRunSeconds']),
    highScoreSeconds: _int(json['highScoreSeconds']),
    checkpointSeconds: _intOrNull(json['checkpointSeconds']),
    checkpointRewardXp: _int(json['checkpointRewardXp']),
    checkpointAwarded: json['checkpointAwarded'] == true,
  );
  final String id;
  final String name;

  /// ISO-8601 instant: the only persisted timing state; durations are always derived from it.
  final String startedAt;
  final int currentRunSeconds;
  final int highScoreSeconds;
  final int? checkpointSeconds;
  final int checkpointRewardXp;
  final bool checkpointAwarded;
}

/// Avatar slots, in the wire spelling used by the server catalog.
abstract final class AvatarSlot {
  static const skin = 'SKIN';
  static const body = 'BODY';
  static const eyes = 'EYES';
  static const top = 'TOP';
  static const hair = 'HAIR';
  static const hairColor = 'HAIR_COLOR';
  static const hairStyle = 'HAIR_STYLE';
  static const faceHair = 'FACE_HAIR';
  static const hat = 'HAT';
  static const lower = 'LOWER';
  static const shoes = 'SHOES';
  static const weapon = 'WEAPON';
}

const avatarRenderOrder = [
  AvatarSlot.body,
  AvatarSlot.skin,
  AvatarSlot.eyes,
  AvatarSlot.top,
  AvatarSlot.lower,
  AvatarSlot.shoes,
  AvatarSlot.hairColor,
  AvatarSlot.hair,
  AvatarSlot.hairStyle,
  AvatarSlot.faceHair,
  AvatarSlot.hat,
  AvatarSlot.weapon,
];

class AvatarAsset {
  const AvatarAsset({
    required this.id,
    required this.slot,
    this.svg,
    this.url,
    this.order = 0,
    this.label = '',
    this.color,
  });
  final String id;
  final String slot;

  /// Inline SVG markup (authenticated catalog embeds it); [url] is the fallback source.
  final String? svg;
  final String? url;
  final int order;
  final String label;
  final String? color;
}

class AvatarSlotDefinition {
  const AvatarSlotDefinition({required this.id, required this.label});
  final String id;
  final String label;
}

/// Selected asset id per [AvatarSlot].
typedef AvatarSelection = Map<String, String?>;

class PlayerProfile {
  const PlayerProfile({
    required this.id,
    required this.displayName,
    required this.avatar,
  });
  final String id;
  final String displayName;
  final AvatarSelection avatar;
}
