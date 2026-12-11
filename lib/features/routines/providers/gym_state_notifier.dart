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

import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:wger/core/consts.dart';
import 'package:wger/core/shared_preferences.dart';
import 'package:wger/features/account/providers/user_profile_notifier.dart';
import 'package:wger/features/exercises/models/exercise.dart';
import 'package:wger/features/routines/models/added_exercise.dart';
import 'package:wger/features/routines/models/log.dart';
import 'package:wger/features/routines/models/overload_option.dart';
import 'package:wger/features/routines/models/page_progress.dart';
import 'package:wger/features/routines/models/routine.dart';
import 'package:wger/features/routines/models/set_config_data.dart';
import 'package:wger/features/routines/models/weight_profile.dart';
import 'package:wger/features/routines/models/weight_unit.dart';
import 'package:wger/features/routines/models/workout_progress.dart';
import 'package:wger/features/routines/providers/gym_log_notifier.dart';
import 'package:wger/features/routines/providers/gym_state.dart';
import 'package:wger/features/routines/providers/routines_notifier.dart';
import 'package:wger/features/routines/providers/workout_logs_notifier.dart';
import 'package:wger/features/routines/providers/workout_logs_repository.dart';
import 'package:wger/features/routines/validators.dart';
import 'package:wger/powersync/server_confirmation.dart';

part 'gym_state_notifier.g.dart';

@Riverpod(keepAlive: true)
class GymStateNotifier extends _$GymStateNotifier {
  final _logger = Logger('GymStateNotifier');

  @override
  GymModeState build() {
    _logger.finer('Initializing GymStateNotifier');
    return GymModeState();
  }

  Future<void> loadPrefs() async {
    final prefs = PreferenceHelper.asyncPref;

    final showExercise = await prefs.getBool(PREFS_SHOW_EXERCISES);
    if (showExercise != null && showExercise != state.showExercisePages) {
      state = state.copyWith(showExercisePages: showExercise);
    }

    final showTimer = await prefs.getBool(PREFS_SHOW_TIMER);
    if (showTimer != null && showTimer != state.showTimerPages) {
      state = state.copyWith(showTimerPages: showTimer);
    }

    final alertOnCountdownEnd = await prefs.getBool(PREFS_ALERT_COUNTDOWN);
    if (alertOnCountdownEnd != null && alertOnCountdownEnd != state.alertOnCountdownEnd) {
      state = state.copyWith(alertOnCountdownEnd: alertOnCountdownEnd);
    }

    final useCountdownBetweenSets = await prefs.getBool(PREFS_USE_COUNTDOWN_BETWEEN_SETS);
    if (useCountdownBetweenSets != null &&
        useCountdownBetweenSets != state.useCountdownBetweenSets) {
      state = state.copyWith(useCountdownBetweenSets: useCountdownBetweenSets);
    }

    final defaultCountdownDurationSeconds = await prefs.getInt(PREFS_COUNTDOWN_DURATION);
    if (defaultCountdownDurationSeconds != null &&
        defaultCountdownDurationSeconds != state.countdownDuration.inSeconds) {
      state = state.copyWith(
        countdownDuration: defaultCountdownDurationSeconds,
      );
    }

    final logScopeWeeks = await prefs.getInt(PREFS_LOG_SCOPE_WEEKS);
    if (logScopeWeeks != null && logScopeWeeks != state.logScopeWeeks) {
      state = state.copyWith(logScopeWeeks: logScopeWeeks);
    }

    final showDistinctLogs = await prefs.getBool(PREFS_SHOW_DISTINCT_LOGS);
    if (showDistinctLogs != null && showDistinctLogs != state.showDistinctLogs) {
      state = state.copyWith(showDistinctLogs: showDistinctLogs);
    }

    final showWorkoutDuration = await prefs.getBool(PREFS_SHOW_WORKOUT_DURATION);
    if (showWorkoutDuration != null && showWorkoutDuration != state.showWorkoutDuration) {
      state = state.copyWith(showWorkoutDuration: showWorkoutDuration);
    }

    final stickySetValues = await prefs.getBool(PREFS_STICKY_SET_VALUES);
    if (stickySetValues != null && stickySetValues != state.stickySetValues) {
      state = state.copyWith(stickySetValues: stickySetValues);
    }

    final progressiveOverload = await prefs.getBool(PREFS_PROGRESSIVE_OVERLOAD);
    if (progressiveOverload != null && progressiveOverload != state.progressiveOverload) {
      state = state.copyWith(progressiveOverload: progressiveOverload);
    }

    final listLayout = await prefs.getBool(PREFS_LIST_LAYOUT);
    if (listLayout != null && listLayout != state.listLayout) {
      state = state.copyWith(listLayout: listLayout);
    }

    final workoutNotification = await prefs.getBool(PREFS_WORKOUT_NOTIFICATION);
    if (workoutNotification != null && workoutNotification != state.showWorkoutNotification) {
      state = state.copyWith(showWorkoutNotification: workoutNotification);
    }

    _logger.finer(
      'Loaded saved preferences: '
      'showExercise=$showExercise '
      'showTimer=$showTimer '
      'alertOnCountdownEnd=$alertOnCountdownEnd '
      'useCountdownBetweenSets=$useCountdownBetweenSets '
      'defaultCountdownDurationSeconds=$defaultCountdownDurationSeconds'
      'logScopeWeeks=$logScopeWeeks '
      'showDistinctLogs=$showDistinctLogs '
      'showWorkoutDuration=$showWorkoutDuration '
      'workoutNotification=$workoutNotification ',
    );
  }

