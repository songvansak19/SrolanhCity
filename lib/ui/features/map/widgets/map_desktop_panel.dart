import 'package:material_ui/material_ui.dart';

import '../../../../data/services/location_service.dart';
import '../../../../data/services/reverse_geocoding_service.dart';
import '../../../../domain/models/report_models.dart';
import '../../../core/l10n.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/bilingual_text.dart';
import '../view_models/map_view_model.dart';
import 'map_filter_chips.dart';
import 'map_legend.dart';
import 'map_report_card.dart';
import 'map_report_detail.dart';
import 'map_search_field.dart';

class MapDesktopPanel extends StatelessWidget {
  const MapDesktopPanel({
    super.key,
    required this.tr,
    required this.state,
    required this.detailReport,
    required this.showBackButton,
    required this.onBack,
    required this.searchController,
    required this.query,
    required this.isSearchingPlace,
    required this.selectedSort,
    required this.selectedCategory,
    required this.locationService,
    required this.geocodingService,
    required this.onQueryChanged,
    required this.onClearQuery,
    required this.onSearchSubmitted,
    required this.onOpenProvinceJump,
    required this.onOpenSort,
    required this.onSelectCategory,
    required this.onTapReport,
    required this.onCloseDetail,
    required this.onTrackReport,
    required this.onFlyToAllCambodia,
  });

  final Bilingual tr;
  final MapViewState state;
  final CivicReport? detailReport;
  final bool showBackButton;
  final VoidCallback onBack;
  final TextEditingController searchController;
  final String query;
  final bool isSearchingPlace;
  final MapReportSort selectedSort;
  final IssueCategory? selectedCategory;
  final LocationService locationService;
  final ReverseGeocodingService geocodingService;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onClearQuery;
  final ValueChanged<String> onSearchSubmitted;
  final VoidCallback onOpenProvinceJump;
  final VoidCallback onOpenSort;
  final ValueChanged<IssueCategory?> onSelectCategory;
  final ValueChanged<CivicReport> onTapReport;
  final VoidCallback onCloseDetail;
  final void Function(CivicReport liveReport) onTrackReport;
  final VoidCallback onFlyToAllCambodia;

  @override
  Widget build(BuildContext context) {
    final provinceSubtitle = state.currentProvince == null
        ? tr.primary('ទូទាំងកម្ពុជា', 'All Cambodia')
        : tr.primary(
            state.currentProvince!.khmer,
            state.currentProvince!.english,
          );

    return Container(
      key: const Key('map-desktop-panel'),
      decoration: const BoxDecoration(
        color: AppColors.paper,
        border: Border(right: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (showBackButton) ...[
                      IconButton(
                        tooltip: tr.primary('ត្រឡប់', 'Back'),
                        onPressed: onBack,
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          BilingualText(
                            bilingual: tr,
                            khmer: 'ផែនទីបញ្ហា',
                            english: 'Issue map',
                            fontSize: 18,
                            isHeader: true,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            provinceSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (state.isFocusedResolvedMode &&
                    state.focusedReport != null) ...[
                  Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      key: const Key('map-focused-resolved-pill'),
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => onTapReport(state.focusedReport!),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.check_circle_rounded,
                              color: AppColors.success,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${state.focusedReport!.id} · ${tr.primary(state.focusedReport!.khmerTitle, state.focusedReport!.englishTitle)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ] else ...[
                  MapSearchField(
                    controller: searchController,
                    tr: tr,
                    query: query,
                    isSearchingPlace: isSearchingPlace,
                    showLegendToggle: false,
                    elevation: 0,
                    onChanged: onQueryChanged,
                    onClear: onClearQuery,
                    onSubmitted: onSearchSubmitted,
                  ),
                  const SizedBox(height: 10),
                  MapFilterChips(
                    tr: tr,
                    currentProvince: state.currentProvince,
                    selectedSort: selectedSort,
                    selectedCategory: selectedCategory,
                    openCount: state.openReports.length,
                    onOpenProvinceJump: onOpenProvinceJump,
                    onOpenSort: onOpenSort,
                    onSelectCategory: onSelectCategory,
                    wrap: true,
                  ),
                  const SizedBox(height: 10),
                  MapPriorityLegend(tr: tr, dense: true),
                ],
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          Expanded(
            child: detailReport != null
                ? Column(
                    key: const Key('map-desktop-detail'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
                        child: Row(
                          children: [
                            TextButton.icon(
                              key: const Key('map-desktop-back-to-list'),
                              onPressed: onCloseDetail,
                              icon: const Icon(
                                Icons.arrow_back_rounded,
                                size: 18,
                              ),
                              label: Text(
                                tr.primary('ត្រឡប់ទៅបញ្ជី', 'Back to list'),
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              key: const Key('map-desktop-detail-close'),
                              tooltip: tr.primary('បិទ', 'Close'),
                              onPressed: onCloseDetail,
                              icon: const Icon(Icons.close_rounded, size: 20),
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 1, color: AppColors.border),
                      Expanded(
                        child: Scrollbar(
                          child: SingleChildScrollView(
                            padding: EdgeInsets.fromLTRB(
                              16,
                              14,
                              16,
                              MediaQuery.viewPaddingOf(context).bottom + 20,
                            ),
                            child: MapReportDetail(
                              report: detailReport!,
                              tr: tr,
                              locationService: locationService,
                              geocodingService: geocodingService,
                              onTrack: onTrackReport,
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : state.viewportReports.isNotEmpty
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                        child: Text(
                          state.isOverviewZoom
                              ? tr.primary(
                                  'ទូទាំងកម្ពុជា · ${state.viewportReports.length} របាយការណ៍',
                                  'All Cambodia · ${state.viewportReports.length} report(s)',
                                )
                              : tr.primary(
                                  'ក្នុងផែនទីនេះ · ${state.viewportReports.length} របាយការណ៍',
                                  'In this area · ${state.viewportReports.length} report(s)',
                                ),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Scrollbar(
                          child: ListView.separated(
                            key: const Key('map-desktop-report-list'),
                            padding: EdgeInsets.fromLTRB(
                              16,
                              4,
                              16,
                              MediaQuery.viewPaddingOf(context).bottom + 16,
                            ),
                            itemCount: state.viewportReports.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final report = state.viewportReports[index];
                              return MapReportCard(
                                key: Key('map-desktop-report-item-${report.id}'),
                                report: report,
                                tr: tr,
                                highlighted: state.highlightedId == report.id,
                                compact: true,
                                onTap: () => onTapReport(report),
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  )
                : state.showEmptyAreaBanner
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Container(
                        key: const ValueKey('map-empty-area-visible'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.explore_outlined,
                              color: AppColors.teal,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                tr.primary(
                                  'គ្មានរបាយការណ៍ក្នុងតំបន់នេះទេ',
                                  'No reports in this map area',
                                ),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                            TextButton(
                              key: const Key('map-empty-area-all-cambodia-btn'),
                              onPressed: onFlyToAllCambodia,
                              child: Text(
                                tr.primary('ទូទាំងកម្ពុជា', 'All Cambodia'),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.teal,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        tr.primary(
                          'គ្មានរបាយការណ៍ដែលត្រូវគ្នាទេ',
                          'No matching reports',
                        ),
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.muted,
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
