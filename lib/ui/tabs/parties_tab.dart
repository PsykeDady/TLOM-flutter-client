import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../api/tlom_api.dart';
import '../../domain/datetime_service.dart';
import '../../i18n/messages.dart';
import '../../models/models.dart';
import '../../state/goals_controller.dart';
import '../theme.dart';
import '../widgets.dart';
import 'store_tab.dart';

const _errorKeys = {
  'INVALID_JOIN_CODE': 'party.error.invalidJoinCode',
  'PARTY_NOT_FOUND': 'party.error.notFound',
  'INVALID_PARTY_REQUEST': 'party.error.invalidParty',
  'INVALID_CAMPAIGN_REQUEST': 'party.error.invalidCampaign',
  'PARTY_CAMPAIGN_NOT_FOUND': 'party.error.campaignNotFound',
  'INVALID_MISSION_REQUEST': 'party.error.invalidMission',
  'PARTY_OCCURRENCE_NOT_FOUND': 'party.error.occurrenceNotFound',
  'INVALID_PURCHASE_REQUEST': 'party.error.invalidPurchase',
  'STORE_NOT_FOUND': 'party.error.storeNotFound',
  'STORE_ITEM_NOT_FOUND': 'party.error.itemNotFound',
  'STORE_ITEM_NOT_IN_STORE': 'party.error.itemNotSold',
  'INSUFFICIENT_FUNDS': 'party.error.insufficientFunds',
  ApiException.networkError: 'api.error.NETWORK_ERROR',
};

List<Json> _maps(Object? value) => value is List
    ? value
          .whereType<Map>()
          .map((item) => item.cast<String, dynamic>())
          .toList()
    : const [];

/// Party: cooperative groups with their own shared Campaigns and a Party-only economy
/// Nothing here ever credits or debits the Personal wallet.
class PartiesTab extends StatefulWidget {
  const PartiesTab({super.key});

  @override
  State<PartiesTab> createState() => _PartiesTabState();
}

class _PartiesTabState extends State<PartiesTab> {
  final _createName = TextEditingController();
  final _joinCode = TextEditingController();
  final _campaignName = TextEditingController();
  final _missionName = TextEditingController();
  final _missionGoals = TextEditingController();
  final _missionReward = TextEditingController(text: '5');

  List<Json> _parties = const [];
  Json? _details;
  String? _selectedPartyId;
  List<Json> _campaigns = const [];
  String? _selectedCampaignId;
  Json? _campaignDetails;
  Json? _partyWallet;
  Json? _partyStore;
  PageFeedback? _feedback;
  bool _busy = false;

  late final TlomApi _api = context.read<TlomApi>();
  late Translate _t;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    for (final controller in [
      _createName,
      _joinCode,
      _campaignName,
      _missionName,
      _missionGoals,
      _missionReward,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _set(VoidCallback change) {
    if (mounted) setState(change);
  }

  void _ok(String key, [Map<String, Object?> values = const {}]) =>
      _set(() => _feedback = (warning: false, text: _t(key, values)));

  void _fail(Object error) {
    final code = errorCode(error);
    final key = _errorKeys[code];
    _set(() => _feedback = (warning: true, text: key != null ? _t(key) : code));
  }

  /// Runs a mutation with the busy flag and uniform error feedback.
  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      _fail(error);
    } finally {
      _set(() => _busy = false);
    }
  }

  Future<void> _refresh() async {
    try {
      final parties = await _api.myParties();
      _set(() => _parties = parties);
    } catch (error) {
      _fail(error);
    }
  }

  Future<void> _loadCampaigns(String partyId) async {
    try {
      final campaigns = await _api.partyCampaigns(partyId);
      _set(() => _campaigns = campaigns);
    } catch (error) {
      _set(() => _campaigns = const []);
      _fail(error);
    }
  }