  Future<void> _savePrefs() async {
    final prefs = PreferenceHelper.asyncPref;
    await prefs.setBool(PREFS_SHOW_EXERCISES, state.showExercisePages);
    await prefs.setBool(PREFS_SHOW_TIMER, state.showTimerPages);
    await prefs.setBool(PREFS_ALERT_COUNTDOWN, state.alertOnCountdownEnd);
    await prefs.setBool(PREFS_USE_COUNTDOWN_BETWEEN_SETS, state.useCountdownBetweenSets);
    await prefs.setInt(
      PREFS_COUNTDOWN_DURATION,
      state.countdownDuration.inSeconds,
    );
    if (state.logScopeWeeks != null) {
      await prefs.setInt(PREFS_LOG_SCOPE_WEEKS, state.logScopeWeeks!);
    } else {
      await prefs.remove(PREFS_LOG_SCOPE_WEEKS);
    }
    await prefs.setBool(PREFS_SHOW_DISTINCT_LOGS, state.showDistinctLogs);
    await prefs.setBool(PREFS_SHOW_WORKOUT_DURATION, state.showWorkoutDuration);
    await prefs.setBool(PREFS_STICKY_SET_VALUES, state.stickySetValues);
    await prefs.setBool(PREFS_PROGRESSIVE_OVERLOAD, state.progressiveOverload);
    await prefs.setBool(PREFS_LIST_LAYOUT, state.listLayout);
    await prefs.setBool(PREFS_WORKOUT_NOTIFICATION, state.showWorkoutNotification);

    _logger.finer(
      'Saved preferences: '
      'showExercise=${state.showExercisePages} '
      'showTimer=${state.showTimerPages} '
      'alertOnCountdownEnd=${state.alertOnCountdownEnd} '
      'useCountdownBetweenSets=${state.useCountdownBetweenSets} '
      'defaultCountdownDuration=${state.countdownDuration.inSeconds}'
      'logScopeWeeks=${state.logScopeWeeks} '
      'showDistinctLogs=${state.showDistinctLogs} '
      'showWorkoutDuration=${state.showWorkoutDuration} '
      'workoutNotification=${state.showWorkoutNotification} ',
    );
  }

  /// Stores the progress through the running workout, since the OS can kill a
  /// backgrounded app at any point, e.g. between two sets
  Future<void> _saveProgress() async {
    // Before initData there is no dayId to store the progress under
    if (!state.isInitialized) {
      return;
    }

    final progress = WorkoutProgress(
      dayId: state.dayId,
      iteration: state.iteration,
      currentPageKey: state.keyOfPage(state.currentPage) ?? 'start',
      workoutStart: state.workoutStart,
      validUntil: state.validUntil,
      pages: {
        for (final MapEntry(:key, :value) in state.progress.entries)
          key: StoredPageProgress(
            done: value.done,
            logId: value.loggedEntry?.id,
            timerStartedAt: value.timerStartedAt,
            log: value.done ? StoredLog.fromLog(value.loggedEntry) : null,
          ),
      },
      routineId: state.routine.id,
      totalSets: state.requiredLogPages.length,
      overload: {
        for (final MapEntry(:key, :value) in state.selectedOverload.entries)
          '$key': StoredOverloadChoice.fromOption(value),
      },
      overloadDecided: state.overloadDecided.toList(),
      extraLogs: {
        for (final MapEntry(:key, :value) in state.extraLogs.entries)
          '$key': value.map(StoredLog.fromLog).nonNulls.toList(),
      },
      drafts: {
        for (final MapEntry(:key, :value) in state.rowDrafts.entries)
          key: StoredRowDraft(weight: value.weight, repetitions: value.repetitions),
      },
      removedRows: state.removedRows.toList(),
    );

    await PreferenceHelper.asyncPref.setString(
      PREFS_WORKOUT_PROGRESS,
      json.encode(progress.toJson()),
    );
    _logger.finer('Saved $progress');
  }

  Future<void> _clearProgress() async {
    await PreferenceHelper.asyncPref.remove(PREFS_WORKOUT_PROGRESS);
    _logger.finer('Cleared stored workout progress');
  }

  /// Opens gym mode for a day and returns the page to start on. Continues the
  /// workout in memory, otherwise starts one that picks up any stored progress.
  Future<int> open(Routine routine, int dayId, int iteration) async {
    final resume = _canResume(dayId);
    final initialPage = initData(routine, dayId, iteration);
    await loadPrefs();

    if (resume && state.pages.isNotEmpty) {
      unawaited(verifyLoggedSets());
      return _takeFirstMissingPage() ?? initialPage;
    }

    calculatePages();
    final restoredPage = await _restoreProgress();
    if (restoredPage != null) {
      unawaited(verifyLoggedSets());
    }
    return _takeFirstMissingPage() ?? restoredPage ?? initialPage;
  }

  /// Whether the next [open] starts on the first missing set, see
  /// [showMissingOnOpen]
  bool _showMissingOnOpen = false;

  /// Makes the next [open] start on the first planned set not logged yet
  /// instead of where the workout was left, e.g. from the reminder of
  /// missing entries
  void showMissingOnOpen() => _showMissingOnOpen = true;

  /// The page of the first planned set not logged yet, null if all are
  int? get _firstMissingPage =>
      state.requiredLogPages.firstWhereOrNull((p) => !state.progressOf(p.key).done)?.pageIndex;

  /// Moves to the first planned set not logged yet, if there is one
  void showFirstMissingSet() {
    if (_firstMissingPage case final page?) {
      setCurrentPage(page);
    }
  }

  /// The page of the first missing set if [showMissingOnOpen] asked for it,
  /// moving there; asked once
  int? _takeFirstMissingPage() {
    if (!_showMissingOnOpen) {
      return null;
    }
    _showMissingOnOpen = false;
    showFirstMissingSet();
    return _firstMissingPage;
  }

