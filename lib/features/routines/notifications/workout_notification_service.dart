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
import 'dart:ui';

import 'package:extended_image/extended_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:wger/features/routines/notifications/workout_notification_content.dart';
import 'package:wger/features/routines/notifications/workout_reminder.dart';
import 'package:wger/features/routines/notifications/workout_rest_warning.dart';
import 'package:wger/l10n/generated/app_localizations.dart';

const WORKOUT_NOTIFICATION_ACTION_LOG_SET = 'log_set';
const WORKOUT_NOTIFICATION_ACTION_SKIP_REST = 'skip_rest';
const WORKOUT_NOTIFICATION_ACTION_EXTEND_REST = 'extend_rest';

/// The buttons of the rest timer: -/+ [REST_ADJUST_STEP], reset to the maximum
const WORKOUT_NOTIFICATION_ACTION_SHORTEN_REST = 'shorten_rest';
const WORKOUT_NOTIFICATION_ACTION_LENGTHEN_REST = 'lengthen_rest';
const WORKOUT_NOTIFICATION_ACTION_MAX_REST = 'max_rest';

/// The main isolate receives notification actions on this port
const WORKOUT_NOTIFICATION_PORT = 'wger_workout_actions';

/// Runs in a separate isolate without the gym state, so it only forwards the
/// action. Without a running app nothing is logged, the user is sent there.
@pragma('vm:entry-point')
Future<void> workoutNotificationBackgroundHandler(NotificationResponse response) async {
  final port = IsolateNameServer.lookupPortByName(WORKOUT_NOTIFICATION_PORT);
  if (port != null) {
    port.send([response.actionId, response.payload, response.input]);
    return;
  }

  final locale = basicLocaleListResolution(
    PlatformDispatcher.instance.locales,
    AppLocalizations.supportedLocales,
  );
  final labels = WorkoutNotificationLabels.of(lookupAppLocalizations(locale));
  final service = LocalWorkoutNotificationService();
  await service.initialize(labels);
  await service.showNotLogged(labels);
}

/// Shows the workout notifications on the platform.
///
/// The controls and the rest alarm share one notification, so the alarm
/// replaces the controls in place when it fires.
abstract class WorkoutNotificationService {
  /// Whether the platform has the ongoing controls notification
  bool get supportsControls;

  /// Registers the actions, before anything else is shown
  Future<void> initialize(WorkoutNotificationLabels labels);

  Future<void> requestPermissions(WorkoutNotificationLabels labels);

  /// Whether rest alarms fire on time. Without, Android may delay them.
  Future<bool> canScheduleExactAlarms();

  /// Sends the user to the system setting for exact alarms
  Future<void> requestExactAlarms();

  Future<void> scheduleRestAlarm(RestAlarm alarm, WorkoutNotificationLabels labels);

  /// Schedules [warning], replacing an earlier one. Separate from the rest
  /// notification, so it is also kept with gym mode on screen.
  Future<void> scheduleRestWarning(RestWarning warning, WorkoutNotificationLabels labels);

  /// Removes a pending or shown rest warning
  Future<void> cancelRestWarning();

  Future<void> showControls(WorkoutControls controls, WorkoutNotificationLabels labels);

  /// Tells the user that an action was not carried out and the app is needed
  Future<void> showNotLogged(WorkoutNotificationLabels labels);

  /// Removes the shown notification and a pending rest alarm, not the
  /// reminder
  Future<void> cancelAll();

  /// Schedules [reminder], replacing an earlier one. Separate from the rest
  /// notification, so it survives [cancelAll].
  Future<void> scheduleReminder(MissingEntriesReminder reminder);

  /// Removes a pending or shown reminder
  Future<void> cancelReminder();

  /// Lets the platform suspend the app again after an action
  Future<void> actionHandled();

  /// Payloads of notifications tapped while the app runs, actions excluded
  Stream<String?> get taps;

  /// The payload of the notification whose tap started the app, null if the
  /// app was started otherwise. Only returned once per app start.
  Future<String?> takeLaunchPayload();
}

