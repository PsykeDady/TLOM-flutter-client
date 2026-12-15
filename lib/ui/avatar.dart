import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';

import '../api/tlom_api.dart';
import '../domain/avatar_service.dart';
import '../models/models.dart';
import '../state/player_controller.dart';
import 'theme.dart';
import 'widgets.dart';

enum AvatarVariant {
  topbar(38.4),
  compact(51.2),
  profile(112),
  editor(null);

  const AvatarVariant(this.width);

  /// Fixed width in logical pixels; `null` fills the available width. Height follows the 4:5 sprite.
  final double? width;
}

Color? _parseColor(String? hex) {
  if (hex == null || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(hex)) return null;
  return Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));
}

/// Shows the gripping hand in front of a held staff. Coordinates follow the 32×40 sprite.
class _GripClipper extends CustomClipper<Rect> {
  const _GripClipper();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
    size.width * 0.1875,
    size.height * 0.725,
    size.width * 0.25,
    size.height * 0.775,
  );

  @override
  bool shouldReclip(_GripClipper oldClipper) => false;
}

/// One avatar SVG layer, optionally tinted (hair style / facial hair masks take the hair colour).
class AvatarLayer extends StatelessWidget {
  const AvatarLayer(this.asset, {super.key, this.tint});
  final AvatarAsset asset;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final filter = tint == null
        ? null
        : ColorFilter.mode(tint!, BlendMode.srcIn);
    final svg = asset.svg;
    if (svg != null && svg.isNotEmpty)
      return SvgPicture.string(svg, fit: BoxFit.contain, colorFilter: filter);
    final url = asset.url;
    if (url == null) return const SizedBox.shrink();
    return SvgPicture.network(
      url,
      fit: BoxFit.contain,
      colorFilter: filter,
      headers: context.read<TlomApi>().authHeaders(),
      placeholderBuilder: (_) => const SizedBox.shrink(),
    );
  }
}

/// Layered pixel-art avatar.
class PlayerAvatar extends StatelessWidget {
  const PlayerAvatar({
    super.key,
    required this.avatar,
    required this.assets,
    required this.label,
    this.variant = AvatarVariant.compact,
  });

  final AvatarSelection? avatar;
  final List<AvatarAsset> assets;
  final String label;
  final AvatarVariant variant;

  @override
  Widget build(BuildContext context) {
    final layers = getAvatarLayers(avatar, assets);
    final hairColor = _parseColor(
      layers
          .where((layer) => layer.slot == AvatarSlot.hairColor)
          .firstOrNull
          ?.color,
    );
    final skin = layers
        .where((layer) => layer.slot == AvatarSlot.skin)
        .firstOrNull;
    final holdsStaff = layers.any(
      (layer) => layer.slot == AvatarSlot.weapon && layer.id == 'weapon-staff',
    );

    final content = layers.isEmpty
        ? FittedBox(
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Text('?', style: TlomText.muted.copyWith(fontSize: 32)),
            ),
          )
        : Stack(
            fit: StackFit.expand,
            children: [
              for (final layer in layers)
                if (layer.slot != AvatarSlot.hairColor)
                  AvatarLayer(
                    layer,
                    key: ValueKey(layer.id),
                    tint:
                        layer.slot == AvatarSlot.hairStyle ||
                            layer.slot == AvatarSlot.faceHair
                        ? hairColor
                        : null,
                  ),
              if (skin != null && holdsStaff)
                ClipRect(
                  clipper: const _GripClipper(),
                  child: AvatarLayer(skin),
                ),
            ],
          );

