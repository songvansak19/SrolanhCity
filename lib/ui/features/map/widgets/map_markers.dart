import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/report_models.dart';
import '../../../../domain/services/map_cluster_service.dart';
import '../../../core/l10n.dart';
import '../../../core/theme.dart';

/// Builds the [Marker] list for the current cluster tier and custom pin.
List<Marker> buildMapMarkers({
  required List<MapClusterItem> clusterItems,
  required LatLng? customPin,
  required String? highlightedId,
  required double currentZoom,
  required Bilingual tr,
  required void Function(LatLng position, double targetZoom) onZoomToCluster,
  required void Function(CivicReport report) onTapReport,
}) {
  return [
    if (customPin != null)
      Marker(
        point: customPin,
        width: 48,
        height: 48,
        alignment: Alignment.topCenter,
        child: const Icon(
          Icons.location_on,
          color: AppColors.teal,
          size: 44,
        ),
      ),
    for (final item in clusterItems)
      switch (item) {
        ProvinceClusterItem() => Marker(
          point: item.position,
          width: 152,
          height: 48,
          child: ProvinceClusterBubble(
            key: Key('province-cluster-${item.province.code}'),
            label: tr.primary(item.province.shortKhmer, item.province.english),
            semanticLabel: tr.primary(
              '${item.province.khmer} · ${item.count} របាយការណ៍ · ពង្រីកមើល',
              '${item.province.english}, ${item.count} reports, zoom in',
            ),
            count: item.count,
            color: item.allResolved
                ? AppColors.success
                : AppColors.priorityColor(item.maxPriorityLevel),
            countForeground: item.allResolved
                ? Colors.white
                : AppColors.priorityForeground(item.maxPriorityLevel),
            onTap: () {
              HapticFeedback.selectionClick();
              onZoomToCluster(item.position, 13.8);
            },
          ),
        ),
        AreaClusterItem() => Marker(
          point: item.position,
          width: 52,
          height: 52,
          child: AreaClusterMarker(
            count: item.count,
            semanticLabel: tr.primary(
              'ចង្កោមរបាយការណ៍ ${item.count} កន្លែង · ពង្រីកមើល',
              'Cluster of ${item.count} reports, zoom in',
            ),
            color: item.allResolved
                ? AppColors.success
                : AppColors.priorityColor(item.maxPriorityLevel),
            foreground: item.allResolved
                ? Colors.white
                : AppColors.priorityForeground(item.maxPriorityLevel),
            onTap: () {
              HapticFeedback.selectionClick();
              onZoomToCluster(
                item.position,
                (currentZoom + 2.2).clamp(13.6, 16.0).toDouble(),
              );
            },
          ),
        ),
        SingleReportPinItem(:final report) => Marker(
          point: report.coordinates,
          width: highlightedId == report.id ? 54 : 48,
          height: highlightedId == report.id ? 54 : 48,
          child: PriorityMarker(
            label: report.status == ReportStatus.resolved
                ? '✓'
                : 'P${report.priority.level}',
            semanticLabel: report.status == ReportStatus.resolved
                ? tr.primary(
                    '${report.khmerTitle} · បានដោះស្រាយ',
                    '${report.englishTitle}, Resolved',
                  )
                : tr.primary(
                    '${report.khmerTitle} · P${report.priority.level}',
                    '${report.englishTitle}, Priority P${report.priority.level}',
                  ),
            color: report.status == ReportStatus.resolved
                ? AppColors.success
                : AppColors.priorityColor(report.priority.level),
            foreground: report.status == ReportStatus.resolved
                ? Colors.white
                : AppColors.priorityForeground(report.priority.level),
            highlighted: highlightedId == report.id,
            onTap: () {
              HapticFeedback.selectionClick();
              onTapReport(report);
            },
          ),
        ),
      },
  ];
}

class ProvinceClusterBubble extends StatelessWidget {
  const ProvinceClusterBubble({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.count,
    required this.color,
    required this.countForeground,
    required this.onTap,
  });

  final String label;
  final String semanticLabel;
  final int count;
  final Color color;
  final Color countForeground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: semanticLabel,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: color, width: 2.2),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 7,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$count',
                      style: AppFonts.displayStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: countForeground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AreaClusterMarker extends StatelessWidget {
  const AreaClusterMarker({
    super.key,
    required this.count,
    required this.semanticLabel,
    required this.color,
    required this.foreground,
    required this.onTap,
  });

  final int count;
  final String semanticLabel;
  final Color color;
  final Color foreground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: semanticLabel,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.24),
              shape: BoxShape.circle,
            ),
            padding: const EdgeInsets.all(5),
            child: Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2.5),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Text(
                '$count',
                style: AppFonts.displayStyle(
                  color: foreground,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PriorityMarker extends StatelessWidget {
  const PriorityMarker({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.color,
    required this.foreground,
    required this.onTap,
    this.highlighted = false,
  });

  final String label;
  final String semanticLabel;
  final Color color;
  final Color foreground;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: semanticLabel,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: highlighted ? AppColors.ink : Colors.white,
                width: highlighted ? 3.5 : 3,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Text(
              label,
              style: AppFonts.displayStyle(
                color: foreground,
                fontWeight: FontWeight.w700,
                fontSize: 11,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
