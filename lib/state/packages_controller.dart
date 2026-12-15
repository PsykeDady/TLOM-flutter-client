import 'package:flutter/foundation.dart';

import '../api/tlom_api.dart';
import '../models/models.dart';

/// Package catalog + the Player's installed runtime content
/// (also feeds missions and campaigns).
class PackagesController extends ChangeNotifier {
  PackagesController(this._api);

  final TlomApi _api;
  bool _disposed = false;

  List<PackageDefinition> catalog = const [];
  Journey journey = const Journey();
  StoreCatalog storeCatalog = const StoreCatalog();

  List<PackageInstallation> get installations => journey.installations;
  List<Currency> get currencies => journey.currencies;
  List<Campaign> get campaigns => journey.campaigns;
  List<Mission> get missions => journey.missions;
  List<Goal> get goals => journey.goals;
  List<GoalOccurrence> get occurrences => journey.occurrences;
  List<Store> get stores => storeCatalog.stores;
  List<StoreItem> get storeItems => storeCatalog.storeItems;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _set(void Function() change) {
    if (_disposed) return;
    change();
    _notify();
  }

  void load() {
    _api
        .packages()
        .then((value) => _set(() => catalog = value))
        .catchError((_) {});
    _api.journey().then(applyJourney).catchError((_) {});
    _api
        .stores()
        .then((value) => _set(() => storeCatalog = value))
        .catchError((_) {});
  }

  void applyJourney(Journey value) => _set(() => journey = value);

  Future<void> refresh() async {
    final (nextJourney, nextStores) = await (
      _api.journey(),
      _api.stores(),
    ).wait;
    _set(() {
      journey = nextJourney;
      storeCatalog = nextStores;
    });
  }

  PackageInstallation? installationOf(PackageDefinition definition) =>
      installations
          .where(
            (item) =>
                item.packageId == definition.id &&
                item.packageVersion == definition.version,
          )
          .firstOrNull;

  bool isInstalled(PackageDefinition definition) =>
      installationOf(definition) != null;

  /// Returns the error codes (empty on success).
  Future<List<String>> installPackage(
    String packageId, [
    Map<String, int> values = const {},
  ]) => _mutate(() => _api.installPackage(packageId, values));

  Future<List<String>> uninstallPackage(String packageId) =>
      _mutate(() => _api.uninstallPackage(packageId));

  Future<List<String>> _mutate(Future<void> Function() action) async {
    try {
      await action();
      await refresh();
      return const [];
    } catch (error) {
      return [errorCode(error)];
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
