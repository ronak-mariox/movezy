import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:movezy_user_app/AppNavigation/app_navigation.dart';
import 'package:movezy_user_app/CommonWidgets/location_icon.dart';
import 'package:movezy_user_app/CommonWidgets/vehicle_availability_notice.dart';
import 'package:movezy_user_app/Screens/SearchScreen/search_screen.dart';
import 'package:movezy_user_app/Services/booking_vehicle_options.dart';
import 'package:movezy_user_app/Services/vehicle_availability.dart';
import 'package:movezy_user_app/CommonWidgets/vehicle_dimension_figure.dart';
import 'package:movezy_user_app/Screens/HomeScreen/Model/booking_data.dart';
import 'package:movezy_user_app/Screens/HomeScreen/Model/home_page_model.dart';
import 'package:movezy_user_app/Screens/ReceiverDetailsScreen/receiver_details_screen.dart';
import 'package:movezy_user_app/Services/booking_service.dart';
import 'package:movezy_user_app/Utils/AppColors/app_colors.dart';

/// Vehicle selection screen with smart recommendations.
/// Calls the backend to get fare estimates for ALL vehicle types
/// and displays them sorted with the best match marked as "Recommended".
class VehicleSelectionScreen extends StatefulWidget {
  final BookingData bookingData;
  final Future<List<VehicleOption>> Function(BookingData)? loadVehicleOptions;
  final Future<VehicleOptionsResult> Function(BookingData)? loadVehicleResult;

  const VehicleSelectionScreen({
    super.key,
    required this.bookingData,
    this.loadVehicleOptions,
    this.loadVehicleResult,
  });

  @override
  State<VehicleSelectionScreen> createState() => _VehicleSelectionScreenState();
}

class _VehicleSelectionScreenState extends State<VehicleSelectionScreen> {
  List<VehicleOption> _options = [];

  /// The category shown (2W / 3W / 4W / HV): the home card that was tapped,
  /// switchable with the tabs above the list (client decision, 2026-11-04).
  String? _category;

  static const _categoryOrder = ['2W', '3W', '4W', 'HV'];
  static const _categoryLabels = {
    '2W': '2 Wheeler',
    '3W': '3 Wheeler',
    '4W': '4 Wheeler',
    'HV': 'Heavy Vehicle',
  };

  /// Categories that have a vehicle for this trip, by size.
  List<String> get _categories => _categoryOrder
      .where((c) => _options.any((o) => o.categoryCode == c))
      .toList();
  bool _isLoading = true;
  String? _error;
  VehicleOptionsException? _failure;
  VehicleAvailability? _availability;
  bool _acknowledgedPreference = false;
  late BookingData _bookingData;
  int? _selectedIndex;

  /// Cargo body preference (client request): 'ANY' | 'OPEN' | 'CLOSED'.
  /// Offered only for 3-wheeler and above — a 2-wheeler has no body type.
  String? _bodyType;

  /// True when the selected vehicle is 3-wheeler or bigger.
  bool get _needsBodyChoice {
    if (_selectedIndex == null || _selectedIndex! >= _options.length) return false;
    final code = _options[_selectedIndex!].categoryCode;
    return code != null && code != '2W';
  }

  @override
  void initState() {
    super.initState();
    _bookingData = widget.bookingData;
    _fetchVehicleOptions();
  }

