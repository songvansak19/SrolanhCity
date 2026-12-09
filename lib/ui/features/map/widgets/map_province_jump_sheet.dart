import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/report_repository.dart';
import '../../../../domain/models/cambodia_locations.dart';
import '../../../../domain/models/report_models.dart';
import '../../../../domain/services/map_cluster_service.dart';
import '../../../core/l10n.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/bilingual_text.dart';

Future<void> showMapProvinceJumpSheet({
  required BuildContext context,
  required ReportRepository repo,
  required Bilingual tr,
  required double currentZoom,
  required LatLng currentCenter,
  required VoidCallback onFlyToAllCambodia,
  required void Function(LatLng center, double zoom) onFlyToPoint,
}) async {
  FocusManager.instance.primaryFocus?.unfocus();
  var sheetQuery = '';
  final isOverview = currentZoom < MapClusterService.provinceClusterMaxZoom;
  final activeProvince = isOverview
      ? null
      : CambodiaLocationCatalog.nearestProvinceForPoint(currentCenter);

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.paper,
    builder: (sheetCtx) => StatefulBuilder(
      builder: (sheetCtx, setSheetState) {
        final needle = sheetQuery.trim().toLowerCase();
        final matches = CambodiaLocationCatalog.provinces
            .where((p) {
              if (needle.isEmpty) return true;
              return p.english.toLowerCase().contains(needle) ||
                  p.khmer.toLowerCase().contains(needle) ||
                  p.aliases.any((a) => a.toLowerCase().contains(needle));
            })
            .toList(growable: false);

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.80,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  BilingualText(
                    bilingual: tr,
                    khmer: 'ទៅកាន់រាជធានី / ខេត្ត (២៥)',
                    english: 'Jump to Province (25)',
                    fontSize: 17,
                  ),
                  const SizedBox(height: 10),
                  InkWell(
                    key: const Key('map-jump-all-cambodia'),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      onFlyToAllCambodia();
                    },
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: isOverview
                            ? AppColors.tealSoft
                            : AppColors.saffronSoft,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isOverview
                              ? AppColors.teal.withValues(alpha: 0.4)
                              : AppColors.saffron.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.public_rounded,
                            color: isOverview
                                ? AppColors.teal
                                : AppColors.saffronInk,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tr.primary(
                                    'ទូទាំងប្រទេសកម្ពុជា (២៥ រាជធានី-ខេត្ត)',
                                    'All Cambodia (25 Provinces)',
                                  ),
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: isOverview
                                        ? AppColors.tealDark
                                        : AppColors.saffronInk,
                                  ),
                                ),
                                Text(
                                  tr.primary(
                                    'ពង្រីកមើលពពុះរបាយការណ៍តាមខេត្តនីមួយៗ',
                                    'Zoom out to view report bubbles by province',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Chip(
                            label: Text(
                              '${repo.reports.where((r) => r.status != ReportStatus.resolved).length}',
                              style: AppFonts.displayStyle(
                                fontSize: 11.5,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('map-province-search'),
                    decoration: InputDecoration(
                      labelText: tr.primary('ស្វែងរកខេត្ត', 'Search province'),
                      hintText: tr.primary(
                        'ស្វែងរកខេត្ត (ឧ. សៀមរាប, ព្រះសីហនុ, កំពត)...',
                        'Search province (e.g., Siem Reap, Kampot)...',
                      ),
                      prefixIcon: const Icon(Icons.search, size: 19),
                      isDense: true,
                    ),
                    onChanged: (v) => setSheetState(() => sheetQuery = v),
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: matches.isEmpty
                        ? Semantics(
                            container: true,
                            liveRegion: true,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 20),
                              child: Text(
                                tr.primary(
                                  'រកមិនឃើញខេត្តដែលត្រូវគ្នាទេ',
                                  'No matching province found',
                                ),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: AppColors.muted,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          )
                        : ListView.separated(
                            shrinkWrap: true,
                            itemCount: matches.length,
                            separatorBuilder: (_, _) => const Divider(
                              height: 1,
                              color: AppColors.border,
                            ),
                            itemBuilder: (_, index) {
                              final province = matches[index];
                              final count = repo.reportCountForProvince(
                                province,
                                includeResolved: false,
                              );
                              final isSelected =
                                  activeProvince?.code == province.code;
                              return ListTile(
                                key: Key('map-jump-province-${province.code}'),
                                dense: true,
                                selected: isSelected,
                                leading: Icon(
                                  province.isCapital
                                      ? Icons.location_city_rounded
                                      : Icons.place_outlined,
                                  color: isSelected
                                      ? AppColors.teal
                                      : (count > 0
                                            ? AppColors.ink
                                            : AppColors.muted),
                                  size: 20,
                                ),
                                title: Text(
                                  tr.primary(province.khmer, province.english),
                                  style: TextStyle(
                                    fontWeight: isSelected || count > 0
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: isSelected
                                        ? AppColors.tealDark
                                        : AppColors.ink,
                                  ),
                                ),
                                subtitle: Text(
                                  tr.secondary(province.khmer, province.english),
                                  style: const TextStyle(fontSize: 11),
                                ),
                                trailing: count > 0
                                    ? Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isSelected
                                              ? AppColors.teal
                                              : AppColors.tealSoft,
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                        child: Text(
                                          '$count',
                                          style: AppFonts.displayStyle(
                                            fontSize: 11.5,
                                            color: isSelected
                                                ? Colors.white
                                                : AppColors.tealDark,
                                          ),
                                        ),
                                      )
                                    : const Text(
                                        '0',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: AppColors.muted,
                                        ),
                                      ),
                                onTap: () {
                                  Navigator.pop(sheetCtx);
                                  HapticFeedback.selectionClick();
                                  onFlyToPoint(
                                    province.center,
                                    province.isCapital ? 13.8 : 13.6,
                                  );
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}
