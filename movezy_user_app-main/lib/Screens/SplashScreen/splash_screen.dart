import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:movezy_user_app/AppNavigation/app_navigation.dart';
import 'package:movezy_user_app/Screens/DashboardScreen/dashboard_screen.dart';
import 'package:movezy_user_app/Screens/LoginScreen/login_screen.dart';
import 'package:movezy_user_app/Utils/PrefsManager/prefs_manager.dart';

const _orange = Color(0xFFFF6200);
const _dark = Color(0xFF2E3E48);

/// Animated splash:
///   * logo pops in (scale + fade), then floats gently
///   * city skyline rises from the bottom
///   * a Movezy truck drives across the road with speed lines
///   * loading dots pulse under the logo
/// Navigation happens once BOTH the intro animation and Prefs loading finish.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  // One-shot intro timeline.
  late final AnimationController _intro =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2800));
  // Looping motion (wheels, road dashes, dots, float).
  late final AnimationController _loop =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();

  late final Animation<double> _logoScale = Tween(begin: 0.55, end: 1.0).animate(
      CurvedAnimation(parent: _intro, curve: const Interval(0.0, 0.35, curve: Curves.easeOutBack)));
  late final Animation<double> _logoFade =
      CurvedAnimation(parent: _intro, curve: const Interval(0.0, 0.22, curve: Curves.easeOut));
  late final Animation<double> _skyline =
      CurvedAnimation(parent: _intro, curve: const Interval(0.08, 0.5, curve: Curves.easeOutCubic));
  late final Animation<double> _road =
      CurvedAnimation(parent: _intro, curve: const Interval(0.2, 0.45, curve: Curves.easeOut));
  late final Animation<double> _truck =
      CurvedAnimation(parent: _intro, curve: const Interval(0.28, 1.0, curve: Curves.easeInOutCubic));
  late final Animation<double> _dots =
      CurvedAnimation(parent: _intro, curve: const Interval(0.35, 0.55, curve: Curves.easeOut));

  bool _animDone = false;
  bool _prefsDone = false;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    _intro.forward().whenComplete(() {
      _animDone = true;
      _goNext();
    });
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    try {
      await Prefs.load();
      Prefs.loadData();
    } catch (e) {
      debugPrint('Prefs load error: $e');
    }
    _prefsDone = true;
    _goNext();
  }

  void _goNext() {
    if (!_animDone || !_prefsDone || _navigated || !mounted) return;
    _navigated = true;
    if (Prefs.check_log_in == true && Prefs.token.isNotEmpty) {
      replaceRoute(context, DashboardScreen());
    } else {
      replaceRoute(context, LoginScreen());
    }
  }

  @override
  void dispose() {
    _intro.dispose();
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
    ));

    final size = MediaQuery.of(context).size;
    const roadBottom = 56.0;

    return Scaffold(
      backgroundColor: Colors.white,
      body: AnimatedBuilder(
        animation: Listenable.merge([_intro, _loop]),
        builder: (context, _) {
          final float = math.sin(_loop.value * 2 * math.pi) * 4 * _logoFade.value;
          return Stack(
            children: [
              // Soft warm wash at the bottom.
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.white, Colors.white, Color(0xFFFFF3EA)],
                      stops: [0, 0.55, 1],
                    ),
                  ),
                ),
              ),

              // Skyline rising.
              Positioned(
                left: 0,
                right: 0,
                bottom: roadBottom + 6 - (1 - _skyline.value) * 120,
                child: Opacity(
                  opacity: _skyline.value,
                  child: Image.asset(
                    'assets/building_image.png',
                    width: size.width,
                    fit: BoxFit.fitWidth,
                  ),
                ),
              ),

              // Road with moving dashes.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: roadBottom + 6,
                child: Opacity(
                  opacity: _road.value,
                  child: CustomPaint(painter: _RoadPainter(_loop.value)),
                ),
              ),

              // Truck driving across.
              Positioned(
                left: -110 + (size.width + 220) * _truck.value,
                bottom: roadBottom - 2 + (_truck.value > 0 && _truck.value < 1 ? math.sin(_loop.value * 4 * math.pi).abs() * 1.5 : 0),
                child: Opacity(
                  opacity: _truck.value == 0 ? 0 : 1,
                  child: SizedBox(
                    width: 110,
                    height: 58,
                    child: CustomPaint(painter: _TruckPainter(_loop.value)),
                  ),
                ),
              ),

              // Logo + loading dots.
              Align(
                alignment: const Alignment(0, -0.18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Transform.translate(
                      offset: Offset(0, float),
                      child: Opacity(
                        opacity: _logoFade.value,
                        child: Transform.scale(
                          scale: _logoScale.value,
                          child: Image.asset('assets/app_icon.png', width: 230, fit: BoxFit.contain),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Opacity(
                      opacity: _dots.value,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: List.generate(3, (i) {
                          final t = (_loop.value - i * 0.18) % 1.0;
                          final pulse = math.max(0.0, math.sin(t * math.pi));
                          return Container(
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            width: 8,
                            height: 8,
                            transform: Matrix4.translationValues(0, -6 * pulse, 0),
                            decoration: BoxDecoration(
                              color: Color.lerp(const Color(0xFFFFC9A6), _orange, pulse),
                              shape: BoxShape.circle,
                            ),
                          );
                        }),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Grey road strip with white centre dashes scrolling left.
class _RoadPainter extends CustomPainter {
  _RoadPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final top = 6.0;
    canvas.drawRect(
      Rect.fromLTWH(0, top, size.width, size.height - top),
      Paint()..color = const Color(0xFF3A4A55),
    );
    canvas.drawRect(Rect.fromLTWH(0, top, size.width, 3), Paint()..color = const Color(0xFF55656F));

    final dash = Paint()..color = Colors.white.withValues(alpha: 0.85);
    const dashW = 26.0, gap = 22.0;
    final y = top + (size.height - top) / 2 - 1.5;
    final shift = t * (dashW + gap);
    for (double x = -shift; x < size.width; x += dashW + gap) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, dashW, 3), const Radius.circular(2)),
        dash,
      );
    }
  }

  @override
  bool shouldRepaint(_RoadPainter old) => old.t != t;
}

/// Small Movezy truck: orange cargo box, dark cab, spinning wheels, speed lines.
class _TruckPainter extends CustomPainter {
  _TruckPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final orange = Paint()..color = _orange;
    final dark = Paint()..color = _dark;

    // Speed lines behind the truck.
    final line = Paint()
      ..color = _orange.withValues(alpha: 0.55)
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    final wobble = math.sin(t * 2 * math.pi) * 3;
    canvas.drawLine(Offset(4 + wobble, 18), Offset(22 + wobble, 18), line);
    canvas.drawLine(Offset(0 - wobble, 28), Offset(20 - wobble, 28), line);
    canvas.drawLine(Offset(8 + wobble, 38), Offset(22 + wobble, 38), line);

    // Cargo box.
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(28, 6, 50, 36), const Radius.circular(5)),
      orange,
    );
    // Box stripe.
    canvas.drawRect(const Rect.fromLTWH(28, 30, 50, 3), Paint()..color = Colors.white.withValues(alpha: 0.35));

    // Cab.
    final cab = Path()
      ..moveTo(80, 42)
      ..lineTo(80, 14)
      ..quadraticBezierTo(80, 12, 83, 12)
      ..lineTo(96, 12)
      ..quadraticBezierTo(99, 12, 100, 15)
      ..lineTo(107, 30)
      ..quadraticBezierTo(108, 32, 108, 35)
      ..lineTo(108, 40)
      ..quadraticBezierTo(108, 42, 106, 42)
      ..close();
    canvas.drawPath(cab, dark);
    // Window.
    final window = Path()
      ..moveTo(86, 17)
      ..lineTo(95, 17)
      ..lineTo(101, 29)
      ..lineTo(86, 29)
      ..close();
    canvas.drawPath(window, Paint()..color = const Color(0xFFDDEBF3));
    // Headlight.
    canvas.drawCircle(const Offset(105, 37), 2, Paint()..color = const Color(0xFFFFD54F));

    // Chassis.
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(26, 41, 84, 5), const Radius.circular(2)),
      dark,
    );

    _wheel(canvas, const Offset(44, 48));
    _wheel(canvas, const Offset(94, 48));
  }

  void _wheel(Canvas canvas, Offset c) {
    canvas.drawCircle(c, 9, Paint()..color = _dark);
    canvas.drawCircle(c, 4.5, Paint()..color = const Color(0xFFE6E6E6));
    final spoke = Paint()
      ..color = _dark
      ..strokeWidth = 1.6;
    final a = t * 2 * math.pi * 2;
    for (var i = 0; i < 3; i++) {
      final ang = a + i * math.pi / 3;
      final d = Offset(math.cos(ang), math.sin(ang)) * 4.5;
      canvas.drawLine(c - d, c + d, spoke);
    }
  }

  @override
  bool shouldRepaint(_TruckPainter old) => old.t != t;
}
