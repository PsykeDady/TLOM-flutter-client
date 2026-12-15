/// Shared presentation primitives of the game shell.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../domain/challenge_service.dart';
import '../domain/journey_service.dart';
import '../i18n/messages.dart';
import '../models/models.dart';
import '../state/localization_controller.dart';
import 'theme.dart';

extension TlomContext on BuildContext {
  /// Translation function bound to the current locale; rebuilds the caller when the language changes.
  Translate get t => watch<LocalizationController>().t;
  String get locale => watch<LocalizationController>().locale;

  /// Translation function for event handlers and async code (does not subscribe).
  Translate get tr => read<LocalizationController>().t;
}

/// Feedback line shown at the top of a page after an action.
typedef PageFeedback = ({bool warning, String text});

// ---------- page scaffolding ----------

class GamePage extends StatelessWidget {
  const GamePage({
    super.key,
    this.eyebrow,
    required this.heading,
    this.intro,
    required this.children,
  });

  final String? eyebrow;
  final String heading;
  final String? intro;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final screen = ScreenClass.of(context);
    final (padding, maxWidth) = switch (screen) {
      ScreenClass.mobile => (
        const EdgeInsets.fromLTRB(Space.s4, Space.s4, Space.s4, Space.s5),
        960.0,
      ),
      ScreenClass.tablet => (
        const EdgeInsets.fromLTRB(Space.s6, Space.s5, Space.s6, Space.s6),
        768.0,
      ),
      ScreenClass.desktop => (const EdgeInsets.all(Space.s6), 1312.0),
    };
    return Scrollbar(
      child: SingleChildScrollView(
        primary: true,
        padding:
            padding +
            EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (eyebrow != null) Eyebrow(eyebrow!),
                Semantics(
                  header: true,
                  child: Text(
                    heading,
                    style: TextStyle(
                      fontSize: screen == ScreenClass.mobile ? 24 : 27.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (intro != null)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.s1),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 736),
                        child: Text(
                          intro!,
                          style: const TextStyle(
                            color: TlomColors.muted,
                            fontSize: 14.4,
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: Space.s4),
                ...children,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.s1),
    child: Text(text.toUpperCase(), style: TlomText.eyebrow),
  );
}

class GameCard extends StatelessWidget {
  const GameCard({
    super.key,
    required this.child,
    this.elevated = false,
    this.danger = false,
    this.flat = false,
  });

  final Widget child;
  final bool elevated;
  final bool danger;

  /// Inner panel (task card, join code…): background colour, no drop shadow.
  final bool flat;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(flat ? Space.s3 : Space.s4),
    decoration: BoxDecoration(
      color: flat
          ? TlomColors.background
          : (elevated ? TlomColors.surfaceElevated : TlomColors.surface),
      border: Border.all(color: danger ? TlomColors.danger : TlomColors.border),
      borderRadius: BorderRadius.all(flat ? Radii.sm : Radii.md),
      boxShadow: flat
          ? null
          : const [
              BoxShadow(
                color: Color(0x4D000000),
                blurRadius: 32,
                offset: Offset(0, 12),
              ),
            ],
    ),
    child: child,
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => GameCard(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.s4),
      child: Text(text, textAlign: TextAlign.center, style: TlomText.muted),
    ),
  );
}

/// Vertical stack with the standard card gap.
class Stacked extends StatelessWidget {
  const Stacked({super.key, required this.children, this.gap = Space.s3});
  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: gap,
    children: children,
  );
}

/// CSS `repeat(auto-fill, minmax(min, 1fr))`: one column on phones, as many equal columns as fit from tablets up.
/// Cards of a row share the same height.
class CardGrid extends StatelessWidget {
  const CardGrid({
    super.key,
    required this.children,
    this.wide = false,
    this.gap = Space.s3,
  });

  final List<Widget> children;

