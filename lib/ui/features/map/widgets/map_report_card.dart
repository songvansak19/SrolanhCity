import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/report_models.dart';
import '../../../core/l10n.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/priority_badge.dart';
import '../../../core/widgets/report_photo.dart';

class MapReportCard extends StatelessWidget {
  const MapReportCard({
    super.key,
    required this.report,
    required this.tr,
    required this.highlighted,
    required this.onTap,
    this.compact = false,
  });

  final CivicReport report;
  final Bilingual tr;
  final bool highlighted;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final photoSize = compact ? 64.0 : 72.0;
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(compact ? 18 : 22),
        child: Container(
          padding: EdgeInsets.all(compact ? 10 : 11),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(compact ? 18 : 22),
            border: Border.all(
              color: highlighted ? AppColors.teal : AppColors.border,
              width: highlighted ? 1.6 : 1,
            ),
            boxShadow: compact ? null : AppColors.cardShadow,
          ),
          child: Row(
            children: [
              ReportPhoto(
                category: report.category,
                localPhotoPath: report.localPhotoPath,
                assetPath: report.status == ReportStatus.resolved
                    ? (report.resolvedAfterAssetPath ?? report.photoAssetPath)
                    : report.photoAssetPath,
                width: photoSize,
                height: photoSize,
                borderRadius: compact ? 12 : 14,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          report.id,
                          style: AppFonts.displayStyle(
                            fontSize: 11.5,
                            color: AppColors.teal,
                          ),
                        ),
                        const SizedBox(width: 6),
                        PriorityBadge(
                          breakdown: report.priority,
                          bilingual: tr,
                          compact: true,
                        ),
                        const Spacer(),
                        Semantics(
                          label: tr.primary(
                            '${report.affectedCitizens} នាក់រងផលប៉ះពាល់',
                            '${report.affectedCitizens} affected citizens',
                          ),
                          excludeSemantics: true,
                          child: Text(
                            '×${report.affectedCitizens}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      tr.primary(report.khmerTitle, report.englishTitle),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    Text(
                      tr.primary(report.khmerLocation, report.englishLocation),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
