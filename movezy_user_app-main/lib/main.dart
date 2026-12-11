import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart' as cupertino_ui;
import 'package:get/get.dart';
import 'package:movezy_user_app/Routes/app_routes.dart';
import 'package:movezy_user_app/Services/push_notification_service.dart';
import 'package:movezy_user_app/Utils/PrefsManager/prefs_manager.dart';
import 'package:movezy_user_app/Utils/Location/location_helper.dart';
import 'package:google_maps_flutter_android/google_maps_flutter_android.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';

/// Removes the stretchy / glow overscroll effect on every screen globally.
class _NoStretchScrollBehavior extends ScrollBehavior {
  @override
  Widget buildOverscrollIndicator(
      BuildContext context, Widget child, ScrollableDetails details) {
    return child; // no glow, no stretch
  }

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics();
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Prefs.load();
  Prefs.loadData();
  // Push notifications; registering the phone happens on the home screen.
  await PushNotificationService.instance.init();
  runApp(const MyApp());

  // Warm-ups while splash/login are on screen, so the first map opens fast:
  // load Google's map renderer now instead of on the first GoogleMap, and
  // start a GPS fix (only if permission was already granted).
  _warmUpMaps();
  LocationHelper.warmUp();
}

Future<void> _warmUpMaps() async {
  try {
    final maps = GoogleMapsFlutterPlatform.instance;
    if (maps is GoogleMapsFlutterAndroid) {
      await maps.initializeWithRenderer(AndroidMapRenderer.latest);
    }
  } catch (_) {
    // Already initialized or unsupported: the map initializes itself lazily.
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    return GetMaterialApp(
      navigatorKey: Get.key,
      debugShowCheckedModeBanner: false,
      locale: Get.deviceLocale,
      // Screens use package:material_ui widgets, but GetMaterialApp only
      // provides flutter/material's localizations. Without these, every
      // TextField throws "No MaterialLocalizations found".
      localizationsDelegates: const [
        DefaultMaterialLocalizations.delegate,
        cupertino_ui.DefaultCupertinoLocalizations.delegate,
      ],
      title: 'Movezy',
      initialRoute: AppRoutes.initialRoute,
      getPages: AppRoutes.pages,
      scrollBehavior: _NoStretchScrollBehavior(),
    );
  }
}
