import 'dart:async';
import 'dart:convert';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'package:movezy_driver_app/ApiUrls/api_urls.dart';
import 'package:movezy_driver_app/Screens/CallScreen/call_screen.dart';
import 'package:movezy_driver_app/Utils/PrefsManager/prefs_manager.dart';

/// In-app voice calls between a booking's customer and partner (Agora).
///
/// Phone numbers are never involved: both sides join a one-off Agora voice
/// channel with tokens the server issues only to that booking's two parties.
///
/// Latency, end to end:
///  * Signalling runs on a dedicated socket (milliseconds) with a
///    high-priority push in parallel for closed apps; whichever lands first
///    rings the phone (invites are de-duplicated by callId).
///  * The caller joins the channel as soon as the server answers, so its
///    media path is already up while the other phone rings.
///  * The invite carries the callee's token: "Accept" joins at once and tells
///    the server in parallel — no extra round trip before audio.
///  * The Agora engine is created once and kept warm (and pre-warmed when an
///    invite arrives); audio-only, speech profile, India/Asia region.
enum CallPhase { idle, calling, ringing, connecting, connected, reconnecting, ended }

class CallInfo {
  final String callId;
  final String bookingId;
  final String appId;
  final String channel;
  final String token;
  final int uid;
  final String peerName;
  final String peerPhoto;
  final bool outgoing;
  final int ringTimeoutSec;

  const CallInfo({
    required this.callId,
    required this.bookingId,
    required this.appId,
    required this.channel,
    required this.token,
    required this.uid,
    required this.peerName,
    required this.peerPhoto,
    required this.outgoing,
    required this.ringTimeoutSec,
  });

  /// From an invite (socket payload or push data — push values are strings).
  static CallInfo? fromInvite(Map<dynamic, dynamic> d) {
    final callId = (d['callId'] ?? '').toString();
    final channel = (d['channel'] ?? '').toString();
    final token = (d['token'] ?? '').toString();
    final appId = (d['appId'] ?? '').toString();
    if (callId.isEmpty || channel.isEmpty || token.isEmpty || appId.isEmpty) return null;
    return CallInfo(
      callId: callId,
      bookingId: (d['bookingId'] ?? '').toString(),
      appId: appId,
      channel: channel,
      token: token,
      uid: int.tryParse('${d['uid']}') ?? 0,
      peerName: (d['callerName'] ?? 'Customer').toString(),
      peerPhoto: (d['callerPhoto'] ?? '').toString(),
      outgoing: false,
      ringTimeoutSec: int.tryParse('${d['ringTimeoutSec']}') ?? 35,
    );
  }

  Map<String, dynamic> toExtra() => {
        'callId': callId,
        'bookingId': bookingId,
        'appId': appId,
        'channel': channel,
        'token': token,
        'uid': '$uid',
        'callerName': peerName,
        'callerPhoto': peerPhoto,
        'ringTimeoutSec': '$ringTimeoutSec',
      };
}

class CallService {
  CallService._();
  static final CallService instance = CallService._();

  // ── State the call screen listens to ──
  final ValueNotifier<CallPhase> phase = ValueNotifier(CallPhase.idle);
  final ValueNotifier<bool> muted = ValueNotifier(false);
  final ValueNotifier<bool> speaker = ValueNotifier(false);
  final ValueNotifier<int> seconds = ValueNotifier(0);
  final ValueNotifier<bool> weakNetwork = ValueNotifier(false);
  final ValueNotifier<String> peerName = ValueNotifier('');
  final ValueNotifier<String> peerPhoto = ValueNotifier('');
  String endMessage = '';

  CallInfo? _current;
  RtcEngine? _engine;
  Future<RtcEngine?>? _engineFuture;
  IO.Socket? _socket;
  Timer? _ticker;
  Timer? _ringTimer;
  Timer? _dropTimer;
  final Set<String> _seenInvites = {};
  final Map<String, CallInfo> _invites = {};
  bool _bootstrapped = false;
  bool _appReady = false;
  bool _screenOpen = false;
  bool _screenPending = false;