  /// Applies the stored progress to the freshly calculated pages
  ///
  /// Returns the page to continue on, or null when there is nothing to restore.
  Future<int?> _restoreProgress() async {
    final stored = await PreferenceHelper.asyncPref.getString(PREFS_WORKOUT_PROGRESS);
    if (stored == null) {
      return null;
    }

    final WorkoutProgress saved;
    try {
      saved = WorkoutProgress.fromJson(json.decode(stored) as Map<String, dynamic>);
    } catch (e) {
      _logger.warning('Discarding unreadable stored workout progress: $e');
      await _clearProgress();
      return null;
    }

    // Only ever continue the same workout, and only while it is plausibly
    // still running
    if (saved.dayId != state.dayId ||
        saved.iteration != state.iteration ||
        saved.validUntil.isBefore(clock.now())) {
      _logger.fine('Stored workout progress does not apply any more, discarding it');
      await _clearProgress();
      return null;
    }

    // Without the logs the done sets and timers still come back, from the
    // values stored with the progress where there are some. A correction
    // without either inserts a new row instead of updating the old one.
    final logIds = saved.pages.values.map((p) => p.logId).nonNulls.toList();
    var logs = <String?, Log>{};
    if (logIds.isNotEmpty) {
      try {
        logs = {
          for (final log in await ref.read(workoutLogRepositoryProvider).getLogsByIds(logIds))
            log.id: log,
        };
      } catch (e) {
        _logger.warning('Could not read the logs of the stored workout progress: $e');
      }
    }

    // Pages the routine no longer has (it was edited, or they were added
    // during the workout) are left out
    final slotPages = state.pages.expand((page) => page.slotPages);
    final progress = {
      for (final slotPage in slotPages)
        if (saved.pages[slotPage.key] case final stored?)
          slotPage.key: PageProgress(
            done: stored.done,
            loggedEntry: logs[stored.logId] ?? stored.log?.toLog(),
            timerStartedAt: stored.timerStartedAt,
          ),
    };

    state = state.copyWith(
      currentPage: state.pageIndexOf(saved.currentPageKey) ?? 0,
      workoutStart: saved.workoutStart,
      validUntil: saved.validUntil,
      progress: progress,
      selectedOverload: {
        for (final MapEntry(:key, :value) in saved.overload.entries)
          if ((int.tryParse(key), value.toOption()) case (final id?, final option?)) id: option,
      },
      overloadDecided: saved.overloadDecided.toSet(),
      extraLogs: {
        for (final MapEntry(:key, :value) in saved.extraLogs.entries)
          ?int.tryParse(key): [for (final log in value) log.toLog()],
      },
      rowDrafts: {
        for (final MapEntry(:key, :value) in saved.drafts.entries)
          key: (weight: value.weight, repetitions: value.repetitions),
      },
      removedRows: saved.removedRows.toSet(),
    );

    _logger.fine('Restored workout progress on page ${state.currentPage}');

    return state.currentPage;
  }

  /// Calculates the page entries
  void calculatePages() {
    var pageIndex = 0;

    final List<PageEntry> pages = [
      // Start page
      PageEntry(type: PageType.start, pageIndex: pageIndex, key: 'start'),
    ];

    // Pages are keyed by a slot entry (a database row) and the number of its
    // set. Counted over the whole day, so an entry in two slots can't collide.
    final setsPerEntry = <int, int>{};
    String nextSet(int slotEntryId) => '$slotEntryId:${(setsPerEntry[slotEntryId] ?? 0) + 1}';

    // Exercises added during the workout follow the page they were added after
    void addAddedPages(String afterKey) {
      for (final (i, added) in state.addedExercises.indexed) {
        if (added.afterPageKey != afterKey) {
          continue;
        }

        final addedKey = 'added:${i + 1}';
        final slotPageIndex = pageIndex;
        pages.add(
          PageEntry(
            type: PageType.set,
            pageIndex: slotPageIndex,
            key: addedKey,
            slotPages: [
              for (var nr = 1; nr <= 4; nr++)
                SlotPageEntry(
                  type: SlotPageType.log,
                  setIndex: nr - 1,
                  pageIndex: pageIndex++,
                  key: '$addedKey:log:$nr',
                  setConfigData: SetConfigData(
                    textRepr: '-/-',
                    exerciseId: added.exercise.id,
                    exercise: added.exercise,
                    slotEntryId: added.slotEntryId,
                    weightUnit: added.weightUnit,
                  ),
                ),
            ],
          ),
        );
        addAddedPages(addedKey);
      }
    }

    pageIndex++;
    for (final (slotIndex, slotData) in state.dayDataGym.slots.indexed) {
      final slotPageIndex = pageIndex;
      final slotEntries = <SlotPageEntry>[];
      int setIndex = 0;

      final firstConfig = slotData.setConfigs.firstOrNull;
      final slotKey = firstConfig == null
          ? 'slot:empty$slotIndex'
          : 'slot:${nextSet(firstConfig.slotEntryId)}';

      // exercise overview page
      if (state.showExercisePages) {
        // Add one overview page per exercise in the slot (e.g. for supersets)
        for (final exerciseId in slotData.exerciseIds) {
          final setConfig = slotData.setConfigs.firstWhereOrNull((c) => c.exerciseId == exerciseId);
          if (setConfig == null) {
            _logger.warning('Exercise with ID $exerciseId not found in slotData!!');
            continue;
          }

          slotEntries.add(
            SlotPageEntry(
              type: SlotPageType.exerciseOverview,
              setIndex: setIndex,
              pageIndex: pageIndex,
              key: 'overview:${nextSet(setConfig.slotEntryId)}',
              setConfigData: setConfig,
            ),
          );
          pageIndex++;
        }
      }

      for (final config in slotData.setConfigs) {
        final setKey = nextSet(config.slotEntryId);
        setsPerEntry.update(config.slotEntryId, (nr) => nr + 1, ifAbsent: () => 1);

        // Log page
        slotEntries.add(
          SlotPageEntry(
            type: SlotPageType.log,
            setIndex: setIndex,
            pageIndex: pageIndex,
            key: 'log:$setKey',
            setConfigData: config,
          ),
        );
        pageIndex++;
        setIndex++;

        // Timer page
        if (state.showTimerPages) {
          slotEntries.add(
            SlotPageEntry(
              type: SlotPageType.timer,
              setIndex: setIndex,
              pageIndex: pageIndex,
              key: 'timer:$setKey',
              setConfigData: config,
            ),
          );
          pageIndex++;
        }
      }

      pages.add(
        PageEntry(
          type: PageType.set,
          pageIndex: slotPageIndex,
          key: slotKey,
          slotPages: slotEntries,
        ),
      );
      addAddedPages(slotKey);
    }

    // Session and summary page
    pages.add(PageEntry(type: PageType.session, pageIndex: pageIndex, key: 'session'));
    pages.add(
      PageEntry(type: PageType.workoutSummary, pageIndex: pageIndex + 1, key: 'summary'),
    );

    state = state.copyWith(pages: pages);
    // print(readPageStructure());
    _logger.finer('Initialized ${state.pages.length} pages');
  }

