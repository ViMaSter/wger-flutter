// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'muscle_overload_notifier.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The overload per muscle group for the day of [entries] of routine [routineId] in
/// the workout started at [before], null unless something was trained before.
/// Offered on every session, whatever the routine and its dates.
///
/// [entries] are the day's planned exercises. Today's muscle groups are
/// compared to the recent session, of any routine, that overlaps them the most:
/// how they were trained last.

@ProviderFor(muscleOverloadPlan)
final muscleOverloadPlanProvider = MuscleOverloadPlanFamily._();

/// The overload per muscle group for the day of [entries] of routine [routineId] in
/// the workout started at [before], null unless something was trained before.
/// Offered on every session, whatever the routine and its dates.
///
/// [entries] are the day's planned exercises. Today's muscle groups are
/// compared to the recent session, of any routine, that overlaps them the most:
/// how they were trained last.

final class MuscleOverloadPlanProvider
    extends
        $FunctionalProvider<
          AsyncValue<MuscleOverloadPlan?>,
          MuscleOverloadPlan?,
          FutureOr<MuscleOverloadPlan?>
        >
    with $FutureModifier<MuscleOverloadPlan?>, $FutureProvider<MuscleOverloadPlan?> {
  /// The overload per muscle group for the day of [entries] of routine [routineId] in
  /// the workout started at [before], null unless something was trained before.
  /// Offered on every session, whatever the routine and its dates.
  ///
  /// [entries] are the day's planned exercises. Today's muscle groups are
  /// compared to the recent session, of any routine, that overlaps them the most:
  /// how they were trained last.
  MuscleOverloadPlanProvider._({
    required MuscleOverloadPlanFamily super.from,
    required ({int routineId, DateTime before, PlannedEntries entries}) super.argument,
  }) : super(
         retry: null,
         name: r'muscleOverloadPlanProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$muscleOverloadPlanHash();

  @override
  String toString() {
    return r'muscleOverloadPlanProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $FutureProviderElement<MuscleOverloadPlan?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<MuscleOverloadPlan?> create(Ref ref) {
    final argument = this.argument as ({int routineId, DateTime before, PlannedEntries entries});
    return muscleOverloadPlan(
      ref,
      routineId: argument.routineId,
      before: argument.before,
      entries: argument.entries,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is MuscleOverloadPlanProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$muscleOverloadPlanHash() => r'41d96f8c51c7a87950712aadfb11d297986a51ec';

/// The overload per muscle group for the day of [entries] of routine [routineId] in
/// the workout started at [before], null unless something was trained before.
/// Offered on every session, whatever the routine and its dates.
///
/// [entries] are the day's planned exercises. Today's muscle groups are
/// compared to the recent session, of any routine, that overlaps them the most:
/// how they were trained last.

final class MuscleOverloadPlanFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<MuscleOverloadPlan?>,
          ({int routineId, DateTime before, PlannedEntries entries})
        > {
  MuscleOverloadPlanFamily._()
    : super(
        retry: null,
        name: r'muscleOverloadPlanProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The overload per muscle group for the day of [entries] of routine [routineId] in
  /// the workout started at [before], null unless something was trained before.
  /// Offered on every session, whatever the routine and its dates.
  ///
  /// [entries] are the day's planned exercises. Today's muscle groups are
  /// compared to the recent session, of any routine, that overlaps them the most:
  /// how they were trained last.

  MuscleOverloadPlanProvider call({
    required int routineId,
    required DateTime before,
    required PlannedEntries entries,
  }) => MuscleOverloadPlanProvider._(
    argument: (routineId: routineId, before: before, entries: entries),
    from: this,
  );

  @override
  String toString() => r'muscleOverloadPlanProvider';
}
