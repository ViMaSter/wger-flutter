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

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:wger/core/consts.dart';
import 'package:wger/features/measurements/providers/body_weight_provider.dart';
import 'package:wger/features/routines/bodyweight_load.dart';
import 'package:wger/features/routines/models/log.dart';
import 'package:wger/features/routines/models/overload_option.dart';
import 'package:wger/features/routines/models/weight_profile.dart';
import 'package:wger/features/routines/progressive_overload.dart';
import 'package:wger/features/routines/providers/weight_profiles_notifier.dart';
import 'package:wger/features/routines/providers/workout_logs_repository.dart';

part 'progressive_overload_notifier.g.dart';

/// The progressive overload options for [exerciseId], based on its last
/// session before [before] (the start of the running workout, so its own sets
/// don't count), its first [plannedSets] sets (all when null) and the
/// repetition range [minReps]..[maxReps].
///
/// The known weights are those of the weight profile assigned to the exercise
/// and those logged before in the weight unit of the last set.
@riverpod
Future<OverloadSuggestions> overloadSuggestions(
  Ref ref, {
  required int exerciseId,
  required DateTime before,
  num? minReps,
  num? maxReps,
  int? plannedSets,
  int? routineId,
}) async {
  final profile = await ref.watch(
    weightProfilesProvider.selectAsync((state) => state.profileFor(exerciseId)),
  );
  final repository = ref.read(workoutLogRepositoryProvider);
  // The last time in this routine: the same exercise done in another
  // routine in between (other slot, other repetitions) isn't what this set
  // builds on. Any routine when this one has none yet.
  var lastSession = routineId == null
      ? const <Log>[]
      : comparableSets(
          await repository.getLastSessionLogsByExercise(
            exerciseId,
            before: before,
            routineId: routineId,
          ),
        );
  if (lastSession.isEmpty) {
    lastSession = comparableSets(
      await repository.getLastSessionLogsByExercise(exerciseId, before: before),
    );
  }

  final logged = lastSession.isEmpty
      ? const <num>[]
      : await repository.getDistinctWeightsByExercise(
          exerciseId,
          weightUnitId: lastSession.last.weightUnitId,
        );
  final knownWeights = knownWeightsOf(
    profile == null ? const [] : achievableWeights(profile),
    logged,
  );

  final sets = [
    for (final log in lastSession) OverloadSet(weight: log.weight, repetitions: log.repetitions!),
  ];

  // Assisted and bodyweight exercises are compared in load, the bodyweight of
  // each set's day plus or minus its weight
  final kind = loadKindOf(weightUnitId: lastSession.lastOrNull?.weightUnitId, profile: profile);
  final readings = kind == LoadKind.plain || lastSession.isEmpty
      ? const <BodyWeightReading>[]
      : await ref.watch(bodyWeightsKgProvider.future);
  final space = LoadSpace(kind, bodyweightOn(readings, before));
  if (!space.active) {
    return OverloadSuggestions(
      lastSession: lastSession,
      options: calculateOverloadOptions(
        lastSession: sets,
        availableWeights: knownWeights,
        minReps: minReps,
        maxReps: maxReps,
        plannedSets: plannedSets,
      ),
      hasAvailableWeights: profile != null,
      profile: profile,
      knownWeights: knownWeights,
      baselineVolume: overloadVolume(overloadBaseline(sets, plannedSets: plannedSets)),
      loadSpace: space,
    );
  }

  final loads = [
    for (final (i, log) in lastSession.indexed)
      space.setToLoad(sets[i], bodyweightThen: bodyweightOn(readings, log.date)),
  ];
  // No assistance at all is the heaviest an assisted machine goes
  final availableLoads = {
    for (final w in [if (kind == LoadKind.assisted) 0, ...knownWeights]) space.toLoad(w)!,
  }.toList()..sort();
  final options = [
    for (final option in calculateOverloadOptions(
      lastSession: loads,
      availableWeights: availableLoads,
      minReps: minReps,
      maxReps: maxReps,
      plannedSets: plannedSets,
    ))
      option.copyWith(sets: [for (final set in option.sets) space.setToLogged(set)]),
  ].where((option) => option.sets.every((set) => (set.weight ?? 0) >= 0)).toList();
  return OverloadSuggestions(
    lastSession: lastSession,
    options: options,
    hasAvailableWeights: profile != null,
    profile: profile,
    knownWeights: knownWeights,
    baselineVolume: overloadVolume(overloadBaseline(loads, plannedSets: plannedSets)),
    loadSpace: space,
    lastSessionLoads: loads,
  );
}

/// The [profileWeights] and the [loggedWeights], ascending, each as a log
/// stores it ([loggableWeight]): suggestions are logged as they are, and the
/// plate math finds the exact weight again ([loadoutFor]). A logged weight
/// within two decimals of a profile weight is that weight: 1.875 is logged as
/// 1.88, or 1.87 by older versions.
List<num> knownWeightsOf(List<num> profileWeights, List<num> loggedWeights) {
  final known = <num>{for (final w in profileWeights) loggableWeight(w)};
  for (final logged in loggedWeights) {
    if (!profileWeights.any((w) => (w - logged).abs() < 0.01 - 1e-9) &&
        !known.any((w) => (w - logged).abs() < weightTolerance)) {
      known.add(logged);
    }
  }
  return known.toList()..sort();
}

/// The sets of [logs] whose volume can be compared: counted in repetitions,
/// or in the time unit of the last set (a plank's seconds count like
/// repetitions), and, with a weight, in the weight unit of the last set. A
/// weight added to the body ([WEIGHT_UNIT_BODY_WEIGHT]) is in kg.
List<Log> comparableSets(List<Log> logs) {
  int? weightGroup(int? unitId) => unitId == WEIGHT_UNIT_BODY_WEIGHT ? WEIGHT_UNIT_KG : unitId;
  final last = logs.lastOrNull;
  final unitId = weightGroup(last?.weightUnitId);
  final repUnitId = isTimeUnit(last?.repetitionsUnitId)
      ? last!.repetitionsUnitId
      : REP_UNIT_REPETITIONS_ID;
  return logs
      .where(
        (log) =>
            log.repetitions != null &&
            log.repetitions! > 0 &&
            log.repetitionsUnitId == repUnitId &&
            (log.weight == null || log.weight == 0 || weightGroup(log.weightUnitId) == unitId),
      )
      .toList();
}

/// Whether [repetitionsUnitId] counts time (seconds or minutes) instead of repetitions
bool isTimeUnit(int? repetitionsUnitId) =>
    repetitionsUnitId == REP_UNIT_SECONDS_ID || repetitionsUnitId == REP_UNIT_MINUTES_ID;