  /// Wider minimum on desktop (manual sections, challenge cards).
  final bool wide;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final minWidth = switch (ScreenClass.of(context)) {
      ScreenClass.mobile => double.infinity,
      ScreenClass.tablet => 304.0,
      ScreenClass.desktop => wide ? 384.0 : 336.0,
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = minWidth.isFinite
            ? ((constraints.maxWidth + gap) / (minWidth + gap)).floor().clamp(
                1,
                12,
              )
            : 1;
        if (columns == 1) return Stacked(gap: gap, children: children);
        return Stacked(
          gap: gap,
          children: [
            for (var start = 0; start < children.length; start += columns)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: gap,
                  children: [
                    for (var index = start; index < start + columns; index++)
                      Expanded(
                        child: index < children.length
                            ? children[index]
                            : const SizedBox.shrink(),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class SplitLine extends StatelessWidget {
  const SplitLine({super.key, required this.start, this.end});
  final Widget start;
  final Widget? end;

  @override
  Widget build(BuildContext context) => Row(
    spacing: Space.s3,
    children: [
      Expanded(child: start),
      ?end,
    ],
  );
}

class CardTitle extends StatelessWidget {
  const CardTitle(this.text, {super.key, this.small = false});
  final String text;
  final bool small;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(text, style: small ? TlomText.h4 : TlomText.h3),
  );
}

// ---------- buttons ----------

enum GameButtonVariant { primary, secondary, danger }

class GameButton extends StatelessWidget {
  const GameButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = GameButtonVariant.primary,
    this.compact = false,
    this.icon,
    this.semanticLabel,
  });

  const GameButton.secondary({
    super.key,
    required this.label,
    required this.onPressed,
    this.compact = false,
    this.icon,
    this.semanticLabel,
  }) : variant = GameButtonVariant.secondary;

  const GameButton.danger({
    super.key,
    required this.label,
    required this.onPressed,
    this.compact = false,
    this.icon,
    this.semanticLabel,
  }) : variant = GameButtonVariant.danger;

  final String label;
  final VoidCallback? onPressed;
  final GameButtonVariant variant;
  final bool compact;
  final IconData? icon;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final background = switch (variant) {
      GameButtonVariant.primary => TlomColors.primary,
      GameButtonVariant.danger => TlomColors.danger,
      GameButtonVariant.secondary => Colors.transparent,
    };
    final foreground = variant == GameButtonVariant.secondary
        ? TlomColors.foreground
        : TlomColors.onPrimary;
    final text = Text(
      label,
      textAlign: TextAlign.center,
      semanticsLabel: semanticLabel,
    );
    return Opacity(
      opacity: onPressed == null ? 0.55 : 1,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: Size(0, compact ? 40 : 44),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 6.4 : 12.8,
            vertical: compact ? 6.4 : 8.8,
          ),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          backgroundColor: background,
          disabledBackgroundColor: background,
          foregroundColor: foreground,
          disabledForegroundColor: foreground,
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.all(Radii.sm),
            side: variant == GameButtonVariant.secondary
                ? const BorderSide(color: TlomColors.border)
                : BorderSide.none,
          ),
          textStyle: Theme.of(context).textTheme.bodyMedium!.copyWith(
            fontWeight: FontWeight.w700,
            fontSize: compact ? 12.8 : 16,
          ),
        ),
        child: icon == null
            ? text
            : Row(
                mainAxisSize: MainAxisSize.min,
                spacing: Space.s1,
                children: [
                  Icon(icon, size: 18),
                  Flexible(child: text),
                ],
              ),
      ),
    );
  }
}

/// Square bordered icon button (menu, close).
class IconSquareButton extends StatelessWidget {
  const IconSquareButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 40,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon, size: 20),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        foregroundColor: TlomColors.foreground,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radii.sm),
          side: BorderSide(color: TlomColors.border),
        ),
      ),
    ),
  );
}

/// Equal-width row of compact actions (CSS `.task-actions`).
class TaskActions extends StatelessWidget {
  const TaskActions({super.key, required this.children, this.columns = 3});
  final List<Widget> children;
  final int columns;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.s3),
    child: IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Space.s1,
        children: [
          for (var index = 0; index < columns; index++)
            Expanded(
              child: index < children.length
                  ? children[index]
                  : const SizedBox.shrink(),
            ),
        ],
      ),
    ),
  );
}

/// Segmented choice (CSS `.option-group` / `.unit-switch`).
class OptionGroup<T> extends StatelessWidget {
  const OptionGroup({
    super.key,
    required this.options,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
    this.joined = false,
    this.enabled = true,
  });

