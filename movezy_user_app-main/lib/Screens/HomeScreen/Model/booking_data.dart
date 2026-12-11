import 'package:movezy_user_app/Screens/HomeScreen/Model/home_page_model.dart';
import 'package:movezy_user_app/Services/booking_service.dart';

/// Data object passed through the booking flow.
/// Accumulates data at each step so downstream screens know what was selected.
class BookingData {
  /// The vehicle selected on the home screen (null if user entered via pickup bar)
  final HomeVehicleType? selectedVehicle;

  /// "WITHIN_CITY" or "OUTSTATION" (null if service sheet was skipped)
  final String? serviceType;

  /// Pickup address text
  String? pickupAddress;

  /// Drop address text
  String? dropAddress;

  /// Who receives the goods at the drop (asked with the locations).
  String? receiverName;
  String? receiverPhone;

  /// Who hands over the goods at pickup, when it isn't the customer. Empty
  /// means the customer is the sender.
  String? senderName;
  String? senderPhone;

  /// House / apartment / shop lines typed under the pickup and drop.
  String? pickupAddressLine;
  String? dropAddressLine;

  /// Pickup coordinates
  double? pickupLat;
  double? pickupLng;

  /// City name of the pickup (from the device geocoder / saved address).
  /// Lets the server apply the city's rate card without a reverse lookup.
  String? pickupCity;

  /// Drop coordinates
  double? dropLat;
  double? dropLng;

  /// Intermediate stops between pickup and drop, in visiting order.
  /// Each entry: {address, lat, lng}. The backend already models these
  /// (booking.stops) and charges per stop — the app just never sent any.
  List<Map<String, dynamic>> stops;

  /// Goods category (e.g. "Boxes /Parcels", "Furniture")
  String? goodsCategory;

  /// Goods type ID from the backend
  String? goodsTypeId;

  /// Goods type category enum from backend: "PERSONAL" or "BUSINESS"
  String? goodsTypeCategory;

  /// All available vehicles (for the vehicle selection screen)
  final List<HomeVehicleType> allVehicles;

  /// Selected add-on service IDs
  List<String> selectedAddonIds;

  /// Applied promo code
  String? promoCode;

  /// Promo discount amount
  double promoDiscount;

  /// Fare estimate from backend
  FareEstimate? fareEstimate;

  /// Payment method: WALLET, CARD, UPI, CASH, etc.
  String paymentMethod;

  /// Goods description
  String? goodsDescription;

  /// Weight the customer declared on LoadAssist's band, in kg (0 = "below
  /// 250kg"). Review seeds its quantity steppers from this so the two screens
  /// can't contradict each other.
  int? goodsWeight;

  /// Cargo body the customer prefers for 3-wheeler and above:
  /// 'ANY' (default), 'OPEN' or 'CLOSED'. Always 'ANY' for 2-wheelers.
  String bodyTypePreference;

  BookingData({
    this.selectedVehicle,
    this.serviceType,
    this.pickupAddress,
    this.dropAddress,
    this.receiverName,
    this.receiverPhone,
    this.senderName,
    this.senderPhone,
    this.pickupAddressLine,
    this.dropAddressLine,
    this.pickupLat,
    this.pickupLng,
    this.pickupCity,
    this.dropLat,
    this.dropLng,
    this.stops = const [],
    this.goodsCategory,
    this.goodsTypeId,
    this.goodsTypeCategory,
    this.allVehicles = const [],
    this.selectedAddonIds = const [],
    this.promoCode,
    this.promoDiscount = 0,
    this.fareEstimate,
    this.paymentMethod = 'CASH',
    this.goodsDescription,
    this.goodsWeight,
    this.bodyTypePreference = 'ANY',
  });

  /// Whether a vehicle has already been chosen (via home screen tap)
  bool get hasVehicle => selectedVehicle != null;

  /// Create a copy with updated fields
  BookingData copyWith({
    bool clearSelectedVehicle = false,
    bool clearFareEstimate = false,
    bool clearPickupCity = false,
    HomeVehicleType? selectedVehicle,
    String? serviceType,
    String? pickupAddress,
    String? dropAddress,
    String? receiverName,
    String? receiverPhone,
    String? senderName,
    String? senderPhone,
    String? pickupAddressLine,
    String? dropAddressLine,
    double? pickupLat,
    double? pickupLng,
    String? pickupCity,
    double? dropLat,
    double? dropLng,
    List<Map<String, dynamic>>? stops,
    String? goodsCategory,
    String? goodsTypeId,
    String? goodsTypeCategory,
    List<HomeVehicleType>? allVehicles,
    List<String>? selectedAddonIds,
    String? promoCode,
    double? promoDiscount,
    FareEstimate? fareEstimate,
    String? paymentMethod,
    String? goodsDescription,
    int? goodsWeight,
    String? bodyTypePreference,
  }) {
    return BookingData(
      selectedVehicle: clearSelectedVehicle
          ? null
          : selectedVehicle ?? this.selectedVehicle,
      serviceType: serviceType ?? this.serviceType,
      pickupAddress: pickupAddress ?? this.pickupAddress,
      dropAddress: dropAddress ?? this.dropAddress,
      pickupLat: pickupLat ?? this.pickupLat,
      pickupLng: pickupLng ?? this.pickupLng,
      pickupCity: clearPickupCity ? null : pickupCity ?? this.pickupCity,
      receiverName: receiverName ?? this.receiverName,
      receiverPhone: receiverPhone ?? this.receiverPhone,
      senderName: senderName ?? this.senderName,
      senderPhone: senderPhone ?? this.senderPhone,
      pickupAddressLine: pickupAddressLine ?? this.pickupAddressLine,
      dropAddressLine: dropAddressLine ?? this.dropAddressLine,
      dropLat: dropLat ?? this.dropLat,
      stops: stops ?? this.stops,
      dropLng: dropLng ?? this.dropLng,
      goodsCategory: goodsCategory ?? this.goodsCategory,
      goodsTypeId: goodsTypeId ?? this.goodsTypeId,
      goodsTypeCategory: goodsTypeCategory ?? this.goodsTypeCategory,
      allVehicles: allVehicles ?? this.allVehicles,
      selectedAddonIds: selectedAddonIds ?? this.selectedAddonIds,
      promoCode: promoCode ?? this.promoCode,
      promoDiscount: promoDiscount ?? this.promoDiscount,
      fareEstimate: clearFareEstimate
          ? null
          : fareEstimate ?? this.fareEstimate,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      goodsDescription: goodsDescription ?? this.goodsDescription,
      goodsWeight: goodsWeight ?? this.goodsWeight,
      bodyTypePreference: bodyTypePreference ?? this.bodyTypePreference,
    );
  }
}