  Future<void> _fetchVehicleOptions() async {
    try {
      setState(() {
        _isLoading = true;
        _error = null;
        _failure = null;
        _availability = null;
        _options = [];
        _selectedIndex = null;
      });

      debugPrint(
        '[VehicleSelection] Fetching options. goodsTypeId=${widget.bookingData.goodsTypeId}, serviceType=${widget.bookingData.serviceType}',
      );
      debugPrint(
        '[VehicleSelection] allVehicles count=${widget.bookingData.allVehicles.length}',
      );
      for (final v in widget.bookingData.allVehicles) {
        debugPrint(
          '[VehicleSelection]   allVehicle: id=${v.id} name=${v.name}',
        );
      }

      // Require real coordinates. These defaulted to fixed Delhi/Noida coords,
      // so with unresolved addresses every vehicle's price/ETA below was quoted
      // for a ~20 km Delhi→Noida trip the user never asked for.
      if (!validBookingCoordinates(
            _bookingData.pickupLat,
            _bookingData.pickupLng,
          ) ||
          !validBookingCoordinates(
            _bookingData.dropLat,
            _bookingData.dropLng,
          )) {
        throw const VehicleOptionsException(
          'INVALID_LOCATIONS',
          'Choose both pickup and drop locations on the map.',
          retryable: false,
        );
      }
      final VehicleOptionsResult result;
      if (widget.loadVehicleResult != null) {
        result = await widget.loadVehicleResult!(_bookingData);
      } else if (widget.loadVehicleOptions != null) {
        final options = await widget.loadVehicleOptions!(_bookingData);
        result = VehicleOptionsResult(
          options: options,
          availability: VehicleAvailability(
            code: options.isEmpty ? 'NO_MATCHING_VEHICLES' : 'AVAILABLE',
            availableCount: options.length,
            preferredCode: _bookingData.selectedVehicle == null
                ? null
                : options.any(
                    (o) => o.vehicleTypeId == _bookingData.selectedVehicle!.id,
                  )
                ? 'AVAILABLE'
                : 'VEHICLE_UNAVAILABLE',
          ),
        );
      } else {
        result = await fetchBookingVehicleOptions(_bookingData);
      }
      final options = result.options;

      debugPrint('[VehicleSelection] API returned ${options.length} options');
      for (final o in options) {
        debugPrint(
          '[VehicleSelection]   option: id=${o.vehicleTypeId} name=${o.name} fare=${o.estimatedFare} recommended=${o.isRecommended}',
        );
      }

      if (mounted) {
        setState(() {
          _options = options;
          _availability = result.availability;
          _acknowledgedPreference = false;
          _selectedIndex = null;
          _isLoading = false;
          if (options.isEmpty) {
            // Every vehicle type has a max distance; none covers this trip.
            _error = result.availability.explanation;
          }
          // Preselect what the customer already chose (a home-screen tile),
          // falling back to the recommended one. This screen now ALWAYS shows
          // — the flow used to skip it entirely when a vehicle was preset, so
          // the customer never saw the other options or their prices.
          final priorId = _bookingData.selectedVehicle?.id;
          final priorIdx = priorId == null
              ? -1
              : options.indexWhere((o) => o.vehicleTypeId == priorId);
          if (priorIdx >= 0) {
            _selectedIndex = priorIdx;
          } else if (priorId == null) {
            final recIdx = options.indexWhere((o) => o.isRecommended);
            if (options.isNotEmpty) _selectedIndex = recIdx >= 0 ? recIdx : 0;
          }
          // Show the tapped card's category, else the selected vehicle's.
          final priorCategory = _bookingData.selectedVehicle?.categoryCode;
          _category = _categories.contains(priorCategory)
              ? priorCategory
              : _selectedIndex != null
                  ? options[_selectedIndex!].categoryCode
                  : (_categories.isEmpty ? null : _categories.first);
        });
      }
    } catch (e) {
      debugPrint('[VehicleSelection] API error: $e');
      if (mounted) {
        setState(() {
          // Show the error and let them retry, rather than falling back to a
          // list priced at each vehicle's base fare. That fallback quoted ₹149
          // for a trip that bills ₹2,887 — it ignores distance entirely — and
          // badged whichever vehicle happened to be first as "Recommended",
          // a recommendation nothing had computed.
          _error =
              "We couldn't load vehicle prices. Check your connection and try again.";
          _failure = e is VehicleOptionsException
              ? e
              : const VehicleOptionsException(
                  'SERVICE_UNAVAILABLE',
                  'Vehicle prices are temporarily unavailable. Please try again.',
                );
          _error = _failure!.message;
          _isLoading = false;
        });
      }
    }
  }

