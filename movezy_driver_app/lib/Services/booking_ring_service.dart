import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:movezy_driver_app/Services/notification_sound.dart';

/// The bell: an in-app looping ring for a new booking offer, plus the
/// heads-up notification (with the same sound) for when the app is in the
/// background or the screen is locked.
///
/// Before this, a new booking arrived silently — a driver looking away from
/// the screen simply missed it, and with one-at-a-time dispatch a missed ring
/// hands the job to the next driver.
class BookingRingService {
  BookingRingService._();
  static final BookingRingService instance = BookingRingService._();

  static const String _bookingChannelId = 'booking_requests_v3';
  static const String _chatChannelId = 'chat_messages_v1';
  // Must match the channelId the backend puts on pushes (other than booking
  // offers, which use the ring channel above).
  static const String _generalChannelId = 'movezy_channel';
  static const String _generalChannelName = 'Account and trip updates';
  static const String _generalChannelDescription =
      'Verification, vehicle, trip and account updates from Movezy';

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();
  AudioPlayer? _player;
  Timer? _vibrateTimer;
  bool _initialised = false;
  bool _ringing = false;

  /// Receives the notification payload ("booking:<id>" or "chat:<id>").
  void Function(String payload)? onNotificationTap;

  bool get isRinging => _ringing;

