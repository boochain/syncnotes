import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/typography.dart';

/// Letter-sized progress ring (Things-style). [value] is 0–1.
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.value,
    this.size = 22,
    this.color,
    this.showPercent = false,
  });

  final double value;
  final double size;
  final Color? color;
  final bool showPercent;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final v = value.clamp(0.0, 1.0);
    final paint = color ?? (v >= 1 ? colors.success : colors.accent);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPainter(value: v, color: paint, track: colors.separator),
        child: showPercent
            ? Center(
                child: Text(
                  '${(v * 100).round()}',
                  style: AppText.caption.style.copyWith(color: colors.text, fontSize: size * 0.32, height: 1),
                ),
              )
            : null,
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.value, required this.color, required this.track});
  final double value;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2 - 1.5;
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = track
      ..strokeCap = StrokeCap.round;
    final fill = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = color
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(c, r, trackPaint);
    if (value > 0) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, 2 * math.pi * value, false, fill);
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.value != value || old.color != color;
}