  Future<void> _loadEconomy(String partyId) async {
    try {
      final (wallet, store) = await (
        _api.partyWallet(partyId),
        _api.partyStores(partyId),
      ).wait;
      _set(() {
        _partyWallet = wallet;
        _partyStore = store;
      });
    } catch (error) {
      _set(() => _partyWallet = _partyStore = null);
      _fail(
        error is ParallelWaitError
            ? (error.errors as (Object?, Object?)).$1 ??
                  (error.errors as (Object?, Object?)).$2 ??
                  error
            : error,
      );
    }
  }

  Future<void> _openParty(String partyId) async {
    setState(() {
      _selectedPartyId = partyId;
      _details = null;
      _campaigns = const [];
      _selectedCampaignId = null;
      _campaignDetails = null;
      _partyWallet = null;
      _partyStore = null;
    });
    try {
      final details = await _api.partyDetails(partyId);
      _set(() => _details = details);
    } catch (error) {
      _fail(error);
    }
    await _loadCampaigns(partyId);
    await _loadEconomy(partyId);
  }

  Future<void> _openCampaign(String campaignId) async {
    setState(() {
      _selectedCampaignId = campaignId;
      _campaignDetails = null;
    });
    _missionName.clear();
    _missionGoals.clear();
    try {
      final details = await _api.partyCampaignDetails(
        _selectedPartyId!,
        campaignId,
      );
      _set(() => _campaignDetails = details);
    } catch (error) {
      _fail(error);
    }
  }

  /// Shared tail of create/join: show the Party the Player just entered.
  Future<void> _enter(Json party, String feedbackKey) async {
    _ok(feedbackKey);
    await _refresh();
    _set(() {
      _selectedPartyId = party['id'] as String?;
      _details = party;
      _selectedCampaignId = null;
      _campaignDetails = null;
    });
    final partyId = party['id'] as String;
    await _loadCampaigns(partyId);
    await _loadEconomy(partyId);
  }

  Future<void> _createParty() async {
    final name = _createName.text.trim();
    if (name.isEmpty) return;
    await _run(() async {
      final created = await _api.createParty(name);
      _createName.clear();
      await _enter(created, 'party.feedback.created');
    });
  }

  Future<void> _joinParty() async {
    final code = _joinCode.text.trim();
    if (code.isEmpty) return;
    await _run(() async {
      final joined = await _api.joinParty(code);
      _joinCode.clear();
      await _enter(joined, 'party.feedback.joined');
    });
  }

  Future<void> _createCampaign() async {
    final name = _campaignName.text.trim();
    final partyId = _selectedPartyId;
    if (name.isEmpty || partyId == null) return;
    await _run(() async {
      await _api.createPartyCampaign(partyId, name);
      _campaignName.clear();
      _set(() {
        _selectedCampaignId = null;
        _campaignDetails = null;
      });
      _ok('party.feedback.campaignCreated');
      await _loadCampaigns(partyId);
    });
  }

  Future<void> _createMission() async {
    final name = _missionName.text.trim();
    final partyId = _selectedPartyId;
    final campaignId = _selectedCampaignId;
    if (name.isEmpty || partyId == null || campaignId == null) return;
    final reward = int.tryParse(_missionReward.text.trim()) ?? 0;
    final goals = [
      for (final line in _missionGoals.text.split('\n'))
        if (line.trim().isNotEmpty)
          <String, dynamic>{
            'name': line.trim(),
            'rewardAmount': reward > 0 ? reward : 0,
          },
    ];
    if (goals.isEmpty) return;
    await _run(() async {
      final result = await _api.createPartyMission(
        partyId,
        campaignId,
        name,
        goals,
      );
      _missionName.clear();
      _missionGoals.clear();
      _set(() => _campaignDetails = result);
      _ok('party.feedback.missionAdded');
    });
  }

  Future<void> _completeOccurrence(String occurrenceId) async {
    final partyId = _selectedPartyId;
    final campaignId = _selectedCampaignId;
    if (partyId == null || campaignId == null) return;
    await _run(() async {
      final result = await _api.completePartyOccurrence(
        partyId,
        campaignId,
        occurrenceId,
      );
      _set(() => _campaignDetails = result);
      final wallet = await _api.partyWallet(partyId);
      _set(() => _partyWallet = wallet);
      _ok('party.feedback.occurrenceCompleted');
    });
  }