/// For platforms without workout notifications
class NoopWorkoutNotificationService implements WorkoutNotificationService {
  @override
  bool get supportsControls => false;

  @override
  Future<void> initialize(WorkoutNotificationLabels labels) async {}

  @override
  Future<void> requestPermissions(WorkoutNotificationLabels labels) async {}

  @override
  Future<bool> canScheduleExactAlarms() async => true;

  @override
  Future<void> requestExactAlarms() async {}

  @override
  Future<void> scheduleRestAlarm(RestAlarm alarm, WorkoutNotificationLabels labels) async {}

  @override
  Future<void> scheduleRestWarning(RestWarning warning, WorkoutNotificationLabels labels) async {}

  @override
  Future<void> cancelRestWarning() async {}

  @override
  Future<void> showControls(WorkoutControls controls, WorkoutNotificationLabels labels) async {}

  @override
  Future<void> showNotLogged(WorkoutNotificationLabels labels) async {}

  @override
  Future<void> cancelAll() async {}

  @override
  Future<void> scheduleReminder(MissingEntriesReminder reminder) async {}

  @override
  Future<void> cancelReminder() async {}

  @override
  Stream<String?> get taps => const Stream.empty();

  @override
  Future<String?> takeLaunchPayload() async => null;

  @override
  Future<void> actionHandled() async {}
}

/// Android and iOS, via flutter_local_notifications
class LocalWorkoutNotificationService implements WorkoutNotificationService {
  static const _notificationId = 1;
  static const _reminderId = 2;
  static const _restWarningId = 3;
  // Default importance, but without sound or vibration: on low importance
  // Android files it under "silent", which the lock screen hides by default
  // and the shade folds away. Android fixes a channel's importance when
  // creating it, hence the new id.
  static const _controlsChannelId = 'workout_controls_v2';
  static const _legacyControlsChannelId = 'workout_controls';
  static const _reminderChannelId = 'workout_reminder';
  // Plays on the notification stream, so it follows the ringer and never
  // sounds like an alarm clock. Android fixes a channel's sound when creating
  // it, hence the new id.
  static const _alarmChannelId = 'rest_alarm_v3';
  static const _legacyAlarmChannelIds = ['rest_alarm', 'rest_alarm_v2'];
  static const _restEndCategory = 'workout_rest_end';
  static const _restEndNoLogCategory = 'workout_rest_end_no_log';
  static const _actionTasksChannel = MethodChannel('de.wger.flutter/notification_actions');

  final _logger = Logger('LocalWorkoutNotificationService');
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _initialized;
  final _taps = StreamController<String?>.broadcast();
  bool _launchPayloadTaken = false;

  @override
  Stream<String?> get taps => _taps.stream;

  @override
  Future<String?> takeLaunchPayload() async {
    if (_launchPayloadTaken) {
      return null;
    }
    _launchPayloadTaken = true;
    try {
      await _initialized;
      final details = await _plugin.getNotificationAppLaunchDetails();
      final response = details?.notificationResponse;
      if (details?.didNotificationLaunchApp != true || response?.actionId != null) {
        return null;
      }
      return response?.payload;
    } catch (e) {
      // Only decides where the workout opens, not worth failing the start for
      _logger.warning('Could not read what started the app: $e');
      return null;
    }
  }

