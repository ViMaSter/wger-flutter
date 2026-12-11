/*
 * This file is part of wger Workout Manager <https://github.com/wger-project>.
 * Copyright (c) 2020 - 2026 wger Team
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

/*
 * Repository for body weight network operations.
 */

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:wger/core/json.dart';
import 'package:wger/database/powersync/database.dart';
import 'package:wger/features/routines/models/log.dart';
import 'package:wger/features/routines/models/session.dart';
import 'package:wger/features/routines/models/weight_profile.dart';

final workoutLogRepositoryProvider = Provider<WorkoutLogRepository>((ref) {
  final db = ref.read(driftPowerSyncDatabase);
  return WorkoutLogRepository(db);
});

/// Local access to the `workout_log` table: writes (add/update/delete) plus a
/// per-exercise read stream and a lookup by ID. Reading logs grouped under
/// their parent session happens through `WorkoutSessionRepository.watchAllDrift`.
class WorkoutLogRepository {
  final _logger = Logger('WorkoutLogRepository');
  final DriftPowersyncDatabase _db;

  WorkoutLogRepository(this._db);

  /// Streams the logs for a single exercise, newest first, with their
  /// repetition and weight units attached.
  ///
  /// Only logs belonging to [routineId] are returned, pass null for all
  /// routines. [since] additionally restricts the result to logs on or after
  /// that point in time.
  Stream<List<Log>> watchLogsByExerciseDrift({
    int? routineId,
    required int exerciseId,
    DateTime? since,
  }) {
    _logger.finer(
      'Watching local logs for exercise $exerciseId, '
      'routine ${routineId ?? 'any'}, since ${since ?? 'always'}',
    );

    final query = _selectWithUnits();

    var whereCondition = _db.workoutLogTable.exerciseId.equals(exerciseId);
    if (routineId != null) {
      whereCondition &= _db.workoutLogTable.routineId.equals(routineId);
    }
    if (since != null) {
      whereCondition &= _db.workoutLogTable.date.isBiggerOrEqualValue(since);
    }
    query.where(whereCondition);
    query.orderBy([
      OrderingTerm(expression: _db.workoutLogTable.date, mode: OrderingMode.desc),
    ]);

    return query.watch().map((rows) => rows.map(_readWithUnits).toList());
  }

  /// The newest log of an exercise across all routines, with its units, or
  /// null if the exercise was never logged
  Future<Log?> getLatestLogByExercise(int exerciseId) async {
    final query = _selectWithUnits()
      ..where(_db.workoutLogTable.exerciseId.equals(exerciseId))
      ..orderBy([OrderingTerm(expression: _db.workoutLogTable.date, mode: OrderingMode.desc)])
      ..limit(1);
    final row = await query.getSingleOrNull();
    return row == null ? null : _readWithUnits(row);
  }

  /// The sets of the last session of an exercise that ended before [before],
  /// oldest first, with their units. Empty if there is none.
  ///
  /// The session is the one of the newest log before [before], logs without a
  /// session are grouped by calendar day instead. With [routineId] only the
  /// logs of that routine count.
  Future<List<Log>> getLastSessionLogsByExercise(
    int exerciseId, {
    required DateTime before,
    int? routineId,
  }) async {
    final latestQuery = _db.select(_db.workoutLogTable)
      ..where(
        (t) =>
            t.exerciseId.equals(exerciseId) &
            t.date.isSmallerThanValue(before) &
            (routineId == null ? const Constant(true) : t.routineId.equals(routineId)),
      )
      ..orderBy([(t) => OrderingTerm(expression: t.date, mode: OrderingMode.desc)])
      ..limit(1);
    final latest = await latestQuery.getSingleOrNull();
    if (latest == null) {
      return [];
    }

    var condition =
        _db.workoutLogTable.exerciseId.equals(exerciseId) &
        _db.workoutLogTable.date.isSmallerThanValue(before);
    if (routineId != null) {
      condition &= _db.workoutLogTable.routineId.equals(routineId);
    }
    if (latest.sessionId != null) {
      condition &= _db.workoutLogTable.sessionId.equals(latest.sessionId!);
    } else {
      final localDate = latest.date.toLocal();
      final dayStart = DateTime(localDate.year, localDate.month, localDate.day);
      final nextDay = DateTime(localDate.year, localDate.month, localDate.day + 1);
      condition &=
          _db.workoutLogTable.sessionId.isNull() &
          _db.workoutLogTable.date.isBiggerOrEqualValue(dayStart) &
          _db.workoutLogTable.date.isSmallerThanValue(nextDay);
    }

    final query = _selectWithUnits()
      ..where(condition)
      ..orderBy([OrderingTerm(expression: _db.workoutLogTable.date)]);
    return (await query.get()).map(_readWithUnits).toList();
  }

