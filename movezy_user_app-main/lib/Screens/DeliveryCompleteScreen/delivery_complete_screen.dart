import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:movezy_user_app/AppNavigation/app_navigation.dart';
import 'package:movezy_user_app/Screens/DashboardScreen/dashboard_Screen.dart';
import 'package:movezy_user_app/Services/booking_service.dart';
import 'package:movezy_user_app/Utils/AppColors/app_colors.dart';
import 'package:movezy_user_app/Utils/Validators/validators.dart';

/// Delivery completion screen — shown when trip status becomes COMPLETED.
/// Allows user to rate driver + give feedback, then returns to home.
class DeliveryCompleteScreen extends StatefulWidget {
  final String bookingId;
  final String bookingNumber;
  final String driverName;
  final String vehicleName;
  final double fare;
  final int coinsEarned;

  const DeliveryCompleteScreen({
    super.key,
    required this.bookingId,
    required this.bookingNumber,
    this.driverName = 'Driver',
    this.vehicleName = 'Vehicle',
    this.fare = 0,
    this.coinsEarned = 0,
  });

  @override
  State<DeliveryCompleteScreen> createState() => _DeliveryCompleteScreenState();
}

class _DeliveryCompleteScreenState extends State<DeliveryCompleteScreen> {
  int _rating = 0;
  final Set<String> _selectedTags = {};
  final _formKey = GlobalKey<FormState>();
  final _commentController = TextEditingController();
  bool _submitting = false;

  final List<String> _feedbackTags = [
    'Professional driver',
    'On-time delivery',
    'Safe handling',
    'Good communication',
    'Clean vehicle',
    'Polite behaviour',
  ];

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _submitRating() async {
    if (_rating == 0) {
      _goHome();
      return;
    }
    if (!(_formKey.currentState?.validate() ?? true)) return;

    setState(() => _submitting = true);
    try {
      await BookingService.rateBooking(
        widget.bookingId,
        rating: _rating,
        feedback: _selectedTags.toList(),
        comment: _commentController.text.trim(),
      );
    } catch (e) {
      debugPrint('Rating submit error: $e');
    }
    if (mounted) _goHome();
  }

  void _goHome() {
    replaceRoute(context, const DashboardScreen());
  }

  static const _ink = Color(0xFF1F1F1F);
  static const _muted = Color(0xFF6B6B6B);
  static const _green = Color(0xFF25AA59);

  /// "Order MZ0218 · 15 Nov, 1:28 pm" — completion time is now.
  String get _orderLine {
    final when = DateFormat("d MMM, h:mm a").format(DateTime.now()).replaceAll("AM", "am").replaceAll("PM", "pm");
    return "Order ${widget.bookingNumber} · $when";
  }

  /// ₹2,460 with Indian digit grouping.
  String get _amount =>
      "₹${NumberFormat.decimalPattern('en_IN').format(widget.fare.round())}";

  /// "How was Suresh?" — first name only; generic when the name is unknown.
  String get _ratingQuestion {
    final first = widget.driverName.trim().split(RegExp(r"\s+")).first;
    return (first.isEmpty || first == 'Driver')
        ? "How was your delivery?"
        : "How was $first?";
  }

  @override
  Widget build(BuildContext context) {
    // Light page now, so dark status-bar icons.
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
    ));
    return Scaffold(
      backgroundColor: Colors.white,
      body: Container(
        // Light cream → white page (redesign), no orange header.
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFF5EE), Color(0xFFFFFBF8)],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: SingleChildScrollView(
        child: Column(
          children: [
            const SizedBox(height: 40),

            // Success icon: green disc with a white tick in a soft green ring
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _green.withValues(alpha: 0.12),
              ),
              child: Container(
                width: 60,
                height: 60,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: _green,
                ),
                child: const Icon(Icons.check, size: 34, color: Colors.white),
              ),
            ),
            const SizedBox(height: 22),
            const Text(
              "Delivery completed!",
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: _ink, letterSpacing: -0.4),
            ),
            const SizedBox(height: 6),
            Text(
              _orderLine,
              style: const TextStyle(fontSize: 13, color: _muted),
            ),
            const SizedBox(height: 14),
            Text(
              _amount,
              style: const TextStyle(
                fontSize: 40,
                fontWeight: FontWeight.w800,
                color: _ink,
                letterSpacing: -0.5,
              ),
            ),

            // Coins earned
            if (widget.coinsEarned > 0) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFE6D6),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  "+${widget.coinsEarned} Movezy coins earned",
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.appColor,
                  ),
                ),
              ),
            ],

            const SizedBox(height: 28),

            // Rating card
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: const [
                  BoxShadow(color: Color(0x12000000), blurRadius: 16, offset: Offset(0, 4)),
                ],
              ),
              child: Column(
                children: [
                  Text(
                    _ratingQuestion,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: _ink,
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Stars
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(5, (i) {
                      return GestureDetector(
                        onTap: () => setState(() => _rating = i + 1),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          child: Icon(
                            Icons.star_rounded,
                            size: 40,
                            color: i < _rating
                                ? const Color(0xFFFF8A00)
                                : const Color(0xFFE6E6E6),
                          ),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 14),

                  // Feedback tags
                  if (_rating > 0) ...[
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: _feedbackTags.map((tag) {
                        final selected = _selectedTags.contains(tag);
                        return GestureDetector(
                          onTap: () {
                            setState(() {
                              if (selected) {
                                _selectedTags.remove(tag);
                              } else {
                                _selectedTags.add(tag);
                              }
                            });
                          },
                          // Selected: light orange pill, orange text.
                          // Unselected: white pill, thin border, dark text.
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 7),
                            decoration: BoxDecoration(
                              color: selected
                                  ? const Color(0xFFFFE6D6)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: selected
                                    ? const Color(0xFFFFE6D6)
                                    : const Color(0xFFE6E6E6),
                              ),
                            ),
                            child: Text(
                              tag,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight:
                                    selected ? FontWeight.w600 : FontWeight.w500,
                                color: selected ? AppColors.appColor : _ink,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),

                    // Comment
                    Form(
                      key: _formKey,
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      child: TextFormField(
                      controller: _commentController,
                      maxLength: 500,
                      validator: Validators.text(
                          field: 'Comment', max: 500, isRequired: false),
                      decoration: InputDecoration(
                        hintText: 'Any additional comments? (optional)',
                        counterText: '',
                        hintStyle: const TextStyle(fontSize: 13, color: _muted),
                        filled: true,
                        fillColor: const Color(0xFFFAFAFA),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: Color(0xFFEDEDED)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: Color(0xFFEDEDED)),
                        ),
                        contentPadding: const EdgeInsets.all(12),
                      ),
                      maxLines: 3,
                      style: const TextStyle(fontSize: 13, color: _ink),
                    ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
        ),
      ),
      bottomNavigationBar: Container(
        color: const Color(0xFFFFFBF8),
        child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.appColor,
                    elevation: 4,
                    shadowColor: AppColors.appColor.withValues(alpha: 0.35),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(28),
                    ),
                  ),
                  onPressed: _submitting ? null : _submitRating,
                  child: _submitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2),
                        )
                      : Text(
                          _rating > 0 ? "Submit rating" : "Go to Home",
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                ),
              ),
              if (_rating > 0) ...[
                const SizedBox(height: 4),
                TextButton(
                  onPressed: _goHome,
                  child: const Text(
                    "Skip",
                    style: TextStyle(
                      color: _muted,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        ),
      ),
    );
  }
}