  /// One tab per category with a vehicle for this trip. Switching keeps the
  /// selection when it is in the new category, else picks its first (smallest).
  Widget _categoryTabs() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final code in _categories)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(_categoryLabels[code] ?? code),
                selected: _category == code,
                showCheckmark: false,
                selectedColor: const Color(0xFFFFE6D6),
                backgroundColor: Colors.white,
                side: BorderSide(
                  color: _category == code
                      ? const Color(0xFFFFE6D6)
                      : const Color(0xFFE3E3E3),
                ),
                labelStyle: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: _category == code ? AppColors.appColor : const Color(0xFF1F1F1F),
                ),
                onSelected: (_) => setState(() {
                  _category = code;
                  final current = _selectedIndex == null
                      ? null
                      : _options[_selectedIndex!];
                  if (current?.categoryCode != code) {
                    final first = _options.indexWhere((o) => o.categoryCode == code);
                    _selectedIndex = first >= 0 ? first : null;
                  }
                }),
              ),
            ),
        ],
      ),
    );
  }

  /// Convert selected VehicleOption back to HomeVehicleType for downstream screens
  HomeVehicleType _toHomeVehicleType(VehicleOption opt) {
    return HomeVehicleType(
      id: opt.vehicleTypeId,
      name: opt.name,
      description: opt.description,
      maxWeightKg: opt.maxWeightKg,
      // Dimensions too — dropping them meant LoadAssist's "Load space" line
      // (gated on lengthFt > 0) could never render on this path.
      lengthFt: opt.lengthFt,
      breadthFt: opt.breadthFt,
      heightFt: opt.heightFt,
      baseFare: opt.baseFare,
      perKmRate: 0,
      perMinuteRate: 0,
      image: opt.image,
      icon: opt.icon,
      sortOrder: opt.sortOrder,
      allowIntraCity: opt.allowIntraCity,
      allowInterCity: opt.allowInterCity,
      categoryCode: opt.categoryCode,
      minRangeKm: opt.minRangeKm,
      maxRangeKm: opt.maxRangeKm,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Selection can change here, so follow the current choice on every build.
    // Only the chosen category's vehicles show; the server sends them smallest
    // to largest.
    final shown = _category == null
        ? _options
        : _options.where((o) => o.categoryCode == _category).toList();
    final recommended = <VehicleOption>[
      if (_selectedIndex != null &&
          _selectedIndex! < _options.length &&
          shown.contains(_options[_selectedIndex!]))
        _options[_selectedIndex!],
    ];
    final others = shown.where((o) => !recommended.contains(o)).toList();

    // Light header now, so dark status-bar icons.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          // ─── Light location header (per the design) ───
          _locationHeader(),

          // Vehicle list
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _error != null && _options.isEmpty
                ? _buildError()
                : ListView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    children: [
                      if (_availability?.preferredUnavailable == true &&
                          !_acknowledgedPreference)
                        _availabilityNotice(),
                      if (_availability?.code == 'PARTIAL_PRICES') ...[
                        Text(
                          _availability!.message ??
                              'Some prices are temporarily unavailable.',
                        ),
                        TextButton(
                          onPressed: _fetchVehicleOptions,
                          child: const Text('Try again'),
                        ),
                      ],
                      if (_availability?.approximate == true)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 12),
                          child: Text(
                            'Distance and prices are estimated while road routing is unavailable. Your trip will be checked again before booking.',
                          ),
                        ),
                      // Distance & duration info
                      // The design has no distance/duration strip here —
                      // each row carries its own "Kg. mins" subtitle.

                      if (_categories.length > 1) ...[
                        _categoryTabs(),
                        const SizedBox(height: 16),
                      ],

                      // Recommended
                      if (recommended.isNotEmpty) ...[
                        Text(
                          "Recommended",
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1F1F1F),
                          ),
                        ),
                        const SizedBox(height: 12),
                        ...recommended.map((opt) {
                          final idx = _options.indexOf(opt);
                          return _buildVehicleCard(
                            opt,
                            idx,
                            isRecommended: true,
                          );
                        }),
                      ],

                      // Others — flat rows separated by hairlines, not cards
                      if (others.isNotEmpty) ...[
                        const SizedBox(height: 22),
                        Text(
                          "Others",
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1F1F1F),
                          ),
                        ),
                        const SizedBox(height: 4),
                        ...others.asMap().entries.map((e) {
                          final opt = e.value;
                          final idx = _options.indexOf(opt);
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildVehicleCard(opt, idx),
                              if (e.key != others.length - 1)
                                const Divider(
                                  height: 1,
                                  thickness: 1.5,
                                  color: Color(0xFFFCEBE0),
                                ),
                            ],
                          );
                        }),
                      ],
                    ],
                  ),
          ),

          // Open / Closed / Any body — 3-wheeler and above only.
          if (!_isLoading && _needsBodyChoice) _bodyTypeSelector(),

          // Bottom button
          Padding(
            // 24 is the design's gap; the device's real bottom inset (gesture
            // bar / nav buttons) is added to it so the "Next / Select a
            // vehicle" button is never underneath the system UI.
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              24 + MediaQuery.of(context).padding.bottom,
            ),
            child: SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _selectedIndex != null
                      ? AppColors.appColor
                      : Colors.grey.shade400,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _selectedIndex != null ? _openReceiverStep : null,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      _selectedIndex != null ? "Next" : "Select a vehicle",
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    if (_selectedIndex != null) ...[
                      const SizedBox(width: 8),
                      const Icon(Icons.arrow_forward, color: Colors.white, size: 20),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }

  /// "Vehicle body" picker: Any (default) / Open body / Closed body.
  Widget _bodyTypeSelector() {
    final current = _bodyType ?? _bookingData.bodyTypePreference;
    Widget option(String value, String title, String hint, IconData icon) {
      final selected = current == value;
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _bodyType = value),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            decoration: BoxDecoration(
              color: selected ? const Color(0xFFFFF1E8) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? AppColors.appColor : const Color(0xFFE6E6E6),
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon,
                    size: 22,
                    color: selected ? AppColors.appColor : const Color(0xFF6B6B6B)),
                const SizedBox(height: 4),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: selected ? AppColors.appColor : const Color(0xFF1F1F1F),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  hint,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: const TextStyle(fontSize: 10.5, color: Color(0xFF6B6B6B)),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "Vehicle body",
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1F1F1F),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              option('ANY', 'Any', 'Fastest match', Icons.all_inclusive_rounded),
              const SizedBox(width: 8),
              option('OPEN', 'Open body', 'Bulky / tall goods', Icons.view_agenda_outlined),
              const SizedBox(width: 8),
              option('CLOSED', 'Closed body', 'Safe from rain & dust', Icons.inventory_2_outlined),
            ],
          ),
        ],
      ),
    );
  }

  /// Light header: "Add Location to Proceed" + pickup/drop + ADD STOP.
  ///
  /// Editing happens on the address screen, so the fields and ADD STOP pop back
  /// there rather than duplicating that editor — stops are already modelled
  /// (BookingData.stops) and are sent on create, so this isn't a dead control.
  Widget _locationHeader() {
    final stops = _bookingData.stops;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 14,
        left: 16,
        right: 16,
        bottom: 18,
      ),
      // Light peach -> white (redesign); orange only for accents.
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFEDE2), Color(0xFFFFF8F4)],
        ),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(28),
          bottomRight: Radius.circular(28),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              InkWell(
                onTap: () => Navigator.pop(context),
                customBorder: const CircleBorder(),
                child: Container(
                  width: 34,
                  height: 34,
                  margin: const EdgeInsets.only(right: 10),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 6, offset: Offset(0, 1))],
                  ),
                  child: const Icon(Icons.chevron_left, color: Color(0xFF1F1F1F), size: 24),
                ),
              ),
              Expanded(
                child: Text(
                  'Add Location to Proceed',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF1F1F1F),
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _addressRow(
            isPickup: true,
            text: _bookingData.pickupAddress ?? 'Pickup location',
            trailing: Icon(
              Icons.gps_fixed,
              size: 20,
              color: AppColors.appColor,
            ),
          ),
          _dashedConnector(),
          // Any intermediate stops sit between pickup and drop, in order.
          for (final s in stops) ...[
            _addressRow(
              icon: Icons.adjust,
              iconColor: const Color(0xFF12B39A),
              text: (s['address'] ?? 'Stop').toString(),
            ),
            _dashedConnector(),
          ],
          _addressRow(
            isPickup: false,
            text: _bookingData.dropAddress ?? 'Drop location',
          ),
          const SizedBox(height: 12),
          Center(
            child: InkWell(
              onTap: _editLocations,
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFE3D2),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_circle, color: AppColors.appColor, size: 18),
                    const SizedBox(width: 6),
                    Text(
                      'Add Stop',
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
        ],
      ),
    );
  }

  Widget _addressRow({
    IconData? icon,
    Color? iconColor,
    // The design's location pair renders from assets; Material glyphs remain
    // for intermediate stops, which have no dedicated artwork.
    bool? isPickup,
    required String text,
    Widget? trailing,
  }) {
    return InkWell(
      onTap: _editLocations,
      child: Row(
        children: [
          // LocationTile centers with LOOSE constraints, so the glyph really
          // renders at AppIconSize.lg. The old Container+Padding here forced
          // the pickup/drop image to 24px (46 − 2×11) and — with no padding on
          // the Icon branch — blew the intermediate-stop glyph up to the full
          // 46px tile. Same trap the client reported as "completely off-sized".
          LocationTile(
            child: isPickup != null
                ? LocationIcon(isPickup: isPickup)
                : Icon(icon, color: iconColor, size: AppIconSize.lg),
          ),
          const SizedBox(width: 10),
          // Expanded so a long address ellipsizes instead of overflowing the
          // header — as a bare Row child it would take unbounded width.
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFF1E2D8)),
                boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 6, offset: Offset(0, 1))],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF1F1F1F),
                      ),
                    ),
                  ),
                  if (trailing != null) ...[const SizedBox(width: 8), trailing],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The dotted link between pickup, stops and drop.
  Widget _dashedConnector() {
    return Padding(
      padding: const EdgeInsets.only(left: 22),
      child: Column(
        children: List.generate(
          3,
          (_) => Container(
            width: 2,
            height: 4,
            margin: const EdgeInsets.symmetric(vertical: 1.5),
            color: const Color(0xFFF2B993),
          ),
        ),
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 48, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            if (_availability != null)
              _availabilityNotice()
            else ...[
              Text(
                _error ??
                    'Vehicle prices are temporarily unavailable. Please try again.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: const Color(0xFF4A4A4A)),
              ),
              const SizedBox(height: 12),
              if (_failure?.retryable != false)
                ElevatedButton(
                  onPressed: _fetchVehicleOptions,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.appColor,
                  ),
                  child: const Text(
                    "Retry",
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              TextButton(
                onPressed: _editLocations,
                child: const Text('Change locations'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _availabilityNotice() => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: VehicleAvailabilityNotice(
      availability: _availability!,
      serviceType: _bookingData.serviceType,
      onAction: _recoverTrip,
    ),
  );

  Future<void> _recoverTrip(TripRecoveryAction action) async {
    if (action == TripRecoveryAction.changeLocations) {
      await _editLocations();
      return;
    }
    if (action == TripRecoveryAction.chooseVehicle && _options.isNotEmpty) {
      setState(() {
        _bookingData = applyTripRecovery(_bookingData, action);
        _acknowledgedPreference = true;
      });
      return; // The customer must tap the vehicle they want; no silent replacement.
    }
    _bookingData = applyTripRecovery(_bookingData, action);
    await _fetchVehicleOptions();
  }

  /// Next → the receiver step, which opens checkout itself. (The old
  /// LoadAssistScreen that sat here unconditionally is gone: Load Assist opens
  /// only from the add-on toggle on checkout.)
  Future<void> _openReceiverStep() async {
    final selected = _options[_selectedIndex!];
    final updatedData = _bookingData.copyWith(
      selectedVehicle: _toHomeVehicleType(selected),
      clearFareEstimate: true,
      // 2-wheelers always ANY; otherwise the customer's choice.
      bodyTypePreference: _needsBodyChoice
          ? (_bodyType ?? _bookingData.bodyTypePreference)
          : 'ANY',
    );
    final result = await pushTo(
      context,
      // Sender at pickup first; it opens the receiver step, then checkout.
      ReceiverDetailsScreen(bookingData: updatedData, isSender: true),
    );
    if (!mounted) return;
    // Whatever was typed survives a trip back here (the receiver screen keeps
    // it on the BookingData it was given).
    _bookingData = _bookingData.copyWith(
      receiverName: updatedData.receiverName,
      receiverPhone: updatedData.receiverPhone,
      senderName: updatedData.senderName,
      senderPhone: updatedData.senderPhone,
      pickupAddressLine: updatedData.pickupAddressLine,
      dropAddressLine: updatedData.dropAddressLine,
    );
    if (result is ReceiverDetailsResult && result.changeDrop) {
      await _editLocations();
    }
  }

  Future<void> _editLocations() async {
    if (_isLoading) return;
    final edited = await Navigator.of(context).push<BookingData>(
      MaterialPageRoute(
        builder: (_) => SearchScreen(
          bookingData: _bookingData,
          onTripValidated: (data) => Navigator.of(context).pop(data),
        ),
      ),
    );
    if (!mounted || edited == null) return;
    _bookingData = edited;
    await _fetchVehicleOptions();
  }

  Widget _buildVehicleCard(
    VehicleOption option,
    int index, {
    bool isRecommended = false,
  }) {
    final isSelected = _selectedIndex == index;
    final hasEstimatedFare = option.estimatedFare > 0;

    // The Recommended entry keeps its card shape, but the orange border and
    // peach fill mean "selected" and nothing else. They used to be tied to
    // isRecommended too, so once the user tapped another vehicle two rows
    // looked selected at once and the recommended one could never visually
    // deselect.
    final boxed = isRecommended || isSelected;

    return GestureDetector(
      onTap: () => setState(() {
        _selectedIndex = index;
        _acknowledgedPreference = true;
      }),
      child: Container(
        margin: EdgeInsets.only(bottom: boxed ? 12 : 0),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFFFF9F5) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: isSelected
              ? Border.all(color: AppColors.appColor, width: 1.5)
              : isRecommended
              // Soft outline: still reads as a card, clearly not selected.
              ? Border.all(color: const Color(0xFFF3DACB), width: 1.2)
              : null,
        ),
        child: Row(
          children: [
            // Picture with its length above and height beside it — the
            // marketplace way of showing what fits.
            VehicleDimensionFigure(
              imageUrl: option.image ?? option.icon,
              lengthFt: option.lengthFt,
              heightFt: option.heightFt,
            ),
            const SizedBox(width: 12),

            // Vehicle info
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      // Expanded: as a bare Row child this got unbounded width, so a
                      // long server-driven vehicle name could never ellipsize.
                      Expanded(
                        child: Text(
                          option.name,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isRecommended) ...[const SizedBox(width: 6)],
                    ],
                  ),
                  const SizedBox(height: 3),
                  // Design reads "50 Kg. 15 mins" — capacity in grey, the ETA
                  // in orange, on one line.
                  RichText(
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    text: TextSpan(
                      style: TextStyle(
                        fontSize: 12.5,
                        color: const Color(0xFF4A4A4A),
                      ),
                      children: [
                        TextSpan(text: option.capacityLabel),
                        if (option.durationLabel.isNotEmpty &&
                            option.estimatedDuration > 0) ...[
                          const TextSpan(text: '. '),
                          TextSpan(
                            text: option.durationLabel,
                            style: TextStyle(
                              color: AppColors.appColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ] else ...[
                          TextSpan(
                            text:
                                '. ${option.allowIntraCity && option.allowInterCity
                                    ? 'City & Outstation'
                                    : option.allowIntraCity
                                    ? 'Within City'
                                    : 'Outstation'}',
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  GestureDetector(
                    onTap: () => _showVehicleDetails(option),
                    behavior: HitTestBehavior.opaque,
                    child: Text(
                      'Know more',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF2563EB),
                        decoration: TextDecoration.underline,
                        decorationStyle: TextDecorationStyle.dotted,
                        decorationColor: const Color(0xFF2563EB),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(width: 8),
            // Price — with the original struck through when an admin discount
            // applies. Both figures come from the server; the discounted one
            // is what createBooking will actually charge, so this is never a
            // displayed-only price.
            if (option.discountedFare != null &&
                option.discountedFare! < option.estimatedFare)
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _capacityBadge(option),
                  const SizedBox(height: 6),
                  Text(
                    "₹ ${option.estimatedFare.toInt()}",
                    style: TextStyle(
                      fontSize: 12.5,
                      color: const Color(0xFF8A8A8A),
                      decoration: TextDecoration.lineThrough,
                    ),
                  ),
                  Text(
                    "₹ ${option.discountedFare!.toInt()}",
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF16A34A),
                    ),
                  ),
                ],
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _capacityBadge(option),
                  const SizedBox(height: 6),
                  Text(
                    "₹ ${hasEstimatedFare ? option.estimatedFare.toInt() : option.baseFare.toInt()}",
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// "2500 kg" pill, as on marketplace listings.
  Widget _capacityBadge(VehicleOption option) {
    if (option.maxWeightKg <= 0) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFE8F0FE),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.shopping_bag, size: 13, color: Color(0xFF1F2937)),
          const SizedBox(width: 4),
          Text(
            '${option.maxWeightKg.toInt()} kg',
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1F2937),
            ),
          ),
        ],
      ),
    );
  }

  /// Everything about the vehicle: size, capacity, what it suits.
  void _showVehicleDetails(VehicleOption option) {
    String ft(double v) => VehicleDimensionFigure.fmt(v);
    final dims = <String>[
      if (option.lengthFt > 0) 'Length ${ft(option.lengthFt)} ft',
      if (option.breadthFt > 0) 'Width ${ft(option.breadthFt)} ft',
      if (option.heightFt > 0) 'Height ${ft(option.heightFt)} ft',
    ];
    final service = option.allowIntraCity && option.allowInterCity
        ? 'Within city & outstation'
        : option.allowIntraCity
        ? 'Within city'
        : 'Outstation';
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  VehicleDimensionFigure(
                    imageUrl: option.image ?? option.icon,
                    lengthFt: option.lengthFt,
                    heightFt: option.heightFt,
                    width: 150,
                    height: 108,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          option.name,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        _capacityBadge(option),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (dims.isNotEmpty) ...[
                const Text(
                  'Load area',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  dims.join(' · '),
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                ),
                const SizedBox(height: 12),
              ],
              const Text(
                'Capacity',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                option.maxWeightKg > 0
                    ? 'Up to ${option.maxWeightKg.toInt()} kg'
                    : 'Not specified',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
              ),
              const SizedBox(height: 12),
              const Text(
                'Suitable for',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                service,
                style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
              ),
              if ((option.description ?? '').trim().isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  option.description!.trim(),
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.grey.shade700,
                    height: 1.35,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    final idx = _options.indexOf(option);
                    if (idx >= 0) setState(() => _selectedIndex = idx);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.appColor,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Select this vehicle',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
