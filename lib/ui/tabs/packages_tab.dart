import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../domain/manual_service.dart';
import '../../models/models.dart';
import '../../state/packages_controller.dart';
import '../theme.dart';
import '../widgets.dart';

/// Packages are a free extension of the Store (not a setting): search, install, configure, uninstall.
class PackagesTab extends StatefulWidget {
  const PackagesTab({super.key});

  @override
  State<PackagesTab> createState() => _PackagesTabState();
}

class _PackagesTabState extends State<PackagesTab> {
  String _query = '';
  bool _busy = false;
  PageFeedback? _feedback;

  Future<void> _uninstall(PackageDefinition definition) async {
    final localization = context.tr;
    final packages = context.read<PackagesController>();
    final confirmed = await showConfirmDialog(
      context,
      title: localization('packages.uninstallConfirm', {
        'name': definition.name,
      }),
      message: localization('packages.uninstallHint'),
      warning: localization('packages.uninstallWarning'),
      confirmLabel: localization('packages.uninstallAction'),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    final errors = await packages.uninstallPackage(definition.id);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _feedback = errors.isEmpty
          ? (
              warning: false,
              text: localization('packages.uninstalledNotice', {
                'name': definition.name,
              }),
            )
          : (warning: true, text: _friendlyError(localization, errors.first));
    });
  }

  static String _friendlyError(
    String Function(String, [Map<String, Object?>]) t,
    String code,
  ) {
    for (final key in ['packages.error.$code', 'api.error.$code']) {
      final text = t(key);
      if (text != key) return text;
    }
    return code;
  }

  Future<void> _install(PackageDefinition definition) async {
    final localization = context.tr;
    final packages = context.read<PackagesController>();
    if (definition.parameters.isNotEmpty) {
      await showGameModal<void>(
        context,
        builder: (_) => PackageConfigurationForm(definition: definition),
      );
      return;
    }
    setState(() => _busy = true);
    final errors = await packages.installPackage(definition.id);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _feedback = errors.isEmpty
          ? null
          : (warning: true, text: _friendlyError(localization, errors.first));
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final packages = context.watch<PackagesController>();
    final needle = normalizeSearchText(_query);
    final visible = needle.isEmpty
        ? packages.catalog
        : packages.catalog
              .where(
                (item) =>
                    normalizeSearchText('${item.name} ${item.description}')
                        .contains(needle),
              )
              .toList();

    return GamePage(
      eyebrow: t('packages.eyebrow'),
      heading: t('packages.title'),
      intro: t('packages.intro'),
      children: [
        if (_feedback != null) Notice.feedback(_feedback!),
        LabeledField(
          label: t('packages.searchLabel'),
          child: GameTextField(
            hint: t('packages.searchPlaceholder'),
            surface: true,
            search: true,
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        const SizedBox(height: Space.s4),
        if (visible.isEmpty) EmptyState(t('packages.empty')),
        CardGrid(
          children: [
            for (final definition in visible)
              () {
                final installation = packages.installationOf(definition);
                return GameCard(
                  key: ValueKey(definition.id),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: Space.s2,
                    children: [
                      SplitLine(
                        start: CardTitle(definition.name),
                        end: StatusBadge(
                          t('packages.free'),
                          tone: BadgeTone.free,
                        ),
                      ),
                      if (definition.description.isNotEmpty)
                        Text(definition.description, style: TlomText.muted),
                      if (installation != null) ...[
                        Text(
                          t('packages.installed'),
                          style: const TextStyle(
                            color: TlomColors.success,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        for (final parameter in definition.parameters)
                          Container(
                            padding: const EdgeInsets.only(top: Space.s2),
                            decoration: const BoxDecoration(
                              border: Border(
                                top: BorderSide(color: TlomColors.border),
                              ),
                            ),
                            child: DefaultTextStyle.merge(
                              style: const TextStyle(fontSize: 13.6),
                              child: SplitLine(
                                start: Text(parameter.label),
                                end: Text(
                                  '${installation.configuration[parameter.id] ?? ''}',
                                  style: TlomText.strong,
                                ),
                              ),
                            ),
                          ),
                        TaskActions(
                          children: [
                            GameButton.secondary(
                              label: t('packages.uninstall'),
                              compact: true,
                              onPressed: _busy
                                  ? null
                                  : () => _uninstall(definition),
                            ),
                          ],
                        ),
                      ] else
                        GameButton(
                          label: definition.parameters.isNotEmpty
                              ? t('packages.configure')
                              : t('packages.install'),
                          onPressed: _busy ? null : () => _install(definition),
                        ),
                    ],
                  ),
                );
              }(),
          ],
        ),
      ],
    );
  }
}

/// Install-time configuration: only the parameters the Package explicitly exposes (never free object editing).
class PackageConfigurationForm extends StatefulWidget {
  const PackageConfigurationForm({super.key, required this.definition});
  final PackageDefinition definition;

  @override
  State<PackageConfigurationForm> createState() =>
      _PackageConfigurationFormState();
}

class _PackageConfigurationFormState extends State<PackageConfigurationForm> {
  late final Map<String, TextEditingController> _values = {
    for (final parameter in widget.definition.parameters)
      parameter.id: TextEditingController(
        text: parameter.defaultValue?.toString() ?? '',
      ),
  };
  bool _busy = false;
  bool _invalid = false;

  @override
  void dispose() {
    for (final controller in _values.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final values = <String, int>{};
    for (final parameter in widget.definition.parameters) {
      final value = int.tryParse(_values[parameter.id]!.text.trim());
      final outOfRange =
          value == null ||
          (parameter.min != null && value < parameter.min!) ||
          (parameter.max != null && value > parameter.max!);
      if (outOfRange) {
        setState(() => _invalid = true);
        return;
      }
      values[parameter.id] = value;
    }
    final packages = context.read<PackagesController>();
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    final errors = await packages.installPackage(widget.definition.id, values);
    if (!mounted) return;
    if (errors.isEmpty) {
      navigator.pop();
    } else {
      setState(() {
        _busy = false;
        _invalid = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.s3,
      children: [
        ModalHeader('${t('packages.configure')} · ${widget.definition.name}'),
        for (final parameter in widget.definition.parameters)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Space.s1,
            children: [
              Text(parameter.label, style: TlomText.strong),
              if (parameter.description != null)
                Text(
                  parameter.description!,
                  style: TlomText.muted.copyWith(fontSize: 14.4),
                ),
              GameTextField(
                controller: _values[parameter.id],
                numeric: true,
                enabled: !_busy,
                hint: parameter.min != null && parameter.max != null
                    ? '${parameter.min} – ${parameter.max}'
                    : null,
              ),
            ],
          ),
        if (_invalid)
          Text(
            t('packages.configurationInvalid'),
            style: const TextStyle(
              color: TlomColors.warning,
              fontWeight: FontWeight.w700,
            ),
          ),
        Row(
          spacing: Space.s2,
          children: [
            Expanded(
              child: GameButton.secondary(
                label: t('common.cancel'),
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
              ),
            ),
            Expanded(
              child: GameButton(
                label: t('packages.install'),
                onPressed: _busy ? null : _submit,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
