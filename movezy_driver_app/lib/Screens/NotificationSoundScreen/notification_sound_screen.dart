import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:movezy_driver_app/Services/notification_sound.dart';

/// Profile → Notification sound: Sound / Vibrate only / Silent.
class NotificationSoundScreen extends StatefulWidget {
  const NotificationSoundScreen({super.key});

  @override
  State<NotificationSoundScreen> createState() => _NotificationSoundScreenState();
}

class _NotificationSoundScreenState extends State<NotificationSoundScreen> {
  static const _orange = Color(0xFFFF6200);
  static const _dark = Color(0xFF1F1F1F);

  NotificationSoundMode _mode = NotificationSoundPrefs.current;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    NotificationSoundPrefs.pull().then((mode) {
      if (!mounted) return;
      setState(() {
        _mode = mode;
        _loading = false;
      });
    });
  }

  Future<void> _select(NotificationSoundMode mode) async {
    if (_saving || mode == _mode) return;
    final previous = _mode;
    setState(() {
      _mode = mode;
      _saving = true;
    });
    final synced = await NotificationSoundPrefs.save(mode);
    if (!mounted) return;
    setState(() => _saving = false);
    if (!synced) {
      // Undo on the phone too, so the phone and the server never disagree.
      await NotificationSoundPrefs.saveLocal(previous);
      if (!mounted) return;
      setState(() => _mode = previous);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text("Couldn't save. Please check your connection and try again."),
      ));
      return;
    }
    if (mode == NotificationSoundMode.vibrate) HapticFeedback.vibrate();
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
    ));

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFFEDE2), Color(0xFFFFF8F4)],
            ),
          ),
        ),
        titleSpacing: 16,
        title: Row(
          children: [
            GestureDetector(
              onTap: () => Navigator.of(context).maybePop(),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: const Icon(Icons.chevron_left, color: _dark, size: 24),
              ),
            ),
            const SizedBox(width: 12),
            const Text(
              'Notification sound',
              style: TextStyle(color: _dark, fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          const Text(
            'Choose how Movezy notifications alert you on this phone.',
            style: TextStyle(fontSize: 14, color: Color(0xFF6B6B6B)),
          ),
          const SizedBox(height: 16),
          _option(
            NotificationSoundMode.sound,
            Icons.volume_up_outlined,
            'Sound',
            'Booking requests ring with the Movezy bell',
          ),
          _option(
            NotificationSoundMode.vibrate,
            Icons.vibration,
            'Vibrate only',
            'Vibrate without any sound',
          ),
          _option(
            NotificationSoundMode.silent,
            Icons.notifications_off_outlined,
            'Silent',
            'Show notifications without sound or vibration',
          ),
          if (_mode != NotificationSoundMode.sound)
            Container(
              margin: const EdgeInsets.only(top: 4),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF6E5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFFD58A)),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 18, color: Color(0xFFB26A00)),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      "Booking requests won't ring. Keep an eye on your phone so you don't miss one: an unanswered request goes to the next driver.",
                      style: TextStyle(fontSize: 12.5, color: Color(0xFF6B4A00)),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          const Text(
            "Your phone's volume and Do Not Disturb settings still apply.",
            style: TextStyle(fontSize: 12, color: Color(0xFF8A8A8A)),
          ),
        ],
      ),
    );
  }

  Widget _option(NotificationSoundMode mode, IconData icon, String title, String subtitle) {
    final selected = _mode == mode;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: selected ? const Color(0xFFFFF8F3) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: _loading ? null : () => _select(mode),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? _orange : const Color(0xFFE6E6E6),
                width: selected ? 1.6 : 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: selected ? const Color(0xFFFFEDE2) : const Color(0xFFF4F4F4),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: selected ? _orange : const Color(0xFF6B6B6B)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600, color: _dark)),
                      const SizedBox(height: 2),
                      Text(subtitle,
                          style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B6B6B))),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (_saving && selected)
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: _orange),
                  )
                else
                  Icon(
                    selected ? Icons.radio_button_checked : Icons.radio_button_off,
                    color: selected ? _orange : const Color(0xFFB8B8B8),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