  /// The distinct weights above zero ever logged for an exercise, ascending.
  ///
  /// With [weightUnitId] only the logs in that unit, so kg and lb weights
  /// don't mix. Logs store two decimals, so 1.875 shows up as 1.87 or 1.88.
  Future<List<num>> getDistinctWeightsByExercise(int exerciseId, {int? weightUnitId}) async {
    final weight = _db.workoutLogTable.weight;
    var condition = _db.workoutLogTable.exerciseId.equals(exerciseId) & weight.isBiggerThanValue(0);
    if (weightUnitId != null) {
      condition &= _db.workoutLogTable.weightUnitId.equals(weightUnitId);
    }

    final query = _db.selectOnly(_db.workoutLogTable, distinct: true)
      ..addColumns([weight])
      ..where(condition)
      ..orderBy([OrderingTerm(expression: weight)]);
    return (await query.get()).map((row) => row.read(weight)).nonNulls.toList();
  }

  /// Whether any of [slotEntryIds] of [routineId] was logged from [since] up
  /// to [before], e.g. whether a day was trained since its routine started
  Future<bool> hasLogsForSlotEntries(
    int routineId,
    List<int> slotEntryIds, {
    required DateTime since,
    required DateTime before,
  }) async {
    if (slotEntryIds.isEmpty) {
      return false;
    }
    final query = _db.select(_db.workoutLogTable)
      ..where(
        (t) =>
            t.routineId.equals(routineId) &
            t.slotEntryId.isIn(slotEntryIds) &
            t.date.isBiggerOrEqualValue(since) &
            t.date.isSmallerThanValue(before),
      )
      ..limit(1);
    return await query.getSingleOrNull() != null;
  }

  /// The sets of the last [limit] sessions before [before], newest session
  /// first and each oldest set first, with their units. Logs without a
  /// session are grouped by calendar day.
  ///
  /// Leaves out the logs of [excludeRoutineId] from [excludeSince] on, the
  /// current run of a routine, so only what came before it is returned.
  Future<List<List<Log>>> getSessionsBefore({
    required DateTime before,
    int? excludeRoutineId,
    DateTime? excludeSince,
    int limit = 14,
  }) async {
    final log = _db.workoutLogTable;
    var condition = log.date.isSmallerThanValue(before);
    if (excludeRoutineId != null) {
      // NULL-safe: logs without a routine stay in
      var current = log.routineId.equals(excludeRoutineId);
      if (excludeSince != null) {
        current &= log.date.isBiggerOrEqualValue(excludeSince);
      }
      condition &= current.not() | log.routineId.isNull();
    }
    final query = _selectWithUnits()
      ..where(condition)
      ..orderBy([OrderingTerm(expression: log.date, mode: OrderingMode.desc)])
      ..limit(limit * 60);

    final sessions = <String, List<Log>>{};
    for (final row in await query.get()) {
      final entry = _readWithUnits(row);
      final local = entry.date.toLocal();
      final key = entry.sessionId ?? 'day:${local.year}-${local.month}-${local.day}';
      if (!sessions.containsKey(key) && sessions.length == limit) {
        continue;
      }
      sessions.putIfAbsent(key, () => []).add(entry);
    }
    return [for (final logs in sessions.values) logs.reversed.toList()];
  }

  /// Writes those of [logs] again whose rows are gone, keeping their IDs so
  /// the server treats a repeat as the same set, and returns them.
  ///
  /// Meant for after the server confirmed the local data (see
  /// `waitForServerConfirmation`): a row missing then is one the server
  /// doesn't have, e.g. an upload it refused. A session that is gone too is
  /// replaced by the one for the log's day.
  Future<List<Log>> resubmitMissing(List<Log> logs) async {
    final ids = logs.map((log) => log.id).nonNulls.toList();
    if (ids.isEmpty) {
      return [];
    }
    final present = (await getLogsByIds(ids)).map((log) => log.id).toSet();
    final missing = logs.where((log) => log.id != null && !present.contains(log.id)).toList();

    for (final log in missing) {
      final copy = log.copyWith();
      final sessionId = copy.sessionId;
      if (sessionId != null) {
        final session = await (_db.select(
          _db.workoutSessionTable,
        )..where((t) => t.id.equals(sessionId))).getSingleOrNull();
        if (session == null) {
          copy.sessionId = null;
        }
      }
      await addLocalDrift(copy);
      _logger.info('Sent the logged set ${log.id} again, the server did not have it');
    }
    return missing;
  }

  /// The logs with one of the [ids] that exist locally, with their units
  Future<List<Log>> getLogsByIds(List<String> ids) async {
    final query = _selectWithUnits()..where(_db.workoutLogTable.id.isIn(ids));
    return (await query.get()).map(_readWithUnits).toList();
  }

  JoinedSelectStatement<HasResultSet, dynamic> _selectWithUnits() {
    return _db.select(_db.workoutLogTable).join([
      leftOuterJoin(
        _db.routineRepetitionUnitTable,
        _db.routineRepetitionUnitTable.id.equalsExp(_db.workoutLogTable.repetitionsUnitId),
      ),
      leftOuterJoin(
        _db.routineWeightUnitTable,
        _db.routineWeightUnitTable.id.equalsExp(_db.workoutLogTable.weightUnitId),
      ),
    ]);
  }

