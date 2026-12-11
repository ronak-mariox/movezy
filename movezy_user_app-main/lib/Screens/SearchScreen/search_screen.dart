import 'dart:convert';
import 'package:movezy_user_app/Utils/Location/location_helper.dart';
import 'package:movezy_user_app/CommonWidgets/vehicle_availability_notice.dart';
import 'package:movezy_user_app/Services/booking_vehicle_options.dart';
import 'package:movezy_user_app/Services/booking_service.dart';
import 'package:movezy_user_app/Services/vehicle_availability.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:movezy_user_app/CommonWidgets/location_icon.dart';
import 'package:movezy_user_app/AppNavigation/app_navigation.dart';
import 'package:hexcolor/hexcolor.dart';
import 'package:movezy_user_app/Screens/DeliveryCategoryScreen/delivery_category_screen.dart';
import 'package:movezy_user_app/Screens/HomeScreen/Model/booking_data.dart';
import 'package:movezy_user_app/Screens/MapPickerScreen/map_picker_screen.dart';
import 'package:movezy_user_app/Screens/SavedAddress/saved_address.dart';
import 'package:movezy_user_app/Screens/SavedAddress/Models/address_model.dart';
import 'package:movezy_user_app/Utils/AppColors/app_colors.dart';
import 'package:movezy_user_app/ApiUrls/api_urls.dart';
import 'package:movezy_user_app/Utils/PrefsManager/prefs_manager.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:movezy_user_app/CommonWidgets/movezy_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:movezy_user_app/Services/routing_service.dart';
import 'package:http/http.dart' as http;

class SearchScreen extends StatefulWidget {
  /// Optional booking data — contains selected vehicle + service type
  /// if user came from a vehicle card tap. Null if user tapped the pickup bar.
  final BookingData? bookingData;
  final Future<VehicleOptionsResult> Function(BookingData)?
  checkVehicleAvailability;
  final ValueChanged<BookingData>? onTripValidated;
  /// False in widget tests: Google's map is a platform view and can't
  /// render there.
  final bool showPreviewMap;
  final Future<List<LatLng>> Function(List<LatLng>)? loadPreviewRoute;

  const SearchScreen({
    super.key,
    this.bookingData,
    this.checkVehicleAvailability,
    this.onTripValidated,
    this.showPreviewMap = true,
    this.loadPreviewRoute,
  });

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _pickupController = TextEditingController();
  final TextEditingController _dropController = TextEditingController();

  double? _pickupLat, _pickupLng;

  /// Pickup city for city-specific pricing; null when unknown (server falls back to a reverse lookup).

  String? _pickupCity;
  double? _dropLat, _dropLng;

  /// Intermediate stops between pickup and drop ("+ ADD STOP" in the design).
  /// The backend has always modelled booking.stops and charged per stop; the
  /// app simply had no way to add one.
  final List<_Stop> _stops = [];
  static const int _maxStops = 3;
  bool _locatingPickup = false;
  bool _checkingVehicles = false;
  bool _proceeding = false;
  late BookingData _draftData;

  /// "Recent places" from the design: the PLACES this customer has been to,
  /// not the orders they placed. Derived from booking history because that is
  /// the only record of where they have actually been — a booking's pickup,
  /// drop and stops each carry an address plus real coordinates.
  List<_RecentPlace> _recentPlaces = [];

  /// Place keys the customer has cleared. Keyed by rounded coordinates rather
  /// than booking id: the same place reached through two different bookings is
  /// one entry in this list, so clearing it must clear both.
  static const String _dismissedRecentKey = 'dismissed_recent_places';
  bool _loadingRecent = true;

  /// Where the customer is now, used for the distance shown on the right of
  /// each row. Null until located — the distance is then omitted rather than
  /// guessed, since a wrong distance is worse than none.
  double? _hereLat, _hereLng;

  /// Road geometry for the route preview under the address fields. The design
  /// shows the trip drawn on a map as stops are added, so the customer can see
  /// the detour a stop causes before committing to it.
  List<LatLng> _previewRoute = const [];
  final MovezyMapController _previewMapController = MovezyMapController();

