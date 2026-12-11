import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A bar with a white chip the driver drags across to confirm an action
/// (Accept Booking, At Pickup, Verify Ride, ...). Swiping — not tapping — is
/// what fires [onSwiped], so a stray touch can't accept or complete a trip.
/// A tap just nudges the chip to show which way to swipe.
///
/// [reverse] swipes right-to-left (chip starts on the right), e.g. Skip.
class SwipeActionButton extends StatefulWidget {
  final String label;
  final VoidCallback? onSwiped;
  final Color color;
  final Color chipColor;
  final Color? iconColor;
  final IconData? icon;
  final double height;
  final double chipWidth;
  final double radius;
  final double chipRadius;
  final double inset;
  final bool busy;
  final bool reverse;
  final TextStyle? textStyle;
  final Border? chipBorder;

  const SwipeActionButton({
    super.key,
    required this.label,
    required this.onSwiped,
    required this.color,
    this.chipColor = Colors.white,
    this.iconColor,
    this.icon,
    this.height = 48,
    this.chipWidth = 56,
    this.radius = 12,
    this.chipRadius = 10,
    this.inset = 2,
    this.busy = false,
    this.reverse = false,
    this.textStyle,
    this.chipBorder,
  });

  @override
  State<SwipeActionButton> createState() => _SwipeActionButtonState();
}

class _SwipeActionButtonState extends State<SwipeActionButton>
    with SingleTickerProviderStateMixin {
  /// How far along the track the chip must be released to count as a swipe.
  static const double _threshold = 0.8;

  late final AnimationController _pos = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  bool _dragging = false;

  bool get _enabled => widget.onSwiped != null && !widget.busy;

  @override
  void didUpdateWidget(covariant SwipeActionButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Once the action has finished (busy cleared, or the button re-enabled),
    // put the chip back at the start so it can be swiped again.
    if (!_dragging && !widget.busy && _pos.value > 0 && !_pos.isAnimating) {
      _pos.animateBack(0, curve: Curves.easeOut);
    }
  }

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  void _onDragStart(DragStartDetails _) {
    if (!_enabled) return;
    _pos.stop();
    _dragging = true;
  }

  void _onDragUpdate(DragUpdateDetails d, double travel) {
    if (!_dragging || travel <= 0) return;
    final dx = widget.reverse ? -d.delta.dx : d.delta.dx;
    _pos.value = (_pos.value + dx / travel).clamp(0.0, 1.0);
  }

  Future<void> _onDragEnd(DragEndDetails d) async {
    if (!_dragging) return;
    _dragging = false;
    final v = d.primaryVelocity ?? 0;
    final flung = widget.reverse ? v < -900 : v > 900;
    if (_pos.value >= _threshold || (flung && _pos.value > 0.4)) {
      HapticFeedback.mediumImpact();
      await _pos.animateTo(1, curve: Curves.easeOut);
      if (!mounted) return;
      widget.onSwiped?.call();
      // If the action doesn't go busy (e.g. validation failed), slide back.
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (mounted && !widget.busy && !_dragging) {
        _pos.animateBack(0, curve: Curves.easeOut);
      }
    } else {
      _pos.animateBack(0, curve: Curves.easeOut);
    }
  }

  /// A tap doesn't fire the action — it nudges the chip to hint "swipe".
  Future<void> _onTap() async {
    if (!_enabled || _pos.isAnimating || _dragging) return;
    HapticFeedback.selectionClick();
    await _pos.animateTo(0.22, curve: Curves.easeOut);
    if (!mounted) return;
    await _pos.animateBack(0, curve: Curves.elasticOut,
        duration: const Duration(milliseconds: 500));
  }

  @override
  Widget build(BuildContext context) {
    final chipH = widget.height - widget.inset * 2;
    final icon = widget.icon ??
        (widget.reverse
            ? Icons.keyboard_double_arrow_left
            : Icons.keyboard_double_arrow_right);

    return Opacity(
      opacity: widget.onSwiped == null && !widget.busy ? 0.6 : 1,
      child: LayoutBuilder(builder: (context, c) {
        final width = c.maxWidth;
        final travel = width - widget.chipWidth - widget.inset * 2;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _onTap,
          onHorizontalDragStart: _onDragStart,
          onHorizontalDragUpdate: (d) => _onDragUpdate(d, travel),
          onHorizontalDragEnd: _onDragEnd,
          onHorizontalDragCancel: () {
            if (_dragging) {
              _dragging = false;
              _pos.animateBack(0, curve: Curves.easeOut);
            }
          },
          child: Container(
            width: width,
            height: widget.height,
            decoration: BoxDecoration(
              color: widget.color,
              borderRadius: BorderRadius.circular(widget.radius),
            ),
            child: AnimatedBuilder(
              animation: _pos,
              builder: (context, _) {
                final p = _pos.value;
                final offset = widget.inset + travel * p;
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(
                          horizontal: widget.chipWidth + widget.inset + 8),
                      child: Opacity(
                        // The label fades as the chip slides over it.
                        opacity: (1 - p * 1.4).clamp(0.0, 1.0),
                        child: Text(
                          widget.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: widget.textStyle ??
                              const TextStyle(
                                  color: Colors.white,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    Positioned(
                      left: widget.reverse ? null : offset,
                      right: widget.reverse ? offset : null,
                      top: widget.inset,
                      child: Container(
                        width: widget.chipWidth,
                        height: chipH,
                        decoration: BoxDecoration(
                          color: widget.chipColor,
                          borderRadius:
                              BorderRadius.circular(widget.chipRadius),
                          border: widget.chipBorder,
                        ),
                        child: Center(
                          child: widget.busy
                              ? SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    color: widget.iconColor ?? widget.color,
                                    strokeWidth: 2.4,
                                  ),
                                )
                              : Icon(icon,
                                  color: widget.iconColor ?? widget.color,
                                  size: 26),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      }),
    );
  }
}
