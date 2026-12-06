import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_timezone/flutter_timezone.dart';

class NotificationService {
  static final NotificationService instance = NotificationService._internal();
  NotificationService._internal();

  final FlutterLocalNotificationsPlugin _notificationsPlugin =
  FlutterLocalNotificationsPlugin();

  Future<void> init() async {
    // 1. Initialize Timezones
    tz.initializeTimeZones();
    final String timeZoneName = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(timeZoneName));

    // 2. Platform settings
    const AndroidInitializationSettings androidSettings =
    AndroidInitializationSettings('@mipmap/ic_launcher');

    const DarwinInitializationSettings iosSettings =
    DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const InitializationSettings settings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _notificationsPlugin.initialize(settings);
  }

  Future<void> requestPermissions() async {
    final androidImplementation =
    _notificationsPlugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidImplementation != null) {
      await androidImplementation.requestNotificationsPermission();
      await androidImplementation.requestExactAlarmsPermission();
    }
  }

  Future<void> scheduleTripReminder({
    required int id,
    required String tripTitle,
    required DateTime scheduledDate,
    DateTime? tripStart,
  }) async {
    const AndroidNotificationDetails androidDetails =
    AndroidNotificationDetails(
      'trip_reminders_channel',
      'Trip Reminders',
      channelDescription: 'Notifications for upcoming scheduled trips',
      importance: Importance.max,
      priority: Priority.high,
    );

    const NotificationDetails platformDetails = NotificationDetails(
      android: androidDetails,
      iOS: DarwinNotificationDetails(),
    );

    final scheduledTzDateTime = tz.TZDateTime.from(scheduledDate, tz.local);

    // comment the line above and uncomment the 2 lines below this to test notifications (sets it to send the notifications in 10 seconds)
    // final testDate = DateTime.now().add(const Duration(seconds: 10));
    // final scheduledTzDateTime = tz.TZDateTime.from(testDate, tz.local);

    final tz.TZDateTime now = tz.TZDateTime.now(tz.local);

    // The reminder time has already passed (e.g. a trip made for tomorrow
    // in the afternoon), but the trip hasn't started: remind right away
    // instead of not at all.
    if (!scheduledTzDateTime.isAfter(now)) {
      if (tripStart != null && tripStart.isAfter(DateTime.now())) {
        await _notificationsPlugin.show(
          id,
          'Upcoming Trip: $tripTitle',
          'Pack your bags! Your trip "$tripTitle" starts soon.',
          platformDetails,
        );
      }
      return;
    }

    // Only schedule if the time is in the future
    if (scheduledTzDateTime.isAfter(now)) {
      await _notificationsPlugin.zonedSchedule(
        id,
        'Upcoming Trip: $tripTitle',
        'Pack your bags! Your trip "$tripTitle" starts soon.',
        scheduledTzDateTime,
        platformDetails,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
        UILocalNotificationDateInterpretation.absoluteTime,
      );
    }
  }

  Future<void> cancelReminder(int id) async {
    await _notificationsPlugin.cancel(id);
  }

  Future<void> cancelAllReminders() async {
    await _notificationsPlugin.cancelAll();
  }
}