  /// Reads the current page structure for debugging purposes
  String readPageStructure() {
    final List<String> out = [];
    out.add('GymModeState structure:');
    for (final page in state.pages) {
      out.add('Page ${page.pageIndex}: ${page.type}');
      for (final slotPage in page.slotPages) {
        out.add(
          '  SlotPage ${slotPage.pageIndex.toString().padLeft(2, ' ')} (set index ${slotPage.setIndex}): ${slotPage.type}',
        );
      }
    }

    return out.join('\n');
  }

  /// Whether the workout in memory is the one for [dayId] and still valid
  bool _canResume(int dayId) =>
      state.isInitialized && dayId == state.dayId && !state.validUntil.isBefore(clock.now());

  int initData(Routine routine, int dayId, int iteration) {
    final currentPage = state.currentPage;

    final shouldReset = !_canResume(dayId);
    if (shouldReset) {
      _logger.fine('Day ID mismatch or expired validUntil date. Resetting to page 0.');
    }
    final initialPage = shouldReset ? 0 : currentPage;

    // set dayId and initial page
    state = state.copyWith(
      isInitialized: true,
      dayId: dayId,
      routine: routine,
      iteration: iteration,
      currentPage: initialPage,
      // A fresh workout also restarts the elapsed timer and the resume window
      workoutStart: shouldReset ? clock.now() : null,
      validUntil: shouldReset ? clock.now().add(DEFAULT_DURATION) : null,
      progress: shouldReset ? const {} : null,
      addedExercises: shouldReset ? const [] : null,
    );

    // Calculate the pages.
    // Note that this is only done if we need to reset, otherwise we keep the
    // existing state like the exercises that have already been done
    if (shouldReset) {
      calculatePages();
    }

    _logger.fine('Initialized GymModeState, initialPage=$initialPage');
    return initialPage;
  }

  void setCurrentPage(int page) {
    state = state.copyWith(currentPage: page);
    _saveProgress();

    // Re-visiting a page that was already logged in this workout: seed the
    // form with the saved entry (keeping its id and session) so saving
    // updates the row instead of inserting a duplicate.
    final slotPage = state.getSlotEntryPageByIndex();

    // Not only from the timer widget, the notifications need the rest while
    // the app draws no frames in the background
    if (slotPage?.type == SlotPageType.timer) {
      startTimerIfNeeded(slotPage!.key);
    }

    final loggedEntry = slotPage == null ? null : state.progressOf(slotPage.key).loggedEntry;
    if (loggedEntry != null) {
      ref.read(gymLogProvider.notifier).editLog(loggedEntry);
      return;
    }

    startNewEntry();
  }

  /// Seeds the log form of the current page with a fresh entry, also to log
  /// another set on a page that was already logged.
  Future<void> startNewEntry() async {
    // Ensure that there is a log entry for the current slot entry
    final slotEntryPage = state.getSlotEntryPageByIndex();
    if (slotEntryPage == null || slotEntryPage.setConfigData == null) {
      return;
    }

    final logNotifier = ref.read(gymLogProvider.notifier)..setLog(_draftFor(slotEntryPage));

    // A chosen progressive overload option wins over the sticky values
    final overloadSet = state.overloadSetFor(slotEntryPage);
    if (overloadSet != null) {
      logNotifier.setRepetitions(overloadSet.repetitions);
      if (overloadSet.weight != null) {
        // An available weight may have more decimals than a log stores
        logNotifier.setWeight(loggableWeight(overloadSet.weight!));
      }
      return;
    }

    if (!state.stickySetValues) {
      return;
    }

    // Pre-fill with the values last logged for this exercise, in this or any
    // earlier workout. Read from the DB so they survive however gym mode was
    // left, and a corrected earlier set keeps its date and doesn't win.
    final seeded = ref.read(gymLogProvider);
    final lastValues = await ref
        .read(workoutLogRepositoryProvider)
        .getLatestLogByExercise(slotEntryPage.setConfigData!.exerciseId);

    // Leave the form alone if the user already moved on or started typing
    if (lastValues != null && ref.mounted && identical(ref.read(gymLogProvider), seeded)) {
      logNotifier.copyValuesFrom(lastValues);
    }
  }

  /// The log draft a slot page starts with, prefilled with the planned values
  Log _draftFor(SlotPageEntry slotPage) => Log.fromSetConfigData(
    slotPage.setConfigData!,
    routineId: state.routine.id,
    iteration: state.iteration,
  );

  /// Ends the rest of the current timer page and moves on. No-op on other pages.
  void skipRest() {
    if (state.getSlotEntryPageByIndex()?.type != SlotPageType.timer) {
      return;
    }
    setCurrentPage(state.currentPage + 1);
  }

  /// Adds [extra] to the running countdown, counted from now if the rest is
  /// already over. No-op without a countdown (other pages, count-up rest).
  void extendRest(Duration extra) {
    final slotPage = state.getSlotEntryPageByIndex();
    final endsAt = state.restEndsAt;
    if (slotPage == null || endsAt == null) {
      return;
    }
    final now = clock.now();
    final newEnd = (endsAt.isAfter(now) ? endsAt : now).add(extra);

    // The rest is stored by its start, so the start moves along with the end
    final startedAt = newEnd.subtract(state.restDurationFor(slotPage)!);
    _updateProgress(slotPage.key, (p) => p.copyWith(timerStartedAt: startedAt));
  }

  /// Restarts the countdown of the current timer page so it ends [remaining]
  /// from now, e.g. to reset it to the minimum or maximum rest of the set,
  /// then [preset] is the one the rest bar marks as chosen.
  /// No-op without a countdown (other pages, count-up rest).
  void resetRest(Duration remaining, {RestPreset? preset}) {
    final slotPage = state.getSlotEntryPageByIndex();
    if (slotPage == null || slotPage.type != SlotPageType.timer) {
      return;
    }
    final duration = state.restDurationFor(slotPage);
    if (duration == null) {
      return;
    }

    // The rest is stored by its start, see [extendRest]
    final startedAt = clock.now().add(remaining).subtract(duration);
    _updateProgress(slotPage.key, (p) => p.copyWith(timerStartedAt: startedAt));
    if (preset != null) {
      ref.read(restPresetCueProvider.notifier).choose(preset, slotPage.key);
    }
  }