  Future<void> _purchase(String storeId, Json item) async {
    final partyId = _selectedPartyId;
    if (partyId == null) return;
    await _run(() async {
      final result = await _api.purchasePartyItem(
        partyId,
        storeId,
        item['id'] as String,
        createRequestId('party-purchase'),
      );
      _set(
        () => _partyWallet =
            (result['wallet'] as Map?)?.cast<String, dynamic>() ?? _partyWallet,
      );
      _ok('party.feedback.purchased', {'name': item['name']});
    });
  }

  // ---------- presentation ----------

  Widget _listItem({
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
    required bool last,
  }) => Semantics(
    button: true,
    selected: selected,
    child: InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: Space.s3),
        decoration: BoxDecoration(
          border: last
              ? null
              : const Border(bottom: BorderSide(color: TlomColors.border)),
        ),
        child: Row(
          spacing: Space.s3,
          children: [
            Expanded(
              child: Text(
                title,
                style: TlomText.strong.copyWith(
                  color: selected ? TlomColors.primary : null,
                ),
              ),
            ),
            Flexible(
              child: Text(
                subtitle,
                style: TlomText.muted,
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  /// Text field + action on one line; the action wraps below on narrow widths.
  Widget _form(List<Widget> fields, Widget action) => Wrap(
    spacing: Space.s2,
    runSpacing: Space.s2,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (final field in fields)
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 192, maxWidth: 420),
          child: field,
        ),
      action,
    ],
  );

  Widget _section(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(top: Space.s4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.s2,
      children: [CardTitle(title, small: true), ...children],
    ),
  );

  Widget _member(Json member, String locale, {required bool last}) {
    final name = (member['displayName'] ?? '').toString();
    return Container(
      padding: const EdgeInsets.symmetric(vertical: Space.s2),
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(bottom: BorderSide(color: TlomColors.border)),
      ),
      child: Row(
        spacing: Space.s3,
        children: [
          ArtSlot(
            child: Text(
              name.isEmpty ? '?' : name.characters.first.toUpperCase(),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$name${member['isCreator'] == true ? _t('party.creatorSuffix') : ''}',
                  style: TlomText.strong,
                ),
                Text(
                  _t('party.joined', {
                    'date':
                        formatDateOnly(member['joinedAt'], locale) ??
                        _t('common.unknownDate'),
                  }),
                  style: TlomText.mutedSmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _wallet() {
    final wallet = _partyWallet;
    if (wallet == null)
      return Text(_t('party.walletUnavailable'), style: TlomText.muted);
    final count = wallet['ledgerEntryCount'] is num
        ? (wallet['ledgerEntryCount'] as num).toInt()
        : 0;
    return GameCard(
      flat: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Space.s2,
        children: [
          for (final balance in _maps(wallet['balances']))
            SplitLine(
              start: Text('${balance['name']}', style: TlomText.strong),
              end: Text('${balance['symbol']} ${balance['balance']}'),
            ),
          Text(
            _t('party.walletShared', {
              'count': count,
              'detail': count == 1
                  ? _t('party.ledgerEntryOne')
                  : _t('party.ledgerEntryOther', {'count': count}),
            }),
            style: TlomText.mutedSmall,
          ),
        ],
      ),
    );
  }

  List<Widget> _store() {
    final catalog = _partyStore;
    if (catalog == null)
      return [Text(_t('party.storeUnavailable'), style: TlomText.muted)];
    final itemsById = {
      for (final item in _maps(catalog['storeItems'])) item['id']: item,
    };
    final rows = [
      for (final store in _maps(catalog['stores']))
        for (final itemId in store['itemIds'] as List? ?? const [])
          if (itemsById[itemId] case final item?) (store: store, item: item),
    ];
    return [
      for (final (index, (:store, :item)) in rows.indexed)
        Container(
          padding: const EdgeInsets.symmetric(vertical: Space.s3),
          decoration: BoxDecoration(
            border: index == rows.length - 1
                ? null
                : const Border(bottom: BorderSide(color: TlomColors.border)),
          ),
          child: Row(
            spacing: Space.s3,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: Space.s1,
                  children: [
                    Text('${item['name']}', style: TlomText.strong),
                    if ((item['description'] ?? '').toString().isNotEmpty)
                      Text(
                        '${item['description']}',
                        style: TlomText.muted.copyWith(fontSize: 13.6),
                      ),
                  ],
                ),
              ),
              Text(
                _t('party.price', {
                  'amount': (item['price'] as Map?)?['amount'],
                }),
                style: TlomText.muted,
              ),
              GameButton.secondary(
                label: _t('party.buy'),
                onPressed: _busy
                    ? null
                    : () => _purchase(store['id'] as String, item),
              ),
            ],
          ),
        ),
    ];
  }

  Widget _goal(Json goal) {
    final occurrences = _maps(goal['occurrences']);
    final pending = occurrences
        .where((occurrence) => occurrence['status'] == OccurrenceStatus.pending)
        .firstOrNull;
    final completed =
        occurrences.firstOrNull?['status'] == OccurrenceStatus.completed;
    final reward = goal['rewardAmount'] is num
        ? (goal['rewardAmount'] as num).toInt()
        : 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.s2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Space.s1,
        children: [
          SplitLine(
            start: Text('${goal['name']}', style: TlomText.strong),
            end: StatusBadge(
              completed
                  ? _t('party.occurrence.completed')
                  : _t('party.occurrence.ready'),
              tone: completed ? BadgeTone.completed : BadgeTone.pending,
            ),
          ),
          if ((goal['description'] ?? '').toString().isNotEmpty)
            Text('${goal['description']}', style: TlomText.muted),
          if (reward > 0)
            Text(_t('party.worth', {'amount': reward}), style: TlomText.muted),
          if (pending != null)
            GameButton.secondary(
              label: _t('common.complete'),
              onPressed: _busy
                  ? null
                  : () => _completeOccurrence(pending['id'] as String),
            ),
        ],
      ),
    );
  }