  Log _readWithUnits(TypedResult row) {
    final log = row.readTable(_db.workoutLogTable);
    final repetitionUnit = row.readTableOrNull(_db.routineRepetitionUnitTable);
    if (repetitionUnit != null) {
      log.repetitionUnit = repetitionUnit;
    }
    final weightUnit = row.readTableOrNull(_db.routineWeightUnitTable);
    if (weightUnit != null) {
      log.weightUnit = weightUnit;
    }
    return log;
  }

  Future<void> deleteLocalDrift(String id) async {
    _logger.finer('Deleting local workout log entry $id');
    await (_db.delete(_db.workoutLogTable)..where((t) => t.id.equals(id))).go();
  }

  /// Deletes the session [sessionId] once no log refers to it any more, e.g.
  /// after every set logged in a workout was undone. A session that still has
  /// logs, also of other exercises, stays. True if it was deleted.
  Future<bool> deleteSessionIfEmpty(String sessionId) => _db.transaction(() async {
    final remaining =
        await (_db.select(_db.workoutLogTable)
              ..where((t) => t.sessionId.equals(sessionId))
              ..limit(1))
            .get();
    if (remaining.isNotEmpty) {
      return false;
    }
    final deleted = await (_db.delete(
      _db.workoutSessionTable,
    )..where((t) => t.id.equals(sessionId))).go();
    _logger.finer('Deleted empty session $sessionId: ${deleted > 0}');
    return deleted > 0;
  });

  /// Logs store two decimals: a weight with more (an add-on of 0.625) would
  /// be refused by the server on upload, so every write goes through here
  void _roundWeight(Log log) {
    final weight = log.weight;
    if (weight != null) {
      log.weight = loggableWeight(weight);
    }
  }

  Future<void> updateLocalDrift(Log log) async {
    _logger.finer('Updating local workout log entry ${log.id}');
    _roundWeight(log);
    final stmt = _db.update(_db.workoutLogTable)..where((t) => t.id.equals(log.id!));
    await stmt.write(log.toCompanion());
  }

  /// Persist a new workout log locally.
  ///
  /// If the log was created without a [Log.sessionId], the matching session is
  /// reused or, if none exists yet, a fresh one is created with [dayId]. Days
  /// that need logs to advance look sessions up by their day, so a lazy session
  /// without one stalls the routine's date sequence (issue wger#2460).
  ///
  /// Wrapping both writes in a Drift transaction guarantees atomicity: a
  /// partial failure either commits both rows or neither, so we never end
  /// up with an orphan session locally.
  Future<void> addLocalDrift(Log log, {int? dayId}) async {
    _logger.finer('Adding local workout log entry ${log.date}');
    _roundWeight(log);

    await _db.transaction(() async {
      log.sessionId ??= await _sessionIdFor(log, dayId: dayId);

      final inserted = await _db.into(_db.workoutLogTable).insertReturning(log.toCompanion());
      log.id = inserted.id;
    });
  }

  /// The session a log without one belongs to, creating it if nothing fits.
  ///
  /// In order: a session the log falls into, then the most recent session that
  /// is still open and started no more than [sessionMaxDuration] ago, then one
  /// on the same day that carries no time at all, otherwise a new one. The first
  /// three mirror what the server does for logs uploaded without a session.
  Future<String?> _sessionIdFor(Log log, {int? dayId}) async {
    final at = dateToUtcIso8601(log.date);

    final covering =
        await (_db.select(_db.workoutSessionTable)
              ..where(
                (t) =>
                    t.routineId.equalsNullable(log.routineId) &
                    t.datetimeStart.isSmallerOrEqualValue(at) &
                    t.datetimeEnd.isBiggerOrEqualValue(at),
              )
              ..limit(1))
            .getSingleOrNull();
    if (covering != null) {
      return covering.id;
    }

    final windowStart = dateToUtcIso8601(log.date.subtract(sessionMaxDuration));
    final open =
        await (_db.select(_db.workoutSessionTable)
              ..where(
                (t) =>
                    t.routineId.equalsNullable(log.routineId) &
                    t.datetimeEnd.isNull() &
                    t.datetimeStart.isBiggerOrEqualValue(windowStart) &
                    t.datetimeStart.isSmallerOrEqualValue(at),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.datetimeStart)])
              ..limit(1))
            .getSingleOrNull();
    if (open != null) {
      return open.id;
    }

    // The start has to be set, otherwise the lookups above can never find this
    // session again and every further log would create one of its own. The day
    // is set so the routine's date sequence advances (issue wger#2460).
    final created = await _db
        .into(_db.workoutSessionTable)
        .insertReturning(
          WorkoutSession(
            routineId: log.routineId,
            dayId: dayId,
            datetimeStart: log.date,
          ).toCompanion(),
        );
    _logger.finer('Created lazy session ${created.id} for log');

    return created.id;
  }
}