  /// Saves the log draft of the current log page, a new set or a correction,
  /// and moves on to the next page. A failed write propagates to the caller.
  Future<void> logCurrentSet() async {
    final slotPage = state.getSlotEntryPageByIndex();
    final log = ref.read(gymLogProvider);
    if (slotPage == null || slotPage.type != SlotPageType.log || log == null) {
      _logger.warning('logCurrentSet called without a log draft on a log page');
      return;
    }

    // Done before the write, so a repeated logPlannedSet is rejected meanwhile
    final wasDone = state.progressOf(slotPage.key).done;
    _updateProgress(slotPage.key, (p) => p.copyWith(done: true));
    try {
      final logs = ref.read(workoutLogProvider);
      if (log.id == null) {
        await logs.addEntry(log, dayId: state.dayId);
      } else {
        await logs.updateEntry(log);
      }
    } catch (_) {
      _updateProgress(slotPage.key, (p) => p.copyWith(done: wasDone));
      rethrow;
    }
    markSlotPageAsDone(slotPage.key, isDone: true, log: log);

    // The user may have moved on or left gym mode during the write
    if (state.currentPage == slotPage.pageIndex) {
      setCurrentPage(slotPage.pageIndex + 1);
    }
  }

  /// Logs the set of the log page [slotPageKey] without the UI, e.g. from a
  /// notification. From the rest right before it the planned values are logged,
  /// on the page itself the current draft, in both cases the values of
  /// [valuesFrom] if given. False if stale, done or incomplete.
  Future<bool> logPlannedSet(String slotPageKey, {Log? valuesFrom}) async {
    final target = state.getSlotPageByKey(slotPageKey);
    if (target == null || target.type != SlotPageType.log || state.progressOf(target.key).done) {
      return false;
    }

    final onTarget = state.currentPage == target.pageIndex;
    final onRestBefore =
        state.currentPage == target.pageIndex - 1 &&
        state.getSlotEntryPageByIndex()?.type == SlotPageType.timer;
    if (!onTarget && !onRestBefore) {
      return false;
    }

    final log = valuesFrom ?? (onTarget ? ref.read(gymLogProvider) : _draftFor(target));
    if (log == null || !isWorkoutLogComplete(repetitions: log.repetitions, weight: log.weight)) {
      return false;
    }

    if (onRestBefore) {
      setCurrentPage(target.pageIndex);
    }
    if (valuesFrom != null) {
      ref.read(gymLogProvider.notifier).copyValuesFrom(valuesFrom);
    }
    await logCurrentSet();
    return true;
  }

  void setShowExercisePages(bool value) {
    state = state.copyWith(showExercisePages: value);
    calculatePages();
    _savePrefs();
  }

  void setShowTimerPages(bool value) {
    state = state.copyWith(showTimerPages: value);
    calculatePages();
    _savePrefs();
  }

  void setAlertOnCountdownEnd(bool value) {
    state = state.copyWith(alertOnCountdownEnd: value);
    _savePrefs();
  }

  void setUseCountdownBetweenSets(bool value) {
    state = state.copyWith(useCountdownBetweenSets: value);
    _savePrefs();
  }

  void setCountdownDuration(int duration) {
    state = state.copyWith(countdownDuration: duration);
    _savePrefs();
  }

  /// Passing null resets the scope to the current routine
  void setLogScopeWeeks(int? weeks) {
    state = state.copyWith(logScopeWeeks: weeks, clearLogScopeWeeks: weeks == null);
    _savePrefs();
  }

  void setShowDistinctLogs(bool value) {
    state = state.copyWith(showDistinctLogs: value);
    _savePrefs();
  }

  void setShowWorkoutDuration(bool value) {
    state = state.copyWith(showWorkoutDuration: value);
    _savePrefs();
  }

  void setStickySetValues(bool value) {
    state = state.copyWith(stickySetValues: value);
    _savePrefs();
  }

  void setProgressiveOverload(bool value) {
    state = state.copyWith(progressiveOverload: value);
    _savePrefs();
  }

  /// Chooses the progressive overload [option] for the sets of [slotEntryId],
  /// null to go back to the planned values. The current set, if it belongs to
  /// that slot entry and isn't logged yet, is pre-filled again right away.
  void selectOverloadOption(int slotEntryId, OverloadOption? option) {
    final selected = {...state.selectedOverload};
    if (option == null) {
      selected.remove(slotEntryId);
    } else {
      selected[slotEntryId] = option;
    }
    state = state.copyWith(
      selectedOverload: selected,
      overloadDecided: {...state.overloadDecided, slotEntryId},
    );
    _saveProgress();

    final slotPage = state.getSlotEntryPageByIndex();
    if (slotPage != null &&
        slotPage.type == SlotPageType.log &&
        slotPage.setConfigData?.slotEntryId == slotEntryId &&
        !state.progressOf(slotPage.key).done) {
      startNewEntry();
    }
  }

  /// Chooses [option] for [slotEntryId] unless an option, also "as planned",
  /// was chosen for it already
  void applyDefaultOverload(int slotEntryId, OverloadOption option) {
    if (state.overloadDecided.contains(slotEntryId)) {
      return;
    }
    selectOverloadOption(slotEntryId, option);
  }

  void setListLayout(bool value) {
    state = state.copyWith(listLayout: value);
    _savePrefs();
  }