  Widget _campaign() {
    final details = _campaignDetails;
    final missions = _maps(details?['missions']);
    return Padding(
      padding: const EdgeInsets.only(top: Space.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Space.s2,
        children: [
          SplitLine(
            start: CardTitle(
              details == null ? _t('party.campaign') : '${details['name']}',
              small: true,
            ),
            end: details == null ? null : TypeBadge(_t('party.shared')),
          ),
          if (details != null && missions.isEmpty)
            Text(_t('party.noMissions'), style: TlomText.muted),
          for (final mission in missions)
            Container(
              margin: const EdgeInsets.only(top: Space.s1),
              padding: const EdgeInsets.only(left: Space.s3),
              decoration: const BoxDecoration(
                border: Border(
                  left: BorderSide(color: TlomColors.border, width: 2),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${mission['name']}',
                    style: const TextStyle(
                      fontSize: 14.4,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  for (final goal in _maps(mission['goals'])) _goal(goal),
                ],
              ),
            ),
          GameTextField(
            controller: _missionName,
            hint: _t('party.missionNamePlaceholder'),
          ),
          GameTextField(
            controller: _missionGoals,
            hint: _t('party.goalNamesPlaceholder'),
            minLines: 3,
            maxLines: 6,
          ),
          LabeledField(
            label: _t('party.rewardLabel'),
            child: GameTextField(
              controller: _missionReward,
              numeric: true,
              hint: _t('party.rewardPlaceholder'),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: GameButton.secondary(
              label: _t('party.addMission'),
              onPressed: _busy ? null : _createMission,
            ),
          ),
        ],
      ),
    );
  }

  Widget _selectedParty(String locale) {
    final details = _details;
    final members = _maps(details?['members']);
    final creator = details?['isCreator'] == true;
    return GameCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SplitLine(
            start: CardTitle(
              details == null ? _t('party.detailsTitle') : '${details['name']}',
            ),
            end: details == null
                ? null
                : TypeBadge(
                    creator ? _t('party.createdByYou') : _t('party.member'),
                  ),
          ),
          if (details != null) ...[
            const SizedBox(height: Space.s3),
            GameCard(
              flat: true,
              child: Row(
                spacing: Space.s2,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: Space.s1,
                      children: [
                        Text(_t('party.joinCode'), style: TlomText.muted),
                        SelectableText(
                          '${details['joinCode']}',
                          style: const TextStyle(
                            color: TlomColors.cyan,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconSquareButton(
                    icon: Icons.copy,
                    tooltip: MaterialLocalizations.of(context).copyButtonLabel,
                    onPressed: () => Clipboard.setData(
                      ClipboardData(text: '${details['joinCode']}'),
                    ),
                  ),
                ],
              ),
            ),
            _section(_t('party.members'), [
              Column(
                children: [
                  for (final (index, member) in members.indexed)
                    _member(member, locale, last: index == members.length - 1),
                ],
              ),
            ]),
          ],
          _section(_t('party.wallet'), [_wallet()]),
          _section(_t('party.store'), _store()),
          _section(_t('party.campaigns'), [
            _form(
              [
                GameTextField(
                  controller: _campaignName,
                  hint: _t('party.campaignNamePlaceholder'),
                ),
              ],
              GameButton.secondary(
                label: _t('party.newCampaign'),
                onPressed: _busy ? null : _createCampaign,
              ),
            ),
            if (_campaigns.isEmpty)
              Text(_t('party.noCampaigns'), style: TlomText.muted)
            else
              for (final (index, campaign) in _campaigns.indexed)
                _listItem(
                  title: '${campaign['name']}',
                  subtitle: campaign['isCreator'] == true
                      ? _t('party.createdByYou')
                      : _t('party.shared'),
                  selected: campaign['id'] == _selectedCampaignId,
                  onTap: () => _openCampaign(campaign['id'] as String),
                  last: index == _campaigns.length - 1,
                ),
          ]),
          if (_selectedCampaignId != null) _campaign(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _t = context.t;
    final locale = context.locale;
    String memberCount(Object? count) => count == 1
        ? t('party.memberCountOne')
        : t('party.memberCountOther', {'count': count});

    return GamePage(
      eyebrow: t('party.eyebrow'),
      heading: t('party.title'),
      intro: t('party.intro'),
      children: [
        if (_feedback != null) Notice.feedback(_feedback!),
        Stacked(
          children: [
            GameCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CardTitle(t('party.yourParties')),
                  if (_parties.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: Space.s2),
                      child: Text(t('party.noParties'), style: TlomText.muted),
                    )
                  else
                    for (final (index, party) in _parties.indexed)
                      _listItem(
                        title: '${party['name']}',
                        subtitle:
                            '${party['isCreator'] == true ? t('party.createdByYou') : t('party.member')} · '
                            '${memberCount(party['memberCount'])}',
                        selected: party['id'] == _selectedPartyId,
                        onTap: () => _openParty(party['id'] as String),
                        last: index == _parties.length - 1,
                      ),
                ],
              ),
            ),
            GameCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Space.s3,
                children: [
                  CardTitle(t('party.createTitle')),
                  _form(
                    [
                      GameTextField(
                        controller: _createName,
                        hint: t('party.namePlaceholder'),
                      ),
                    ],
                    GameButton(
                      label: t('party.createAction'),
                      onPressed: _busy ? null : _createParty,
                    ),
                  ),
                ],
              ),
            ),
            GameCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Space.s3,
                children: [
                  CardTitle(t('party.joinTitle')),
                  _form(
                    [
                      GameTextField(
                        controller: _joinCode,
                        hint: t('party.joinCodePlaceholder'),
                        autocorrect: false,
                      ),
                    ],
                    GameButton.secondary(
                      label: t('party.joinAction'),
                      onPressed: _busy ? null : _joinParty,
                    ),
                  ),
                ],
              ),
            ),
            if (_selectedPartyId != null) _selectedParty(locale),
          ],
        ),
      ],
    );
  }
}
