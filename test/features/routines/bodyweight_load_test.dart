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

import 'package:flutter_test/flutter_test.dart';
import 'package:wger/core/consts.dart';
import 'package:wger/features/routines/bodyweight_load.dart';
import 'package:wger/features/routines/models/overload_option.dart';
import 'package:wger/features/routines/models/weight_profile.dart';

void main() {
  group('bodyweightOn', () {
    final readings = <BodyWeightReading>[
      (date: DateTime(2026, 11, 1, 7), kg: 88),
      (date: DateTime(2026, 11, 20, 7), kg: 92),
    ];

    test('the latest reading on or before the day', () {
      expect(bodyweightOn(readings, DateTime(2026, 11, 10)), 88);
      expect(bodyweightOn(readings, DateTime(2026, 12, 3)), 92);
    });

    test('a reading later on the same day counts for that day', () {
      expect(bodyweightOn(readings, DateTime(2026, 11, 20, 6)), 92);
    });

    test('before the first reading, the earliest one', () {
      expect(bodyweightOn(readings, DateTime(2026, 10, 1)), 88);
    });

    test('unknown without readings', () {
      expect(bodyweightOn(const [], DateTime(2026, 11, 10)), isNull);
    });
  });

  group('loadKindOf', () {
    const stack = WeightProfile(id: 'p', name: 'Assist', kind: WeightProfileKind.linear);

    test('an assisting profile wins over the unit', () {
      expect(
        loadKindOf(weightUnitId: WEIGHT_UNIT_KG, profile: stack.copyWith(assists: true)),
        LoadKind.assisted,
      );
    });

    test('the Body Weight unit adds to the body', () {
      expect(loadKindOf(weightUnitId: WEIGHT_UNIT_BODY_WEIGHT, profile: null), LoadKind.bodyweight);
    });

    test('anything else is the logged weight', () {
      expect(loadKindOf(weightUnitId: WEIGHT_UNIT_KG, profile: stack), LoadKind.plain);
    });
  });

  group('LoadSpace', () {
    test('assisted: bodyweight minus the counterweight, and back', () {
      const space = LoadSpace(LoadKind.assisted, 90);
      expect(space.toLoad(20), 70);
      expect(space.toLoad(20, bodyweightThen: 85), 65);
      expect(space.toLoad(100), 0, reason: 'more assistance than bodyweight moves nothing');
      expect(space.toLogged(76), 14);
      expect(space.toLogged(95), -5, reason: 'beyond bodyweight is out of reach');
    });

    test('bodyweight: bodyweight plus the added weight, and back', () {
      const space = LoadSpace(LoadKind.bodyweight, 90);
      expect(space.toLoad(0), 90);
      expect(space.toLoad(5, bodyweightThen: 88), 93);
      expect(space.toLogged(97.5), 7.5);
    });

    test('results are logged with two decimals', () {
      expect(const LoadSpace(LoadKind.assisted, 80).toLogged(70.375), 9.63);
    });

    test('unknown bodyweight and plain exercises keep the weight', () {
      for (final space in [const LoadSpace(LoadKind.assisted, null), LoadSpace.plain]) {
        expect(space.active, isFalse);
        expect(space.toLoad(20), 20);
        expect(space.toLogged(20), 20);
      }
    });

    test('sets convert their weight and keep their repetitions', () {
      const space = LoadSpace(LoadKind.assisted, 90);
      expect(
        space.setToLoad(const OverloadSet(weight: 20, repetitions: 5)),
        const OverloadSet(weight: 70, repetitions: 5),
      );
      expect(
        space.setToLogged(const OverloadSet(weight: 70, repetitions: 5)),
        const OverloadSet(weight: 20, repetitions: 5),
      );
    });
  });
}