  @override
  bool get supportsControls => defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<void> initialize(WorkoutNotificationLabels labels) {
    // The iOS action labels are registered once, with the first labels seen
    return _initialized ??= _plugin
        .initialize(
          settings: InitializationSettings(
            android: const AndroidInitializationSettings('ic_stat_wger'),
            iOS: DarwinInitializationSettings(
              requestAlertPermission: false,
              requestBadgePermission: false,
              requestSoundPermission: false,
              notificationCategories: [
                DarwinNotificationCategory(
                  _restEndCategory,
                  actions: [
                    DarwinNotificationAction.plain(
                      WORKOUT_NOTIFICATION_ACTION_LOG_SET,
                      labels.logSet,
                    ),
                    DarwinNotificationAction.plain(
                      WORKOUT_NOTIFICATION_ACTION_EXTEND_REST,
                      labels.extendRest,
                    ),
                  ],
                ),
                DarwinNotificationCategory(
                  _restEndNoLogCategory,
                  actions: [
                    DarwinNotificationAction.plain(
                      WORKOUT_NOTIFICATION_ACTION_EXTEND_REST,
                      labels.extendRest,
                    ),
                  ],
                ),
              ],
            ),
          ),
          onDidReceiveBackgroundNotificationResponse: workoutNotificationBackgroundHandler,
          onDidReceiveNotificationResponse: (response) {
            // Actions go through the background handler, see above
            if (response.actionId == null) {
              _taps.add(response.payload);
            }
          },
        )
        .then((_) => _deleteLegacyChannels());
  }

  /// The previous alarm channel played on the alarm stream; the old controls
  /// channel was silent, hidden on the lock screen
  Future<void> _deleteLegacyChannels() async {
    for (final channelId in [..._legacyAlarmChannelIds, _legacyControlsChannelId]) {
      try {
        await _android?.deleteNotificationChannel(channelId: channelId);
      } catch (e) {
        _logger.warning('Could not delete the old channel $channelId: $e');
      }
    }
  }

  Future<void> _ensureInitialized(WorkoutNotificationLabels labels) =>
      _initialized ?? initialize(labels);

