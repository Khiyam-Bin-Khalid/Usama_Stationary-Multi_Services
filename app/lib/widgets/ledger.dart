import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';

/// A total under a ruled line, as at the foot of a paper bill. Every total in
/// the app uses it.
class RuledTotal extends StatelessWidget {
  final String label;
  final String value;
  const RuledTotal({super.key, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(height: 1, color: AppColors.textPrimary),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: Text(label, style: text.bodyMedium)),
            Text(value, style: text.titleLarge),
          ],
        ),
      ],
    );
  }
}

/// White paper with a torn lower edge, for the bill at the till.
class BillPaperBorder extends ShapeBorder {
  static const double tooth = 8;
  static const double depth = 4;
  const BillPaperBorder();

  @override
  EdgeInsetsGeometry get dimensions => const EdgeInsets.only(bottom: depth);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final teeth = (rect.width / tooth).round().clamp(1, 1000);
    final step = rect.width / teeth;
    final path = Path()
      ..moveTo(rect.left, rect.top)
      ..lineTo(rect.right, rect.top)
      ..lineTo(rect.right, rect.bottom - depth);
    for (var i = 0; i < teeth; i++) {
      final right = rect.right - i * step;
      path
        ..lineTo(right - step / 2, rect.bottom)
        ..lineTo(right - step, rect.bottom - depth);
    }
    return path..close();
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) => canvas.drawPath(
        getOuterPath(rect),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = AppColors.border,
      );

  @override
  ShapeBorder scale(double t) => this;
}
