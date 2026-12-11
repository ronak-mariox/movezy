import 'dart:convert';
import 'package:movezy_user_app/Screens/InvoiceScreen/invoice_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hexcolor/hexcolor.dart' show HexColor;
import 'package:http/http.dart' as http;
import 'package:movezy_user_app/ApiUrls/api_urls.dart';
import 'package:movezy_user_app/CommonWidgets/app_bar.dart';
import 'package:movezy_user_app/CommonWidgets/booking_terms_sheet.dart';
import 'package:movezy_user_app/CommonWidgets/order_status_timeline.dart';
import 'package:movezy_user_app/Screens/HelpSupportScreen/help_support_screen.dart';
import 'package:movezy_user_app/Services/booking_service.dart';
import 'package:movezy_user_app/Utils/PrefsManager/prefs_manager.dart';

class BookingDetailsScreen extends StatefulWidget {
  final String bookingId;
  const BookingDetailsScreen({super.key, required this.bookingId});

  @override
  State<BookingDetailsScreen> createState() => _BookingDetailsScreenState();
}

class _BookingDetailsScreenState extends State<BookingDetailsScreen> {
  Map<String, dynamic>? _booking;
  bool _isLoading = true;
  String? _error;

  bool _reporting = false;

  @override
  void initState() {
    super.initState();
    _fetchBookingDetails();
  }

