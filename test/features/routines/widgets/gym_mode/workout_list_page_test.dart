/*
 * This file is part of wger Workout Manager <https://github.com/wger-project>.
 * Copyright (c)  2026 wger Team
 *
 * wger Workout Manager is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Affero General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Affero General Public License for more details.
 *
 * You should have received a copy of the GNU Affero General Public License
 * along with this program.  If not, see <http://www.gnu.org/licenses/>.
 */

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:wger/core/consts.dart';
import 'package:wger/core/shared_preferences.dart';
import 'package:wger/features/exercises/models/translation.dart';
import 'package:wger/features/exercises/providers/exercise_repository.dart';
import 'package:wger/features/exercises/providers/exercises_notifier.dart';
import 'package:wger/features/measurements/providers/body_weight_provider.dart';
import 'package:wger/features/routines/bodyweight_load.dart';
import 'package:wger/features/routines/models/log.dart';
import 'package:wger/features/routines/models/overload_option.dart';
import 'package:wger/features/routines/models/page_progress.dart';
import 'package:wger/features/routines/models/repetition_unit.dart';
import 'package:wger/features/routines/models/weight_profile.dart';
import 'package:wger/features/routines/providers/gym_state_notifier.dart';
import 'package:wger/features/routines/providers/weight_profiles_notifier.dart';
import 'package:wger/features/routines/providers/workout_logs_repository.dart';
import 'package:wger/features/routines/widgets/gym_mode/workout_list_page.dart';
import 'package:wger/l10n/generated/app_localizations.dart';
import 'package:wger/l10n/localizations_delegates.dart';

import '../../../../../test_data/exercises.dart';
import '../../../../../test_data/routines.dart' as testdata;
import 'workout_list_page_test.mocks.dart';

/// Captures what a tapped link would open, without opening anything
class _FakeUrlLauncher extends Fake with MockPlatformInterfaceMixin implements UrlLauncherPlatform {
  String? launchedUrl;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launchedUrl = url;
    return true;
  }
}

