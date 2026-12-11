import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show FormFieldValidator;

/// Shared form-field validators for the whole app.
///
/// Every validator has the `FormFieldValidator<String>` shape: it returns
/// `null` when the value is valid, or the message to show under the field.
/// Use them directly as `validator: Validators.mobile`, or compose with
/// [Validators.optional] for fields the user may leave blank.
class Validators {
  Validators._();

  static final RegExp _mobile = RegExp(r'^[6-9]\d{9}$');
  static final RegExp _pincode = RegExp(r'^[1-9]\d{5}$');
  static final RegExp _email =
      RegExp(r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$");
  static final RegExp _personName = RegExp(r"^[A-Za-z][A-Za-z .'-]*$");
  static final RegExp _gstin =
      RegExp(r'^\d{2}[A-Z]{5}\d{4}[A-Z][1-9A-Z]Z[0-9A-Z]$');
  static final RegExp _cardHolder = RegExp(r"^[A-Za-z][A-Za-z .'-]*$");

  static String _t(String? v) => (v ?? '').trim();

  /// Strips spaces, dashes and a leading +91 / 0 so pasted numbers validate.
  static String normalizeMobile(String? v) {
    var s = _t(v).replaceAll(RegExp(r'[\s-]'), '');
    if (s.startsWith('+91')) s = s.substring(3);
    if (s.length == 11 && s.startsWith('0')) s = s.substring(1);
    return s;
  }

  /// Wraps [validator] so an empty value passes (for optional fields).
  static FormFieldValidator<String> optional(FormFieldValidator<String> validator) =>
      (v) => _t(v).isEmpty ? null : validator(v);

  static FormFieldValidator<String> required([String field = 'This field']) =>
      (v) => _t(v).isEmpty ? '$field is required' : null;

  static String? mobile(String? v) {
    final s = normalizeMobile(v);
    if (s.isEmpty) return 'Mobile number is required';
    if (!RegExp(r'^\d+$').hasMatch(s)) return 'Only digits are allowed';
    if (s.length != 10) return 'Enter a 10-digit mobile number';
    if (!_mobile.hasMatch(s)) return 'Enter a valid Indian mobile number';
    return null;
  }

  static String? email(String? v) {
    final s = _t(v);
    if (s.isEmpty) return 'Email is required';
    if (s.length > 254 || !_email.hasMatch(s)) return 'Enter a valid email address';
    return null;
  }

  static FormFieldValidator<String> name({String field = 'Name', int min = 2, int max = 50}) =>
      (v) {
        final s = _t(v);
        if (s.isEmpty) return '$field is required';
        if (s.length < min) return '$field must be at least $min characters';
        if (s.length > max) return '$field must be at most $max characters';
        if (!_personName.hasMatch(s)) {
          return '$field can contain only letters, spaces, . \' -';
        }
        return null;
      };

  /// Free text such as house no., area, landmark, company name.
  static FormFieldValidator<String> text({
    String field = 'This field',
    int min = 1,
    int max = 200,
    bool isRequired = true,
  }) =>
      (v) {
        final s = _t(v);
        if (s.isEmpty) return isRequired ? '$field is required' : null;
        if (s.length < min) return '$field must be at least $min characters';
        if (s.length > max) return '$field must be at most $max characters';
        return null;
      };

  static String? pincode(String? v) {
    final s = _t(v);
    if (s.isEmpty) return 'Pincode is required';
    if (!_pincode.hasMatch(s)) return 'Enter a valid 6-digit pincode';
    return null;
  }

  static FormFieldValidator<String> otp({int length = 6}) => (v) {
        final s = _t(v);
        if (s.isEmpty) return 'OTP is required';
        if (!RegExp('^\\d{$length}\$').hasMatch(s)) return 'Enter the $length-digit OTP';
        return null;
      };

  static String? gstin(String? v) {
    final s = _t(v).toUpperCase();
    if (s.isEmpty) return 'GSTIN is required';
    if (!_gstin.hasMatch(s)) return 'Enter a valid 15-character GSTIN';
    return null;
  }

  /// Whole-rupee or decimal amount within [min]..[max].
  static FormFieldValidator<String> amount({
    String field = 'Amount',
    num min = 1,
    num? max,
    bool allowDecimal = false,
  }) =>
      (v) {
        final s = _t(v);
        if (s.isEmpty) return '$field is required';
        final re = allowDecimal ? RegExp(r'^\d+(\.\d{1,2})?$') : RegExp(r'^\d+$');
        if (!re.hasMatch(s)) {
          return allowDecimal ? 'Enter a valid amount' : 'Enter a whole number';
        }
        final n = num.parse(s);
        if (n < min) return '$field must be at least ₹$min';
        if (max != null && n > max) return '$field cannot exceed ₹$max';
        return null;
      };

  static String? cardNumber(String? v) {
    final s = _t(v).replaceAll(RegExp(r'[\s-]'), '');
    if (s.isEmpty) return 'Card number is required';
    if (!RegExp(r'^\d{12,19}$').hasMatch(s)) return 'Enter a valid card number';
    if (!_luhn(s)) return 'Card number is not valid';
    return null;
  }

  static String? cardHolder(String? v) {
    final s = _t(v);
    if (s.isEmpty) return 'Name on card is required';
    if (s.length < 2 || s.length > 26 || !_cardHolder.hasMatch(s)) {
      return 'Enter the name as printed on the card';
    }
    return null;
  }

  /// Expiry as MM/YY (or MM/YYYY); must not be in the past.
  static String? cardExpiry(String? v) {
    final m = RegExp(r'^(\d{2})\s*/\s*(\d{2}|\d{4})$').firstMatch(_t(v));
    if (_t(v).isEmpty) return 'Expiry date is required';
    if (m == null) return 'Use MM/YY format';
    final month = int.parse(m.group(1)!);
    var year = int.parse(m.group(2)!);
    if (year < 100) year += 2000;
    if (month < 1 || month > 12) return 'Enter a valid month';
    final now = DateTime.now();
    final endOfMonth = DateTime(year, month + 1);
    if (!endOfMonth.isAfter(now)) return 'Card has expired';
    if (year > now.year + 20) return 'Enter a valid year';
    return null;
  }

  static String? cvv(String? v) {
    final s = _t(v);
    if (s.isEmpty) return 'CVV is required';
    if (!RegExp(r'^\d{3,4}$').hasMatch(s)) return 'Enter a 3 or 4-digit CVV';
    return null;
  }

  static bool _luhn(String digits) {
    var sum = 0;
    var alt = false;
    for (var i = digits.length - 1; i >= 0; i--) {
      var n = digits.codeUnitAt(i) - 48;
      if (alt) {
        n *= 2;
        if (n > 9) n -= 9;
      }
      sum += n;
      alt = !alt;
    }
    return sum % 10 == 0;
  }
}

/// Ready-made input formatters to pair with the validators above, so users
/// can't type characters a field will reject anyway.
class InputFormatters {
  InputFormatters._();

