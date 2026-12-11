import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:movezy_driver_app/Services/Call/call_service.dart';

/// The in-call screen (outgoing and answered calls). Everything on it comes
/// from [CallService]; it closes itself when the call ends.
class CallScreen extends StatefulWidget {
  const CallScreen({super.key});

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen>
    with SingleTickerProviderStateMixin {
  static const _orange = Color(0xFFFF6200);
  static const _red = Color(0xFFE5483B);

  final CallService _call = CallService.instance;
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();
  Timer? _closeTimer;

  @override
  void initState() {
    super.initState();
    _call.phase.addListener(_onPhase);
  }

  void _onPhase() {
    final p = _call.phase.value;
    if ((p == CallPhase.ended || p == CallPhase.idle) && _closeTimer == null) {
      HapticFeedback.mediumImpact();
      // Rebuild so PopScope's canPop reflects the ended call; it is only read
      // at build time, and nothing above the inner builders listens to phase.
      if (mounted) setState(() {});
      _closeTimer = Timer(const Duration(milliseconds: 1200), () {
        if (!mounted) return;
        final route = ModalRoute.of(context);
        // pop(), not maybePop(): the call is over, so the back-guard must not
        // hold the screen open. Only if this screen is still on top.
        if (route != null && route.isCurrent) Navigator.of(context).pop();
      });
    }
  }

  @override
  void dispose() {
    _call.phase.removeListener(_onPhase);
    _closeTimer?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  String _status(CallPhase p, int secs) {
    switch (p) {
      case CallPhase.calling:
        return 'Calling…';
      case CallPhase.ringing:
        return 'Ringing…';
      case CallPhase.connecting:
        return 'Connecting…';
      case CallPhase.connected:
        final m = (secs ~/ 60).toString().padLeft(2, '0');
        final s = (secs % 60).toString().padLeft(2, '0');
        return '$m:$s';
      case CallPhase.reconnecting:
        return 'Reconnecting…';
      case CallPhase.ended:
      case CallPhase.idle:
        return _call.endMessage.isEmpty ? 'Call ended' : _call.endMessage;
    }
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
    return PopScope(
      // The call keeps running; back only leaves once it has ended.
      canPop: !_call.busy || _call.phase.value == CallPhase.ended,
      child: Scaffold(
        backgroundColor: const Color(0xFF1B1B1D),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF2A2A2E), Color(0xFF141416)],
            ),
          ),
          child: SafeArea(
            child: AnimatedBuilder(
              animation: Listenable.merge([
                _call.phase,
                _call.seconds,
                _call.muted,
                _call.speaker,
                _call.weakNetwork,
                _call.peerName,
                _call.peerPhoto,
              ]),
              builder: (context, _) {
                final p = _call.phase.value;
                final live = p == CallPhase.connected || p == CallPhase.reconnecting;
                final ended = p == CallPhase.ended || p == CallPhase.idle;
                final waiting = p == CallPhase.calling ||
                    p == CallPhase.ringing ||
                    p == CallPhase.connecting;
                return Column(
                  children: [
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.lock_outline,
                            size: 14, color: Colors.white.withValues(alpha: 0.55)),
                        const SizedBox(width: 6),
                        Text(
                          'Movezy call · your number stays private',
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.55),
                              fontSize: 12.5),
                        ),
                      ],
                    ),
                    const Spacer(flex: 2),
                    _avatar(waiting),
                    const SizedBox(height: 26),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        _call.peerName.value,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _status(p, _call.seconds.value),
                      style: TextStyle(
                        color: ended
                            ? const Color(0xFFFFB4A8)
                            : Colors.white.withValues(alpha: 0.75),
                        fontSize: 16,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 12),
                    AnimatedOpacity(
                      opacity: live && _call.weakNetwork.value ? 1 : 0,
                      duration: const Duration(milliseconds: 250),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0x33FFB020),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.network_check, size: 15, color: Color(0xFFFFC34D)),
                            SizedBox(width: 6),
                            Text('Weak network',
                                style: TextStyle(color: Color(0xFFFFC34D), fontSize: 12.5)),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(flex: 3),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(28, 0, 28, 36),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _roundButton(
                            icon: _call.muted.value ? Icons.mic_off : Icons.mic_none,
                            label: _call.muted.value ? 'Unmute' : 'Mute',
                            active: _call.muted.value,
                            onTap: ended ? null : _call.toggleMute,
                          ),
                          _endButton(ended),
                          _roundButton(
                            icon: _call.speaker.value
                                ? Icons.volume_up
                                : Icons.volume_down_outlined,
                            label: 'Speaker',
                            active: _call.speaker.value,
                            onTap: ended ? null : _call.toggleSpeaker,
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _avatar(bool waiting) {
    final photo = _call.peerPhoto.value;
    final name = _call.peerName.value.trim();
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    final core = Container(
      width: 116,
      height: 116,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [Color(0xFFFF8A3D), _orange],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: photo.startsWith('http')
          ? Image.network(photo,
              width: 116,
              height: 116,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _initial(initial))
          : _initial(initial),
    );
    if (!waiting) return core;
    return SizedBox(
      width: 200,
      height: 200,
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, child) {
          return Stack(
            alignment: Alignment.center,
            children: [
              for (final offset in const [0.0, 0.5])
                Builder(builder: (_) {
                  final t = (_pulse.value + offset) % 1.0;
                  return Container(
                    width: 116 + 84 * t,
                    height: 116 + 84 * t,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _orange.withValues(alpha: 0.22 * (1 - t)),
                    ),
                  );
                }),
              child!,
            ],
          );
        },
        child: core,
      ),
    );
  }

  Widget _initial(String c) => Text(c,
      style: const TextStyle(
          color: Colors.white, fontSize: 46, fontWeight: FontWeight.w700));

  Widget _roundButton({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback? onTap,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: active ? Colors.white : Colors.white.withValues(alpha: 0.12),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 64,
              height: 64,
              child: Icon(icon,
                  size: 28, color: active ? const Color(0xFF1B1B1D) : Colors.white),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(label,
            style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12.5)),
      ],
    );
  }

  Widget _endButton(bool ended) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: ended ? Colors.white24 : _red,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: ended ? null : _call.hangUp,
            child: const SizedBox(
              width: 76,
              height: 76,
              child: Icon(Icons.call_end, size: 34, color: Colors.white),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(ended ? 'Ended' : 'End',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12.5)),
      ],
    );
  }
}