  Future<void> init({bool handleLaunch = true}) async {
    if (_initialised) return;

    try {
      // Single-colour status-bar icon; the launcher icon shows as a white
      // square there.
      const android = AndroidInitializationSettings('@drawable/ic_notification');
      const ios = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      await _notifications.initialize(
        settings: const InitializationSettings(android: android, iOS: ios),
        onDidReceiveNotificationResponse: (resp) {
          final p = resp.payload;
          if (p != null && p.isNotEmpty) onNotificationTap?.call(p);
        },
      );

      final androidImpl = _notifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (androidImpl != null) {
        // Android caches a channel's sound forever; a new id is the only way
        // to change it, hence the version suffix.
        await androidImpl.createNotificationChannel(
          AndroidNotificationChannel(
            _bookingChannelId,
            'Booking requests',
            description: 'Rings when a new booking is offered to you',
            importance: Importance.max,
            playSound: true,
            sound: const RawResourceAndroidNotificationSound('booking_bell'),
            enableVibration: true,
          ),
        );
        await androidImpl.createNotificationChannel(
          const AndroidNotificationChannel(
            _chatChannelId,
            'Customer messages',
            description: 'Messages from the customer on your current trip',
            importance: Importance.high,
          ),
        );
        await androidImpl.createNotificationChannel(
          const AndroidNotificationChannel(
            _generalChannelId,
            _generalChannelName,
            description: _generalChannelDescription,
            importance: Importance.high,
          ),
        );

        // Vibrate-only and silent twins of every channel, for drivers who
        // chose them in Profile → Notification sound. The backend sends
        // booking offers and updates to these ids too.
        for (final mode in [NotificationSoundMode.vibrate, NotificationSoundMode.silent]) {
          final vibrate = mode == NotificationSoundMode.vibrate;
          final suffix = vibrate ? ' (vibrate only)' : ' (silent)';
          await androidImpl.createNotificationChannel(
            AndroidNotificationChannel(
              NotificationSoundPrefs.channelFor(_bookingChannelId, mode),
              'Booking requests$suffix',
              description: 'New booking offers, without the bell',
              importance: Importance.max,
              playSound: false,
              enableVibration: vibrate,
            ),
          );
          await androidImpl.createNotificationChannel(
            AndroidNotificationChannel(
              NotificationSoundPrefs.channelFor(_chatChannelId, mode),
              'Customer messages$suffix',
              description: 'Messages from the customer on your current trip',
              importance: Importance.high,
              playSound: false,
              enableVibration: vibrate,
            ),
          );
          await androidImpl.createNotificationChannel(
            AndroidNotificationChannel(
              NotificationSoundPrefs.channelFor(_generalChannelId, mode),
              '$_generalChannelName$suffix',
              description: _generalChannelDescription,
              importance: Importance.high,
              playSound: false,
              enableVibration: vibrate,
            ),
          );
        }
      }
      await NotificationSoundPrefs.load();

      // App opened from a notification while it was killed.
      _initialised = true;
      if (!handleLaunch) return;
      final launch = await _notifications.getNotificationAppLaunchDetails();
      final p = launch?.notificationResponse?.payload;
      if (launch?.didNotificationLaunchApp == true &&
          p != null &&
          p.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => onNotificationTap?.call(p),
        );
      }
    } catch (e) {
      debugPrint('ring: notification init failed: $e');
    }
  }

  Future<void> requestPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await _notifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    } catch (_) {}
  }

  Future<void> startRing() async {
    if (_ringing) return;
    _ringing = true;
    final mode = await NotificationSoundPrefs.load();
    if (!_ringing) return; // stopped while the mode was loading
    if (mode == NotificationSoundMode.silent) return;
    if (mode == NotificationSoundMode.vibrate) {
      // Vibrate only: pulse until the offer is answered or expires.
      void buzz() {
        try {
          HapticFeedback.vibrate();
        } catch (_) {}
      }
      buzz();
      _vibrateTimer?.cancel();
      _vibrateTimer = Timer.periodic(const Duration(milliseconds: 1200), (_) => buzz());
      return;
    }
    try {
      _player ??= AudioPlayer();
      await _player!.setReleaseMode(ReleaseMode.loop);
      await _player!.play(AssetSource('sounds/booking_bell.mp3'), volume: 1.0);
    } catch (e) {
      debugPrint('ring: play failed: $e');
    }
  }

  Future<void> stopRing() async {
    if (!_ringing) return;
    _ringing = false;
    _vibrateTimer?.cancel();
    _vibrateTimer = null;
    try {
      await _player?.stop();
    } catch (_) {}
  }

  // The foreground-service isolate must cancel the same notification as the
  // UI isolate, including after an app restart.
  static int _idFor(String payload) {
    var hash = 0;
    for (final code in payload.codeUnits) {
      hash = (hash * 31 + code) & 0x7fffffff;
    }
    return hash;
  }

  Future<void> showBookingNotification({
    required String bookingId,
    required String pickup,
    double fare = 0,
    Duration? expiresIn,
  }) async {
    try {
      final mode = await NotificationSoundPrefs.load();
      final withSound = mode == NotificationSoundMode.sound;
      await _notifications.show(
        id: _idFor('booking:$bookingId'),
        title: 'New booking request',
        body: [
          if (fare > 0) '₹${fare.toStringAsFixed(0)}',
          if (pickup.isNotEmpty) 'Pickup: $pickup',
        ].join(' · '),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            NotificationSoundPrefs.channelFor(_bookingChannelId, mode),
            'Booking requests',
            channelDescription: 'Rings when a new booking is offered to you',
            importance: Importance.max,
            priority: Priority.max,
            category: AndroidNotificationCategory.call,
            fullScreenIntent: true,
            playSound: withSound,
            sound: withSound
                ? const RawResourceAndroidNotificationSound('booking_bell')
                : null,
            enableVibration: mode != NotificationSoundMode.silent,
            ticker: 'New booking request',
            autoCancel: true,
            timeoutAfter: expiresIn?.inMilliseconds,
          ),
          iOS: DarwinNotificationDetails(
            presentSound: withSound,
            presentAlert: true,
          ),
        ),
        payload: 'booking:$bookingId',
      );
    } catch (e) {
      debugPrint('ring: booking notification failed: $e');
    }
  }

  Future<void> cancelBookingNotification(String bookingId) async {
    try {
      await _notifications.cancel(id: _idFor('booking:$bookingId'));
    } catch (_) {}
  }

  Future<void> showChatNotification({
    required String bookingId,
    required String preview,
  }) async {
    try {
      final mode = await NotificationSoundPrefs.load();
      final withSound = mode == NotificationSoundMode.sound;
      await _notifications.show(
        id: _idFor('chat:$bookingId'),
        title: 'New message from the customer',
        body: preview,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            NotificationSoundPrefs.channelFor(_chatChannelId, mode),
            'Customer messages',
            channelDescription:
                'Messages from the customer on your current trip',
            importance: Importance.high,
            priority: Priority.high,
            category: AndroidNotificationCategory.message,
            autoCancel: true,
            playSound: withSound,
            enableVibration: mode != NotificationSoundMode.silent,
          ),
          iOS: DarwinNotificationDetails(
            presentSound: withSound,
            presentAlert: true,
          ),
        ),
        payload: 'chat:$bookingId',
      );
    } catch (e) {
      debugPrint('ring: chat notification failed: $e');
    }
  }

  /// A server push that arrived while the app is open (Android only shows
  /// pushes itself when the app is in the background). [payload] uses the
  /// same `booking:<id>` / `chat:<id>` form, or is empty to just open the app.
  Future<void> showGeneralNotification({
    required String title,
    required String body,
    String payload = '',
  }) async {
    try {
      final mode = await NotificationSoundPrefs.load();
      final withSound = mode == NotificationSoundMode.sound;
      await _notifications.show(
        id: _idFor('push:$title:$body:${DateTime.now().millisecondsSinceEpoch}'),
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            NotificationSoundPrefs.channelFor(_generalChannelId, mode),
            _generalChannelName,
            channelDescription: _generalChannelDescription,
            importance: Importance.high,
            priority: Priority.high,
            color: const Color(0xFFFF6200),
            autoCancel: true,
            playSound: withSound,
            enableVibration: mode != NotificationSoundMode.silent,
          ),
          iOS: DarwinNotificationDetails(
            presentSound: withSound,
            presentAlert: true,
          ),
        ),
        payload: payload,
      );
    } catch (e) {
      debugPrint('ring: push notification failed: $e');
    }
  }
}