@GenerateMocks([WorkoutLogRepository, ExerciseRepository])
void main() {
  var bodyWeights = <BodyWeightReading>[];
  late ProviderContainer container;
  late MockWorkoutLogRepository logRepo;
  late List<Log> added;

  // The first exercise is planned with 3 × 3 at 100 kg, see the test routine
  late List<String> firstExerciseRows;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    added = [];
    logRepo = MockWorkoutLogRepository();
    when(logRepo.getLatestLogByExercise(any)).thenAnswer((_) async => null);
    // Nothing trained before, nothing to compare the muscle groups with
    when(
      logRepo.getSessionsBefore(
        before: anyNamed('before'),
        excludeRoutineId: anyNamed('excludeRoutineId'),
        excludeSince: anyNamed('excludeSince'),
      ),
    ).thenAnswer((_) async => []);
    final exerciseRepo = MockExerciseRepository();
    when(
      exerciseRepo.watchAllDrift(),
    ).thenAnswer((_) => Stream.value(ExerciseState(getTestExercises())));
    when(
      logRepo.getDistinctWeightsByExercise(any, weightUnitId: anyNamed('weightUnitId')),
    ).thenAnswer((_) async => []);
    when(logRepo.addLocalDrift(any, dayId: anyNamed('dayId'))).thenAnswer((invocation) async {
      added.add((invocation.positionalArguments[0] as Log)..id = 'log-${added.length + 1}');
    });
    // Last time: two sets of 3 at 100 kg for the first exercise, nothing else
    when(
      logRepo.getLastSessionLogsByExercise(
        any,
        before: anyNamed('before'),
        routineId: anyNamed('routineId'),
      ),
    ).thenAnswer(
      (invocation) async => invocation.positionalArguments[0] == 1
          ? [
              for (var i = 0; i < 2; i++)
                Log(exerciseId: 1, repetitions: 3, weight: 100)
                  ..weightUnit = testdata.testWeightUnit1,
            ]
          : [],
    );

    bodyWeights = [];
    container = ProviderContainer.test(
      overrides: [
        workoutLogRepositoryProvider.overrideWithValue(logRepo),
        exerciseRepositoryProvider.overrideWithValue(exerciseRepo),
        // Unknown bodyweight unless a test sets readings
        bodyWeightsKgProvider.overrideWith((ref) async => bodyWeights),
      ],
    );

    // The shared fixture uses one slot entry for everything, give the second
    // slot its own so the exercises get their own blocks
    final routine = testdata.getTestRoutine();
    for (final day in routine.dayDataGym) {
      for (final config in day.slots.skip(1).expand((slot) => slot.setConfigs)) {
        config.slotEntryId = 2;
      }
    }
    final notifier = container.read(gymStateProvider.notifier)
      ..initData(routine, routine.days.first.id!, 1)
      ..calculatePages();
    firstExerciseRows = notifier.state.logPagesBySlotEntry.first.map((p) => p.key).toList();
  });

  Future<void> pumpList(WidgetTester tester, {Size size = const Size(1080, 4000)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                final controller = PageController();
                return PageView(
                  controller: controller,
                  children: [WorkoutListPage(controller), const Text('session page')],
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String row, String column) => find.byKey(ValueKey('$row-$column'));

  String textOf(WidgetTester tester, String row, String column) =>
      tester.widget<TextField>(field(row, column)).controller!.text;

  bool isGreen(WidgetTester tester, String row, String column) =>
      tester.widget<TextField>(field(row, column)).decoration!.fillColor != Colors.transparent;

  testWidgets('pre-fills the smallest overload and marks what beats last time', (tester) async {
    await pumpList(tester);
    final [first, second, third] = firstExerciseRows;

    expect(find.textContaining('600 kg'), findsNothing, reason: 'No volume sum');
    expect(find.textContaining('Last time'), findsNothing);
    expect(find.byKey(ValueKey('$first-previous')), findsOneWidget);
    expect(find.text('100 × 3'), findsNWidgets(2));

    // One more repetition on the first set
    expect((textOf(tester, first, 'weight'), textOf(tester, first, 'reps')), ('100', '4'));
    expect((textOf(tester, second, 'weight'), textOf(tester, second, 'reps')), ('100', '3'));
    expect(isGreen(tester, first, 'reps'), isTrue);
    expect(isGreen(tester, first, 'weight'), isFalse);
    expect(isGreen(tester, second, 'reps'), isFalse);
    expect(isGreen(tester, second, 'weight'), isFalse);

    // Not done last time: new, so all of it counts
    expect(tester.widget<Text>(find.byKey(ValueKey('$third-previous'))).data, '–');
    expect(isGreen(tester, third, 'weight'), isTrue);
    expect(isGreen(tester, third, 'reps'), isTrue);
  });

  testWidgets('entered values come back when the page is built again', (tester) async {
    await pumpList(tester);
    final second = firstExerciseRows[1];

    await tester.enterText(field(second, 'reps'), '7');
    await tester.enterText(field(second, 'weight'), '97.5');
    await tester.pumpWidget(const SizedBox());
    await pumpList(tester);

    expect((textOf(tester, second, 'weight'), textOf(tester, second, 'reps')), ('97.5', '7'));
    expect(container.read(gymStateProvider).rowDrafts[second], (weight: 97.5, repetitions: 7));
  });

  testWidgets('shows the planned sets and repetitions above the options', (tester) async {
    final firstBlock = container.read(gymStateProvider).logPagesBySlotEntry.first;
    final slotEntryId = firstBlock.first.setConfigData!.slotEntryId;
    await pumpList(tester);

    // Planned 3 repetitions, no maximum
    Text range() => tester.widget<Text>(find.byKey(ValueKey('rep-range-$slotEntryId')));
    expect(range().data, '3 sets of 3 reps');

    for (final page in firstBlock) {
      page.setConfigData!.maxRepetitions = 5;
    }
    await tester.pumpWidget(const SizedBox());
    await pumpList(tester);
    expect(range().data, '3 sets of 3–5 reps');
    expect(
      tester.getTopLeft(find.byKey(ValueKey('rep-range-$slotEntryId'))).dy,
      lessThan(tester.getTopLeft(find.text('As before').first).dy),
    );
  });

  testWidgets('a heavier weight typed in turns its cell green', (tester) async {
    await pumpList(tester);
    final second = firstExerciseRows[1];

    await tester.enterText(field(second, 'weight'), '102.5');
    await tester.pump();

    expect(isGreen(tester, second, 'weight'), isTrue);
    expect(isGreen(tester, second, 'reps'), isFalse);
  });

  testWidgets('"as before" copies last time, the sets beyond it repeat its last one', (
    tester,
  ) async {
    // Unlike the plan (3 × 100 kg): 5 × 95 kg, then 4 × 95 kg
    when(
      logRepo.getLastSessionLogsByExercise(
        1,
        before: anyNamed('before'),
        routineId: anyNamed('routineId'),
      ),
    ).thenAnswer(
      (_) async => [
        for (final reps in [5, 4])
          Log(exerciseId: 1, repetitions: reps, weight: 95)..weightUnit = testdata.testWeightUnit1,
      ],
    );
    await pumpList(tester);
    final [first, second, third] = firstExerciseRows;

    await tester.tap(find.text('As before').first);
    await tester.pumpAndSettle();

    expect((textOf(tester, first, 'weight'), textOf(tester, first, 'reps')), ('95', '5'));
    expect((textOf(tester, second, 'weight'), textOf(tester, second, 'reps')), ('95', '4'));
    expect((textOf(tester, third, 'weight'), textOf(tester, third, 'reps')), ('95', '4'));
    expect(isGreen(tester, first, 'reps'), isFalse);
    expect(isGreen(tester, second, 'weight'), isFalse);
    expect(find.text('As planned'), findsNothing);
  });

  testWidgets('shows every planned set although last time had fewer', (tester) async {
    await pumpList(tester);

    // Planned 3, done 2 last time
    expect(firstExerciseRows, hasLength(3));
    for (final row in firstExerciseRows) {
      expect(find.byKey(ValueKey('$row-done')), findsOneWidget);
    }
  });

  testWidgets('no repetitions-needed line for a heavier option', (tester) async {
    await _setWeights(container, 1, [110]);
    await pumpList(tester);

    await tester.tap(find.text('110 kg'));
    await tester.pumpAndSettle();

    expect(textOf(tester, firstExerciseRows.first, 'weight'), '110');
    expect(find.textContaining('repetitions in total'), findsNothing);
  });

  testWidgets('checking a set logs the values of its row and starts the rest', (tester) async {
    await pumpList(tester);
    final first = firstExerciseRows.first;
    expect(find.byKey(const ValueKey('rest-bar')), findsNothing);

    await tester.enterText(field(first, 'reps'), '5');
    await tester.tap(find.byKey(ValueKey('$first-done')));
    await tester.pumpAndSettle();

    expect(added.single.repetitions, 5);
    expect(added.single.weight, 100);
    expect(container.read(gymStateProvider).progressOf(first).done, isTrue);
    expect(find.byKey(const ValueKey('rest-bar')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('rest-bar-skip')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('rest-bar')), findsNothing);
  });

  group('checking a set closes the keyboard, no other field takes over', () {
    bool anyFieldFocused(WidgetTester tester) =>
        tester.widgetList<EditableText>(find.byType(EditableText)).any((e) => e.focusNode.hasFocus);

    testWidgets('a planned set', (tester) async {
      await pumpList(tester);
      final [first, second, ...] = firstExerciseRows;
      // Focused before, the field focus would return to
      await tester.showKeyboard(field(second, 'weight'));
      await tester.enterText(field(first, 'reps'), '5');

      await tester.tap(find.byKey(ValueKey('$first-done')));
      await tester.pumpAndSettle();

      expect(container.read(gymStateProvider).progressOf(first).done, isTrue);
      expect(anyFieldFocused(tester), isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('a set added with "add set", whose row is replaced', (tester) async {
      await pumpList(tester);
      final first = firstExerciseRows.first;
      final slotEntryId = container
          .read(gymStateProvider)
          .logPagesBySlotEntry
          .first
          .first
          .setConfigData!
          .slotEntryId;
      await tester.tap(find.byKey(ValueKey('add-set-$slotEntryId')));
      await tester.pumpAndSettle();
      final row = 'pending:$slotEntryId:0';
      await tester.showKeyboard(field(first, 'weight'));
      await tester.enterText(field(row, 'reps'), '5');

      await tester.tap(find.byKey(ValueKey('$row-done')));
      await tester.pumpAndSettle();

      expect(added, hasLength(1));
      expect(anyFieldFocused(tester), isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
    });
  });

  testWidgets('the rest bar adjusts the countdown like the timer page', (tester) async {
    final now = DateTime.utc(2026, 11, 22, 10);
    await withClock(Clock.fixed(now), () async {
      // 120s rest from the test routine, plus a maximum for this test
      final firstBlock = container.read(gymStateProvider).logPagesBySlotEntry.first;
      for (final page in firstBlock) {
        page.setConfigData!.maxRestTime = 180;
      }
      await pumpList(tester);
      await tester.tap(find.byKey(ValueKey('${firstExerciseRows.first}-done')));
      await tester.pumpAndSettle();

      DateTime? endsAt() => container.read(gymStateProvider).restEndsAt;
      expect(endsAt(), now.add(const Duration(seconds: 120)));
      expect(find.text('Rest 2:00'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('rest-bar-plus')));
      await tester.pump();
      expect(endsAt(), now.add(const Duration(seconds: 135)));
      expect(find.text('Rest 2:15'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('rest-bar-minus')));
      await tester.tap(find.byKey(const ValueKey('rest-bar-minus')));
      await tester.pump();
      expect(endsAt(), now.add(const Duration(seconds: 105)));

      await tester.tap(find.byKey(const ValueKey('rest-bar-max')));
      await tester.pump();
      expect(endsAt(), now.add(const Duration(seconds: 180)));

      await tester.tap(find.byKey(const ValueKey('rest-bar-min')));
      await tester.pump();
      expect(endsAt(), now.add(const Duration(seconds: 120)));
    });
  });

  testWidgets('a checked set can be edited, the rest keeps running', (tester) async {
    when(logRepo.deleteLocalDrift(any)).thenAnswer((_) async {});
    final now = DateTime.utc(2026, 11, 22, 10);
    await withClock(Clock.fixed(now), () async {
      await pumpList(tester);
      final first = firstExerciseRows.first;
      await tester.tap(find.byKey(ValueKey('$first-done')));
      await tester.pumpAndSettle();
      final endsAt = container.read(gymStateProvider).restEndsAt;

      await tester.enterText(field(first, 'reps'), '7');
      await tester.pump();
      expect(find.byIcon(Icons.save_outlined), findsOneWidget, reason: 'Unsaved edit');
      expect(added, hasLength(1), reason: 'Nothing saved while typing');

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(added, hasLength(2));
      expect((added.last.repetitions, added.last.weight), (7, 100));
      verify(logRepo.deleteLocalDrift('log-1'));
      expect(container.read(gymStateProvider).progressOf(first).done, isTrue);
      expect(container.read(gymStateProvider).restEndsAt, endsAt);
      expect(find.byIcon(Icons.save_outlined), findsNothing);

      // The save button saves instead of unchecking
      await tester.enterText(field(first, 'weight'), '105');
      await tester.tap(find.byKey(ValueKey('$first-done')));
      await tester.pumpAndSettle();
      expect((added.last.repetitions, added.last.weight), (7, 105));
      verify(logRepo.deleteLocalDrift('log-2'));
      expect(container.read(gymStateProvider).progressOf(first).done, isTrue);
      expect(container.read(gymStateProvider).restEndsAt, endsAt);
    });
  });

  testWidgets('min and max of the rest follow the set checked last', (tester) async {
    final now = DateTime.utc(2026, 11, 22, 10);
    await withClock(Clock.fixed(now), () async {
      final blocks = container.read(gymStateProvider).logPagesBySlotEntry;
      for (final page in blocks.first) {
        page.setConfigData!.maxRestTime = 180;
      }
      for (final page in blocks[1]) {
        page.setConfigData!
          ..restTime = 60
          ..maxRestTime = 240;
      }
      await pumpList(tester);
      await tester.tap(find.byKey(ValueKey('${firstExerciseRows.first}-done')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(ValueKey('${blocks[1].first.key}-done')));
      await tester.tap(find.byKey(ValueKey('${blocks[1].first.key}-done')));
      await tester.pumpAndSettle();

      // The first rest was still running, its end stays
      DateTime? endsAt() => container.read(gymStateProvider).restEndsAt;
      expect(endsAt(), now.add(const Duration(seconds: 120)));

      await tester.tap(find.byKey(const ValueKey('rest-bar-max')));
      await tester.pump();
      expect(endsAt(), now.add(const Duration(seconds: 240)));

      await tester.tap(find.byKey(const ValueKey('rest-bar-min')));
      await tester.pump();
      expect(endsAt(), now.add(const Duration(seconds: 60)));
    });
  });

  testWidgets('checking a set short of the reps bursts particles from the max button', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 12, 5, 10);
    await withClock(Clock.fixed(now), () async {
      final blocks = container.read(gymStateProvider).logPagesBySlotEntry;
      for (final page in blocks.first) {
        page.setConfigData!
          ..maxRepetitions = 99
          ..maxRestTime = 180;
      }
      await pumpList(tester);
      expect(find.byKey(const ValueKey('rest-preset-burst')), findsNothing);

      await tester.tap(find.byKey(ValueKey('${firstExerciseRows.first}-done')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      Finder burstIn(String key) => find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byKey(const ValueKey('rest-preset-burst')),
      );
      expect(burstIn('rest-bar-max-burst'), findsOneWidget);
      expect(burstIn('rest-bar-min-burst'), findsNothing);
      expect(container.read(gymStateProvider).restEndsAt, now.add(const Duration(seconds: 180)));

      // Plays once
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('rest-preset-burst')), findsNothing);
    });
  });

  group('the chosen rest length stays marked', () {
    bool chosen(WidgetTester tester, String key) =>
        tester.widget<IconButton>(find.byKey(ValueKey(key))).isSelected ?? false;
    Color? background(WidgetTester tester, String key) =>
        tester.widget<IconButton>(find.byKey(ValueKey(key))).style?.backgroundColor?.resolve({});

    void withRange() {
      for (final page in container.read(gymStateProvider).logPagesBySlotEntry.first) {
        page.setConfigData!
          ..maxRepetitions = 99
          ..maxRestTime = 180;
      }
    }

    testWidgets('after checking a set, in the tonal color, until set by hand', (tester) async {
      final now = DateTime.utc(2026, 12, 5, 10);
      await withClock(Clock.fixed(now), () async {
        withRange();
        await pumpList(tester);
        await tester.tap(find.byKey(ValueKey('${firstExerciseRows.first}-done')));
        await tester.pumpAndSettle();

        final tonal = Theme.of(
          tester.element(find.byKey(const ValueKey('rest-bar'))),
        ).colorScheme.secondaryContainer;
        expect(chosen(tester, 'rest-bar-max'), isTrue);
        expect(background(tester, 'rest-bar-max'), tonal);
        expect(chosen(tester, 'rest-bar-min'), isFalse);
        expect(background(tester, 'rest-bar-min'), isNull);

        // Long after the burst, the mark is still there
        await tester.pump(const Duration(seconds: 30));
        expect(chosen(tester, 'rest-bar-max'), isTrue);

        await tester.tap(find.byKey(const ValueKey('rest-bar-min')));
        await tester.pumpAndSettle();
        expect(chosen(tester, 'rest-bar-min'), isTrue);
        expect(chosen(tester, 'rest-bar-max'), isFalse);
        expect(find.byKey(const ValueKey('rest-preset-burst')), findsNothing);
      });
    });

    testWidgets('with reduced motion, without the burst', (tester) async {
      final now = DateTime.utc(2026, 12, 5, 10);
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await withClock(Clock.fixed(now), () async {
        withRange();
        await pumpList(tester);
        await tester.tap(find.byKey(ValueKey('${firstExerciseRows.first}-done')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byKey(const ValueKey('rest-preset-burst')), findsNothing);
        expect(chosen(tester, 'rest-bar-max'), isTrue);
      });
    });
  });

  testWidgets('without a maximum rest its button is disabled', (tester) async {
    await pumpList(tester);
    await tester.tap(find.byKey(ValueKey('${firstExerciseRows.first}-done')));
    await tester.pumpAndSettle();

    expect(
      tester.widget<IconButton>(find.byKey(const ValueKey('rest-bar-max'))).onPressed,
      isNull,
    );
    expect(
      tester.widget<IconButton>(find.byKey(const ValueKey('rest-bar-min'))).onPressed,
      isNotNull,
    );
  });

  testWidgets('"add set" adds a row that logs an extra set', (tester) async {
    await pumpList(tester);
    final slotEntryId = container
        .read(gymStateProvider)
        .logPagesBySlotEntry
        .first
        .first
        .setConfigData!
        .slotEntryId;

    await tester.tap(find.byKey(ValueKey('add-set-$slotEntryId')));
    await tester.pumpAndSettle();
    final row = 'pending:$slotEntryId:0';
    expect(field(row, 'reps'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('$row-done')));
    await tester.pumpAndSettle();

    expect(added.single.slotEntryId, slotEntryId);
    expect(container.read(gymStateProvider).extraLogs[slotEntryId], hasLength(1));
    expect(field('extra:$slotEntryId:0', 'reps'), findsOneWidget);
    expect(field(row, 'reps'), findsNothing);
  });

  group('an exercise on an assisted machine', () {
    // Last week, at 90 kg: 2 × 5 with 21 kg of assistance, 69 kg moved per rep
    setUp(() async {
      bodyWeights = [(date: DateTime.utc(2026, 1, 1), kg: 90)];
      when(
        logRepo.getLastSessionLogsByExercise(
          any,
          before: anyNamed('before'),
          routineId: anyNamed('routineId'),
        ),
      ).thenAnswer(
        (invocation) async => invocation.positionalArguments[0] == 1
            ? [
                for (var i = 0; i < 2; i++)
                  Log(exerciseId: 1, repetitions: 5, weight: 21)
                    ..weightUnit = testdata.testWeightUnit1
                    ..date = DateTime.utc(2026, 2, 1, 10),
              ]
            : [],
      );
      final profiles = container.read(weightProfilesProvider.notifier);
      await profiles.upsertProfile(
        const WeightProfile(
          id: 'assist',
          name: 'Assisted dip',
          kind: WeightProfileKind.linear,
          base: 7,
          step: 7,
          max: 84,
          assists: true,
        ),
      );
      await profiles.assign(1, 'assist');
    });

    // The assigned profile is read from the preferences, which complete in
    // real time, not in the test's fake clock
    Future<void> pumpAssisted(WidgetTester tester) async {
      await pumpList(tester);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }

    testWidgets('the weight column is the assistance', (tester) async {
      await pumpAssisted(tester);

      expect(
        tester.widget<Text>(find.byKey(const ValueKey('header-weight')).first).data,
        'ASSIST (kg)',
      );
    });

    testWidgets('less assistance beats last time, more does not', (tester) async {
      await pumpAssisted(tester);
      final [first, second, ...] = firstExerciseRows;

      await tester.enterText(field(first, 'weight'), '14');
      await tester.enterText(field(second, 'weight'), '28');
      await tester.pump();

      expect(isGreen(tester, first, 'weight'), isTrue);
      expect(isGreen(tester, second, 'weight'), isFalse);
    });

    testWidgets('totals are the load moved', (tester) async {
      await pumpAssisted(tester);
      final slotEntryId = container
          .read(gymStateProvider)
          .logPagesBySlotEntry
          .first
          .first
          .setConfigData!
          .slotEntryId;

      expect(
        tester.widget<Text>(find.byKey(ValueKey('total-previous-$slotEntryId'))).data,
        endsWith('690'),
        reason: '2 × 5 × (90 − 21)',
      );
    });
  });

  group('an exercise in seconds with its weight added to the body (a plank)', () {
    setUp(() {
      // Last time: 60 s without and 45 s with 5 kg added
      when(
        logRepo.getLastSessionLogsByExercise(
          any,
          before: anyNamed('before'),
          routineId: anyNamed('routineId'),
        ),
      ).thenAnswer(
        (invocation) async => invocation.positionalArguments[0] == 1
            ? [
                Log(
                  exerciseId: 1,
                  repetitions: 60,
                  weight: 0,
                  repetitionsUnitId: REP_UNIT_SECONDS_ID,
                  weightUnitId: WEIGHT_UNIT_BODY_WEIGHT,
                ),
                Log(
                  exerciseId: 1,
                  repetitions: 45,
                  weight: 5,
                  repetitionsUnitId: REP_UNIT_SECONDS_ID,
                  weightUnitId: WEIGHT_UNIT_BODY_WEIGHT,
                ),
              ]
            : [],
      );
      final routine = testdata.getTestRoutine();
      for (final day in routine.dayDataGym) {
        for (final config in day.slots.skip(1).expand((slot) => slot.setConfigs)) {
          config.slotEntryId = 2;
        }
        for (final config in day.slots.first.setConfigs) {
          config
            ..repetitionsUnitId = REP_UNIT_SECONDS_ID
            ..repetitionsUnit = const RepetitionUnit(id: REP_UNIT_SECONDS_ID, name: 'Seconds')
            ..weightUnitId = WEIGHT_UNIT_BODY_WEIGHT;
        }
      }
      final notifier = container.read(gymStateProvider.notifier)
        ..initData(routine, routine.days.first.id!, 1)
        ..calculatePages();
      firstExerciseRows = notifier.state.logPagesBySlotEntry.first.map((p) => p.key).toList();
    });

    String textOfKey(WidgetTester tester, String key) =>
        tester.widget<Text>(find.byKey(ValueKey(key)).first).data!;

    testWidgets('headers name the time unit and the added weight', (tester) async {
      await pumpList(tester);

      expect(textOfKey(tester, 'header-reps'), 'SECONDS');
      expect(textOfKey(tester, 'header-weight'), '+ WEIGHT (kg)');
    });

    testWidgets('previous sets read as durations, with the added weight', (tester) async {
      await pumpList(tester);
      final [first, second, ...] = firstExerciseRows;

      expect(textOfKey(tester, '$first-previous'), '60 s');
      expect(textOfKey(tester, '$second-previous'), '+5 × 45 s');
    });

    testWidgets('an exercise in repetitions keeps its headers', (tester) async {
      await pumpList(tester);

      // The second exercise is a normal one
      expect(
        tester.widgetList<Text>(find.byKey(const ValueKey('header-reps'))).last.data,
        'REPS',
      );
      expect(
        tester.widgetList<Text>(find.byKey(const ValueKey('header-weight'))).last.data,
        startsWith('WEIGHT'),
      );
    });
  });

  group('description, volume and totals', () {
    int slotEntryOf(int block) => container
        .read(gymStateProvider)
        .logPagesBySlotEntry[block]
        .first
        .setConfigData!
        .slotEntryId;

    void setDescription(int block, String description) {
      for (final page in container.read(gymStateProvider).logPagesBySlotEntry[block]) {
        final exercise = page.setConfigData!.exercise;
        final translation = exercise.translations.first;
        page.setConfigData!.exercise = exercise.copyWith(
          translations: [
            Translation(
              id: translation.id,
              uuid: translation.uuid,
              created: translation.created,
              name: translation.name,
              description: description,
              exerciseId: translation.exerciseId,
              language: translation.language,
            ),
          ],
        );
      }
    }

    testWidgets('shows the routine comment of the exercise, not its description', (
      tester,
    ) async {
      setDescription(0, '<p>Keep the back flat</p>');
      // Only the entry's comment, the slot comments have their own test
      for (final slot in container.read(gymStateProvider).dayDataGym.slots) {
        slot.comment = '';
      }
      for (final page in container.read(gymStateProvider).logPagesBySlotEntry.first) {
        page.setConfigData!.comment = 'Slow negatives, see https://example.com/curl';
      }
      await pumpList(tester);

      final comment = find.byKey(ValueKey('exercise-comment-${slotEntryOf(0)}'));
      expect(comment, findsOneWidget);
      expect(
        find.descendant(
          of: comment,
          matching: find.textContaining('https://example.com/curl', findRichText: true),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Keep the back flat', findRichText: true), findsNothing);
      expect(
        tester.getBottomLeft(comment).dy,
        lessThanOrEqualTo(
          tester.getTopLeft(find.byKey(ValueKey('rep-range-${slotEntryOf(0)}'))).dy,
        ),
      );
      expect(find.byKey(ValueKey('exercise-comment-${slotEntryOf(1)}')), findsNothing);
    });

    testWidgets('shows the slot comment below the exercise, its link opens', (tester) async {
      const url = 'https://www.youtube.com/watch?v=htDXu61MPio';
      final gymState = container.read(gymStateProvider);
      gymState.routine.dayDataGym
              .firstWhere((d) => d.day?.id == gymState.dayId && d.iteration == gymState.iteration)
              .slots
              .firstWhere(
                (slot) => slot.setConfigs.any((c) => c.slotEntryId == slotEntryOf(0)),
              )
              .comment =
          'Warm up: 4 Sets - $url';
      final launcher = _FakeUrlLauncher();
      final original = UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = original);
      await pumpList(tester);

      final comment = find.byKey(ValueKey('exercise-comment-${slotEntryOf(0)}'));
      expect(
        find.descendant(
          of: comment,
          matching: find.textContaining('Warm up: 4 Sets', findRichText: true),
        ),
        findsOneWidget,
      );
      // Each exercise its own slot's comment
      expect(
        find.descendant(
          of: find.byKey(ValueKey('exercise-comment-${slotEntryOf(1)}')),
          matching: find.text('Side rises'),
        ),
        findsOneWidget,
      );

      await tester.tapOnText(find.textRange.ofSubstring(url));
      expect(launcher.launchedUrl, url);
    });

    testWidgets('shows the comment of the routine above the first exercise', (tester) async {
      container.read(gymStateProvider).routine.description = 'Deload week https://example.com';
      await pumpList(tester);

      final comment = find.byKey(const ValueKey('routine-comment'));
      expect(
        find.descendant(
          of: comment,
          matching: find.textContaining('https://example.com', findRichText: true),
        ),
        findsOneWidget,
      );
      expect(
        tester.getBottomLeft(comment).dy,
        lessThanOrEqualTo(
          tester.getTopLeft(find.byKey(ValueKey('exercise-block-${slotEntryOf(0)}'))).dy,
        ),
      );
    });

    testWidgets('no routine comment without one', (tester) async {
      container.read(gymStateProvider).routine.description = '  ';
      await pumpList(tester);

      expect(find.byKey(const ValueKey('routine-comment')), findsNothing);
    });

    testWidgets('planned volume of the targets, actual volume of the logged sets', (tester) async {
      await pumpList(tester);
      final slotEntryId = slotEntryOf(0);
      final [first, second, _] = firstExerciseRows;
      String volume() => tester.widget<Text>(find.byKey(ValueKey('volume-$slotEntryId'))).data!;

      // Pre-filled: 100 × 4, 100 × 3, 100 × 3
      expect(volume(), 'Planned 1,000 kg · Actual 0 kg');

      // Entered values count as the target of their set
      await tester.enterText(field(second, 'reps'), '5');
      await tester.pump();
      expect(volume(), 'Planned 1,200 kg · Actual 0 kg');

      // The logged values of a set, here more than pre-filled
      await tester.enterText(field(first, 'reps'), '6');
      await tester.tap(find.byKey(ValueKey('$first-done')));
      await tester.pumpAndSettle();
      expect(volume(), 'Planned 1,400 kg · Actual 600 kg');

      // An extra set only adds to what was done
      await tester.tap(find.byKey(ValueKey('add-set-$slotEntryId')));
      await tester.pumpAndSettle();
      await tester.enterText(field('pending:$slotEntryId:0', 'weight'), '50');
      await tester.enterText(field('pending:$slotEntryId:0', 'reps'), '2');
      await tester.tap(find.byKey(ValueKey('pending:$slotEntryId:0-done')));
      await tester.pumpAndSettle();
      // ... and with last time beaten, the set still to do shrinks to one rep
      expect(volume(), 'Planned 1,200 kg · Actual 700 kg');
    });

    testWidgets('totals of last time, the checked sets and all sets, relative to last time', (
      tester,
    ) async {
      await pumpList(tester);
      final slotEntryId = slotEntryOf(0);
      final [first, _, third] = firstExerciseRows;
      Text total(String cell) =>
          tester.widget<Text>(find.byKey(ValueKey('total-$cell-$slotEntryId')));
      final context = tester.element(find.byKey(ValueKey('total-all-$slotEntryId')));
      final scheme = Theme.of(context).colorScheme;

      // Last time 2 × 3 × 100 kg; pre-filled 100 × 4, 100 × 3, 100 × 3
      expect(total('previous').data, 'Total 600');
      expect(total('checked').data, '0');
      expect(total('checked-diff').data, '(−600)');
      expect(total('checked-diff').style!.color, scheme.error);
      expect(total('all').data, '1,000');
      expect(total('all-diff').data, '(+400)');
      expect(total('all-diff').style!.color, isNot(scheme.error));

      // Typed in, not checked: only the total of all sets follows
      await tester.enterText(field(third, 'reps'), '1');
      await tester.pump();
      expect(total('checked').data, '0');
      expect(total('all').data, '800');

      await tester.tap(find.byKey(ValueKey('$first-done')));
      await tester.pumpAndSettle();
      expect(total('checked').data, '400');
      expect(total('checked-diff').data, '(−200)');

      // Below the last set, above "add set"
      final totals = find.byKey(ValueKey('total-all-$slotEntryId'));
      expect(
        tester.getTopLeft(totals).dy,
        greaterThan(tester.getBottomLeft(field(third, 'reps')).dy),
      );
      expect(
        tester.getBottomLeft(totals).dy,
        lessThan(tester.getTopLeft(find.byKey(ValueKey('add-set-$slotEntryId'))).dy),
      );
    });
  });

  group('adapting to what was logged', () {
    // Last time 3 × 8 at 100 kg in a range of 6–8, the equipment also has
    // 120 kg: the heavier option is 7 / 7 / 7 at 120 kg (2520 > 2400)
    setUp(() {
      when(
        logRepo.getLastSessionLogsByExercise(
          any,
          before: anyNamed('before'),
          routineId: anyNamed('routineId'),
        ),
      ).thenAnswer(
        (invocation) async => invocation.positionalArguments[0] == 1
            ? [
                for (var i = 0; i < 3; i++)
                  Log(exerciseId: 1, repetitions: 8, weight: 100)
                    ..weightUnit = testdata.testWeightUnit1,
              ]
            : [],
      );
      when(
        logRepo.getDistinctWeightsByExercise(any, weightUnitId: anyNamed('weightUnitId')),
      ).thenAnswer((invocation) async => invocation.positionalArguments[0] == 1 ? [100] : []);
      for (final page in container.read(gymStateProvider).logPagesBySlotEntry.first) {
        page.setConfigData!
          ..repetitions = 6
          ..maxRepetitions = 8;
      }
    });

    Future<void> logFirst(WidgetTester tester, String reps) async {
      final first = firstExerciseRows.first;
      await tester.enterText(field(first, 'reps'), reps);
      await tester.tap(find.byKey(ValueKey('$first-done')));
      await tester.pumpAndSettle();
    }

    testWidgets('more repetitions than planned shrink the sets still to do', (tester) async {
      await _setWeights(container, 1, [120]);
      await pumpList(tester);
      final [_, second, third] = firstExerciseRows;
      expect(textOf(tester, second, 'reps'), '7');
      expect(textOf(tester, third, 'reps'), '7');

      await logFirst(tester, '8');

      // 960 + 7 × 120 + 6 × 120 = 2520, the least still beating 2400
      expect((textOf(tester, second, 'weight'), textOf(tester, second, 'reps')), ('120', '7'));
      expect((textOf(tester, third, 'weight'), textOf(tester, third, 'reps')), ('120', '6'));
      expect(find.byKey(const ValueKey('fill-help-1')), findsNothing);
    });

    testWidgets('falling short offers extra sets with a lighter weight', (tester) async {
      await _setWeights(container, 1, [120]);
      await pumpList(tester);

      // 360 + 2 × 8 × 120 = 2280 can't beat 2400 anymore
      await logFirst(tester, '3');

      expect(find.byKey(const ValueKey('fill-help-1')), findsOneWidget);
      expect(find.textContaining('Fill with 100 kg'), findsOneWidget);
      // Only one lighter weight is known, so ask for more
      expect(find.byKey(const ValueKey('fill-need-weights-1')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('fill-chip-1-0')));
      await tester.pumpAndSettle();

      expect(textOf(tester, 'pending:1:0', 'weight'), '100');
      expect(find.byKey(const ValueKey('fill-help-1')), findsNothing);
      expect(container.read(gymStateProvider).selectedOverload[1]!.type, OverloadType.fill);
    });

    testWidgets('a lighter weight typed into a set is fatigue too', (tester) async {
      await _setWeights(container, 1, [120]);
      await pumpList(tester);
      final [first, second, third] = firstExerciseRows;

      for (final row in [first, second, third]) {
        await tester.enterText(field(row, 'weight'), '100');
      }
      await tester.pumpAndSettle();

      // 3 × 8 × 100 = 2400 at most, not more than last time
      expect(find.byKey(const ValueKey('fill-help-1')), findsOneWidget);
    });

    testWidgets('plate math icon warns about a weight the equipment lacks', (tester) async {
      await _setWeights(container, 1, [120]);
      await pumpList(tester);
      final first = firstExerciseRows.first;
      IconData iconOf() => tester
          .widget<Icon>(
            find.descendant(
              of: find.byKey(ValueKey('$first-plates')),
              matching: find.byType(Icon),
            ),
          )
          .icon!;

      expect(iconOf(), Icons.fitness_center);
      await tester.enterText(field(first, 'weight'), '115');
      await tester.pump();
      expect(iconOf(), Icons.warning_amber_rounded);

      await tester.enterText(field(first, 'weight'), '120');
      await tester.pump();
      await tester.tap(find.byKey(ValueKey('$first-plates')));
      await tester.pumpAndSettle();
      expect(find.text('Take 120'), findsOneWidget);
    });
  });

  group('continuing a workout', () {
    void markDone(Iterable<String> keys) {
      final notifier = container.read(gymStateProvider.notifier);
      notifier.state = notifier.state.copyWith(
        progress: {for (final key in keys) key: const PageProgress(done: true)},
      );
    }

    testWidgets('scrolls the first open set to the middle', (tester) async {
      final blocks = container.read(gymStateProvider).logPagesBySlotEntry;
      // The first exercise is done, the second one is next
      final next = blocks[1].first.key;
      markDone(firstExerciseRows);

      await pumpList(tester, size: const Size(800, 500));

      final list = tester.getRect(find.byKey(const ValueKey('workout-list')));
      final row = tester.getRect(find.byKey(ValueKey('set-row-$next')));
      expect(list.contains(row.center), isTrue, reason: 'next set on screen');
      expect(row.center.dy, closeTo(list.center.dy, list.height * 0.15), reason: 'centred');
      expect(
        tester.getRect(find.byKey(ValueKey('set-row-${firstExerciseRows.first}'))).bottom,
        lessThan(list.top),
        reason: 'first set scrolled off',
      );
    });

    testWidgets('stays at the top when no set is logged yet', (tester) async {
      // Short enough that the first set sits below the middle
      await pumpList(tester, size: const Size(800, 400));

      final scrollable = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(const ValueKey('workout-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(scrollable.position.pixels, 0);
    });
  });

  group('finishing the workout', () {
    void markDone(Iterable<String> keys) {
      final notifier = container.read(gymStateProvider.notifier);
      notifier.state = notifier.state.copyWith(
        progress: {for (final key in keys) key: const PageProgress(done: true)},
      );
    }

    Future<String?> storedProgress(WidgetTester tester) => tester.runAsync<String?>(
      () => PreferenceHelper.asyncPref.getString(PREFS_WORKOUT_PROGRESS),
    );

    testWidgets('asks first, listing the exercises with sets left', (tester) async {
      final state = container.read(gymStateProvider);
      final blocks = state.logPagesBySlotEntry;
      final secondSlotEntry = blocks[1].first.setConfigData!.slotEntryId;
      final firstSlotEntry = blocks[0].first.setConfigData!.slotEntryId;
      markDone([...firstExerciseRows, blocks[1].first.key]);
      await pumpList(tester);

      await tester.tap(find.byKey(const ValueKey('finish-workout')));
      await tester.pumpAndSettle();

      expect(find.byType(FinishWorkoutDialog), findsOneWidget);
      expect(find.text('Finish with fewer sets?'), findsOneWidget);
      expect(find.byKey(ValueKey('finish-missing-$firstSlotEntry')), findsNothing);
      expect(
        find.descendant(
          of: find.byType(FinishWorkoutDialog),
          matching: find.text(
            blocks[1].first.setConfigData!.exercise.getTranslation('en').name,
          ),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<Text>(find.byKey(ValueKey('finish-planned-$secondSlotEntry'))).data,
        '3',
      );
      expect(tester.widget<Text>(find.byKey(ValueKey('finish-logged-$secondSlotEntry'))).data, '1');

      // Cancel keeps the workout
      await tester.tap(find.byKey(const ValueKey('finish-workout-cancel')));
      await tester.pumpAndSettle();
      expect(find.byType(FinishWorkoutDialog), findsNothing);
      expect(container.read(gymStateProvider).progressOf(blocks[1].first.key).done, isTrue);
      expect(find.text('session page'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('finish-workout')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('finish-workout-confirm')));
      await tester.pumpAndSettle();

      expect(container.read(gymStateProvider).progress, isEmpty);
      expect(find.text('session page'), findsOneWidget);
    });

    testWidgets('finishes right away with every planned set logged', (tester) async {
      final blocks = container.read(gymStateProvider).logPagesBySlotEntry;
      markDone(blocks.expand((block) => block).map((p) => p.key));
      await pumpList(tester);
      // Something stored, so it can be seen to go
      container.read(gymStateProvider.notifier).setRowDraft('x', weight: 1, repetitions: 1);
      expect(await storedProgress(tester), isNotNull);

      await tester.tap(find.byKey(const ValueKey('finish-workout')));
      await tester.pumpAndSettle();

      expect(find.byType(FinishWorkoutDialog), findsNothing);
      expect(find.text('session page'), findsOneWidget);
      expect(await storedProgress(tester), isNull);
    });
  });
  group('removing a row by holding it', () {
    setUp(() {
      when(logRepo.deleteLocalDrift(any)).thenAnswer((_) async {});
    });

    Future<void> holdAndAnswer(WidgetTester tester, String row, {required bool confirm}) async {
      await tester.longPress(find.byKey(ValueKey('$row-previous')));
      await tester.pumpAndSettle();
      expect(find.text('Remove this set?'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey(confirm ? 'remove-set-confirm' : 'remove-set-cancel')));
      await tester.pumpAndSettle();
    }

    testWidgets('an unchecked set leaves the table and the plan, nothing is deleted', (
      tester,
    ) async {
      await pumpList(tester);
      final [first, second, third] = firstExerciseRows;

      await holdAndAnswer(tester, second, confirm: false);
      expect(field(second, 'reps'), findsOneWidget, reason: 'Cancelled');

      await holdAndAnswer(tester, second, confirm: true);
      expect(field(second, 'reps'), findsNothing);
      expect(field(first, 'reps'), findsOneWidget);
      expect(field(third, 'reps'), findsOneWidget);
      // No other row took the place of the removed one
      expect(find.byKey(ValueKey('set-row-pending:${_slotEntry(container)}:0')), findsNothing);
      final state = container.read(gymStateProvider);
      expect(state.requiredLogPages.map((p) => p.key), isNot(contains(second)));
      expect(state.removedRows, {second});
      verifyNever(logRepo.deleteLocalDrift(any));
    });

    testWidgets('a checked set is deleted with its row', (tester) async {
      await pumpList(tester);
      final first = firstExerciseRows.first;
      await tester.tap(find.byKey(ValueKey('$first-done')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rest-bar-skip')));
      await tester.pumpAndSettle();

      await holdAndAnswer(tester, first, confirm: true);

      verify(logRepo.deleteLocalDrift('log-1')).called(1);
      expect(field(first, 'reps'), findsNothing);
      expect(container.read(gymStateProvider).progressOf(first).done, isFalse);
    });

    testWidgets('a row added with "add set" goes away without a trace', (tester) async {
      await pumpList(tester);
      final slotEntryId = _slotEntry(container);
      await tester.tap(find.byKey(ValueKey('add-set-$slotEntryId')));
      await tester.pumpAndSettle();

      await holdAndAnswer(tester, 'pending:$slotEntryId:0', confirm: true);

      expect(field('pending:$slotEntryId:0', 'reps'), findsNothing);
      verifyNever(logRepo.deleteLocalDrift(any));
    });
  });

  testWidgets('offers the sets that beat the muscle groups as trained last', (tester) async {
    // The muscle groups were last trained with 3 × 3 at 105 kg (Glutes and
    // Biceps 945)
    final previous = DateTime.utc(2024, 10, 30, 17);
    when(
      logRepo.getSessionsBefore(
        before: anyNamed('before'),
        excludeRoutineId: anyNamed('excludeRoutineId'),
        excludeSince: anyNamed('excludeSince'),
      ),
    ).thenAnswer(
      // Later than the suggestions of the exercises, as from the database:
      // the smallest step must not be chosen in the meantime
      (_) => Future.delayed(
        const Duration(milliseconds: 250),
        () => [
          [
            for (var i = 0; i < 3; i++)
              Log(exerciseId: 1, repetitions: 3, weight: 105, sessionId: 'before', date: previous)
                ..repetitionsUnitId = 1,
          ],
        ],
      ),
    );
    when(
      logRepo.getDistinctWeightsByExercise(1, weightUnitId: anyNamed('weightUnitId')),
    ).thenAnswer((_) async => [100, 102.5, 105, 107.5, 110]);

    await pumpList(tester);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    final [first, second, third] = firstExerciseRows;

    expect(find.byKey(const ValueKey('programme-switch')), findsOneWidget);
    final chipFinder = find.byKey(ValueKey('overload-chip-${_slotEntry(container)}-0'));
    final chip = tester.widget<ChoiceChip>(chipFinder);
    expect((chip.label as Text).data, 'Muscle groups');
    // Offered, the exercise's own smallest step stays the default
    expect(chip.selected, isFalse);

    await tester.ensureVisible(chipFinder);
    await tester.tap(chipFinder);
    await tester.pumpAndSettle();

    // 3 × 3 at 105 is only as much, 107.5 on every set beats it
    for (final row in [first, second, third]) {
      expect((textOf(tester, row, 'weight'), textOf(tester, row, 'reps')), ('107.5', '3'));
    }
    expect(tester.widget<ChoiceChip>(chipFinder).selected, isTrue);
  });
}

/// Assigns fixed equipment weights [weights] to the exercise [exerciseId]
Future<void> _setWeights(ProviderContainer container, int exerciseId, List<num> weights) async {
  final notifier = container.read(weightProfilesProvider.notifier);
  await container.read(weightProfilesProvider.future);
  await notifier.upsertProfile(
    WeightProfile(id: 'p$exerciseId', name: 'p', kind: WeightProfileKind.fixed, fixed: weights),
  );
  await notifier.assign(exerciseId, 'p$exerciseId');
}

int _slotEntry(ProviderContainer container) =>
    container.read(gymStateProvider).logPagesBySlotEntry.first.first.setConfigData!.slotEntryId;
