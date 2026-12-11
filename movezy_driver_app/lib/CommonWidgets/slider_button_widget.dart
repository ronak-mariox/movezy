import 'package:movezy_driver_app/CommonWidgets/swipe_action_button.dart';
import 'package:movezy_driver_app/Utils/AppColors/app_colors.dart';
import 'package:flutter/material.dart';

/// Swipe-to-confirm bar (e.g. "At Pickup"). [onTap] fires when the driver
/// swipes the white chip to the right — a plain tap only nudges the chip.
class SliderButtonWidget extends StatelessWidget {
  final VoidCallback? onTap;
  final String text;
  final double? height;
  final BorderRadius? borderRadius;
  final Color? backgroundColor;
  final Color? textColor;
  final EdgeInsets? padding;
  final EdgeInsets? margin;
  final TextStyle? textStyle;
  final LinearGradient? linearGradient;
  final bool? isEnabled;
  final bool? showBorder;
  final Border? border;
  final Color? arrowColor;

  const SliderButtonWidget({
    super.key,
    this.onTap,
    required this.text,
    this.height,
    this.borderRadius,
    this.backgroundColor,
    this.textColor,
    this.padding,
    this.margin,
    this.textStyle,
    this.linearGradient,
    this.isEnabled,
    this.showBorder,
    this.border,
    this.arrowColor,
  });

  @override
  Widget build(BuildContext context) {
    const Color cardBorder = Color(0xFFE6EEF2);
    final h = height ?? 50;
    final color = backgroundColor ?? AppColors.appColor;

    return Container(
      margin: margin ?? EdgeInsets.zero,
      padding: padding ?? EdgeInsets.zero,
      width: MediaQuery.of(context).size.width,
      child: SwipeActionButton(
        label: text,
        onSwiped: isEnabled == false ? null : onTap,
        color: color,
        iconColor: arrowColor ?? color,
        height: h,
        chipWidth: 58,
        inset: 3,
        radius: 20,
        chipRadius: 17,
        chipBorder: Border.all(color: cardBorder),
        textStyle: textStyle ??
            TextStyle(
              color: textColor ?? Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
      ),
    );
  }
}
