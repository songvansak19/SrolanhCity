import 'package:material_ui/material_ui.dart';

import '../../../core/l10n.dart';
import '../../../core/theme.dart';

/// Displays the Ministry Action Level 1–5 priority legend (P5 down to P1).
class MapPriorityLegend extends StatelessWidget {
  const MapPriorityLegend({
    super.key,
    required this.tr,
    this.dense = false,
  });

  final Bilingual tr;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('map-priority-legend'),
      width: dense ? double.infinity : null,
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 10 : 12,
        vertical: dense ? 7 : 8,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(dense ? 12 : 16),
        border: dense ? Border.all(color: AppColors.border) : null,
        boxShadow: dense ? null : AppColors.cardShadow,
      ),
      child: Wrap(
        spacing: dense ? 8 : 10,
        runSpacing: 6,
        children: [
          _LegendDot(
            color: AppColors.priorityColor(5),
            label: 'P5 ${tr.primary('បន្ទាន់', 'Critical')}',
          ),
          _LegendDot(
            color: AppColors.priorityColor(4),
            label: 'P4 ${tr.primary('ខ្ពស់', 'High')}',
          ),
          _LegendDot(
            color: AppColors.priorityColor(3),
            label: 'P3 ${tr.primary('មធ្យម', 'Medium')}',
          ),
          _LegendDot(
            color: AppColors.priorityColor(2),
            label: 'P2 ${tr.primary('ទាប', 'Minor')}',
          ),
          _LegendDot(
            color: AppColors.priorityColor(1),
            label: 'P1 ${tr.primary('ស្រាល', 'Low')}',
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
        ),
      ],
    );
  }
}