  @override
  Future<void> requestPermissions(WorkoutNotificationLabels labels) async {
    await _ensureInitialized(labels);
    final android = _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    final granted =
        await android?.requestNotificationsPermission() ??
        await ios?.requestPermissions(alert: true, sound: true);
    _logger.fine('Notification permission granted: $granted');
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<bool> canScheduleExactAlarms() async =>
      await _android?.canScheduleExactNotifications() ?? true;

  @override
  Future<void> requestExactAlarms() async {
    await _android?.requestExactAlarmsPermission();
  }

  @override
  Future<void> scheduleRestAlarm(RestAlarm alarm, WorkoutNotificationLabels labels) async {
    await _ensureInitialized(labels);
    final exact = await canScheduleExactAlarms();
    await _plugin.zonedSchedule(
      id: _notificationId,
      scheduledDate: tz.TZDateTime.from(alarm.at, tz.UTC),
      title: alarm.title,
      body: alarm.body,
      payload: alarm.payload.encode(),
      androidScheduleMode: exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          alarm.silent ? _controlsChannelId : _alarmChannelId,
          alarm.silent ? labels.controlsChannel : labels.alarmChannel,
          audioAttributesUsage: AudioAttributesUsage.notification,
          importance: alarm.silent ? Importance.defaultImportance : Importance.high,
          priority: alarm.silent ? Priority.defaultPriority : Priority.high,
          // A silent one stands in for the controls, the timer replaces them,
          // so both stay like them
          ongoing: alarm.silent || alarm.isTimer,
          autoCancel: !alarm.silent && !alarm.isTimer,
          requestPromotedOngoing: alarm.isTimer,
          playSound: !alarm.silent,
          enableVibration: !alarm.silent,
          category: alarm.silent
              ? AndroidNotificationCategory.workout
              : AndroidNotificationCategory.alarm,
          visibility: NotificationVisibility.public,
          subText: alarm.subtitle,
          // The timer counts on below zero from the end of the rest
          showWhen: alarm.isTimer,
          when: alarm.isTimer ? alarm.at.millisecondsSinceEpoch : null,
          usesChronometer: alarm.isTimer,
          chronometerCountDown: alarm.isTimer,
          largeIcon: await _cachedImage(alarm.image),
          actions: alarm.isTimer
              ? _timerActions(
                  labels,
                  canLengthen: alarm.canLengthenRest,
                  maxRest: alarm.maxRest,
                  canLogSet: alarm.canLogSet,
                  quickLogs: alarm.quickLogs,
                )
              : [
                  if (alarm.canExtendRest)
                    AndroidNotificationAction(
                      WORKOUT_NOTIFICATION_ACTION_EXTEND_REST,
                      labels.extendRest,
                    ),
                  if (alarm.canLogSet) _logSetAction(alarm.quickLogs, labels),
                ],
        ),
        iOS: DarwinNotificationDetails(
          subtitle: alarm.subtitle,
          presentSound: !alarm.silent,
          // iOS fixes the actions per category, these are the combinations used
          categoryIdentifier: alarm.canLogSet
              ? _restEndCategory
              : (alarm.canExtendRest ? _restEndNoLogCategory : null),
        ),
      ),
    );
  }

  @override
  Future<void> showControls(WorkoutControls controls, WorkoutNotificationLabels labels) async {
    await _ensureInitialized(labels);
    final chronometerAt = controls.chronometerAt;
    await _plugin.show(
      id: _notificationId,
      title: controls.title,
      body: controls.body,
      payload: controls.payload.encode(),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _controlsChannelId,
          labels.controlsChannel,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          ongoing: true,
          autoCancel: false,
          // A rest timer becomes a Live Update: a chip in the status bar,
          // buttons on the lock screen. Android 16+ only, ignored before.
          requestPromotedOngoing: controls.isTimer,
          onlyAlertOnce: true,
          playSound: false,
          enableVibration: false,
          category: AndroidNotificationCategory.workout,
          visibility: NotificationVisibility.public,
          subText: controls.subtitle,
          showWhen: chronometerAt != null,
          when: chronometerAt?.millisecondsSinceEpoch,
          usesChronometer: chronometerAt != null,
          chronometerCountDown: controls.chronometerCountsDown,
          largeIcon: await _cachedImage(controls.image),
          actions: [
            if (controls.canSkipRest)
              AndroidNotificationAction(WORKOUT_NOTIFICATION_ACTION_SKIP_REST, labels.skipRest),
            ..._timerActions(
              labels,
              canShorten: controls.canShortenRest,
              canLengthen: controls.canLengthenRest,
              maxRest: controls.maxRest,
              canLogSet: controls.canLogSet,
              quickLogs: controls.quickLogs,
            ),
          ],
        ),
      ),
    );
  }

  /// The buttons of the rest timer in app order, then "log set". Android shows
  /// three at most: the content never asks for more (-/+/max while the rest
  /// runs, +/max/log once it is over).
  List<AndroidNotificationAction> _timerActions(
    WorkoutNotificationLabels labels, {
    bool canShorten = false,
    bool canLengthen = false,
    Duration? maxRest,
    bool canLogSet = false,
    List<String> quickLogs = const [],
  }) => [
    if (canShorten)
      AndroidNotificationAction(WORKOUT_NOTIFICATION_ACTION_SHORTEN_REST, labels.shortenRest),
    if (canLengthen)
      AndroidNotificationAction(WORKOUT_NOTIFICATION_ACTION_LENGTHEN_REST, labels.lengthenRest),
    if (maxRest != null)
      AndroidNotificationAction(WORKOUT_NOTIFICATION_ACTION_MAX_REST, labels.maxRest),
    if (canLogSet) _logSetAction(quickLogs, labels),
  ];

  /// "Log set" logs the planned values, Android offers the [quickLogs] next to
  /// it. Without free text, tapping the button itself sends no input.
  AndroidNotificationAction _logSetAction(
    List<String> quickLogs,
    WorkoutNotificationLabels labels,
  ) => AndroidNotificationAction(
    WORKOUT_NOTIFICATION_ACTION_LOG_SET,
    labels.logSet,
    inputs: [
      if (quickLogs.isNotEmpty)
        AndroidNotificationActionInput(choices: quickLogs, allowFreeFormInput: false),
    ],
  );

  /// The image if the app has it on disk already, the notification never waits
  /// for a download
  Future<FilePathAndroidBitmap?> _cachedImage(Uri? image) async {
    if (image == null) {
      return null;
    }
    try {
      final path = await getCachedImageFilePath(image.toString());
      return path == null ? null : FilePathAndroidBitmap(path);
    } on Exception catch (e) {
      _logger.fine('No cached image for the notification: $e');
      return null;
    }
  }

  @override
  Future<void> showNotLogged(WorkoutNotificationLabels labels) async {
    await _ensureInitialized(labels);
    await _plugin.show(
      id: _notificationId,
      title: labels.notLoggedTitle,
      body: labels.notLoggedBody,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _alarmChannelId,
          labels.alarmChannel,
          audioAttributesUsage: AudioAttributesUsage.notification,
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: const DarwinNotificationDetails(),
      ),
    );
  }

  @override
  Future<void> scheduleRestWarning(RestWarning warning, WorkoutNotificationLabels labels) async {
    await _ensureInitialized(labels);
    // An inexact alarm may come minutes late, after the rest is over: a
    // warning at the wrong time is worse than none
    if (!await canScheduleExactAlarms()) {
      await _plugin.cancel(id: _restWarningId);
      return;
    }
    await _plugin.zonedSchedule(
      id: _restWarningId,
      scheduledDate: tz.TZDateTime.from(warning.at, tz.UTC),
      title: warning.title,
      body: warning.body,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      notificationDetails: NotificationDetails(
        // The channel of the rest alarm, so both sound the same
        android: AndroidNotificationDetails(
          _alarmChannelId,
          labels.alarmChannel,
          audioAttributesUsage: AudioAttributesUsage.notification,
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.alarm,
          visibility: NotificationVisibility.public,
          // The rest alarm takes over once the rest is over
          timeoutAfter: REST_WARNING_BEFORE.inMilliseconds,
        ),
        // With the app in front the countdown is on screen, only the sound
        // is wanted. In the background it shows as usual.
        iOS: const DarwinNotificationDetails(
          presentSound: true,
          presentAlert: false,
          presentBanner: false,
          presentList: false,
        ),
      ),
    );
  }

  @override
  Future<void> cancelRestWarning() async {
    await _initialized;
    await _plugin.cancel(id: _restWarningId);
  }

  @override
  Future<void> cancelAll() async {
    // The app initializes the service at startup, so this also reaches
    // notifications left behind by an earlier process
    await _initialized;
    await _plugin.cancel(id: _notificationId);
  }

  @override
  Future<void> scheduleReminder(MissingEntriesReminder reminder) async {
    // Initialized at app start, the reminder has no action labels of its own
    await _initialized;
    final exact = await canScheduleExactAlarms();
    await _plugin.zonedSchedule(
      id: _reminderId,
      scheduledDate: tz.TZDateTime.from(reminder.at, tz.UTC),
      title: reminder.title,
      body: reminder.body,
      payload: WORKOUT_REMINDER_PAYLOAD,
      androidScheduleMode: exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _reminderChannelId,
          reminder.channelName,
          category: AndroidNotificationCategory.reminder,
          visibility: NotificationVisibility.public,
        ),
        iOS: const DarwinNotificationDetails(),
      ),
    );
  }

  @override
  Future<void> cancelReminder() async {
    await _initialized;
    await _plugin.cancel(id: _reminderId);
  }

  @override
  Future<void> actionHandled() async {
    // Only iOS holds the app awake for an action, see AppDelegate.swift
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    try {
      await _actionTasksChannel.invokeMethod<void>('actionHandled');
    } on PlatformException catch (e) {
      _logger.warning('Could not end the background task: $e');
    }
  }
}

/// Whether rest alarms fire on time. Rechecked when the app comes back to the
/// front, the user may have granted it in the system settings meanwhile.
final exactAlarmsAllowedProvider = FutureProvider.autoDispose<bool>((ref) {
  final lifecycle = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(lifecycle.dispose);
  return ref.read(workoutNotificationServiceProvider).canScheduleExactAlarms();
});

final workoutNotificationServiceProvider = Provider<WorkoutNotificationService>((ref) {
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    return LocalWorkoutNotificationService();
  }
  return NoopWorkoutNotificationService();
});