  bool get busy => phase.value != CallPhase.idle;

  // ───────────────────────── lifecycle ─────────────────────────

  /// From main(): listen to the incoming-call UI and pick up a call that was
  /// accepted while the app was closed (the accept is what launched us).
  Future<void> bootstrap() async {
    if (_bootstrapped || kIsWeb) return;
    _bootstrapped = true;
    FlutterCallkitIncoming.onEvent.listen(_onCallkitEvent);
    try {
      final active = await FlutterCallkitIncoming.activeCalls();
      for (final c in active) {
        final info = CallInfo.fromInvite(c.extra ?? const {});
        if (info == null) continue;
        if (c.isAccepted) {
          unawaited(_accept(info));
        } else {
          _invites[info.callId] = info;
          _seenInvites.add(info.callId);
        }
      }
    } catch (e) {
      debugPrint('call: activeCalls failed: $e');
    }
  }

  /// After sign-in, once the home screen is up: open the signalling socket.
  Future<void> start() async {
    if (kIsWeb) return;
    await bootstrap();
    _appReady = true;
    if (_screenPending && busy) _openScreen();
    _connectSocket();
    // Pre-warm the audio engine so the first call doesn't pay for its setup.
    final appId = Prefs.getString(_appIdKey);
    if (appId.isNotEmpty) unawaited(_ensureEngine(appId));
  }

  /// On sign-out.
  Future<void> stop() async {
    _appReady = false;
    _socket?.dispose();
    _socket = null;
    if (busy) await hangUp();
  }

  String get _authToken => Prefs.getString('access_token');

  void _connectSocket() {
    final token = _authToken;
    if (token.isEmpty) return;
    if (_socket != null) {
      if (_socket!.disconnected) _socket!.connect();
      return;
    }
    final s = IO.io(
      ApiUrls.socketUrl,
      IO.OptionBuilder()
          .setTransports(['websocket'])
          .setAuth({'token': token})
          // Own connection: screens open and dispose theirs freely.
          .enableForceNew()
          .enableReconnection()
          .setReconnectionDelay(1000)
          .setReconnectionDelayMax(5000)
          .build(),
    );
    s.on('call:incoming', (d) {
      if (d is Map) handleInvite(d);
    });
    s.on('call:accepted', (d) {
      final id = d is Map ? '${d['callId']}' : '';
      if (_current?.callId == id && phase.value != CallPhase.connected) {
        phase.value = CallPhase.connecting;
      }
    });
    s.on('call:ended', (d) {
      if (d is! Map) return;
      _onRemoteEnded('${d['callId']}', '${d['reason']}');
    });
    s.on('call:answered-elsewhere', (d) {
      final id = d is Map ? '${d['callId']}' : '';
      if (_current?.callId != id) _dismissIncoming(id);
    });
    _socket = s;
  }

