import 'package:geolocator/geolocator.dart';

/// Fast location for the whole app.
///
/// A fresh GPS fix takes seconds (often 5-10 indoors), which used to leave
/// every map parked on a default city with "Getting address…" until it
/// arrived. Screens should instead:
///   1. call [lastKnown] and show that immediately (memory cache, else the
///      OS's last fix — both effectively instant), then
///   2. call [current] in the background and move only if it differs.
class LocationHelper {
  LocationHelper._();

  static Position? _cached;

  /// Fixes older than this are still shown instantly, but callers should
  /// refine them with [current].
  static const Duration freshFor = Duration(minutes: 2);

  static bool get hasFreshFix =>
      _cached != null &&
      DateTime.now().difference(_cached!.timestamp) < freshFor;

  /// True when location may be read; asks once if not yet decided.
  static Future<bool> ensurePermission() async {
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    return perm == LocationPermission.always ||
        perm == LocationPermission.whileInUse;
  }

  /// Best position available right now without waiting for GPS.
  static Future<Position?> lastKnown() async {
    if (_cached != null) return _cached;
    try {
      if (!await ensurePermission()) return null;
      final p = await Geolocator.getLastKnownPosition();
      if (p != null) _cached = p;
      return p;
    } catch (_) {
      return null;
    }
  }

  /// A fresh fix (medium accuracy is plenty for a pickup pin and is much
  /// faster than high). Falls back to [lastKnown] on timeout or error.
  static Future<Position?> current({
    Duration timeLimit = const Duration(seconds: 8),
    LocationAccuracy accuracy = LocationAccuracy.medium,
  }) async {
    try {
      if (!await ensurePermission()) return null;
      final p = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: accuracy,
          timeLimit: timeLimit,
        ),
      );
      _cached = p;
      return p;
    } catch (_) {
      return lastKnown();
    }
  }

  /// Starts a fresh fix in the background (e.g. at app start) so the first
  /// map screen already has a recent position.
  /// Never prompts: does nothing until the user has granted permission.
  static Future<void> warmUp() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.always ||
          perm == LocationPermission.whileInUse) {
        await lastKnown();
        await current();
      }
    } catch (_) {}
  }

  /// Metres between two positions — use to skip re-centering on tiny moves.
  static double distance(
          double lat1, double lng1, double lat2, double lng2) =>
      Geolocator.distanceBetween(lat1, lng1, lat2, lng2);
}
