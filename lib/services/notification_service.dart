import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'dart:async';

class NotificationResponse {
  final int id;
  final String? actionId;
  final String? payload;

  NotificationResponse({required this.id, this.actionId, this.payload});
}

class NotificationService {
  static final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();
  static final StreamController<NotificationResponse> _onActionStream =
      StreamController<NotificationResponse>.broadcast();
  static Stream<NotificationResponse> get onAction => _onActionStream.stream;

  static Future<void> init() async {
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    // iOS parity: initialize Darwin (iOS) too so media notifications work the
    // same on Android (APK) and iPhone (IPA).
    // NOTE: do NOT request permission here. Requesting permission suspends
    // `initialize()` until the user answers the system prompt, which would
    // block app start / page open. We request permission separately, in a
    // fire-and-forget way, AFTER init completes.
    const DarwinInitializationSettings initializationSettingsIOS =
        DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false, // media notifications are silent
      defaultPresentAlert: true,
      defaultPresentSound: false,
    );

    const InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsIOS,
    );

    await _notificationsPlugin.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: (details) {
        if (details.id != null) {
          _onActionStream.add(
            NotificationResponse(
              id: details.id!,
              actionId: details.actionId,
              payload: details.payload,
            ),
          );
        }
      },
    );

    // Create high importance channel for progress
    const AndroidNotificationChannel updateChannel = AndroidNotificationChannel(
      'cute_browser_updates',
      'Browser Updates',
      description: 'Notifications for app updates and downloads',
      importance: Importance.high,
      showBadge: true,
    );

    // Create media playback channel
    const AndroidNotificationChannel mediaChannel = AndroidNotificationChannel(
      'cute_browser_media',
      'Media Playback',
      description: 'Notifications for video and audio playback',
      importance: Importance.max,
      showBadge: false,
      enableVibration: false,
      playSound: false,
    );

    final androidPlugin = _notificationsPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    await androidPlugin?.createNotificationChannel(updateChannel);
    await androidPlugin?.createNotificationChannel(mediaChannel);

    // iOS permission (mirrors Android POST_NOTIFICATIONS).
    // Fire-and-forget: never block `init()` / app start / page open on the
    // user answering the system permission dialog.
    final iosPlugin = _notificationsPlugin
        .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    unawaited(iosPlugin?.requestPermissions(alert: true, badge: true, sound: false));
  }

  /// Requests notification permission without blocking. Safe to call anytime.
  static Future<void> requestPermissionsNonBlocking() async {
    try {
      final iosPlugin = _notificationsPlugin
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
      await iosPlugin?.requestPermissions(alert: true, badge: true, sound: false);
    } catch (_) {}
  }

  static Future<void> showMediaNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    const AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
          'cute_browser_media',
          'Media Playback',
          channelDescription: 'Notifications for video and audio playback',
          importance: Importance.max,
          priority: Priority.high,
          ongoing: true,
          autoCancel: false,
          showWhen: false,
          enableVibration: false,
          playSound: false,
          visibility: NotificationVisibility.public,
          category: AndroidNotificationCategory.transport,
        );

    // iOS: ongoing media uses the system Now Playing center; post a silent
    // notification as well so behavior matches Android.
    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentSound: false,
      presentBadge: false,
    );

    const NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _notificationsPlugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: notificationDetails,
    );
  }

  static Future<void> showDownloadProgress({
    required int id,
    required String title,
    required int progress,
    required int maxProgress,
  }) async {
    final AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
          'cute_browser_updates',
          'Browser Updates',
          channelDescription: 'Notifications for app updates and downloads',
          importance: Importance.low,
          priority: Priority.low,
          onlyAlertOnce: true,
          showProgress: true,
          maxProgress: maxProgress,
          progress: progress,
          ongoing: true,
          autoCancel: false,
          actions: progress == maxProgress
              ? null
              : [
                  const AndroidNotificationAction(
                    'cancel_download',
                    'Cancel',
                    showsUserInterface: false,
                    cancelNotification: true,
                  ),
                ],
        );

    final NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
    );

    await _notificationsPlugin.show(
      id: id,
      title: title,
      body: progress == maxProgress
          ? 'Download Complete'
          : 'Downloading... $progress%',
      notificationDetails: notificationDetails,
      payload: 'downloads_screen',
    );
  }

  static Future<void> cancel(int id) async {
    await _notificationsPlugin.cancel(id: id);
  }
}