  @override
  void initState() {
    super.initState();
    _draftData = widget.bookingData ?? BookingData();
    if (widget.bookingData?.pickupAddress != null) {
      _pickupController.text = widget.bookingData!.pickupAddress!;
      _pickupLat = widget.bookingData!.pickupLat;
      _pickupLng = widget.bookingData!.pickupLng;
      _pickupCity = widget.bookingData!.pickupCity;
    }
    if (widget.bookingData?.dropAddress != null) {
      _dropController.text = widget.bookingData!.dropAddress!;
      _dropLat = widget.bookingData!.dropLat;
      _dropLng = widget.bookingData!.dropLng;
    }
    for (final raw in widget.bookingData?.stops ?? <Map<String, dynamic>>[]) {
      final stop = _Stop();
      stop.controller.text = (raw['address'] ?? '').toString();
      stop.lat = (raw['lat'] as num?)?.toDouble();
      stop.lng = (raw['lng'] as num?)?.toDouble();
      _stops.add(stop);
    }
    _fetchRecentPlaces();
    _refreshPreviewRoute();
    // Pickup starts at where the customer is (client feedback, 2026-11-12);
    // they can still type, pick from the list or use the map to change it.
    if (_pickupController.text.trim().isEmpty) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _useCurrentLocation(silent: true));
    }
  }

  /// Remember what was cleared, so it stays cleared.
  ///
  /// These places are derived from real booking history and there is no
  /// endpoint to hide a booking (and deleting one would be wrong), so the
  /// dismissal is remembered locally — "Clear All" used to empty the list in
  /// memory only, and every entry came straight back on the next visit.
  Future<void> _clearRecentPlaces() async {
    final dismissed = Prefs.getStringList(_dismissedRecentKey).toSet()
      ..addAll(_recentPlaces.map((p) => p.key));
    await Prefs.setStringList(_dismissedRecentKey, dismissed.toList());
    if (mounted) setState(() => _recentPlaces.clear());
  }

  /// Build "Recent places" from booking history.
  ///
  /// A booking records where the customer actually went — pickup, drop and any
  /// intermediate stops — each with an address AND coordinates. Those are the
  /// places. The previous version listed BOOKINGS instead ("Tata Ace • #MZ0007"),
  /// which is a different thing and is what the design's Recent places section
  /// replaced. More bookings are pulled than rows shown because several
  /// bookings commonly share a place, and duplicates collapse into one entry.
  Future<void> _fetchRecentPlaces() async {
    try {
      final token = Prefs.getString('token');
      if (token.isEmpty) {
        if (mounted) setState(() => _loadingRecent = false);
        return;
      }
      final response = await http.get(
        Uri.parse('${ApiUrls.userBookingsUrl}?page=1&limit=15'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );
      if (response.statusCode != 200) {
        if (mounted) setState(() => _loadingRecent = false);
        return;
      }

      final json = jsonDecode(response.body);
      final List bookings = json['data']?['bookings'] ?? [];
      final dismissed = Prefs.getStringList(_dismissedRecentKey).toSet();

      // Newest first, de-duplicated by rounded coordinates: ~4 decimal places
      // is roughly 11 m, close enough that two pins that far apart are the
      // same doorway.
      final seen = <String>{};
      final places = <_RecentPlace>[];
      for (final b in bookings) {
        for (final raw in [b['pickup'], b['drop'], ...?(b['stops'] as List?)]) {
          final place = _RecentPlace.fromLocation(raw);
          if (place == null) continue;
          if (dismissed.contains(place.key)) continue;
          if (!seen.add(place.key)) continue;
          places.add(place);
        }
      }

      if (mounted) {
        setState(() {
          _recentPlaces = places.take(5).toList();
          _loadingRecent = false;
        });
      }
      _resolveDistances();
    } catch (e) {
      debugPrint('Fetch recent places error: $e');
      if (mounted) setState(() => _loadingRecent = false);
    }
  }

  /// Fill in the distance shown on each row, once we know where the user is.
  /// Best-effort: if permission is denied or the fix fails, the rows simply
  /// render without a distance.
  Future<void> _resolveDistances() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return;
      }
      // Last known fix is plenty for a "2.7km" label and is instant; only
      // fall back to a (low-accuracy, time-limited) GPS fix without one.
      final pos = await LocationHelper.lastKnown() ??
          await LocationHelper.current(accuracy: LocationAccuracy.low);
      if (pos == null) return;
      if (!mounted) return;
      setState(() {
        _hereLat = pos.latitude;
        _hereLng = pos.longitude;
      });
    } catch (e) {
      debugPrint('Recent places distance lookup skipped: $e');
    }
  }

  /// True once there is a route worth drawing — used to swap the address
  /// pickers for the map preview.
  bool get _hasRoutePreview => _routeWaypoints.length >= 2;

  /// Every point of the trip, in the order it is travelled: pickup, each stop
  /// that has coordinates, then drop. Used for both the map markers and the
  /// route geometry.
  List<LatLng> get _routeWaypoints => [
    if (_pickupLat != null && _pickupLng != null)
      LatLng(_pickupLat!, _pickupLng!),
    for (final st in _stops)
      if (st.hasCoords) LatLng(st.lat!, st.lng!),
    if (_dropLat != null && _dropLng != null) LatLng(_dropLat!, _dropLng!),
  ];

  /// Redraw the preview whenever the trip changes — a stop added, removed, or
  /// given a location. Falls back to straight segments when routing is
  /// unavailable, so the map is never blank while points exist.
  Future<void> _refreshPreviewRoute() async {
    final pts = _routeWaypoints;
    if (pts.length < 2) {
      if (mounted) setState(() => _previewRoute = const []);
      return;
    }
    final drawn = <LatLng>[];
    if (widget.loadPreviewRoute != null) {
      drawn.addAll(await widget.loadPreviewRoute!(pts));
    } else {
      for (var i = 0; i < pts.length - 1; i++) {
        drawn.addAll(await RoutingService.route(pts[i], pts[i + 1]));
      }
    }
    if (!mounted) return;
    setState(() => _previewRoute = drawn.length >= 2 ? drawn : pts);
    _fitPreviewToRoute();
  }

  /// Frame the whole trip. Without this the map stays on its initial centre and
  /// a stop added far away simply falls outside the visible area.
  void _fitPreviewToRoute() {
    final pts = _previewRoute.isNotEmpty ? _previewRoute : _routeWaypoints;
    if (pts.length < 2) return;
    // A no-op until the map exists; onMapReady frames it then.
    _previewMapController.fitPoints(pts, padding: 36);
  }

  /// Straight-line km from the user to a place, or null when we cannot say.
  double? _distanceKmTo(_RecentPlace p) {
    if (_hereLat == null || _hereLng == null) return null;
    const d = Distance();
    return d.as(
          LengthUnit.Meter,
          LatLng(_hereLat!, _hereLng!),
          LatLng(p.lat, p.lng),
        ) /
        1000.0;
  }

  @override
  void dispose() {
    _pickupController.dispose();
    _dropController.dispose();
    for (final s in _stops) {
      s.controller.dispose();
    }
    super.dispose();
  }

  void _addStop() {
    if (_stops.length >= _maxStops) return;
    setState(() => _stops.add(_Stop()));
  }

  void _removeStop(int index) {
    setState(() {
      _stops[index].controller.dispose();
      _stops.removeAt(index);
    });
    // The route shortens as soon as the stop is gone.
    _refreshPreviewRoute();
  }

  /// Pick a stop's location on the map. A stop is only usable with real
  /// coordinates, so this always goes through the picker.
  Future<void> _pickStopLocation(int index) async {
    final stop = _stops[index];
    final result = await Navigator.push<MapPickerResult>(
      context,
      MaterialPageRoute(
        builder: (_) => MapPickerScreen(
          title: 'Pick Stop ${index + 1}',
          initialLocation: stop.lat != null
              ? LatLng(stop.lat!, stop.lng!)
              : null,
          initialAddress: stop.controller.text,
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      stop.controller.text = result.address;
      stop.lat = result.lat;
      stop.lng = result.lng;
    });
    _refreshPreviewRoute();
  }

  /// Open map picker for pickup or drop
  Future<void> _openMapPicker({required bool isPickup}) async {
    final result = await Navigator.push<MapPickerResult>(
      context,
      MaterialPageRoute(
        builder: (_) => MapPickerScreen(
          title: isPickup ? 'Pick Pickup Location' : 'Pick Drop Location',
          initialLocation: isPickup
              ? (_pickupLat != null ? LatLng(_pickupLat!, _pickupLng!) : null)
              : (_dropLat != null ? LatLng(_dropLat!, _dropLng!) : null),
          initialAddress: isPickup
              ? _pickupController.text
              : _dropController.text,
        ),
      ),
    );

    if (result != null && mounted) {
      setState(() {
        if (isPickup) {
          _pickupController.text = result.address;
          _pickupLat = result.lat;
          _pickupLng = result.lng;
          _pickupCity = result.city;
        } else {
          _dropController.text = result.address;
          _dropLat = result.lat;
          _dropLng = result.lng;
        }
      });
      _refreshPreviewRoute();
    }
  }

  /// Open the saved-address picker, then ask whether the chosen address should
  /// fill the pickup or drop field, and populate it (address + coordinates).
  Future<void> _pickFromSavedAddresses() async {
    final selected = await Navigator.push<AddressModel>(
      context,
      MaterialPageRoute(
        builder: (_) => const SavedAddressScreen(selectionMode: true),
      ),
    );
    if (selected == null || !mounted) return;

    // Ask which field this address is for.
    final useForPickup = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 16),
            const Text(
              'Use this address as',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: Icon(Icons.my_location, color: AppColors.appColor),
              title: const Text('Pickup location'),
              onTap: () => Navigator.pop(context, true),
            ),
            ListTile(
              leading: Icon(Icons.location_on, color: AppColors.appColor),
              title: const Text('Drop location'),
              onTap: () => Navigator.pop(context, false),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (useForPickup == null || !mounted) return;

    final label = _formatSavedAddress(selected);
    setState(() {
      if (useForPickup) {
        _pickupController.text = label;
        _pickupLat = selected.latitude;
        _pickupLng = selected.longitude;
        _pickupCity = selected.city.trim().isEmpty
            ? null
            : selected.city.trim();
      } else {
        _dropController.text = label;
        _dropLat = selected.latitude;
        _dropLng = selected.longitude;
      }
    });
    _refreshPreviewRoute();
  }

  String _formatSavedAddress(AddressModel a) {
    final parts = [
      a.houseNo,
      a.area,
      a.city,
    ].where((p) => p.trim().isNotEmpty).toList();
    return parts.join(', ');
  }

  /// Use GPS to get current location as pickup. [silent] is the automatic
  /// fill on opening: no error messages, and it never overwrites a pickup the
  /// customer started entering meanwhile.
  Future<void> _useCurrentLocation({bool silent = false}) async {
    setState(() => _locatingPickup = true);
    try {
      // Check permissions
      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.deniedForever ||
          perm == LocationPermission.denied) {
        if (mounted && !silent) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Location permission denied')),
          );
        }
        return;
      }

      // A fix from the last 2 minutes is used as-is (instant); otherwise get
      // a fresh one, which falls back to the last known fix on timeout.
      final pos = LocationHelper.hasFreshFix
          ? await LocationHelper.lastKnown()
          : await LocationHelper.current();
      if (pos == null) throw Exception('Location unavailable');

      // Reverse geocode to get address text
      final placemarks = await Geocoding().placemarkFromCoordinates(
        pos.latitude,
        pos.longitude,
      );
      String address = 'Current Location';
      String? city;
      if (placemarks.isNotEmpty) {
        final p = placemarks.first;
        final parts = [
          p.name,
          p.subLocality,
          p.locality,
          p.administrativeArea,
        ].where((s) => s != null && s.isNotEmpty);
        address = parts.join(', ');
        city = (p.locality ?? '').isNotEmpty
            ? p.locality
            : p.subAdministrativeArea;
      }

      if (silent && _pickupController.text.trim().isNotEmpty) return;
      if (mounted) {
        setState(() {
          _pickupController.text = address;
          _pickupLat = pos.latitude;
          _pickupLng = pos.longitude;
          _pickupCity = city;
        });
        _refreshPreviewRoute();
      }
    } catch (e) {
      if (mounted && !silent) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not get location: $e')));
      }
    } finally {
      if (mounted) setState(() => _locatingPickup = false);
    }
  }

  /// Geocode an address text to coordinates
  Future<bool> _geocodeAddresses() async {
    final pickup = _pickupController.text.trim();
    final drop = _dropController.text.trim();

    // Only geocode if we don't already have coordinates
    if (_pickupLat == null || _pickupLng == null) {
      try {
        final locations = await Geocoding().locationFromAddress(pickup);
        if (locations.isNotEmpty) {
          _pickupLat = locations.first.latitude;
          _pickupLng = locations.first.longitude;
          _pickupCity = null;
        }
      } catch (_) {
        // Geocoding failed — set null, fallback will be used
        debugPrint('Pickup geocoding failed for: $pickup');
      }
    }

    if (_dropLat == null || _dropLng == null) {
      try {
        final locations = await Geocoding().locationFromAddress(drop);
        if (locations.isNotEmpty) {
          _dropLat = locations.first.latitude;
          _dropLng = locations.first.longitude;
        }
      } catch (_) {
        debugPrint('Drop geocoding failed for: $drop');
      }
    }

    return true;
  }

  /// Navigate to delivery category with current addresses
  /// One numbered stop row: badge, address (tap to pick on map), remove.
  /// The design's route preview: the trip drawn on a map directly under the
  /// address fields, so a stop's detour is visible before the customer
  /// commits. Nothing is shown until there are at least two points to join —
  /// an empty map would just be a grey rectangle.
  Widget _routePreviewMap() {
    final pts = _routeWaypoints;
    if (pts.isEmpty) return const SizedBox.shrink();
    // Pickup only (no drop yet): still show the map, centred on the pickup,
    // instead of an empty page. Tapping it opens the drop picker.
    final single = pts.length == 1;

    final line = single
        ? const <LatLng>[]
        : (_previewRoute.isNotEmpty ? _previewRoute : pts);
    final pickup = pts.first;
    final last = pts.last;

    final map = ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          // Bigger map: ~45% of the screen (min 320), so it fills the
          // space under the pickers instead of a small compact card.
          height: (MediaQuery.of(context).size.height * 0.45)
              .clamp(320.0, 460.0),
          child: !widget.showPreviewMap
              ? const ColoredBox(color: Color(0xFFE8EEF2))
              : MovezyMap(
            // Re-created when the pickup moves, so the camera follows it.
            key: single
                ? ValueKey('pickup-${pickup.latitude},${pickup.longitude}')
                : const ValueKey('route-preview'),
            controller: _previewMapController,
            initialCenter: pickup,
            initialZoom: single ? 15 : 11,
            // A preview, not a map screen: taps belong to the fields above,
            // and a scrollable map inside a scrollable page fights the page.
            interactive: false,
            onMapReady: _fitPreviewToRoute,
            lines: [
              if (line.isNotEmpty)
              MapLine(
                id: 'route',
                points: line,
                width: 4,
                color: HexColor('#2D5BE3'),
              ),
            ],
            markers: [
              // Pickup — the green pin the design puts at the origin.
              MapMarker(
                id: 'pickup',
                key: 'search-pickup',
                point: pickup,
                width: 34,
                height: 42,
                alignment: Alignment.topCenter,
                child: Icon(
                  Icons.location_on,
                  size: 32,
                  color: HexColor('#22A447'),
                ),
              ),
              // Each intermediate stop carries its number, matching the
              // numbered badge on its field above.
              for (var i = 1; i < pts.length - 1; i++)
                MapMarker(
                  id: 'stop-$i',
                  key: 'search-pin-$i',
                  point: pts[i],
                  width: 30,
                  height: 38,
                  alignment: Alignment.topCenter,
                  child: _numberedPin('$i'),
                ),
              // Final drop.
              if (pts.length > 1)
                MapMarker(
                  id: 'drop',
                  key: 'search-pin-${pts.length - 1}',
                  point: last,
                  width: 30,
                  height: 38,
                  alignment: Alignment.topCenter,
                  child: _numberedPin('${pts.length - 1}'),
                ),
            ],
          ),
        ),
      );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 0),
      child: !single
          ? map
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _openMapPicker(isPickup: false),
              child: Stack(
                children: [
                  map,
                  // Absorbs the map's own gestures so the tap lands here.
                  Positioned.fill(child: Container(color: Colors.transparent)),
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: const [
                          BoxShadow(
                              color: Color(0x1F000000),
                              blurRadius: 8,
                              offset: Offset(0, 2)),
                        ],
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.map, color: AppColors.appColor, size: 20),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Tap to choose drop on map',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF1F1F1F),
                              ),
                            ),
                          ),
                          const Icon(Icons.chevron_right,
                              color: Color(0xFF8A8A8A)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  /// Red teardrop with a white number, as the design draws each stop.
  Widget _numberedPin(String label) {
    return Stack(
      alignment: Alignment.topCenter,
      children: [
        Icon(Icons.location_on, size: 32, color: HexColor('#E23B32')),
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _stopRow(int index) {
    final stop = _stops[index];
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          const SizedBox(width: 15),
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            // Orange tile, white numeral — the design's numbered badge. It
            // was inverted (white tile, orange numeral), which read as a
            // disabled field rather than an ordered stop.
            decoration: BoxDecoration(
              color: HexColor('#E85D18'),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.white, width: 2),
            ),
            child: Text(
              '${index + 1}',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () => _pickStopLocation(index),
              child: Container(
                height: 45,
                margin: const EdgeInsets.only(left: 10, right: 15),
                padding: const EdgeInsets.symmetric(horizontal: 15),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFF1E2D8)),
                  boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 6, offset: Offset(0, 1))],
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        stop.controller.text.isEmpty
                            ? 'Where is your Stop ${index + 1}?'
                            : stop.controller.text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w400,
                          color: stop.controller.text.isEmpty
                              ? Colors.grey
                              : Colors.black,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () => _removeStop(index),
                      child: const Padding(
                        padding: EdgeInsets.only(left: 6),
                        child: Icon(Icons.close, size: 18, color: Colors.grey),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _proceedToCategory() async {
    if (_proceeding) return;
    final pickup = _pickupController.text.trim();
    final drop = _dropController.text.trim();

    if (pickup.isEmpty || drop.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Please enter both pickup and drop locations"),
        ),
      );
      return;
    }

    setState(() {
      _checkingVehicles = true;
      _proceeding = true;
    });
    try {
      // Try to geocode addresses if we don't have coords
      await _geocodeAddresses();
      if (!mounted) return;

      // A stop without coordinates can't be routed or priced — make the user
      // finish it rather than silently dropping it from the trip.
      final incomplete = _stops.indexWhere(
        (s) => s.controller.text.trim().isEmpty || !s.hasCoords,
      );
      if (incomplete != -1) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                "Pick Stop ${incomplete + 1} on the map so we can route to it.",
              ),
            ),
          );
        }
        return;
      }

      var data = _draftData.copyWith(
        clearFareEstimate: true,
        clearPickupCity: _pickupCity == null,
        pickupAddress: pickup,
        dropAddress: drop,
        pickupLat: _pickupLat,
        pickupLng: _pickupLng,
        pickupCity: _pickupCity,
        dropLat: _dropLat,
        dropLng: _dropLng,
        stops: _stops.where((s) => s.hasCoords).map((s) => s.toJson()).toList(),
      );

      // Check the complete route before the customer enters goods/pricing screens.
      // Recheck after an explicit service switch; never silently replace their vehicle.
      while (mounted) {
        setState(() => _checkingVehicles = true);
        final result = widget.checkVehicleAvailability != null
            ? await widget.checkVehicleAvailability!(data)
            : await fetchBookingVehicleOptions(data, eligibilityOnly: true);
        if (!mounted) return;
        setState(() => _checkingVehicles = false);
        if (!result.availability.needsDecision) break;
        final action = await showVehicleAvailabilityNotice(
          context,
          result.availability,
          data.serviceType,
        );
        if (!mounted ||
            action == null ||
            action == TripRecoveryAction.changeLocations) {
          return;
        }
        data = applyTripRecovery(data, action);
        setState(() => _draftData = data);
      }
      if (!mounted) return;
      if (widget.onTripValidated != null) {
        widget.onTripValidated!(data);
      } else {
        pushTo(context, DeliveryCategoryScreen(bookingData: data));
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _checkingVehicles = false);
      final failure = error is VehicleOptionsException
          ? error
          : const VehicleOptionsException(
              'SERVICE_UNAVAILABLE',
              'We could not check vehicle availability yet. Please try again.',
            );
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            failure.code == 'CONNECTION'
                ? 'Check your connection'
                : 'Trip could not be checked',
          ),
          content: Text(failure.message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(failure.retryable ? 'Back to locations' : 'OK'),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _checkingVehicles = false;
          _proceeding = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.dark,
      ),
    );

    return Scaffold(
      backgroundColor: HexColor("#E7F7F5"),
      body: Column(
        children: [
          // The page scrolls; the Search button below stays pinned.
          //
          // Making the header content-sized (so it grows with each stop) only
          // moved the overflow up a level: this root Column never scrolled, so
          // the growth pushed the page past the viewport instead of clipping
          // inside the header. It overflowed a 320x568 screen by ~103px with
          // ZERO stops, and a 360x640 by ~158px with three — the stops feature
          // was unusable on any sub-800dp-tall device.
          Expanded(
            child: AbsorbPointer(
              absorbing: _proceeding,
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    Container(
                      // Sizes to its content. This was a hard-coded 285px that predates
                      // the stops feature: each stop row adds ~55px, so adding even one
                      // overflowed the header and clipped the stop rows and the ADD STOP
                      // button — on the very first tap of the feature. The design shows
                      // the header growing with each stop.
                      width: MediaQuery.of(context).size.width,
                      // Light peach -> white (redesign); orange only for accents.
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xFFFFEDE2), Color(0xFFFFF8F4)],
                        ),
                        borderRadius: BorderRadius.only(
                          bottomLeft: Radius.circular(25),
                          bottomRight: Radius.circular(25),
                        ),
                      ),
                      child: Container(
                        padding: const EdgeInsets.only(top: 50, bottom: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Top Row
                            Row(
                              children: [
                                SizedBox(width: 5),
                                // Expanded: as a bare Row child this inner Row got
                                // unbounded width, so the title laid out at its intrinsic
                                // width and could never ellipsize. Bounding it here is
                                // what lets the Expanded below have space to divide.
                                Expanded(
                                  child: Row(
                                    children: [
                                      InkWell(
                                        onTap: () {
                                          Navigator.pop(context);
                                        },
                                        child: Container(
                                          width: 34,
                                          height: 34,
                                          margin: const EdgeInsets.only(left: 12, right: 10),
                                          alignment: Alignment.center,
                                          decoration: const BoxDecoration(
                                            color: Colors.white,
                                            shape: BoxShape.circle,
                                            boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 6, offset: Offset(0, 1))],
                                          ),
                                          child: const Icon(
                                            Icons.chevron_left,
                                            color: Color(0xFF1F1F1F),
                                            size: 24,
                                          ),
                                        ),
                                      ),
                                      // Expanded + ellipsis: the back arrow is a fixed 40px,
                                      // so the title takes the rest instead of its intrinsic
                                      // width. At default scale it fits (~195px of ~275px) and
                                      // looks unchanged; at a 1.5x+ text scale it used to run
                                      // off a 320dp screen.
                                      Expanded(
                                        child: Text(
                                          _draftData.serviceType == 'OUTSTATION'
                                              ? 'Outstation locations'
                                              : 'Add Location to Proceed',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Color(0xFF1F1F1F),
                                            fontSize: 17,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 20),

                            // Pickup field
                            Row(
                              children: [
                                SizedBox(width: 20),
                                const RouteMarkerTile.pickup(),

                                Expanded(
                                  child: Container(
                                    margin: EdgeInsets.only(
                                      left: 10,
                                      right: 15,
                                    ),
                                    padding: const EdgeInsets.only(
                                      left: 15,
                                      right: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: const Color(0xFFF1E2D8)),
                                      boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 6, offset: Offset(0, 1))],
                                    ),
                                    // readOnly + onTap instead of AbsorbPointer. The
                                    // AbsorbPointer wrapped the whole TextField —
                                    // suffixIcon included — so the GPS crosshair could
                                    // never be tapped: the hit was swallowed and fell
                                    // through to the map picker, leaving
                                    // _useCurrentLocation() unreachable dead code.
                                    child: TextField(
                                      controller: _pickupController,
                                      readOnly: true,
                                      onTap: () =>
                                          _openMapPicker(isPickup: true),
                                      decoration: InputDecoration(
                                        suffixIcon: GestureDetector(
                                          onTap: _useCurrentLocation,
                                          child: Container(
                                            padding: EdgeInsets.all(10),
                                            child: _locatingPickup
                                                ? SizedBox(
                                                    height: 20,
                                                    width: 20,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                          color: AppColors
                                                              .appColor,
                                                        ),
                                                  )
                                                : Image.asset(
                                                    "assets/current_location.png",
                                                    height: 20,
                                                    width: 20,
                                                  ),
                                          ),
                                        ),
                                        hintText: "Pickup From",
                                        border: InputBorder.none,
                                        hintStyle: const TextStyle(
                                          fontSize: 15,
                                          color: Color(0xFF1F1F1F),
                                          fontWeight: FontWeight.w400,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 15),

                            // Drop field
                            Row(
                              children: [
                                SizedBox(width: 20),
                                const RouteMarkerTile.drop(),

                                Expanded(
                                  child: GestureDetector(
                                    onTap: () =>
                                        _openMapPicker(isPickup: false),
                                    child: Container(
                                      margin: EdgeInsets.only(
                                        left: 10,
                                        right: 15,
                                      ),
                                      padding: const EdgeInsets.only(
                                        left: 15,
                                        right: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: const Color(0xFFF1E2D8)),
                                        boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 6, offset: Offset(0, 1))],
                                      ),
                                      child: AbsorbPointer(
                                        child: TextField(
                                          controller: _dropController,
                                          decoration: InputDecoration(
                                            suffixIcon: GestureDetector(
                                              onTap: () => _openMapPicker(
                                                isPickup: false,
                                              ),
                                              child: Container(
                                                padding: EdgeInsets.all(10),
                                                child: Icon(
                                                  Icons.map,
                                                  color: AppColors.appColor,
                                                  size: 22,
                                                ),
                                              ),
                                            ),
                                            hintText: "Drop At",
                                            border: InputBorder.none,
                                            hintStyle: const TextStyle(
                                              fontSize: 15,
                                              color: Color(0xFF1F1F1F),
                                              fontWeight: FontWeight.w400,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            // ── Stops between pickup and drop ──
                            ..._stops.asMap().entries.map(
                              (e) => _stopRow(e.key),
                            ),

                            if (_stops.length < _maxStops)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Center(
                                  child: InkWell(
                                    onTap: _addStop,
                                    borderRadius: BorderRadius.circular(20),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFE3D2),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.add_circle,
                                            color: AppColors.appColor,
                                            size: 18,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            "Add Stop",
                                            style: TextStyle(
                                              color: AppColors.appColor,
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),

                    // Route preview — the design shows the trip on a map as stops
                    // are added.
                    if (_hasRoutePreview) _routePreviewMap(),

                    SizedBox(height: 20),

                    // Saved Addresses and Recent places are the ways to START a trip.
                    // Once pickup and drop are set the route preview above replaces
                    // them, as in the design — keeping pickers on screen below a drawn
                    // route is just noise the customer has to scroll past.
                    if (!_hasRoutePreview) ...[
                      InkWell(
                        onTap: _pickFromSavedAddresses,
                        child: Container(
                          color: Colors.white,
                          height: 60,
                          child: Row(
                            children: [
                              SizedBox(width: 20),

                              Container(
                                width: 40,
                                height: 40,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFEDE2),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                      color: const Color(0xFFFFD9C2)),
                                ),
                                child: Icon(
                                  Icons.bookmark_rounded,
                                  color: AppColors.appColor,
                                  size: 22,
                                ),
                              ),

                              SizedBox(width: 12),

                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      "Saved Addresses",
                                      style: TextStyle(
                                        color: Color(0xFF1F1F1F),
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      "Home, work & other places",
                                      style: TextStyle(
                                        color: Color(0xFF8A8A8A),
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              Container(
                                width: 28,
                                height: 28,
                                alignment: Alignment.center,
                                decoration: const BoxDecoration(
                                  color: Color(0xFFF4F4F4),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.chevron_right_rounded,
                                  size: 20,
                                  color: Color(0xFF6B6B6B),
                                ),
                              ),

                              SizedBox(width: 20),
                            ],
                          ),
                        ),
                      ),

                      SizedBox(height: 20),

                      // ─── RECENT PLACES (real data) ───
                      // The design's section: places the customer has been to, with the
                      // distance from where they are now. It replaced a "Recent
                      // Deliveries" list that showed ORDERS ("Tata Ace • #MZ0007") — a
                      // different thing, and not what the design asks for.
                      Container(
                        color: Colors.white,
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                        child: Row(
                          children: [
                            const Text(
                              "Recent places",
                              style: TextStyle(
                                color: Colors.black,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Spacer(),
                            if (_recentPlaces.isNotEmpty)
                              InkWell(
                                onTap: _clearRecentPlaces,
                                child: Text(
                                  "Clear All",
                                  style: TextStyle(
                                    color: HexColor('#F4BE05'),
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),

                      if (_loadingRecent)
                        Container(
                          color: Colors.white,
                          height: 80,
                          child: const Center(
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      else if (_recentPlaces.isEmpty)
                        Container(
                          color: Colors.white,
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                          child: Text(
                            "Places you travel to will appear here.",
                            style: TextStyle(
                              color: HexColor("#777777"),
                              fontSize: 13,
                            ),
                          ),
                        )
                      else
                        Container(
                          color: Colors.white,
                          child: Column(
                            children: _recentPlaces.map((place) {
                              final km = _distanceKmTo(place);
                              return InkWell(
                                onTap: () {
                                  // Fill the drop field, WITH coordinates. A tap that set
                                  // only the text left the downstream screens to guess the
                                  // coordinates, which priced a route the customer had not
                                  // chosen.
                                  setState(() {
                                    _dropController.text = [
                                      place.name,
                                      place.address,
                                    ].where((e) => e.isNotEmpty).join(', ');
                                    _dropLat = place.lat;
                                    _dropLng = place.lng;
                                  });
                                  _refreshPreviewRoute();
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 14,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Icon(
                                          Icons.access_time,
                                          size: 22,
                                          color: HexColor("#9E9E9E"),
                                        ),
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              place.name,
                                              style: const TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w600,
                                                color: Colors.black,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            if (place.address.isNotEmpty) ...[
                                              const SizedBox(height: 3),
                                              Text(
                                                place.address,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  color: HexColor("#9E9E9E"),
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      // Distance is omitted entirely when the user's
                                      // position is unknown — a made-up number here would
                                      // be indistinguishable from a real one.
                                      if (km != null) ...[
                                        const SizedBox(width: 12),
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 2,
                                          ),
                                          child: Text(
                                            km < 10
                                                ? "${km.toStringAsFixed(1)}km"
                                                : "${km.round()}km",
                                            style: const TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w500,
                                              color: Colors.black,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      // Pickup-only map fills the space under the pickers.
                      _routePreviewMap(),
                      const SizedBox(height: 20),
                    ],
                    // NOTE: a hardcoded "Popular in your area" list (Railway Station /
                    // Airport Terminal / City Bus Stand / Industrial Area) used to live
                    // here. It is not in the design — which has Saved Addresses + Recent
                    // places — and it was actively harmful: tapping an entry only set the
                    // drop TEXT with no coordinates, and the downstream screens then
                    // substituted fixed Delhi/Noida coords, so the user saw fares for a
                    // route that wasn't theirs and could book to the wrong place.
                    // The Spacer that was here is gone: a Spacer inside a
                    // SingleChildScrollView's Column asserts on unbounded height, and it
                    // clamped to 0 and absorbed nothing once space went negative anyway.
                  ],
                ),
              ),
            ),
          ),
          // Search / Proceed button — outside the scroll view so it stays
          // reachable no matter how tall the content gets.
          Container(
            width: double.infinity,
            // Vertical 12 is the design's gap; the device's real bottom inset
            // (gesture bar / nav buttons) is added to the bottom only, so the
            // Search button is never partly underneath the system UI.
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              12 + MediaQuery.of(context).padding.bottom,
            ),
            color: Colors.white,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.appColor,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 0,
              ),
              onPressed: _proceeding ? null : _proceedToCategory,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_checkingVehicles)
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    const Icon(Icons.search, color: Colors.white, size: 20),
                  SizedBox(width: 8),
                  Text(
                    _checkingVehicles ? 'Checking trip…' : 'search vehicle',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// An intermediate stop between pickup and drop.
///
/// Only usable once it has real coordinates — an address string alone can't be
/// routed or priced, and inventing coordinates is exactly what caused the old
/// "fares for a Delhi route you never asked for" bug.
/// One entry in the design's "Recent places" list.
///
/// A booking location has an `address` and coordinates but NO name field, so
/// the title is taken from the leading segment of the address — for
/// "Sector 62 Office, Noida, UP" that yields "Sector 62 Office", which is what
/// a person calls the place. When the address has no comma there is nothing to
/// split, so the whole string becomes the title and the subtitle is dropped
/// rather than repeating it.
class _RecentPlace {
  final String name;
  final String address;
  final double lat;
  final double lng;

  const _RecentPlace({
    required this.name,
    required this.address,
    required this.lat,
    required this.lng,
  });

  /// Identity for de-duplication and for remembering a dismissal. ~4 decimal
  /// places is about 11 m — two pins closer than that are the same doorway,
  /// and the same place reached via different bookings must collapse to one.
  String get key => '${lat.toStringAsFixed(4)},${lng.toStringAsFixed(4)}';

  /// Null when the location is unusable — no address, or no coordinates. A row
  /// without coordinates could not be tapped to fill a field (the downstream
  /// screens need lat/lng to price the trip) and could not show a distance, so
  /// it is dropped instead of rendered as a dead entry.
  static _RecentPlace? fromLocation(dynamic raw) {
    if (raw is! Map) return null;
    final address = (raw['address'] ?? '').toString().trim();
    final lat = (raw['lat'] as num?)?.toDouble();
    final lng = (raw['lng'] as num?)?.toDouble();
    if (address.isEmpty || lat == null || lng == null) return null;

    final parts = address
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final name = parts.isNotEmpty ? parts.first : address;
    final rest = parts.length > 1 ? parts.sublist(1).join(', ') : '';

    return _RecentPlace(name: name, address: rest, lat: lat, lng: lng);
  }
}

class _Stop {
  final TextEditingController controller = TextEditingController();
  double? lat;
  double? lng;

  bool get hasCoords => lat != null && lng != null;

  /// Shape the backend expects for booking.stops.
  Map<String, dynamic> toJson() => {
    'address': controller.text.trim(),
    'lat': lat,
    'lng': lng,
  };
}
