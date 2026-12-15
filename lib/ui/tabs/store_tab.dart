import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../domain/journey_service.dart';
import '../../state/goals_controller.dart';
import '../theme.dart';
import '../widgets.dart';

class StoreTab extends StatelessWidget {
  const StoreTab({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final goals = context.watch<GoalsController>();
    final symbols = {
      for (final currency in goals.currencies) currency.id: currency.symbol,
    };
    final itemsById = {for (final item in goals.storeItems) item.id: item};
    final balances = {
      for (final item in goals.walletBalances) item.currency.id: item.balance,
    };
    final outcome = goals.lastPurchase;
    final feedback = switch (outcome) {
      null => null,
      PurchaseOutcome(error: 'INSUFFICIENT_FUNDS') => t('store.insufficient'),
      PurchaseOutcome(error: _?) => t('store.unavailable'),
      PurchaseOutcome(:final purchase) => t('store.purchased', {
        'name': itemsById[purchase?.storeItemId]?.name ?? t('store.item'),
      }),
    };

    return GamePage(
      eyebrow: t('store.eyebrow'),
      heading: t('store.title'),
      intro: t('store.intro'),
      children: [
        if (feedback != null)
          Notice(warning: outcome?.error != null, child: Text(feedback)),
        if (goals.stores.isEmpty) EmptyState(t('store.empty')),
        for (final (index, store) in goals.stores.indexed) ...[
          if (index > 0) const SizedBox(height: Space.s4),
          CardTitle(store.name),
          const SizedBox(height: Space.s3),
          CardGrid(
            children: [
              for (final item in getStoreItems(store, goals.storeItems))
                () {
                  final symbol =
                      symbols[item.price.currencyId] ?? item.price.currencyId;
                  final canAfford =
                      (balances[item.price.currencyId] ?? 0) >=
                      item.price.amount;
                  return GameCard(
                    key: ValueKey(item.id),
                    elevated: true,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: Space.s3,
                      children: [
                        const ArtSlot(
                          child: Icon(
                            Icons.diamond_outlined,
                            color: TlomColors.primary,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: Space.s2,
                            children: [
                              SplitLine(
                                start: CardTitle(item.name, small: true),
                                end: StatusBadge(
                                  canAfford
                                      ? t('store.available')
                                      : t('store.needMore'),
                                  tone: canAfford
                                      ? BadgeTone.completed
                                      : BadgeTone.skipped,
                                ),
                              ),
                              if (item.description.isNotEmpty)
                                Text(item.description, style: TlomText.muted),
                              RewardBadge('${item.price.amount} $symbol'),
                              GameButton(
                                label: t('store.buy'),
                                semanticLabel: t('store.buyAria', {
                                  'name': item.name,
                                  'amount': item.price.amount,
                                  'symbol': symbol,
                                }),
                                onPressed: () =>
                                    goals.purchaseStoreItem(store.id, item.id),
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
      ],
    );
  }
}

/// Framed square placeholder for item / member art (CSS `.art-slot`).
class ArtSlot extends StatelessWidget {
  const ArtSlot({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: 56,
    height: 56,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: TlomColors.surfaceElevated,
      border: Border.all(color: TlomColors.primary, width: 2),
      borderRadius: const BorderRadius.all(Radii.sm),
    ),
    child: DefaultTextStyle.merge(
      style: const TextStyle(color: TlomColors.primary, fontSize: 20),
      child: child,
    ),
  );
}
