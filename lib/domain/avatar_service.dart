import '../models/models.dart';

const AvatarSelection defaultAvatarSelection = {
  AvatarSlot.body: 'body-farmer',
  AvatarSlot.eyes: 'eyes-brown',
  AvatarSlot.top: 'top-farmer',
  AvatarSlot.hair: 'hair-short',
  AvatarSlot.hairStyle: 'hair-short',
  AvatarSlot.faceHair: 'face-clean',
  AvatarSlot.hairColor: 'hair-brown',
  AvatarSlot.skin: 'skin-medium',
  AvatarSlot.hat: 'hat-none',
  AvatarSlot.lower: 'lower-farmer',
  AvatarSlot.shoes: 'shoes-brown',
  AvatarSlot.weapon: 'weapon-none',
};

/// Robes hide the lower outfit (the selection is retained, only not rendered/editable).
bool coversLowerOutfit(AvatarSelection? avatar) =>
    const ['top-apprentice', 'top-mage'].contains(avatar?[AvatarSlot.top]);

/// Ordered layers to paint: render order by slot, hats hide scalp hair, robes hide the lower outfit.
List<AvatarAsset> getAvatarLayers(
  AvatarSelection? avatar,
  List<AvatarAsset> avatarAssets,
) {
  final selected = avatar ?? const {};
  final assetsById = {for (final asset in avatarAssets) asset.id: asset};
  final hat = assetsById[selected[AvatarSlot.hat]];
  final wearsHat = hat?.slot == AvatarSlot.hat && hat?.id != 'hat-none';
  return [
    for (final slot in avatarRenderOrder)
      if (!(slot == AvatarSlot.lower && coversLowerOutfit(avatar)) &&
          !(wearsHat &&
              (slot == AvatarSlot.hair || slot == AvatarSlot.hairStyle)))
        if (assetsById[selected[slot]] case final asset?
            when asset.slot == slot)
          asset,
  ];
}

AvatarSelection updatePlayerAvatarSelection(
  AvatarSelection avatar,
  List<AvatarAsset> avatarAssets,
  String slot,
  String assetId,
) {
  final asset = avatarAssets.where((item) => item.id == assetId).firstOrNull;
  if (!avatarRenderOrder.contains(slot) || asset == null || asset.slot != slot)
    return avatar;
  return {...avatar, slot: assetId};
}

/// False when a saved slot points to an asset the current catalog no longer offers.
bool isAvatarSelectionConforming(
  AvatarSelection? avatar,
  List<AvatarAsset> avatarAssets,
) {
  final assetsById = {for (final asset in avatarAssets) asset.id: asset};
  return defaultAvatarSelection.keys.every((slot) {
    if (slot == AvatarSlot.hair || slot == AvatarSlot.body) return true;
    final assetId = avatar?[slot];
    return assetId != null && assetsById[assetId]?.slot == slot;
  });
}
