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

import 'dart:math';

import 'package:wger/core/consts.dart';
import 'package:wger/features/routines/models/overload_option.dart';
import 'package:wger/features/routines/models/weight_profile.dart';

/// A reading of the official body weight, see MeasurementRepository.getBodyWeightsKg
typedef BodyWeightReading = ({DateTime date, double kg});

/// The bodyweight on [day]: the latest reading on or before it (that whole
/// day), else the earliest one after it, null without readings. [readings]
/// are sorted oldest first.
num? bodyweightOn(List<BodyWeightReading> readings, DateTime day) {
  if (readings.isEmpty) {
    return null;
  }
  final end = DateTime(day.year, day.month, day.day + 1);
  BodyWeightReading? latest;
  for (final r in readings) {
    if (!r.date.isBefore(end)) {
      break;
    }
    latest = r;
  }
  return (latest ?? readings.first).kg;
}

/// How the logged weight of an exercise relates to the load it moves
enum LoadKind {
  /// The logged weight is the load
  plain,

  /// The equipment helps (its profile [WeightProfile.assists]): the load is
  /// the bodyweight minus the logged counterweight
  assisted,

  /// wger's Body Weight unit, e.g. the plank: the load is the bodyweight plus
  /// the logged added weight
  bodyweight,
}

/// The [LoadKind] of an exercise from the weight unit of its sets and its
/// assigned weight profile
LoadKind loadKindOf({required int? weightUnitId, required WeightProfile? profile}) =>
    profile?.assists == true
    ? LoadKind.assisted
    : weightUnitId == WEIGHT_UNIT_BODY_WEIGHT
    ? LoadKind.bodyweight
    : LoadKind.plain;

/// Converts between logged weights and the load moved, for exercises whose
/// load depends on bodyweight. Overload is compared in load: with more
/// assistance being easier, "heavier" is less assistance, and the same set
/// after gaining bodyweight is more. Without a known [bodyweight] (or for
/// [LoadKind.plain]) both directions keep the weight as it is.
class LoadSpace {
  final LoadKind kind;

  /// Today's bodyweight, null when unknown
  final num? bodyweight;

  const LoadSpace(this.kind, this.bodyweight);

  static const plain = LoadSpace(LoadKind.plain, null);

  /// Whether weights are converted at all
  bool get active => kind != LoadKind.plain && bodyweight != null;

  /// The load of [weight], with the bodyweight of the day it was logged
  /// ([bodyweightThen]) or today's
  num? toLoad(num? weight, {num? bodyweightThen}) {
    if (!active) {
      return weight;
    }
    final bw = bodyweightThen ?? bodyweight!;
    return switch (kind) {
      LoadKind.assisted => max(0, bw - (weight ?? 0)),
      LoadKind.bodyweight => bw + (weight ?? 0),
      LoadKind.plain => weight,
    };
  }

  /// The weight to log for [load] today, as a log stores it. Below zero when
  /// the load can't be reached: more than bodyweight on an assisted machine,
  /// less than bodyweight with added weight.
  num? toLogged(num? load) {
    if (!active || load == null) {
      return load;
    }
    return switch (kind) {
      LoadKind.assisted => loggableWeight(bodyweight! - load),
      LoadKind.bodyweight => loggableWeight(load - bodyweight!),
      LoadKind.plain => load,
    };
  }

  OverloadSet setToLoad(OverloadSet set, {num? bodyweightThen}) => OverloadSet(
    weight: toLoad(set.weight, bodyweightThen: bodyweightThen),
    repetitions: set.repetitions,
  );

  OverloadSet setToLogged(OverloadSet set) =>
      OverloadSet(weight: toLogged(set.weight), repetitions: set.repetitions);
}