    return Semantics(
      image: true,
      label: layers.isEmpty ? '$label, appearance unavailable' : label,
      child: ExcludeSemantics(
        child: SizedBox(
          width: variant.width,
          child: AspectRatio(
            aspectRatio: 4 / 5,
            child: Container(
              clipBehavior: Clip.antiAlias,
              foregroundDecoration: BoxDecoration(
                border: Border.all(color: TlomColors.primary, width: 2),
                borderRadius: const BorderRadius.all(Radii.sm),
              ),
              decoration: const BoxDecoration(
                color: TlomColors.surfaceElevated,
                borderRadius: BorderRadius.all(Radii.sm),
              ),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showAvatarEditor(BuildContext context) => showDialog<void>(
  context: context,
  barrierColor: const Color(0xBA10111B),
  builder: (_) => const AvatarEditorDialog(),
);

/// Avatar editor: persistent preview, independently scrolling
/// controls, one save per selection, explicit reset.
class AvatarEditorDialog extends StatefulWidget {
  const AvatarEditorDialog({super.key});

  @override
  State<AvatarEditorDialog> createState() => _AvatarEditorDialogState();
}

class _AvatarEditorDialogState extends State<AvatarEditorDialog> {
  bool _confirmReset = false;
  bool _busy = false;
  String? _errorKey;

  void _close() {
    if (_busy) return;
    if (_confirmReset) {
      setState(() => _confirmReset = false);
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _save(Future<void> Function() change, String errorKey) async {
    setState(() {
      _busy = true;
      _errorKey = null;
    });
    try {
      await change();
      if (mounted) setState(() => _confirmReset = false);
    } catch (_) {
      if (mounted) setState(() => _errorKey = errorKey);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final player = context.watch<PlayerController>();
    final ready = player.avatarReady;
    final avatar = player.profile?.avatar;
    final lowerCovered = coversLowerOutfit(avatar);
    final needsReset =
        ready && !isAvatarSelectionConforming(avatar, player.avatarAssets);
    final size = MediaQuery.sizeOf(context);
    final sideBySide =
        (size.width >= 640 && size.height >= 400) ||
        (size.width > size.height && size.height < 400);

    final preview = Container(
      color: TlomColors.background,
      padding: const EdgeInsets.all(Space.s3),
      alignment: Alignment.center,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: sideBySide ? 192 : 104),
        child: PlayerAvatar(
          avatar: avatar,
          assets: player.avatarAssets,
          label: t('settings.avatarPreview'),
          variant: AvatarVariant.editor,
        ),
      ),
    );

    final Widget controls;
    if (player.avatarLoadFailed) {
      controls = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Space.s3,
        children: [
          Text(t('settings.avatarLoadError')),
          GameButton.secondary(
            label: t('settings.avatarRetry'),
            onPressed: player.reloadAvatarEditor,
          ),
        ],
      );
    } else if (!ready) {
      controls = Text(t('settings.avatarLoading'));
    } else if (_confirmReset) {
      controls = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Space.s3,
        children: [
          CardTitle(t('settings.avatarResetConfirm')),
          Text(t('settings.avatarResetWarning')),
          Wrap(
            spacing: Space.s2,
            runSpacing: Space.s2,
            children: [
              GameButton.secondary(
                label: t('common.cancel'),
                onPressed: _busy
                    ? null
                    : () => setState(() => _confirmReset = false),
              ),
              GameButton.danger(
                label: t('settings.avatarResetAction'),
                onPressed: _busy
                    ? null
                    : () => _save(
                        player.resetAvatar,
                        'settings.avatarResetError',
                      ),
              ),
            ],
          ),
        ],
      );
    } else {
      final slots = player.avatarSlots!
          .where((slot) => slot.id != AvatarSlot.body)
          .toList();
      controls = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (needsReset)
            Notice(warning: true, child: Text(t('settings.avatarResetHint'))),
          for (final (index, slot) in slots.indexed)
            Container(
              padding: const EdgeInsets.symmetric(vertical: Space.s3),
              decoration: BoxDecoration(
                border: index == slots.length - 1
                    ? null
                    : const Border(
                        bottom: BorderSide(color: TlomColors.border),
                      ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Space.s2,
                children: [
                  CardTitle(t(slot.label), small: true),
                  if (slot.id == AvatarSlot.lower && lowerCovered)
                    Text(
                      t('settings.avatarLowerCovered'),
                      style: TlomText.muted,
                    ),
                  Wrap(
                    spacing: Space.s2,
                    runSpacing: Space.s2,
                    children: [
                      for (final asset in player.avatarAssets.where(
                        (asset) => asset.slot == slot.id,
                      ))
                        _AvatarChoice(
                          asset: asset,
                          label: t(asset.label),
                          selected: avatar?[slot.id] == asset.id,
                          onTap:
                              _busy ||
                                  (slot.id == AvatarSlot.lower && lowerCovered)
                              ? null
                              : () => _save(
                                  () => player.selectAvatarAsset(
                                    slot.id,
                                    asset.id,
                                  ),
                                  'settings.avatarSaveError',
                                ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      );
    }

    final scrollingControls = Scrollbar(
      child: SingleChildScrollView(
        primary: true,
        padding: const EdgeInsets.symmetric(
          horizontal: Space.s4,
          vertical: Space.s3,
        ),
        child: controls,
      ),
    );

    return PopScope(
      canPop: !_busy && !_confirmReset,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Dialog(
        backgroundColor: TlomColors.surface,
        insetPadding: const EdgeInsets.all(Space.s3),
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          side: BorderSide(color: TlomColors.border),
          borderRadius: BorderRadius.all(Radii.lg),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 896, maxHeight: 736),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.s4,
                  vertical: Space.s3,
                ),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: TlomColors.border)),
                ),
                child: Row(
                  spacing: Space.s3,
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          t('settings.avatarEdit'),
                          style: const TextStyle(
                            fontSize: 21.6,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    IconSquareButton(
                      icon: Icons.close,
                      tooltip: t('common.close'),
                      onPressed: _busy ? null : _close,
                    ),
                  ],
                ),
              ),
              if (_busy) _EditorStatus(t('settings.avatarSaving')),
              if (_errorKey != null)
                _EditorStatus(t(_errorKey!), warning: true),
              Expanded(
                child: sideBySide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 3, child: preview),
                          const VerticalDivider(
                            width: 1,
                            color: TlomColors.border,
                          ),
                          Expanded(flex: 7, child: scrollingControls),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          preview,
                          Expanded(child: scrollingControls),
                        ],
                      ),
              ),
              if (ready)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Space.s4,
                    vertical: Space.s3,
                  ),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: TlomColors.border)),
                  ),
                  alignment: AlignmentDirectional.centerEnd,
                  child: GameButton.secondary(
                    label: t('settings.avatarResetAction'),
                    onPressed: _busy || _confirmReset
                        ? null
                        : () => setState(() {
                            _errorKey = null;
                            _confirmReset = true;
                          }),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditorStatus extends StatelessWidget {
  const _EditorStatus(this.text, {this.warning = false});
  final String text;
  final bool warning;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.s4,
        vertical: Space.s2,
      ),
      decoration: BoxDecoration(
        color: warning ? TlomColors.noticeWarning : null,
        border: const Border(bottom: BorderSide(color: TlomColors.border)),
      ),
      child: Text(text),
    ),
  );
}

class _AvatarChoice extends StatelessWidget {
  const _AvatarChoice({
    required this.asset,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final AvatarAsset asset;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null ? 0.55 : 1,
    child: Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: TlomColors.background,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radii.sm),
          side: BorderSide(
            color: selected ? TlomColors.cyan : TlomColors.border,
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 92,
            child: Padding(
              padding: const EdgeInsets.all(Space.s2),
              child: Column(
                spacing: Space.s1,
                children: [
                  SizedBox(width: 32, height: 40, child: AvatarLayer(asset)),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13.6, height: 1.2),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
