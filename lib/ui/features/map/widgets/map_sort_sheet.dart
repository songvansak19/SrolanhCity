import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/bilingual_text.dart';
import '../view_models/map_view_model.dart';

Future<MapReportSort?> showMapSortSheet({
  required BuildContext context,
  required Bilingual tr,
  required MapReportSort selectedSort,
}) {
  HapticFeedback.selectionClick();
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<MapReportSort>(
    context: context,
    showDragHandle: true,
    backgroundColor: AppColors.paper,
    builder: (sheetContext) {
      const options =
          <
            ({
              MapReportSort mode,
              IconData icon,
              String khmerTitle,
              String englishTitle,
              String khmerSubtitle,
              String englishSubtitle,
            })
          >[
            (
              mode: MapReportSort.nearest,
              icon: Icons.near_me_outlined,
              khmerTitle: 'ជិតបំផុត',
              englishTitle: 'Nearest',
              khmerSubtitle: 'តម្រៀបតាមចម្ងាយពីកណ្តាលផែនទី',
              englishSubtitle: 'Closest to the current map center',
            ),
            (
              mode: MapReportSort.priorityHighToLow,
              icon: Icons.keyboard_double_arrow_up_rounded,
              khmerTitle: 'អាទិភាពខ្ពស់បំផុត (P5 → P1)',
              englishTitle: 'Highest priority (P5 → P1)',
              khmerSubtitle: 'បញ្ហាបន្ទាន់ និងគ្រោះថ្នាក់ខ្លាំងមុនគេ',
              englishSubtitle: 'Urgent and high-impact hazards first',
            ),
            (
              mode: MapReportSort.priorityLowToHigh,
              icon: Icons.keyboard_double_arrow_down_rounded,
              khmerTitle: 'អាទិភាពទាបបំផុត (P1 → P5)',
              englishTitle: 'Lowest priority (P1 → P5)',
              khmerSubtitle: 'បញ្ហាកម្រិតស្រាលមុនគេ',
              englishSubtitle: 'Minor issues first',
            ),
            (
              mode: MapReportSort.newest,
              icon: Icons.schedule_rounded,
              khmerTitle: 'ថ្មីបំផុត',
              englishTitle: 'Newest',
              khmerSubtitle: 'របាយការណ៍ដែលទើបផ្ញើចូលថ្មីៗមុនគេ',
              englishSubtitle: 'Most recently submitted reports first',
            ),
          ];

      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          child: Column(
            key: const Key('map-sort-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BilingualText(
                bilingual: tr,
                khmer: 'តម្រៀបរបាយការណ៍',
                english: 'Sort reports',
                fontSize: 16,
                isHeader: true,
              ),
              const SizedBox(height: 12),
              for (final opt in options) ...[
                Builder(
                  builder: (context) {
                    final isSelected = opt.mode == selectedSort;
                    final title = tr.primary(opt.khmerTitle, opt.englishTitle);
                    final subtitle = tr.primary(
                      opt.khmerSubtitle,
                      opt.englishSubtitle,
                    );
                    return Semantics(
                      inMutuallyExclusiveGroup: true,
                      checked: isSelected,
                      label: '$title, $subtitle',
                      child: InkWell(
                        key: Key('map-sort-option-${opt.mode.name}'),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          Navigator.of(sheetContext).pop(opt.mode);
                        },
                        borderRadius: BorderRadius.circular(14),
                        child: ExcludeSemantics(
                          child: Container(
                            width: double.infinity,
                            constraints: const BoxConstraints(minHeight: 56),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AppColors.tealSoft
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isSelected
                                    ? AppColors.teal
                                    : AppColors.inputBorder,
                                width: isSelected ? 1.8 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  opt.icon,
                                  size: 20,
                                  color: isSelected
                                      ? AppColors.tealDark
                                      : AppColors.muted,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        title,
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.ink,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        subtitle,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          height: 1.35,
                                          color: AppColors.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(
                                  isSelected
                                      ? Icons.radio_button_checked_rounded
                                      : Icons.radio_button_off_rounded,
                                  size: 20,
                                  color: isSelected
                                      ? AppColors.tealDark
                                      : AppColors.muted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      );
    },
  );
}