  /// Raise a real support ticket for this booking (was a "coming soon" snackbar).
  Future<void> _reportIssue() async {
    if (_reporting) return;
    setState(() => _reporting = true);
    final bookingNumber = _booking?['bookingNumber'] ?? widget.bookingId;
    try {
      final res = await http.post(
        Uri.parse(ApiUrls.supportTicketsUrl),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ${Prefs.token}',
        },
        body: json.encode({
          'category': 'booking',
          'subject': 'Issue with booking $bookingNumber',
          'message': 'Customer reported an issue with booking $bookingNumber.',
        }),
      ).timeout(const Duration(seconds: 15));
      final body = json.decode(res.body);
      final ok = (res.statusCode == 200 || res.statusCode == 201) && body['success'] == true;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok
            ? 'Ticket created. Support will contact you shortly.'
            : 'Could not create ticket. Please try again.'),
        backgroundColor: ok ? Colors.green : Colors.red,
      ));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Could not create ticket. Please try again.'),
        backgroundColor: Colors.red,
      ));
    } finally {
      if (mounted) setState(() => _reporting = false);
    }
  }

  Future<void> _fetchBookingDetails() async {
    try {
      final result = await BookingService.getBookingById(widget.bookingId);
      if (mounted) {
        setState(() {
          _booking = result['data'] ?? result;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'COMPLETED': return 'Completed';
      case 'CANCELLED': return 'Cancelled';
      case 'SEARCHING': return 'Searching';
      case 'ASSIGNED': return 'Assigned';
      case 'DRIVER_ARRIVED': return 'Driver Arrived';
      case 'PICKED': return 'Picked Up';
      case 'IN_PROGRESS': return 'In Progress';
      default: return status;
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'COMPLETED': return HexColor("#25AA59");
      case 'CANCELLED': return Colors.red;
      case 'SEARCHING': return Colors.orange;
      default: return HexColor("#5680E2");
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: HexColor("#FFFAF6"),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text('Error: $_error'))
              : _booking == null
                  ? const Center(child: Text('Booking not found'))
                  : _buildContent(),
    );
  }

  Widget _buildContent() {
    final b = _booking!;
    final status = b['status'] ?? 'SEARCHING';
    final bookingNumber = b['bookingNumber'] ?? '';
    final pickup = b['pickup'] ?? {};
    final drop = b['drop'] ?? {};

    // Vehicle info
    final vt = b['vehicleTypeId'];
    String vehicleName = '---';
    String? vehicleIcon;
    if (vt is Map) {
      vehicleName = vt['name'] ?? '---';
      // Artwork is `image`; `icon` is empty on every catalogue type, so this
      // fell through to the bundled bike picture — a 3-wheeler booking showed
      // a two-wheeler.
      vehicleIcon = [vt['image'], vt['icon']]
          .map((v) => (v ?? '').toString().trim())
          .firstWhere((v) => v.isNotEmpty, orElse: () => '');
      if (vehicleIcon.isEmpty) vehicleIcon = null;
    }

    // Driver info
    final driver = b['driverId'];
    String driverName = '---';
    if (driver is Map) {
      driverName = driver['fullName'] ?? driver['name'] ?? '---';
    }

    // Fare info
    final finalFare = (b['finalFare'] ?? b['fare'] ?? 0).toDouble();
    final baseFare = (b['baseFare'] ?? 0).toDouble();
    // The booking stores `totalDiscount` (promoDiscount + coinDiscount); the
    // legacy `discount` field is deprecated and always 0, so the receipt showed
    // "Offer / Coupon ₹0" even when a promo had been applied.
    final discount =
        (b['totalDiscount'] ?? b['discount'] ?? 0).toDouble();

    return SingleChildScrollView(
      child: Column(
        children: [
          commonAppBar(
            height: 105,
            context: context,
            child: Container(
              padding: const EdgeInsets.only(top: 50),
              child: Row(
                children: [
                  InkWell(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      padding: const EdgeInsets.only(left: 16),
                      width: 40, height: 35,
                      alignment: Alignment.center,
                      child: const Icon(Icons.arrow_back_ios, color: Colors.white),
                    ),
                  ),
                  const SizedBox(width: 5),
                  const Text("Details", style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
                  const Spacer(),
                ],
              ),
            ),
          ),

          const SizedBox(height: 20),

          // Booking Info Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                // Header row
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Vehicle icon
                    if (vehicleIcon != null)
                      Image.network(
                        ApiUrls.imageProxyUrl(vehicleIcon),
                        width: 50, height: 40, fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Icon(Icons.local_shipping, size: 40),
                      )
                    else
                      // Neutral fallback, never a specific vehicle.
                      const Icon(Icons.local_shipping, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              // Headline sizes from the design — these were 14/13,
                              // which read as secondary text next to the address
                              // block rather than as the card's title.
                              Text("ID #$bookingNumber", style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                              const Spacer(),
                              Text(
                                _statusLabel(status),
                                style: TextStyle(color: _statusColor(status), fontSize: 16, fontWeight: FontWeight.bold),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              // The bullet belongs to the driver's name in the
                              // design and is blue like it, not grey like the
                              // vehicle label.
                              Text(vehicleName, style: const TextStyle(fontSize: 14, color: Colors.black54)),
                              Text("  •  ", style: TextStyle(fontSize: 14, color: HexColor("#5680E2"), fontWeight: FontWeight.bold)),
                              Text(driverName, style: TextStyle(fontSize: 14, color: HexColor("#5680E2"), fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 15),

                // Location Steps
                Container(
                  width: MediaQuery.of(context).size.width - 40,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: HexColor("#FFFAF6").withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 30,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const SizedBox(height: 10),
                            Container(
                              height: 13, width: 13,
                              decoration: BoxDecoration(borderRadius: BorderRadius.circular(100), color: HexColor("#25AA59")),
                            ),
                            const SizedBox(height: 1),
                            Image.asset('assets/small_dotted_line.png', width: 1, height: 70, fit: BoxFit.cover),
                            const SizedBox(height: 1),
                            Image.asset('assets/clip_path.png', width: 18, height: 18, fit: BoxFit.cover),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            _locationTile(
                              title: pickup['contactName'] ?? 'Pickup',
                              phone: pickup['contactPhone'] ?? '',
                              address: pickup['address'] ?? '---',
                              isFirst: true,
                            ),
                            const SizedBox(height: 18),
                            _locationTile(
                              title: drop['contactName'] ?? 'Drop',
                              phone: drop['contactPhone'] ?? '',
                              address: drop['address'] ?? '---',
                              isFirst: false,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 15),

                // Action buttons
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: _reporting ? null : _reportIssue,
                        child: Container(
                          height: 50,
                          decoration: BoxDecoration(
                            border: Border.all(color: HexColor("#EE6A2C"), width: 1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Center(
                            child: Text(_reporting ? "Reporting..." : "Report Issue", style: TextStyle(color: HexColor("#EE6A2C"), fontWeight: FontWeight.w500, fontSize: 13)),
                          ),
                        ),
                      ),
                    ),
                    // The invoice endpoint only matches COMPLETED bookings, so
                    // offering this on an active ride always 404s.
                    if (status == 'COMPLETED') ...[
                      const SizedBox(width: 15),
                      Expanded(
                        child: InkWell(
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => InvoiceScreen(bookingId: widget.bookingId),
                            ),
                          ),
                          child: Container(
                            height: 50,
                            decoration: BoxDecoration(
                              border: Border.all(color: HexColor("#2A5CD0"), width: 1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Center(
                              child: Text("View Invoice", style: TextStyle(color: HexColor("#2A5CD0"), fontWeight: FontWeight.w500, fontSize: 13)),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),

                const SizedBox(height: 18),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Order Status Timeline
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: OrderStatusTimeline(currentStatus: status),
          ),

          const SizedBox(height: 20),

          _fareSummaryCard(b, finalFare, baseFare, discount),

          const SizedBox(height: 20),

          // Order Help Section
          _orderHelpSection(context, status),

          const SizedBox(height: 30),
        ],
      ),
    );
  }

  /// The receipt, itemised as the trip was priced — Base + KM, with the km and
  /// rate on the distance line — so it can be checked line by line. Anything
  /// the booking holds that isn't itemised below lands in "Other charges", so
  /// the rows always reach the subtotal. Older bookings without the rate show
  /// the plain labels.
  Widget _fareSummaryCard(
      Map b, double finalFare, double baseFare, double discount) {
    double n(dynamic v) => v is num ? v.toDouble() : 0;
    String plain(double v) =>
        v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
    String money(double v) => '₹${v.toStringAsFixed(2)}';
    final distanceKm = n(b['distanceKm']);
    final perKmRate = n(b['perKmRate']);
    final includedKm = n(b['includedKm']);
    final distanceCharge = n(b['distanceCharge']);
    final timeCharge = n(b['timeCharge']);
    final surge = n(b['surgeFare']);
    final surgeMultiplier = n(b['surgeMultiplier']);
    final stops = n(b['stopCharges']);
    final addons = n(b['addonTotal']);
    final minimumAdj = n(b['minimumFareAdjustment']);
    final subtotal = n(b['subtotal']);
    final gst = n(b['gstAmount']);
    final gstPercentage = n(b['gstPercentage']);
    final priced = perKmRate > 0 && distanceKm > 0;
    final other = subtotal -
        (baseFare + distanceCharge + timeCharge + surge + stops + addons + minimumAdj);
    final itemised = subtotal > 0;

    final lines = <List<String>>[
      if (itemised) ...[
        [
          priced && includedKm > 0
              ? 'Base fare (incl. first ${plain(includedKm)} km)'
              : 'Base fare',
          money(baseFare)
        ],
        if (distanceCharge > 0)
          [
            priced
                ? 'Distance ${(distanceKm - includedKm).clamp(0, double.infinity).toStringAsFixed(2)} km × ₹${plain(perKmRate)}/km'
                : 'Distance',
            money(distanceCharge)
          ],
        if (timeCharge > 0) ['Time', money(timeCharge)],
        if (surge > 0)
          [surgeMultiplier > 1 ? 'Surge (×${plain(surgeMultiplier)})' : 'Surge', money(surge)],
        if (stops > 0) ['Extra stops', money(stops)],
        if (addons > 0) ['Add-on services', money(addons)],
        if (minimumAdj > 0) ['Minimum fare adjustment', money(minimumAdj)],
        if (other >= 0.05) ['Other charges', money(other)],
        ['Subtotal', money(subtotal)],
        if (gst > 0)
          [gstPercentage > 0 ? 'GST (${plain(gstPercentage)}%)' : 'GST', money(gst)],
      ],
      if (discount > 0) ['Offer / Coupon', '-${money(discount)}'],
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(color: Colors.white),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 5),
          const Text("Ride Summary", style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: _boxDecoration(),
            child: Column(
              children: [
                if (itemised && distanceKm > 0) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Trip distance ${distanceKm.toStringAsFixed(2)} km (by road)',
                      style: GoogleFonts.poppins(
                          fontSize: 12, color: Colors.grey.shade600),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                for (final l in lines) ...[
                  _fareRow(l[0], l[1]),
                  const SizedBox(height: 8),
                  Image.asset("assets/dotted_line.png", height: 1),
                  const SizedBox(height: 8),
                ],
                _fareRow('Amount Payable', '₹${finalFare.toStringAsFixed(2)}', bold: true),
              ],
            ),
          ),
        ],
      ),
    );
  }

  BoxDecoration _boxDecoration() {
    return BoxDecoration(
      borderRadius: BorderRadius.circular(12),
      color: Colors.white,
      boxShadow: [
        BoxShadow(
          color: Colors.black12,
          blurRadius: 6,
          offset: const Offset(0, 2),
        ),
      ],
    );
  }

  Widget _fareRow(String title, String amount, {bool bold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // 12pt was well below the design, which sets the receipt at body size.
        Expanded(
          child: Text(
            title,
            style: GoogleFonts.poppins(
              fontSize: 14.5,
              fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          amount,
          style: GoogleFonts.poppins(
            fontSize: 14.5,
            fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
          ),
        )
      ],
    );
  }

  /// Location tile widget
  Widget _locationTile({
    required String title,
    required String phone,
    required String address,
    required bool isFirst,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [

        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text("$title ",
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 15)),

                  Text(phone,
                      style: TextStyle(color: HexColor("#334A4C"), fontSize: 12)
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(address, style:  TextStyle(color: HexColor("#334A4C"), fontSize: 12)),
            ],
          ),
        ),
      ],
    );
  }

  /// Porter-style "Order help" section
  Widget _orderHelpSection(BuildContext context, String status) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 12,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 16, top: 16, bottom: 8),
            child: Text(
              "Order help",
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
          // Contact us
          _helpItem(
            icon: Icons.headset_mic,
            iconColor: Colors.grey.shade700,
            title: "Contact us",
            subtitle: "Raise a support ticket",
            trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: Colors.grey),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const HelpSupportScreen()),
              );
            },
          ),
          const Divider(height: 1, indent: 16, endIndent: 16),
          // Terms and conditions
          _helpItem(
            icon: Icons.description_outlined,
            iconColor: Colors.grey.shade700,
            title: "Terms and conditions",
            trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: Colors.grey),
            onTap: () => showBookingTermsSheet(context),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _helpItem({
    required IconData icon,
    required Color iconColor,
    required String title,
    String? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 22, color: iconColor),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(subtitle, style: TextStyle(fontSize: 12, color: Colors.grey.shade500)),
                  ],
                ],
              ),
            ),
            if (trailing != null) trailing,
          ],
        ),
      ),
    );
  }
}