  static final List<TextInputFormatter> mobile = [
    FilteringTextInputFormatter.digitsOnly,
    LengthLimitingTextInputFormatter(10),
  ];
  static final List<TextInputFormatter> pincode = [
    FilteringTextInputFormatter.digitsOnly,
    LengthLimitingTextInputFormatter(6),
  ];
  static List<TextInputFormatter> otp([int length = 6]) => [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(length),
      ];
  static final List<TextInputFormatter> name = [
    FilteringTextInputFormatter.allow(RegExp(r"[A-Za-z .'-]")),
    LengthLimitingTextInputFormatter(50),
  ];
  static final List<TextInputFormatter> wholeAmount = [
    FilteringTextInputFormatter.digitsOnly,
    LengthLimitingTextInputFormatter(7),
  ];
  static final List<TextInputFormatter> gstin = [
    FilteringTextInputFormatter.allow(RegExp(r'[0-9A-Za-z]')),
    LengthLimitingTextInputFormatter(15),
    _UpperCaseFormatter(),
  ];
  static final List<TextInputFormatter> cvv = [
    FilteringTextInputFormatter.digitsOnly,
    LengthLimitingTextInputFormatter(4),
  ];
}

class _UpperCaseFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.copyWith(text: newValue.text.toUpperCase());
}