  /// Logs the set of the log page [slotPageKey] with [repetitions] and
  /// [weight], or corrects it when it was logged already, without the page
  /// being shown. Then starts the rest after it, if there is one.
  Future<void> logSetAt(String slotPageKey, {num? repetitions, num? weight}) async {
    final slotPage = state.getSlotPageByKey(slotPageKey);
    if (slotPage == null || slotPage.type != SlotPageType.log) {
      _logger.warning('logSetAt called for $slotPageKey, which is no log page');
      return;
    }

    final log = (state.progressOf(slotPageKey).loggedEntry?.copyWith() ?? _draftFor(slotPage))
      ..repetitions = repetitions
      ..weight = weight;
    if (log.id == null) {
      log.date = clock.now();
    }

    final wasDone = state.progressOf(slotPageKey).done;
    _updateProgress(slotPageKey, (p) => p.copyWith(done: true));
    try {
      final logs = ref.read(workoutLogProvider);
      if (log.id == null) {
        await logs.addEntry(log, dayId: state.dayId);
      } else {
        await logs.updateEntry(log);
      }
    } catch (_) {
      _updateProgress(slotPageKey, (p) => p.copyWith(done: wasDone));
      rethrow;
    }
    _clearRowDraft(slotPageKey);
    markSlotPageAsDone(slotPageKey, isDone: true, log: log);

    final timer = state.timerPageAfter(slotPage);
    if (!wasDone && timer != null) {
      setCurrentPage(timer.pageIndex);
    }
  }

  /// Corrects the set logged on the log page [slotPageKey] in the list
  /// layout: the old row is replaced by a new one with [repetitions] and
  /// [weight]. The rest keeps running as it is.
  Future<void> editLoggedSetAt(String slotPageKey, {num? repetitions, num? weight}) async {
    final old = state.progressOf(slotPageKey).loggedEntry;
    if (old == null) {
      return;
    }
    final log = await _resubmit(old, repetitions: repetitions, weight: weight);
    if (log == null) {
      return;
    }
    // A copy, see [markSlotPageAsDone]
    _updateProgress(slotPageKey, (p) => p.copyWith(loggedEntry: log.copyWith()));
  }

  /// Like [editLoggedSetAt] for the extra set at [index] of [slotEntryId]
  Future<void> editExtraSet(
    int slotEntryId,
    int index, {
    num? repetitions,
    num? weight,
  }) async {
    final old = state.extraLogs[slotEntryId]?.elementAtOrNull(index);
    if (old == null) {
      return;
    }
    final log = await _resubmit(old, repetitions: repetitions, weight: weight);
    if (log == null) {
      return;
    }
    // The extra sets may have changed during the write
    final logs = [...?state.extraLogs[slotEntryId]];
    final at = logs.indexWhere((l) => identical(l, old));
    if (at < 0) {
      return;
    }
    logs[at] = log;
    state = state.copyWith(extraLogs: {...state.extraLogs, slotEntryId: logs});
    _saveProgress();
  }

  /// Saves [old] with [repetitions] and [weight] as a new row, keeping its
  /// date and session, and deletes the old row. The new one is written first,
  /// so a failed write leaves the old set in place. Null if nothing changed.
  Future<Log?> _resubmit(Log old, {num? repetitions, num? weight}) async {
    if (old.repetitions == repetitions && old.weight == weight) {
      return null;
    }
    final log = old.copyWith()
      ..id = null
      ..repetitions = repetitions
      ..weight = weight;
    await ref.read(workoutLogProvider).addEntry(log, dayId: state.dayId);
    await _deleteLog(old);
    return log;
  }

  /// Undoes logging the set of the log page [slotPageKey], deleting its row
  Future<void> unlogSetAt(String slotPageKey) async {
    await _deleteLog(state.progressOf(slotPageKey).loggedEntry);
    _updateProgress(slotPageKey, (p) => p.copyWith(done: false, loggedEntry: null));
  }

  /// Sessions whose logs were deleted in this workout, checked by
  /// [discardEmptySessions] when gym mode is left
  final _sessionsToCheck = <String>{};

  /// Deletes the saved [log], remembering its session in case it is empty now
  Future<void> _deleteLog(Log? log) async {
    final id = log?.id;
    if (id == null) {
      return;
    }
    await ref.read(workoutLogProvider).deleteEntry(id);
    if (log!.sessionId case final sessionId?) {
      _sessionsToCheck.add(sessionId);
    }
  }

  /// Deletes the sessions that lost all their logs because sets were unchecked
  /// or removed in this workout, e.g. after checking a set and unchecking it
  /// again. Sessions with logs left, also of other exercises, stay.
  Future<void> discardEmptySessions() async {
    final sessions = {..._sessionsToCheck};
    _sessionsToCheck.clear();
    for (final sessionId in sessions) {
      if (!ref.mounted) {
        return;
      }
      try {
        await ref.read(workoutLogProvider).deleteSessionIfEmpty(sessionId);
      } catch (e, s) {
        _logger.warning('Could not check the session $sessionId for logs', e, s);
      }
    }
  }

  /// Removes a row from the set table of [slotEntryId] in the list layout:
  /// the planned set [pageKey], or the extra set at [extraIndex]. A logged set
  /// is deleted. [optionIndex] is the set of the chosen overload option the
  /// row showed, dropped so that no other row takes its place.
  Future<void> removeListRow(
    int slotEntryId, {
    String? pageKey,
    int? extraIndex,
    int? optionIndex,
  }) async {
    if (pageKey != null) {
      await _deleteLog(state.progressOf(pageKey).loggedEntry);
      state = state.copyWith(
        removedRows: {...state.removedRows, pageKey},
        progress: {...state.progress}..remove(pageKey),
      );
      _clearRowDraft(pageKey);
    }

    if (extraIndex != null) {
      final logs = [...?state.extraLogs[slotEntryId]];
      if (extraIndex >= 0 && extraIndex < logs.length) {
        await _deleteLog(logs.removeAt(extraIndex));
        state = state.copyWith(extraLogs: {...state.extraLogs, slotEntryId: logs});
      }
    }

    final option = state.selectedOverload[slotEntryId];
    if (option != null && optionIndex != null && optionIndex < option.sets.length) {
      state = state.copyWith(
        selectedOverload: {
          ...state.selectedOverload,
          slotEntryId: option.copyWith(sets: [...option.sets]..removeAt(optionIndex)),
        },
      );
    }
    _saveProgress();
  }