  final List<T> options;
  final T selected;
  final String Function(T option) labelOf;
  final ValueChanged<T> onSelected;

  /// One bordered strip of equal segments instead of separate wrapping buttons.
  final bool joined;
  final bool enabled;

  Widget _option(BuildContext context, T option) {
    final active = option == selected;
    return Semantics(
      button: true,
      selected: active,
      child: InkWell(
        onTap: enabled ? () => onSelected(option) : null,
        borderRadius: joined ? null : const BorderRadius.all(Radii.sm),
        child: Container(
          constraints: BoxConstraints(minHeight: joined ? 44 : 40),
          padding: EdgeInsets.symmetric(
            horizontal: joined ? Space.s1 : Space.s3,
            vertical: Space.s2,
          ),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? TlomColors.primary : null,
            border: joined
                ? null
                : Border.all(
                    color: active ? TlomColors.primary : TlomColors.border,
                  ),
            borderRadius: joined ? null : const BorderRadius.all(Radii.sm),
          ),
          child: Text(
            labelOf(option),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: active
                  ? TlomColors.onPrimary
                  : (joined ? TlomColors.muted : TlomColors.foreground),
              fontWeight: active || joined ? FontWeight.w700 : FontWeight.w400,
              fontSize: joined ? 12.8 : 16,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = joined
        ? Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              border: Border.all(color: TlomColors.border),
              borderRadius: const BorderRadius.all(Radii.sm),
            ),
            child: Row(
              children: [
                for (final option in options)
                  Expanded(child: _option(context, option)),
              ],
            ),
          )
        : Wrap(
            spacing: Space.s2,
            runSpacing: Space.s2,
            children: [for (final option in options) _option(context, option)],
          );
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Material(type: MaterialType.transparency, child: content),
    );
  }
}

// ---------- badges, progress, notices ----------

enum BadgeTone { pending, completed, skipped, reminder, free }

class StatusBadge extends StatelessWidget {
  const StatusBadge(this.text, {super.key, required this.tone});
  final String text;
  final BadgeTone tone;

  @override
  Widget build(BuildContext context) {
    final color = switch (tone) {
      BadgeTone.pending => TlomColors.warning,
      BadgeTone.completed || BadgeTone.free => TlomColors.success,
      BadgeTone.skipped => TlomColors.danger,
      BadgeTone.reminder => TlomColors.cyan,
    };
    return _Badge(
      text,
      color: color,
      border: tone == BadgeTone.free ? TlomColors.success : TlomColors.border,
    );
  }
}

class TypeBadge extends StatelessWidget {
  const TypeBadge(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) =>
      _Badge(text, color: TlomColors.primary, background: TlomColors.typeBadge);
}

class RewardBadge extends StatelessWidget {
  const RewardBadge(this.text, {super.key, this.experience = false});
  final String text;
  final bool experience;

  @override
  Widget build(BuildContext context) => _Badge(
    text,
    color: experience ? TlomColors.cyan : TlomColors.warning,
    background: TlomColors.rewardBadge,
  );
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, {required this.color, this.background, this.border});
  final String text;
  final Color color;
  final Color? background;
  final Color? border;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4.8),
    decoration: BoxDecoration(
      color: background,
      border: border == null ? null : Border.all(color: border!),
      borderRadius: const BorderRadius.all(Radii.sm),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: color,
        fontSize: 12.8,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class OccurrenceStatusBadge extends StatelessWidget {
  const OccurrenceStatusBadge(this.occurrence, {super.key});
  final GoalOccurrence occurrence;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    if (occurrence.status == OccurrenceStatus.completed)
      return StatusBadge(t('status.completed'), tone: BadgeTone.completed);
    if (occurrence.status == OccurrenceStatus.skipped)
      return StatusBadge(t('status.skipped'), tone: BadgeTone.skipped);
    if (occurrence.remindAt != null)
      return StatusBadge(t('status.reminder'), tone: BadgeTone.reminder);
    return StatusBadge(t('status.pending'), tone: BadgeTone.pending);
  }
}

