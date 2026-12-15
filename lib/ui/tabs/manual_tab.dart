import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../domain/manual_service.dart';
import '../../models/models.dart';
import '../theme.dart';
import '../widgets.dart';

/// Bilingual manual content, loaded from the canonical `assets/manual.json`.
final Future<List<Json>> _manualSections = rootBundle
    .loadString('assets/manual.json')
    .then(
      (source) => (jsonDecode(source) as List)
          .whereType<Map>()
          .map((section) => section.cast<String, dynamic>())
          .toList(),
    );

class ManualTab extends StatefulWidget {
  const ManualTab({super.key});

  @override
  State<ManualTab> createState() => _ManualTabState();
}

class _ManualTabState extends State<ManualTab> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final locale = context.locale;
    return FutureBuilder(
      future: _manualSections,
      builder: (context, snapshot) {
        final all = snapshot.data ?? const <Json>[];
        final sections = searchManual(all, _query, locale);
        return GamePage(
          eyebrow: t('manual.eyebrow'),
          heading: t('manual.title'),
          intro: t('manual.intro', {'count': countManualEntries(all)}),
          children: [
            LabeledField(
              label: t('manual.searchLabel'),
              child: GameTextField(
                hint: t('manual.searchPlaceholder'),
                surface: true,
                search: true,
                onChanged: (value) => setState(() => _query = value),
              ),
            ),
            const SizedBox(height: Space.s4),
            if (sections.isEmpty && snapshot.hasData)
              EmptyState(t('manual.empty')),
            CardGrid(
              wide: true,
              children: [
                for (final section in sections)
                  () {
                    final entries = manualEntries(section);
                    return GameCard(
                      key: ValueKey(section['id']),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              localized(section['title'], locale),
                              style: const TextStyle(
                                color: TlomColors.primary,
                                fontSize: 16.8,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          for (final (index, entry) in entries.indexed)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                vertical: Space.s2,
                              ),
                              decoration: BoxDecoration(
                                border: index == entries.length - 1
                                    ? null
                                    : const Border(
                                        bottom: BorderSide(
                                          color: TlomColors.border,
                                        ),
                                      ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: Space.s1,
                                children: [
                                  Text(
                                    localized(entry['title'], locale),
                                    style: const TextStyle(
                                      fontSize: 15.2,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    localized(entry['body'], locale),
                                    style: const TextStyle(
                                      color: TlomColors.muted,
                                      fontSize: 14,
                                      height: 1.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    );
                  }(),
              ],
            ),
          ],
        );
      },
    );
  }
}