  /// Keeps the values entered for the set in the row [rowKey] of the list
  /// layout that isn't logged yet, also across leaving the workout
  void setRowDraft(String rowKey, {num? weight, num? repetitions}) {
    state = state.copyWith(
      rowDrafts: {...state.rowDrafts, rowKey: (weight: weight, repetitions: repetitions)},
    );
    _saveProgress();
  }

  void _clearRowDraft(String rowKey) {
    if (state.rowDrafts.containsKey(rowKey)) {
      state = state.copyWith(rowDrafts: {...state.rowDrafts}..remove(rowKey));
    }
  }

  /// Makes sure the server has every set logged in this workout: once it
  /// confirmed the local data, sets whose rows are gone (an upload it refused,
  /// a write lost with the session) are written again. Runs when a workout is
  /// continued; does nothing while the server can't confirm, e.g. offline.
  Future<void> verifyLoggedSets() async {
    final dayId = state.dayId;
    final logs = [
      for (final progress in state.progress.values)
        if (progress.done && progress.loggedEntry?.id != null) progress.loggedEntry!,
      ...state.extraLogs.values.expand((logs) => logs),
    ];
    if (logs.isEmpty) {
      return;
    }

    // Runs in the background, a failure only means no check this time
    try {
      final confirmed = await ref.read(serverConfirmationProvider)();
      // The workout may have ended or changed while waiting
      if (!confirmed || !ref.mounted || !state.isInitialized || state.dayId != dayId) {
        _logger.fine('Logged sets not verified, the server could not confirm them');
        return;
      }

      final resent = await ref.read(workoutLogRepositoryProvider).resubmitMissing(logs);
      _logger.info('Verified ${logs.length} logged sets, sent ${resent.length} again');
    } catch (e, s) {
      _logger.warning('Could not verify the logged sets', e, s);
    }
  }

  /// Logs a set of [slotEntryId] beyond its planned ones, e.g. the extra set
  /// of [OverloadType.moreSets] or one added in the list layout. [draftKey]
  /// is the row it was entered in, its draft is done with.
  Future<void> logExtraSet(
    int slotEntryId, {
    num? repetitions,
    num? weight,
    String? draftKey,
  }) async {
    final template = state.logPagesBySlotEntry
        .firstWhereOrNull((pages) => pages.first.setConfigData!.slotEntryId == slotEntryId)
        ?.last;
    if (template == null) {
      return;
    }

    final log = _draftFor(template)
      ..repetitions = repetitions
      ..weight = weight
      ..date = clock.now();
    await ref.read(workoutLogProvider).addEntry(log, dayId: state.dayId);
    state = state.copyWith(
      extraLogs: {
        ...state.extraLogs,
        slotEntryId: [...?state.extraLogs[slotEntryId], log],
      },
    );
    if (draftKey != null) {
      _clearRowDraft(draftKey);
    }
    _saveProgress();
  }

  /// Undoes [logExtraSet] for the extra set at [index] of [slotEntryId]
  Future<void> removeExtraSet(int slotEntryId, int index) async {
    final logs = [...?state.extraLogs[slotEntryId]];
    if (index < 0 || index >= logs.length) {
      return;
    }
    await _deleteLog(logs.removeAt(index));
    state = state.copyWith(extraLogs: {...state.extraLogs, slotEntryId: logs});
    _saveProgress();
  }

  void setShowWorkoutNotification(bool value) {
    state = state.copyWith(showWorkoutNotification: value);
    _savePrefs();
  }

  /// Applies [update] to the progress of the page with [key]
  void _updateProgress(String key, PageProgress Function(PageProgress) update) {
    state = state.copyWith(progress: {...state.progress, key: update(state.progressOf(key))});
    _saveProgress();
  }

  /// Starts the timer of the slot page with [key], unless it is already
  /// running.
  ///
  /// The start time lives in the gym state (not the timer widget) so the
  /// countdown continues when the page is disposed and re-created while
  /// navigating, e.g. when going back to correct a logged set during the
  /// rest period.
  void startTimerIfNeeded(String key) {
    final slotPage = state.getSlotPageByKey(key);
    if (slotPage == null) {
      _logger.warning('No slot page found for key $key');
      return;
    }
    if (state.progressOf(key).timerStartedAt != null) {
      return;
    }

    _updateProgress(key, (p) => p.copyWith(timerStartedAt: clock.now()));
    _logger.fine('Started timer for slot page $key');
  }

  /// [log] is the entry saved from this page during the current workout. It
  /// is kept in the page's progress so revisiting the page pre-fills the form
  /// with the saved values and saving updates the row instead of inserting a
  /// duplicate. Without [log], an entry saved before is kept.
  ///
  /// Saving a new entry, unlike correcting one, also (re)starts the rest timer
  /// that follows the set.
  void markSlotPageAsDone(String key, {required bool isDone, Log? log}) {
    final slotPage = state.getSlotPageByKey(key);
    if (slotPage == null) {
      _logger.warning('No slot page found for key $key');
      return;
    }

    final previousEntry = state.progressOf(key).loggedEntry;

    // A copy, so later edits in the form don't change the saved entry
    _updateProgress(
      key,
      (p) => p.copyWith(done: isDone, loggedEntry: log?.copyWith() ?? p.loggedEntry),
    );
    _logger.fine('Set done=$isDone for slot page $key');

    // Scrolling past the timer (e.g. "jump to") already started it
    final timerPage = state.getSlotEntryPageByIndex(slotPage.pageIndex + 1);
    final isNewEntry = previousEntry?.id != log?.id;
    if (isNewEntry && timerPage?.type == SlotPageType.timer) {
      _startRestOn(timerPage!, log: log);
    }
  }