class RewardBadges extends StatelessWidget {
  const RewardBadges({
    super.key,
    required this.rewards,
    required this.currencies,
  });
  final List<Reward> rewards;
  final List<Currency> currencies;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final symbols = {
      for (final currency in currencies) currency.id: currency.symbol,
    };
    final visible = rewards
        .where(
          (reward) =>
              reward.type == RewardType.experience ||
              reward.type == RewardType.currency,
        )
        .toList();
    if (visible.isEmpty) return const SizedBox.shrink();
    return Semantics(
      label: t('reward.label'),
      child: Padding(
        padding: const EdgeInsets.only(top: Space.s2),
        child: Wrap(
          spacing: Space.s2,
          runSpacing: Space.s2,
          children: [
            for (final reward in visible)
              reward.type == RewardType.experience
                  ? RewardBadge(
                      t('reward.xp', {'amount': reward.amount}),
                      experience: true,
                    )
                  : RewardBadge(
                      t('reward.currency', {
                        'amount': reward.amount,
                        'symbol':
                            symbols[reward.currencyId] ?? reward.currencyId,
                      }),
                    ),
          ],
        ),
      ),
    );
  }
}

class ProgressDisplay extends StatelessWidget {
  const ProgressDisplay({
    super.key,
    required this.progress,
    required this.label,
  });
  final MissionProgress progress;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.s2,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: progress.ratio.clamp(0, 1).toDouble(),
            minHeight: 10.4,
            backgroundColor: TlomColors.track,
            color: TlomColors.primary,
            semanticsLabel: label,
            semanticsValue: '${progress.percentage}%',
          ),
        ),
        DefaultTextStyle.merge(
          style: const TextStyle(color: TlomColors.muted, fontSize: 13.6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                t('progress.value', {
                  'current': progress.current,
                  'target': progress.target,
                }),
              ),
              Text('${progress.percentage}%'),
            ],
          ),
        ),
      ],
    );
  }
}

class Notice extends StatelessWidget {
  const Notice({super.key, required this.child, this.warning = false});

  Notice.feedback(PageFeedback feedback, {super.key})
    : child = Text(feedback.text),
      warning = feedback.warning;

  final Widget child;
  final bool warning;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      margin: const EdgeInsets.only(bottom: Space.s4),
      padding: const EdgeInsets.all(Space.s4),
      decoration: BoxDecoration(
        color: warning ? TlomColors.noticeWarning : TlomColors.notice,
        border: Border.all(
          color: warning ? TlomColors.warning : TlomColors.success,
        ),
        borderRadius: const BorderRadius.all(Radii.md),
      ),
      child: child,
    ),
  );
}

// ---------- form controls ----------

class LabeledField extends StatelessWidget {
  const LabeledField({super.key, required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Space.s1,
    children: [
      Text(label.toUpperCase(), style: TlomText.eyebrow),
      child,
    ],
  );
}

class GameTextField extends StatelessWidget {
  const GameTextField({
    super.key,
    this.controller,
    this.hint,
    this.onChanged,
    this.onSubmitted,
    this.enabled = true,
    this.numeric = false,
    this.maxLines = 1,
    this.minLines,
    this.surface = false,
    this.search = false,
    this.keyboardType,
    this.autocorrect = true,
  });

  final TextEditingController? controller;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool enabled;

  /// Whole non-negative numbers only.
  final bool numeric;
  final int? maxLines;
  final int? minLines;

  /// Field drawn on the page background (search) rather than inside a card.
  final bool surface;
  final bool search;
  final TextInputType? keyboardType;
  final bool autocorrect;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    enabled: enabled,
    onChanged: onChanged,
    onSubmitted: onSubmitted,
    maxLines: maxLines,
    minLines: minLines,
    autocorrect: autocorrect,
    keyboardType: numeric ? TextInputType.number : keyboardType,
    textInputAction: search ? TextInputAction.search : null,
    inputFormatters: numeric ? [FilteringTextInputFormatter.digitsOnly] : null,
    decoration: InputDecoration(
      hintText: hint,
      fillColor: surface ? TlomColors.surface : null,
      prefixIcon: search
          ? const Icon(Icons.search, size: 20, color: TlomColors.muted)
          : null,
    ),
  );
}