  // ───────────────────────── API ─────────────────────────

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $_authToken',
      };

  Future<Map<String, dynamic>> _post(String url) async {
    final res = await http
        .post(Uri.parse(url), headers: _headers)
        .timeout(const Duration(seconds: 15));
    Map<String, dynamic> body = {};
    try {
      final b = jsonDecode(res.body);
      if (b is Map) body = Map<String, dynamic>.from(b);
    } catch (_) {}
    if (res.statusCode >= 400) {
      throw Exception((body['message'] ?? 'Call failed (${res.statusCode})').toString());
    }
    final data = body['data'];
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  String _startUrl(String bookingId) => '${ApiUrls.baseUrlApi}/driver/app/bookings/$bookingId/call';
  String _actionUrl(String callId, String action) => '${ApiUrls.baseUrlApi}/driver/app/calls/$callId/$action';

  void _report(String callId, String action) {
    unawaited(_post(_actionUrl(callId, action)).then((_) {}, onError: (e) {
      debugPrint('call: $action failed: $e');
    }));
  }

  // ───────────────────────── Agora engine ─────────────────────────

  static const _appIdKey = 'agora_app_id';

  Future<RtcEngine?> _ensureEngine(String appId) {
    if (_engine != null) return Future.value(_engine);
    if (appId.isNotEmpty && Prefs.getString(_appIdKey) != appId) {
      unawaited(Future(() => Prefs.setString(_appIdKey, appId)));
    }
    return _engineFuture ??= _createEngine(appId).then((e) {
      _engineFuture = null;
      return e;
    });
  }

  Future<RtcEngine?> _createEngine(String appId) async {
    try {
      final engine = createAgoraRtcEngine();
      await engine.initialize(RtcEngineContext(
        appId: appId,
        channelProfile: ChannelProfileType.channelProfileCommunication,
        audioScenario: AudioScenarioType.audioScenarioChatroom,
        // Route through Agora's India + Asia edge: shortest path for both
        // parties, fewer hops than the global default.
        areaCode: AreaCode.areaCodeIn.value() | AreaCode.areaCodeAs.value(),
      ));
      engine.registerEventHandler(RtcEngineEventHandler(
        onJoinChannelSuccess: (conn, elapsed) {
          debugPrint('call: joined ${conn.channelId} in ${elapsed}ms');
        },
        onUserJoined: (conn, remoteUid, elapsed) => _onPeerJoined(),
        onUserOffline: (conn, remoteUid, reason) {
          if (reason == UserOfflineReasonType.userOfflineQuit) {
            _finish('Call ended', report: null);
          } else {
            _onPeerDropped();
          }
        },
        onConnectionStateChanged: (conn, state, reason) {
          if (state == ConnectionStateType.connectionStateReconnecting) {
            if (phase.value == CallPhase.connected) phase.value = CallPhase.reconnecting;
          } else if (state == ConnectionStateType.connectionStateConnected) {
            if (phase.value == CallPhase.reconnecting) phase.value = CallPhase.connected;
          } else if (state == ConnectionStateType.connectionStateFailed) {
            _finish('Call dropped — check your internet', report: 'end');
          }
        },
        onNetworkQuality: (conn, remoteUid, tx, rx) {
          if (remoteUid != 0) return; // 0 = this device's own link
          final bad = tx.index >= QualityType.qualityBad.index ||
              rx.index >= QualityType.qualityBad.index;
          if (tx != QualityType.qualityUnknown || rx != QualityType.qualityUnknown) {
            weakNetwork.value = bad;
          }
        },
        onError: (err, msg) => debugPrint('call: agora error $err $msg'),
      ));
      await engine.enableAudio();
      await engine.disableVideo();
      await engine.setAudioProfile(
        profile: AudioProfileType.audioProfileSpeechStandard,
        scenario: AudioScenarioType.audioScenarioChatroom,
      );
      await engine.setDefaultAudioRouteToSpeakerphone(false);
      _engine = engine;
      return engine;
    } catch (e) {
      debugPrint('call: engine init failed: $e');
      return null;
    }
  }

  Future<bool> _join(CallInfo info) async {
    final engine = await _ensureEngine(info.appId);
    if (engine == null) return false;
    try {
      await engine.muteLocalAudioStream(false);
      await engine.joinChannel(
        token: info.token,
        channelId: info.channel,
        uid: info.uid,
        options: const ChannelMediaOptions(
          clientRoleType: ClientRoleType.clientRoleBroadcaster,
          channelProfile: ChannelProfileType.channelProfileCommunication,
          publishMicrophoneTrack: true,
          autoSubscribeAudio: true,
          publishCameraTrack: false,
          autoSubscribeVideo: false,
        ),
      );
      return true;
    } catch (e) {
      debugPrint('call: join failed: $e');
      return false;
    }
  }

  Future<bool> _micPermission() async {
    final status = await Permission.microphone.request();
    return status.isGranted;
  }

  // ───────────────────────── outgoing ─────────────────────────

  /// The Call button: call the other party of [bookingId].
  Future<void> callBooking(BuildContext context, String bookingId, {String? peerLabel}) async {
    if (bookingId.isEmpty) return;
    void snack(String m) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
      }
    }

    if (busy) {
      snack("You're already on a call.");
      return;
    }
    if (!await _micPermission()) {
      snack('Allow microphone access to make calls.');
      return;
    }

    _reset();
    peerName.value = peerLabel ?? 'Customer';
    phase.value = CallPhase.calling;
    _openScreen(); // instant feedback; the request runs underneath

    try {
      final d = await _post(_startUrl(bookingId));
      if (phase.value != CallPhase.calling) {
        // Hung up before the server answered.
        final id = (d['callId'] ?? '').toString();
        if (id.isNotEmpty) _report(id, 'cancel');
        return;
      }
      final info = CallInfo(
        callId: (d['callId'] ?? '').toString(),
        bookingId: bookingId,
        appId: (d['appId'] ?? '').toString(),
        channel: (d['channel'] ?? '').toString(),
        token: (d['token'] ?? '').toString(),
        uid: int.tryParse('${d['uid']}') ?? 0,
        peerName: (d['peerName'] ?? peerName.value).toString(),
        peerPhoto: (d['peerPhoto'] ?? '').toString(),
        outgoing: true,
        ringTimeoutSec: int.tryParse('${d['ringTimeoutSec']}') ?? 35,
      );
      _current = info;
      peerName.value = info.peerName;
      peerPhoto.value = info.peerPhoto;
      phase.value = CallPhase.ringing;
      // Safety net in case the server's "missed" never arrives.
      _ringTimer = Timer(Duration(seconds: info.ringTimeoutSec + 5), () {
        if (phase.value == CallPhase.ringing) _finish('No answer', report: 'cancel');
      });
      if (!await _join(info)) {
        _finish("Couldn't start the call. Please try again.", report: 'cancel');
      }
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      _finish(msg.isEmpty ? "Couldn't start the call." : msg, report: null);
    }
  }

  // ───────────────────────── incoming ─────────────────────────

  /// An invite from the socket or a push while the app is running.
  void handleInvite(Map<dynamic, dynamic> data) {
    final info = CallInfo.fromInvite(data);
    if (info == null || _seenInvites.contains(info.callId)) return;
    _seenInvites.add(info.callId);
    final expires = DateTime.tryParse('${data['expiresAt']}');
    if (expires != null && expires.isBefore(DateTime.now())) return;
    if (busy) {
      // Already on a call: tell the caller straight away.
      _report(info.callId, 'decline');
      return;
    }
    _invites[info.callId] = info;
    unawaited(_ensureEngine(info.appId)); // pre-warm: accept → audio faster
    unawaited(showIncoming(info));
  }

  /// Push data while running (foreground FCM).
  void handlePushData(Map<String, dynamic> data) {
    final type = '${data['type']}';
    if (type == 'CALL_INCOMING') {
      handleInvite(data);
    } else if (type == 'CALL_CANCELLED') {
      _onRemoteEnded('${data['callId']}', '${data['reason']}');
    }
  }

  /// The native incoming-call UI (full screen on a locked phone). Static so
  /// the background push handler can use it without the app running.
  static Future<void> showIncoming(CallInfo info) async {
    await FlutterCallkitIncoming.showCallkitIncoming(CallKitParams(
      id: uuidOf(info.callId),
      nameCaller: info.peerName,
      appName: 'Movezy',
      avatar: info.peerPhoto.isEmpty ? null : info.peerPhoto,
      handle: 'Movezy call',
      type: 0, // audio
      duration: info.ringTimeoutSec * 1000,
      extra: info.toExtra(),
      missedCallNotification: const NotificationParams(
        showNotification: true,
        isShowCallback: false,
        subtitle: 'Missed Movezy call',
      ),
      android: const AndroidParams(
        isCustomNotification: true,
        isShowLogo: false,
        isShowCallID: false,
        ringtonePath: 'system_ringtone_default',
        backgroundColor: '#1F1F1F',
        actionColor: '#FF6200',
        textColor: '#FFFFFF',
        incomingCallNotificationChannelName: 'Incoming calls',
        missedCallNotificationChannelName: 'Missed calls',
        isShowFullLockedScreen: true,
        isImportant: true,
        textAccept: 'Accept',
        textDecline: 'Decline',
      ),
      ios: const IOSParams(
        handleType: 'generic',
        supportsVideo: false,
        maximumCallGroups: 1,
        maximumCallsPerCallGroup: 1,
        supportsDTMF: false,
        supportsHolding: false,
        supportsGrouping: false,
        supportsUngrouping: false,
        configureAudioSession: true,
        audioSessionMode: 'voiceChat',
        audioSessionActive: true,
        ringtonePath: 'system_ringtone_default',
      ),
    ));
  }

  /// Background / killed-app push (top-level handler calls this).
  static Future<void> handleBackgroundPush(Map<String, dynamic> data) async {
    final type = '${data['type']}';
    if (type == 'CALL_INCOMING') {
      final expires = DateTime.tryParse('${data['expiresAt']}');
      if (expires != null && expires.isBefore(DateTime.now())) return;
      final info = CallInfo.fromInvite(data);
      if (info != null) await showIncoming(info);
    } else if (type == 'CALL_CANCELLED') {
      final id = '${data['callId']}';
      if (id.isNotEmpty) await FlutterCallkitIncoming.endCall(uuidOf(id));
    }
  }

  void _onCallkitEvent(CallEvent? event) {
    if (event == null) return;
    if (event is CallEventActionCallAccept) {
      final info = CallInfo.fromInvite(event.callKitParams.extra ?? const {}) ??
          _invites[callIdOf(event.callKitParams.id)];
      if (info != null) unawaited(_accept(info));
    } else if (event is CallEventActionCallDecline) {
      final id = callIdOf(event.callKitParams.id);
      _invites.remove(id);
      _report(id, 'decline');
    } else if (event is CallEventActionCallEnded) {
      final id = callIdOf(event.callKitParams.id);
      if (_current?.callId == id && busy && phase.value != CallPhase.ended) {
        unawaited(hangUp());
      }
    } else if (event is CallEventActionCallTimeout) {
      _invites.remove(callIdOf(event.id));
    }
  }

  Future<void> _accept(CallInfo info) async {
    if (_current?.callId == info.callId && busy) return;
    _invites.remove(info.callId);
    _reset();
    _current = info;
    peerName.value = info.peerName;
    peerPhoto.value = info.peerPhoto;
    phase.value = CallPhase.connecting;
    _openScreen();

    if (!await _micPermission()) {
      _finish('Allow microphone access to take calls.', report: 'decline');
      return;
    }
    // Join first, report in parallel: audio flows as soon as both are in.
    final joined = _join(info);
    final reported = _post(_actionUrl(info.callId, 'accept'));
    try {
      final r = await reported;
      if (r['ok'] == false) {
        _finish('The call has ended.', report: null);
        return;
      }
    } catch (e) {
      debugPrint('call: accept report failed: $e');
    }
    if (!await joined) {
      _finish("Couldn't connect the call.", report: 'end');
      return;
    }
    try {
      await FlutterCallkitIncoming.setCallConnected(uuidOf(info.callId));
    } catch (_) {}
  }

  // ───────────────────────── in call ─────────────────────────

  void _onPeerJoined() {
    _dropTimer?.cancel();
    _ringTimer?.cancel();
    if (phase.value == CallPhase.connected) return;
    phase.value = CallPhase.connected;
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => seconds.value++);
  }

  void _onPeerDropped() {
    if (phase.value != CallPhase.connected) return;
    phase.value = CallPhase.reconnecting;
    _dropTimer?.cancel();
    _dropTimer = Timer(const Duration(seconds: 20), () {
      if (phase.value == CallPhase.reconnecting) {
        _finish('Call dropped', report: 'end');
      }
    });
  }

  void _onRemoteEnded(String callId, String reason) {
    if (_current?.callId == callId && busy && phase.value != CallPhase.ended) {
      const messages = {
        'declined': 'Call declined',
        'cancelled': 'Call cancelled',
        'missed': 'No answer',
        'busy': 'Busy on another call',
        'failed': 'Call failed',
      };
      _finish(messages[reason] ?? 'Call ended', report: null);
    } else {
      _dismissIncoming(callId);
    }
  }

  void _dismissIncoming(String callId) {
    _invites.remove(callId);
    if (callId.isNotEmpty) {
      unawaited(FlutterCallkitIncoming.endCall(uuidOf(callId)).catchError((_) {}));
    }
  }

  Future<void> toggleMute() async {
    muted.value = !muted.value;
    await _engine?.muteLocalAudioStream(muted.value);
  }

  Future<void> toggleSpeaker() async {
    speaker.value = !speaker.value;
    await _engine?.setEnableSpeakerphone(speaker.value);
  }

  /// The red button.
  Future<void> hangUp() async {
    final call = _current;
    final p = phase.value;
    final action = p == CallPhase.connected || p == CallPhase.reconnecting
        ? 'end'
        : (call?.outgoing ?? true)
            ? 'cancel'
            : 'end';
    _finish(p == CallPhase.calling || p == CallPhase.ringing ? 'Call cancelled' : 'Call ended',
        report: call == null ? null : action);
  }

  /// Leave the channel and close out; [report] tells the server (null = it
  /// already knows).
  void _finish(String message, {required String? report}) {
    if (phase.value == CallPhase.idle || phase.value == CallPhase.ended) return;
    final call = _current;
    if (call != null && report != null) _report(call.callId, report);
    _ticker?.cancel();
    _ticker = null;
    _ringTimer?.cancel();
    _dropTimer?.cancel();
    endMessage = message;
    phase.value = CallPhase.ended;
    unawaited(_engine?.leaveChannel().catchError((_) {}));
    if (call != null) {
      unawaited(FlutterCallkitIncoming.endCall(uuidOf(call.callId)).catchError((_) {}));
    }
    Timer(const Duration(milliseconds: 1400), () {
      if (phase.value == CallPhase.ended) {
        _current = null;
        phase.value = CallPhase.idle;
      }
    });
  }

  void _reset() {
    _ticker?.cancel();
    _ticker = null;
    _ringTimer?.cancel();
    _dropTimer?.cancel();
    muted.value = false;
    speaker.value = false;
    seconds.value = 0;
    weakNetwork.value = false;
    peerPhoto.value = '';
    endMessage = '';
  }

  // ───────────────────────── screen ─────────────────────────

  void _openScreen() {
    if (_screenOpen) return;
    final nav = Get.key.currentState;
    if (!_appReady || nav == null) {
      _screenPending = true;
      return;
    }
    _screenPending = false;
    _screenOpen = true;
    nav
        .push(MaterialPageRoute(builder: (_) => const CallScreen()))
        .whenComplete(() => _screenOpen = false);
  }

  // ───────────────────────── ids ─────────────────────────

  /// CallKit wants a UUID; the server's callId is a 24-hex ObjectId.
  static String uuidOf(String callId) {
    final h = callId.toLowerCase().replaceAll(RegExp('[^0-9a-f]'), '').padLeft(32, '0');
    final s = h.substring(h.length - 32);
    return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-'
        '${s.substring(16, 20)}-${s.substring(20)}';
  }

  static String callIdOf(String uuid) {
    final h = uuid.replaceAll('-', '');
    return h.length >= 24 ? h.substring(h.length - 24) : h;
  }
}
