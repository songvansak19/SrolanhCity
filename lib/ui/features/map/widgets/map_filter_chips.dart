import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/cambodia_locations.dart';
import '../../../../domain/models/report_models.dart';
import '../../../core/l10n.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/edge_fade.dart';
import '../view_models/map_view_model.dart';

String mapSortShortLabel(MapReportSort sort, Bilingual tr) {
  return switch (sort) {
    MapReportSort.nearest => tr.primary(
      'តម្រៀប · ជិតបំផុត',
      'Sort · Nearest',
    ),
    MapReportSort.priorityHighToLow => tr.primary(
      'អាទិភាពខ្ពស់ P5→P1',
      'Priority P5→P1',
    ),
    MapReportSort.priorityLowToHigh => tr.primary(
      'អាទិភាពទាប P1→P5',
      'Priority P1→P5',
    ),
    MapReportSort.newest => tr.primary('ថ្មីបំផុត', 'Newest'),
  };
}

String mapSortSemanticLabel(MapReportSort sort, Bilingual tr) {
  return switch (sort) {
    MapReportSort.nearest => tr.primary(
      'តម្រៀបរបាយការណ៍៖ ជិតបំផុត',
      'Sort reports: Nearest',
    ),
    MapReportSort.priorityHighToLow => tr.primary(
      'តម្រៀបរបាយការណ៍៖ អាទិភាពខ្ពស់បំផុត P5 ដល់ P1',
      'Sort reports: Priority high to low, P5 to P1',
    ),
    MapReportSort.priorityLowToHigh => tr.primary(
      'តម្រៀបរបាយការណ៍៖ អាទិភាពទាបបំផុត P1 ដល់ P5',
      'Sort reports: Priority low to high, P1 to P5',
    ),
    MapReportSort.newest => tr.primary(
      'តម្រៀបរបាយការណ៍៖ ថ្មីបំផុត',
      'Sort reports: Newest',
    ),
  };
}

class MapFilterChips extends StatelessWidget {
  const MapFilterChips({
    super.key,
    required this.tr,
    required this.currentProvince,
    required this.selectedSort,
    required this.selectedCategory,
    required this.openCount,
    required this.onOpenProvinceJump,
    required this.onOpenSort,
    required this.onSelectCategory,
    this.wrap = false,
  });

  final Bilingual tr;
  final ProvinceOption? currentProvince;
  final MapReportSort selectedSort;
  final IssueCategory? selectedCategory;
  final int openCount;
  final VoidCallback onOpenProvinceJump;
  final VoidCallback onOpenSort;
  final ValueChanged<IssueCategory?> onSelectCategory;
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final chips = <Widget>[
      ActionChip(
        key: const Key('map-province-filter-btn'),
        backgroundColor: AppColors.teal,
        side: BorderSide.none,
        avatar: const Icon(
          Icons.public_rounded,
          size: 16,
          color: Colors.white,
        ),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              currentProvince == null
                  ? tr.primary('ទូទាំងកម្ពុជា', 'All Cambodia')
                  : tr.primary(
                      currentProvince!.shortKhmer,
                      currentProvince!.english,
                    ),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
            const SizedBox(width: 2),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: Colors.white,
            ),
          ],
        ),
        onPressed: () {
          HapticFeedback.selectionClick();
          onOpenProvinceJump();
        },
      ),
      MergeSemantics(
        child: Semantics(
          hint: tr.primary('បើកជម្រើសតម្រៀប', 'Opens sort options'),
          label: mapSortSemanticLabel(selectedSort, tr),
          child: ActionChip(
          key: const Key('map-priority-sort-btn'),
          materialTapTargetSize: MaterialTapTargetSize.padded,
          backgroundColor: selectedSort == MapReportSort.nearest
              ? Colors.white
              : AppColors.tealSoft,
          side: BorderSide(
            color: selectedSort == MapReportSort.nearest
                ? AppColors.inputBorder
                : AppColors.teal,
          ),
          avatar: const Icon(
            Icons.sort_rounded,
            size: 16,
            color: AppColors.tealDark,
          ),
          label: ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  mapSortShortLabel(selectedSort, tr),
                  style: const TextStyle(
                    color: AppColors.tealDark,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(width: 2),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 16,
                  color: AppColors.tealDark,
                ),
              ],
            ),
          ),
          onPressed: onOpenSort,
        ),
      ),
      ),
      FilterChip(
        label: Text(tr.primary('ទាំងអស់ ($openCount)', 'All ($openCount)')),
        selected: selectedCategory == null,
        backgroundColor: Colors.white,
        onSelected: (_) => onSelectCategory(null),
      ),
      for (final cat in IssueCategory.values)
        FilterChip(
          label: Text(tr.categoryPrimary(cat)),
          selected: selectedCategory == cat,
          backgroundColor: Colors.white,
          onSelected: (selected) => onSelectCategory(selected ? cat : null),
        ),
    ];

    if (wrap) {
      return Wrap(spacing: 6, runSpacing: 6, children: chips);
    }

    return EdgeFade(
      axis: Axis.horizontal,
      fadeStart: false,
      fadeEnd: true,
      fadeFraction: 0.08,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final chip in chips) ...[chip, const SizedBox(width: 6)],
            const SizedBox(width: 22),
          ],
        ),
      ),
    );
  }
}
