import 'package:flutter/foundation.dart';

import '../api/tlom_api.dart';
import '../domain/avatar_service.dart';
import '../models/models.dart';

const _wireSlots = {
  'body': AvatarSlot.body,
  'eyes': AvatarSlot.eyes,
  'top': AvatarSlot.top,
  'hair': AvatarSlot.hair,
  'hairStyle': AvatarSlot.hairStyle,
  'faceHair': AvatarSlot.faceHair,
  'hairColor': AvatarSlot.hairColor,
  'skin': AvatarSlot.skin,
  'hat': AvatarSlot.hat,
  'lower': AvatarSlot.lower,
  'shoes': AvatarSlot.shoes,
  'weapon': AvatarSlot.weapon,
};

PlayerProfile playerProfileFromJson(Json player) {
  final avatar = player['avatar'];
  return PlayerProfile(
    id: (player['id'] ?? '').toString(),
    displayName: (player['displayName'] ?? '').toString(),
    avatar: avatar is Map
        ? {
            for (final MapEntry(key: field, value: slot) in _wireSlots.entries)
              slot: avatar[field] as String?,
          }
        : {...defaultAvatarSelection},
  );
}

/// Player profile + avatar catalog.
/// Profile and catalog load independently; a failure of either is reported with a visible retry.
class PlayerController extends ChangeNotifier {
  PlayerController(this._api);

  final TlomApi _api;
  bool _disposed = false;
  int _attempt = 0;

  PlayerProfile? profile;
  List<AvatarSlotDefinition>? avatarSlots;
  List<AvatarAsset> avatarAssets = const [];
  bool avatarLoadFailed = false;

  bool get avatarReady =>
      profile != null && avatarSlots != null && !avatarLoadFailed;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void load() {
    final attempt = ++_attempt;
    bool stale() => _disposed || attempt != _attempt;
    void fail(Object _) {
      if (stale()) return;
      avatarLoadFailed = true;
      _notify();
    }

    _api
        .me()
        .then((player) {
          if (stale()) return;
          profile = playerProfileFromJson(player);
          _notify();
        })
        .catchError(fail);

    _api
        .avatarCatalog()
        .then((catalog) {
          if (stale()) return;
          final slots = (catalog['slots'] as List? ?? const [])
              .whereType<Map>()
              .toList();
          if (slots.isEmpty) throw const ApiException('EMPTY_AVATAR_CATALOG');
          avatarSlots = [
            for (final slot in slots)
              AvatarSlotDefinition(
                id: slot['id'].toString(),
                label: (slot['labelKey'] ?? slot['label'] ?? slot['id'])
                    .toString(),
              ),
          ];
          avatarAssets = [
            for (final slot in slots)
              for (final (index, asset)
                  in (slot['assets'] as List? ?? const [])
                      .whereType<Map>()
                      .indexed)
                AvatarAsset(
                  id: asset['id'].toString(),
                  slot: slot['id'].toString(),
                  svg: asset['svg'] as String?,
                  url: _api.avatarAssetUrl(asset['id'].toString()),
                  order: index,
                  color: asset['color'] as String?,
                  label: (asset['labelKey'] ?? asset['label'] ?? asset['id'])
                      .toString(),
                ),
          ];
          _notify();
        })
        .catchError(fail);
  }

  void reloadAvatarEditor() {
    avatarLoadFailed = false;
    avatarSlots = null;
    _notify();
    load();
  }

  Future<void> _saveAvatar(AvatarSelection selected) async {
    final player = await _api.updateAvatar({
      for (final MapEntry(key: field, value: slot) in _wireSlots.entries)
        field: selected[slot],
    });
    profile = playerProfileFromJson(player);
    _notify();
  }

  /// Saves one slot change. Saved parts missing from the current catalog fall back to the defaults.
  Future<void> selectAvatarAsset(String slot, String assetId) {
    final selection = <String, String?>{
      for (final MapEntry(key: part, value: fallback)
          in defaultAvatarSelection.entries)
        part:
            avatarAssets.any(
              (asset) =>
                  asset.slot == part && asset.id == profile?.avatar[part],
            )
            ? profile!.avatar[part]
            : fallback,
    };
    final next = updatePlayerAvatarSelection(
      selection,
      avatarAssets,
      slot,
      assetId,
    );
    next[AvatarSlot.hair] =
        next[AvatarSlot.hairStyle]; // HAIR is a legacy alias of HAIR_STYLE
    return _saveAvatar(next);
  }

  Future<void> resetAvatar() => _saveAvatar({...defaultAvatarSelection});

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