/// Amount + minutes/hours/days selector. The stored value stays seconds; durations are never progress.
class DurationInput extends StatelessWidget {
  const DurationInput({
    super.key,
    this.label,
    required this.amount,
    required this.unit,
    required this.onUnitChanged,
    this.enabled = true,
    this.allowEmpty = false,
  });

  final String? label;
  final TextEditingController amount;
  final String unit;
  final ValueChanged<String> onUnitChanged;
  final bool enabled;
  final bool allowEmpty;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final row = Row(
      spacing: Space.s2,
      children: [
        SizedBox(
          width: 128,
          child: Semantics(
            label: label ?? t('duration.amount'),
            child: GameTextField(
              controller: amount,
              numeric: true,
              enabled: enabled,
              hint: allowEmpty ? t('common.optional') : null,
            ),
          ),
        ),
        Expanded(
          child: Semantics(
            label: t('duration.unit'),
            child: OptionGroup<String>(
              joined: true,
              enabled: enabled,
              options: durationUnits,
              selected: unit,
              labelOf: (option) => t('duration.unit.$option'),
              onSelected: onUnitChanged,
            ),
          ),
        ),
      ],
    );
    return label == null ? row : LabeledField(label: label!, child: row);
  }
}

// ---------- modals ----------

/// Bottom sheet on phones/tablets, centred dialog on desktop (CSS `.modal-layer`). Escape and the scrim dismiss it.
Future<T?> showGameModal<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool dismissible = true,
  double maxWidth = 512,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: const Color(0x99000000),
    transitionDuration: const Duration(milliseconds: 200),
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOut);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.06),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
    pageBuilder: (context, _, _) {
      final desktop = ScreenClass.of(context) == ScreenClass.desktop;
      final media = MediaQuery.of(context);
      return SafeArea(
        bottom: false,
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 150),
          padding:
              EdgeInsets.only(bottom: media.viewInsets.bottom) +
              (desktop ? const EdgeInsets.all(Space.s5) : EdgeInsets.zero),
          child: Align(
            alignment: desktop ? Alignment.center : Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: desktop ? maxWidth : double.infinity,
                maxHeight: (media.size.height - media.viewInsets.bottom) * 0.88,
              ),
              child: Material(
                color: TlomColors.surfaceElevated,
                clipBehavior: Clip.antiAlias,
                elevation: 12,
                shape: RoundedRectangleBorder(
                  side: const BorderSide(color: TlomColors.border),
                  borderRadius: desktop
                      ? const BorderRadius.all(Radii.lg)
                      : const BorderRadius.vertical(top: Radii.lg),
                ),
                child: SingleChildScrollView(
                  padding:
                      const EdgeInsets.all(Space.s4) +
                      EdgeInsets.only(
                        bottom: desktop ? 0 : media.padding.bottom,
                      ),
                  child: SizedBox(
                    width: double.infinity,
                    child: builder(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class ModalHeader extends StatelessWidget {
  const ModalHeader(this.title, {super.key, this.onClose});
  final String title;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.s3),
    child: Row(
      spacing: Space.s3,
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 19.2,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        IconSquareButton(
          icon: Icons.close,
          tooltip: context.t('common.close'),
          onPressed: onClose ?? () => Navigator.of(context).maybePop(),
        ),
      ],
    ),
  );
}

/// Destructive-action confirmation. Resolves to `true` only when the Player confirms.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  String? warning,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final confirmed = await showGameModal<bool>(
    context,
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModalHeader(title),
        if (message != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.s3),
            child: Text(message),
          ),
        if (warning != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.s3),
            child: Text(
              warning,
              style: const TextStyle(
                color: TlomColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: Space.s1),
          child: Row(
            spacing: Space.s2,
            children: [
              Expanded(
                child: GameButton.secondary(
                  label: context.t('common.cancel'),
                  onPressed: () => Navigator.of(context).pop(false),
                ),
              ),
              Expanded(
                child: GameButton(
                  label: confirmLabel,
                  variant: destructive
                      ? GameButtonVariant.danger
                      : GameButtonVariant.primary,
                  onPressed: () => Navigator.of(context).pop(true),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
