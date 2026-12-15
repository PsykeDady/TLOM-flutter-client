import 'package:flutter_test/flutter_test.dart';
import 'package:tlom_client/domain/avatar_service.dart';
import 'package:tlom_client/domain/challenge_service.dart';
import 'package:tlom_client/domain/datetime_service.dart';
import 'package:tlom_client/domain/journey_service.dart';
import 'package:tlom_client/domain/manual_service.dart';
import 'package:tlom_client/models/models.dart';

String t(String key, [Map<String, Object?> values = const {}]) =>
    '$key:${values['count']}';

void main() {
  group('challenge service', () {
    test('elapsed time is derived from startedAt and never negative', () {
      final now = DateTime.utc(2026, 1, 2, 12);
      expect(elapsedSeconds('2026-01-02T11:59:00Z', now), 60);
      expect(elapsedSeconds(DateTime.utc(2026, 1, 1, 12), now), secondsPerDay);
      expect(elapsedSeconds('2026-01-03T00:00:00Z', now), 0);
      expect(elapsedSeconds('not a date', now), 0);
      expect(elapsedSeconds(null, now), 0);
    });

    test('record is beaten only by a strictly longer run', () {
      expect(isRecordBeaten(11, 10), isTrue);
      expect(isRecordBeaten(10, 10), isFalse);
      expect(isRecordBeaten(1, null), isTrue);
    });

    test('checkpoint view: configured / reached / claimable / awarded', () {
      final none = checkpointView(currentRunSeconds: 500);
      expect(
        [none.configured, none.reached, none.claimable],
        [false, false, false],
      );

      final pending = checkpointView(
        currentRunSeconds: 50,
        checkpointSeconds: 100,
        checkpointRewardXp: 20,
      );
      expect(
        [pending.configured, pending.reached, pending.claimable],
        [true, false, false],
      );

      final claimable = checkpointView(
        currentRunSeconds: 100,
        checkpointSeconds: 100,
        checkpointRewardXp: 20,
      );
      expect(
        [claimable.reached, claimable.claimable, claimable.rewardXp],
        [true, true, 20],
      );

      final awarded = checkpointView(
        currentRunSeconds: 200,
        checkpointSeconds: 100,
        checkpointRewardXp: 20,
        checkpointAwarded: true,
      );
      expect([awarded.claimable, awarded.awarded], [false, true]);

      expect(
        checkpointView(
          currentRunSeconds: 200,
          checkpointSeconds: 100,
          checkpointRewardXp: 0,
        ).claimable,
        isFalse,
      );
    });

    test('durationToSeconds accepts positive whole amounts only', () {
      expect(durationToSeconds('2', 'days'), 2 * secondsPerDay);
      expect(durationToSeconds('3', 'hours'), 10800);
      expect(durationToSeconds(' 15 ', 'minutes'), 900);
      expect(durationToSeconds('2.9', 'minutes'), 120);
      expect(durationToSeconds(1), secondsPerDay);
      for (final invalid in ['', '0', '-1', 'abc', '0.5']) {
        expect(durationToSeconds(invalid, 'days'), isNull, reason: invalid);
      }
      expect(durationToSeconds('1', 'weeks'), isNull);
    });

    test('splitDuration picks the largest exactly-dividing unit', () {
      expect(splitDuration(2 * secondsPerDay), (amount: 2, unit: 'days'));
      expect(splitDuration(7200), (amount: 2, unit: 'hours'));
      expect(splitDuration(5400), (amount: 90, unit: 'minutes'));
      expect(splitDuration(20), (amount: 1, unit: 'minutes'));
      expect(splitDuration(0), (amount: 0, unit: 'minutes'));
      expect(splitDuration(null), (amount: 0, unit: 'minutes'));
    });

    test('durationText uses the largest whole unit', () {
      expect(durationText(3 * secondsPerDay + 5, t), 'duration.days:3');
      expect(durationText(7300, t), 'duration.hours:2');
      expect(durationText(125, t), 'duration.minutes:2');
      expect(durationText(59, t), 'duration.seconds:59');
      expect(durationText(null, t), 'duration.seconds:0');
    });
  });

  group('goal service', () {
    const goals = [
      Goal(
        id: 'g1',
        name: 'Walk',
        goalType: GoalType.routines,
        rewards: [
          Reward(
            id: 'r1',
            type: RewardType.currency,
            currencyId: 'hc',
            amount: 2,
          ),
          Reward(id: 'r2', type: RewardType.experience, amount: 10),
        ],
      ),
      Goal(id: 'g2', name: 'Plan', goalType: GoalType.oneshots),
    ];
    const occurrences = [
      GoalOccurrence(id: 'o1', goalId: 'g1'),
      GoalOccurrence(id: 'o2', goalId: 'g2'),
      GoalOccurrence(id: 'o3', goalId: 'missing'),
    ];

    test('occurrence items join goals, filter by type and drop orphans', () {
      expect(
        getGoalOccurrenceItems(
          goals,
          occurrences,
        ).map((item) => item.occurrence.id),
        ['o1', 'o2'],
      );
      expect(
        getGoalOccurrenceItems(
          goals,
          occurrences,
          GoalType.oneshots,
        ).map((item) => item.goal.id),
        ['g2'],
      );
    });

    test('actionable occurrences exclude resolved and future reminders', () {
      final now = DateTime(2026, 1, 1, 12);
      final list = [
        occurrences[0].copyWith(remindAt: now.add(const Duration(hours: 1))),
        occurrences[1].copyWith(
          remindAt: now.subtract(const Duration(hours: 1)),
        ),
      ];
      expect(
        getActionableGoalOccurrences(
          goals,
          list,
          now,
        ).map((item) => item.occurrence.id),
        ['o2'],
      );
    });

    test('completing is idempotent and reports the goal rewards', () {
      final first = completeGoalOccurrence(goals, occurrences, 'o1');
      expect(first.completion?.goalName, 'Walk');
      expect(first.completion?.experience, 10);
      expect(first.occurrences.first.status, OccurrenceStatus.completed);
      final second = completeGoalOccurrence(goals, first.occurrences, 'o1');
      expect(second.completion, isNull);
      expect(identical(second.occurrences, first.occurrences), isTrue);
      expect(
        completeGoalOccurrence(goals, occurrences, 'o3').completion,
        isNull,
      );
    });

    test('skip and postpone only touch pending occurrences', () {
      final skipped = skipGoalOccurrence(occurrences, 'o1');
      expect(skipped.occurrences.first.status, OccurrenceStatus.skipped);
      expect(
        skipGoalOccurrence(skipped.occurrences, 'o1').skippedOccurrence,
        isNull,
      );
      final remindAt = DateTime(2026, 5, 1);
      expect(
        postponeGoalOccurrence(
          occurrences,
          'o2',
          remindAt,
        ).postponedOccurrence?.remindAt,
        remindAt,
      );
      expect(
        postponeGoalOccurrence(
          skipped.occurrences,
          'o1',
          remindAt,
        ).postponedOccurrence,
        isNull,
      );
    });

    test(
      'ledger is the source of truth: rewards are credited once per source key',
      () {
        final completion = completeGoalOccurrence(
          goals,
          occurrences,
          'o1',
        ).completion;
        final first = accountGoalOccurrenceRewards(
          const [],
          completion,
          DateTime(2026),
        );
        expect(first.createdEntries.map((entry) => entry.sourceKey), [
          'GOAL_OCCURRENCE:o1:r1',
        ]);
        final second = accountGoalOccurrenceRewards(
          first.ledgerEntries,
          completion,
          DateTime(2026),
        );
        expect(second.createdEntries, isEmpty);
        expect(getWalletBalance(second.ledgerEntries, 'hc'), 2);
        expect(
          accountGoalOccurrenceRewards(
            const [],
            null,
            DateTime(2026),
          ).ledgerEntries,
          isEmpty,
        );
      },
    );

    test('wallet split separates coins from experience', () {
      const balances = [
        WalletBalance(
          currency: Currency(
            id: xpCurrencyId,
            name: 'Experience',
            symbol: 'XP',
          ),
          balance: 40,
        ),
        WalletBalance(
          currency: Currency(id: 'hc', name: 'Healthy Coin', symbol: 'HC'),
          balance: 3,
        ),
      ];
      final split = splitWalletBalances(balances);
      expect(split.experienceBalance, 40);
      expect(split.coins.map((item) => item.currency.id), ['hc']);
      expect(splitWalletBalances(const []).experienceBalance, 0);
    });
  });

  group('mission service', () {
    const goals = [
      Goal(
        id: 'a',
        name: 'A',
        goalType: GoalType.oneshots,
        rewards: [
          Reward(id: 'a-xp', type: RewardType.experience, amount: 10),
          Reward(
            id: 'a-c',
            type: RewardType.currency,
            currencyId: 'st',
            amount: 1,
          ),
        ],
      ),
      Goal(
        id: 'b',
        name: 'B',
        goalType: GoalType.oneshots,
        rewards: [
          Reward(
            id: 'b-c',
            type: RewardType.currency,
            currencyId: 'st',
            amount: 2,
          ),
        ],
      ),
      Goal(id: 'r', name: 'R', goalType: GoalType.routines),
    ];
    const mission = Mission(
      id: 'm',
      name: 'M',
      goalIds: ['a', 'b', 'r', 'gone'],
      progressStrategy: MissionProgressStrategy.activityCompletion,
    );

    test('activity completion counts completed one-shot goals only', () {
      final progress = getMissionProgress(mission, goals, const [
        GoalOccurrence(
          id: '1',
          goalId: 'a',
          status: OccurrenceStatus.completed,
        ),
        GoalOccurrence(id: '2', goalId: 'b'),
        GoalOccurrence(
          id: '3',
          goalId: 'r',
          status: OccurrenceStatus.completed,
        ),
      ]);
      expect(
        [
          progress.current,
          progress.target,
          progress.percentage,
          progress.completed,
        ],
        [1, 2, 50, false],
      );
    });

    test('manual progress is bounded and safe', () {
      MissionProgress manual(num current, num target) => getMissionProgress(
        Mission(
          id: 'x',
          name: 'X',
          progress: MissionManualProgress(current: current, target: target),
        ),
        const [],
        const [],
      );
      expect(manual(7, 5).current, 5);
      expect(manual(7, 5).completed, isTrue);
      expect(manual(-1, 5).current, 0);
      expect(manual(3, 0).percentage, 0);
      expect(manual(3, 0).completed, isFalse);
    });

    test('supporting goals keep mission order and skip unknown ids', () {
      expect(getMissionSupportingGoals(mission, goals).map((goal) => goal.id), [
        'a',
        'b',
        'r',
      ]);
    });

    test('reward badges aggregate experience first, then currencies', () {
      final badges = getMissionRewardBadges(mission, goals);
      expect(
        badges.map((reward) => (reward.type, reward.currencyId, reward.amount)),
        [(RewardType.experience, null, 10), (RewardType.currency, 'st', 3)],
      );
    });

    test('campaign missions and store items resolve by id', () {
      const campaign = Campaign(id: 'c', name: 'C', missionIds: ['m']);
      expect(
        getCampaignMissions(campaign, const [
          mission,
          Mission(id: 'other', name: 'O'),
        ]).single.id,
        'm',
      );
      const store = Store(id: 's', name: 'S', itemIds: ['i1']);
      const items = [
        StoreItem(
          id: 'i1',
          name: 'Pizza',
          price: Price(currencyId: 'hc', amount: 1),
        ),
        StoreItem(
          id: 'i2',
          name: 'Other',
          price: Price(currencyId: 'hc', amount: 1),
        ),
      ];
      expect(getStoreItems(store, items).single.name, 'Pizza');
    });
  });

  group('avatar service', () {
    const assets = [
      AvatarAsset(id: 'skin-medium', slot: AvatarSlot.skin),
      AvatarAsset(id: 'top-farmer', slot: AvatarSlot.top),
      AvatarAsset(id: 'top-mage', slot: AvatarSlot.top),
      AvatarAsset(id: 'lower-farmer', slot: AvatarSlot.lower),
      AvatarAsset(id: 'hair-short', slot: AvatarSlot.hairStyle),
      AvatarAsset(
        id: 'hair-brown',
        slot: AvatarSlot.hairColor,
        color: '#70462f',
      ),
      AvatarAsset(id: 'hat-none', slot: AvatarSlot.hat),
      AvatarAsset(id: 'hat-mage', slot: AvatarSlot.hat),
    ];
    const base = <String, String?>{
      AvatarSlot.skin: 'skin-medium',
      AvatarSlot.top: 'top-farmer',
      AvatarSlot.lower: 'lower-farmer',
      AvatarSlot.hairStyle: 'hair-short',
      AvatarSlot.hairColor: 'hair-brown',
      AvatarSlot.hat: 'hat-none',
    };

    test('layers follow the render order', () {
      expect(getAvatarLayers(base, assets).map((asset) => asset.id), [
        'skin-medium',
        'top-farmer',
        'lower-farmer',
        'hair-brown',
        'hair-short',
        'hat-none',
      ]);
      expect(getAvatarLayers(null, assets), isEmpty);
    });

    test('robes hide the lower outfit and hats hide scalp hair', () {
      final robe = getAvatarLayers({
        ...base,
        AvatarSlot.top: 'top-mage',
      }, assets).map((asset) => asset.id);
      expect(robe, isNot(contains('lower-farmer')));
      final hat = getAvatarLayers({
        ...base,
        AvatarSlot.hat: 'hat-mage',
      }, assets).map((asset) => asset.id);
      expect(hat, isNot(contains('hair-short')));
      expect(hat, contains('hat-mage'));
    });

    test('selection only accepts an asset of the same slot', () {
      expect(
        updatePlayerAvatarSelection(
          base,
          assets,
          AvatarSlot.top,
          'top-mage',
        )[AvatarSlot.top],
        'top-mage',
      );
      expect(
        identical(
          updatePlayerAvatarSelection(base, assets, AvatarSlot.top, 'hat-mage'),
          base,
        ),
        isTrue,
      );
      expect(
        identical(
          updatePlayerAvatarSelection(base, assets, AvatarSlot.top, 'unknown'),
          base,
        ),
        isTrue,
      );
    });

    test('conformity ignores legacy HAIR/BODY and flags missing assets', () {
      expect(
        isAvatarSelectionConforming(base, assets),
        isFalse,
      ); // eyes, face hair, shoes, weapon are not in this catalog
      final full = [
        ...assets,
        for (final entry in defaultAvatarSelection.entries)
          AvatarAsset(id: entry.value!, slot: entry.key),
      ];
      expect(
        isAvatarSelectionConforming({
          ...defaultAvatarSelection,
          AvatarSlot.hair: 'gone',
          AvatarSlot.body: null,
        }, full),
        isTrue,
      );
      expect(
        isAvatarSelectionConforming({
          ...defaultAvatarSelection,
          AvatarSlot.eyes: 'eyes-removed',
        }, full),
        isFalse,
      );
    });
  });

  group('manual service', () {
    final sections = <Json>[
      {
        'id': 'start',
        'title': {'it': 'Per iniziare', 'en': 'Getting started'},
        'entries': [
          {
            'id': 'loop',
            'title': {'it': 'Il ciclo', 'en': 'The loop'},
            'body': {'it': 'Scopri un\'attività', 'en': 'Discover an activity'},
          },
          {
            'id': 'menu',
            'title': {'it': 'Il menù', 'en': 'The menu'},
            'body': {'en': 'Open the side menu'},
          },
        ],
      },
      {
        'id': 'store',
        'title': {'en': 'Store'},
        'entries': [
          {
            'id': 'buy',
            'title': {'en': 'Buying'},
            'body': {'en': 'Spend coins'},
          },
        ],
      },
    ];

    test('normalization is accent and case insensitive', () {
      expect(normalizeSearchText('  Attività   PIÙ  '), 'attivita piu');
      expect(normalizeSearchText(null), '');
    });

    test('search matches every token, falls back to English and drops empty sections', () {
      expect(searchManual(sections, '', 'it'), same(sections));
      final accent = searchManual(sections, 'ATTIVITA', 'it');
      expect(accent.single['id'], 'start');
      expect(manualEntries(accent.single).single['id'], 'loop');
      expect(
        manualEntries(searchManual(sections, 'side menu', 'it').single)
            .single['id'],
        'menu',
      );
      expect(searchManual(sections, 'store coins').single['id'], 'store');
      expect(searchManual(sections, 'dragon'), isEmpty);
      expect(countManualEntries(sections), 3);
    });
  });

  group('datetime service', () {
    test('invalid values format to null, never to a placeholder string', () {
      expect(formatDateTime(null), isNull);
      expect(formatDateTime(''), isNull);
      expect(formatDateTime('nope'), isNull);
      expect(formatDateOnly(null), isNull);
      expect(toDate('2026-03-04T05:06:07Z'), DateTime.utc(2026, 3, 4, 5, 6, 7));
    });

    test('next quarter hour is always in the future', () {
      expect(
        nextQuarterHour(DateTime(2026, 1, 1, 10, 0, 30)),
        DateTime(2026, 1, 1, 10, 15),
      );
      expect(
        nextQuarterHour(DateTime(2026, 1, 1, 10, 14)),
        DateTime(2026, 1, 1, 10, 15),
      );
      expect(
        nextQuarterHour(DateTime(2026, 1, 1, 10, 15)),
        DateTime(2026, 1, 1, 10, 30),
      );
      expect(
        nextQuarterHour(DateTime(2026, 1, 1, 23, 50)),
        DateTime(2026, 1, 2),
      );
    });
  });
}