  /// Starts the rest of [timerPage], unless the countdown on screen still
  /// runs: then the new rest ends when that one would have, so only what the
  /// rest belongs to (its minimum and maximum) changes, not the time left.
  ///
  /// A new rest is set to the maximum rest when [log] fell short of the most
  /// repetitions planned, else to the minimum, see [restPresetAfter].
  void _startRestOn(SlotPageEntry timerPage, {Log? log}) {
    final now = clock.now();
    final runningEnd = state.restEndsAt;
    final duration = state.restDurationFor(timerPage);
    if (runningEnd != null && runningEnd.isAfter(now) && duration != null) {
      final startedAt = runningEnd.subtract(duration);
      _updateProgress(timerPage.key, (p) => p.copyWith(timerStartedAt: startedAt));
      // The time left stays, so does the length it was set to
      final cues = ref.read(restPresetCueProvider.notifier);
      if (cues.state case final cue?) {
        cues.choose(cue.preset, timerPage.key);
      }
      return;
    }

    final preset = restPresetAfter(timerPage, repetitions: log?.repetitions);
    final maxRest = timerPage.setConfigData?.maxRestTime;
    // The rest is stored by its start, see [resetRest]
    final startedAt = preset == RestPreset.max
        ? now.add(Duration(seconds: maxRest!.toInt())).subtract(duration!)
        : now;
    _updateProgress(timerPage.key, (p) => p.copyWith(timerStartedAt: startedAt));
    if (preset != null) {
      ref.read(restPresetCueProvider.notifier).show(preset, timerPage.key);
    }
  }

  /// Replaces the exercise everywhere in the workout, also where it was added
  void replaceExercises({
    required int originalExerciseId,
    required Exercise newExercise,
  }) {
    state = state.copyWith(
      routine: state.routine.replaceExercise(originalExerciseId, newExercise),
      addedExercises: [
        for (final added in state.addedExercises)
          if (added.exercise.id == originalExerciseId)
            added.copyWith(exercise: newExercise)
          else
            added,
      ],
    );
    calculatePages();
    _logger.fine('Replaced exercise $originalExerciseId with ${newExercise.id}');
  }

  void addExerciseAfterPage(
    String pageEntryKey, {
    required Exercise newExercise,
  }) {
    final page = state.pages.firstWhereOrNull((p) => p.key == pageEntryKey);
    if (page == null) {
      _logger.warning('No page found for key $pageEntryKey');
      return;
    }

    // Ad-hoc set configs bypass routine hydration, so resolve the profile
    // default weight unit (kg/lb) here; the log draft picks it up from the
    // unit object.
    final profile = ref.read(userProfileProvider).value;
    final weightUnits = ref.read(routineWeightUnitProvider).value ?? const <WeightUnit>[];
    final defaultWeightUnitId = profile?.defaultWeightUnitId ?? WEIGHT_UNIT_KG;
    final defaultWeightUnit = weightUnits.firstWhereOrNull((u) => u.id == defaultWeightUnitId);

    state = state.copyWith(
      addedExercises: [
        ...state.addedExercises,
        AddedExercise(
          afterPageKey: pageEntryKey,
          exercise: newExercise,
          slotEntryId: page.slotPages.first.setConfigData!.slotEntryId,
          weightUnit: defaultWeightUnit,
        ),
      ],
    );
    calculatePages();
  }

  /// Resets the workout start time to now, e.g. when the user taps "start"
  void startWorkout() {
    _logger.fine('Setting workout start time');
    state = state.copyWith(workoutStart: clock.now());
    _saveProgress();
  }

  /// Ends the workout from the list layout: the stored progress is removed
  /// and every set value is reset, so opening the workout again starts fresh.
  ///
  /// Unlike [clear] the routine, day and start of the workout stay, since the
  /// session page shown next still saves the session with them. Marking the
  /// state as not initialized stops the rest timer and the notification, keeps
  /// the progress from being stored again and makes the next [open] start a
  /// new workout. The summary page clears the rest as before.
  Future<void> finishWorkout() async {
    _logger.fine('Finishing workout');
    state = state.copyWith(
      isInitialized: false,
      currentPage: 0,
      progress: const {},
      addedExercises: const [],
      selectedOverload: const {},
      overloadDecided: const {},
      extraLogs: const {},
      rowDrafts: const {},
      removedRows: const {},
    );
    await _clearProgress();
  }

  void clear() {
    _logger.fine('Clearing state');
    state = state.copyWith(
      isInitialized: false,
      pages: [],
      currentPage: 0,
      progress: const {},
      addedExercises: const [],
      selectedOverload: const {},
      overloadDecided: const {},
      extraLogs: const {},
      rowDrafts: const {},
      removedRows: const {},

      validUntil: clock.now().add(DEFAULT_DURATION),
      workoutStart: clock.now(),
    );
    _clearProgress();
  }
}

/// The two lengths a rest can be reset to
enum RestPreset { min, max }

/// Which length the rest on [timerPage] starts with after a set of
/// [repetitions]: the maximum rest when the set fell short of the most
/// repetitions planned (the maximum of a range, else the planned number), the
/// minimum once it reached them. Null for a rest that counts up.
RestPreset? restPresetAfter(SlotPageEntry timerPage, {num? repetitions}) {
  final config = timerPage.setConfigData;
  final minRest = config?.restTime;
  if (minRest == null) {
    return null;
  }
  final maxRest = config!.maxRestTime;
  final mostReps = config.maxRepetitions ?? config.repetitions;
  final fellShort = repetitions != null && mostReps != null && repetitions < mostReps;
  return fellShort && maxRest != null && maxRest > minRest ? RestPreset.max : RestPreset.min;
}

/// The length the rest on the timer page `timerKey` was last set to, and
/// `burstAt` when a checked set picked it, so the rest bar marks the chosen
/// button and points it out once
typedef RestPresetCue = ({RestPreset preset, String timerKey, DateTime? burstAt});

final restPresetCueProvider = NotifierProvider<RestPresetCueNotifier, RestPresetCue?>(
  RestPresetCueNotifier.new,
);

class RestPresetCueNotifier extends Notifier<RestPresetCue?> {
  @override
  RestPresetCue? build() => null;

  /// A checked set started the rest with [preset]
  void show(RestPreset preset, String timerKey) {
    state = (preset: preset, timerKey: timerKey, burstAt: clock.now());
  }

  /// The rest was set to [preset] otherwise, e.g. by hand: marked, no burst
  void choose(RestPreset preset, String timerKey) {
    state = (preset: preset, timerKey: timerKey, burstAt: null);
  }
}
