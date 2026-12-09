import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/repositories/report_repository.dart';
import '../../../data/services/location_service.dart';
import '../../../data/services/reverse_geocoding_service.dart';
import '../../../domain/models/cambodia_locations.dart';
import '../../../domain/models/report_models.dart';
import '../../../domain/services/map_cluster_service.dart';
import '../../core/l10n.dart';
import '../../core/map_tile_config.dart';
import '../../core/report_scope.dart';
import '../../core/theme.dart';
import '../report/views/fake_gps_page.dart';
import '../report/views/report_wizard_page.dart';
import '../tracking/tracking_page.dart';
import 'view_models/map_view_model.dart';
import 'widgets/map_controls.dart';
import 'widgets/map_desktop_panel.dart';
import 'widgets/map_filter_chips.dart';
import 'widgets/map_legend.dart';
import 'widgets/map_markers.dart';
import 'widgets/map_pin_action_card.dart';
import 'widgets/map_province_jump_sheet.dart';
import 'widgets/map_report_card.dart';
import 'widgets/map_report_detail.dart';
import 'widgets/map_search_field.dart';
import 'widgets/map_sort_sheet.dart';

class MapPage extends StatefulWidget {
  const MapPage({
    super.key,
    this.onBack,
    this.focusedReportId,
    this.locationService = const LocationService(),
    this.geocodingService,
  });

  final VoidCallback? onBack;
  final String? focusedReportId;
  final LocationService locationService;
  final ReverseGeocodingService? geocodingService;

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();
  final PageController _carouselController = PageController(
    viewportFraction: 0.86,
  );

  late final ReverseGeocodingService _geocodingService;
  MapViewModel? _vm;
  bool _didAutoOpenFocusedSheet = false;

  @override
  void initState() {
    super.initState();
    _geocodingService = widget.geocodingService ?? ReverseGeocodingService();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_vm != null) return;

    final repo = ReportScope.read(context);
    final vm = MapViewModel(
      repository: repo,
      locationService: widget.locationService,
      geocodingService: _geocodingService,
      focusedReportId: widget.focusedReportId,
    );
    _vm = vm;

    if (widget.focusedReportId != null) {
      final focused = repo.findById(widget.focusedReportId!);
      if (focused != null &&
          focused.status == ReportStatus.resolved &&
          !_didAutoOpenFocusedSheet) {
        _didAutoOpenFocusedSheet = true;
        final isDesktop =
            MediaQuery.sizeOf(context).width >= kDesktopWebBreakpoint;
        if (isDesktop) {
          vm.openDetail(focused.id);
        } else {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _openIncidentSheet(focused, Bilingual(repo.settings.englishFirst));
          });
        }
      }
    }
  }

  @override
  void didUpdateWidget(covariant MapPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final vm = _vm;
    if (vm == null || widget.focusedReportId == oldWidget.focusedReportId) {
      return;
    }
    final focused = vm.updateFocusedReportId(widget.focusedReportId);
    if (focused == null) return;

    _didAutoOpenFocusedSheet = false;
    if (vm.mapReady) {
      _mapController.move(focused.coordinates, MapTileConfig.streetFocusZoom);
      vm.applyCamera(_mapController.camera);
    }
    if (focused.status == ReportStatus.resolved) {
      _didAutoOpenFocusedSheet = true;
      final repo = ReportScope.read(context);
      final isDesktop =
          MediaQuery.sizeOf(context).width >= kDesktopWebBreakpoint;
      if (isDesktop) {
        vm.openDetail(focused.id);
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _openIncidentSheet(focused, Bilingual(repo.settings.englishFirst));
        });
      }
    }
  }

  @override
  void dispose() {
    _vm?.dispose();
    _searchController.dispose();
    _carouselController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  Offset _focusOffset(BuildContext context, MapViewState state) {
    final padding = MediaQuery.paddingOf(context);
    final top = padding.top + 124.0;
    final bottom = (state.showBottomCarousel ? 150.0 : 24.0) + padding.bottom;
    return Offset(0, (top - bottom) / 2);
  }

  void _moveCamera(
    LatLng target,
    double zoom, {
    bool avoidOverlays = false,
    MapViewState? state,
    bool resetCarousel = true,
  }) {
    final vm = _vm;
    if (vm == null) return;
    final clamped = zoom
        .clamp(LocationService.minMapZoom, LocationService.maxMapZoom)
        .toDouble();
    vm.focusCamera(target, clamped);
    if (vm.mapReady) {
      final isDesktop =
          MediaQuery.sizeOf(context).width >= kDesktopWebBreakpoint;
      final offset = (avoidOverlays && !isDesktop && state != null)
          ? _focusOffset(context, state)
          : Offset.zero;
      _mapController.move(target, clamped, offset: offset);
      vm.applyCamera(_mapController.camera);
    }
    if (resetCarousel && _carouselController.hasClients) {
      _carouselController.jumpToPage(0);
    }
  }

  void _flyToAllCambodia() {
    HapticFeedback.selectionClick();
    _moveCamera(
      CambodiaLocationCatalog.cambodiaOverviewCenter,
      CambodiaLocationCatalog.cambodiaOverviewZoom,
    );
  }

  void _setZoom(double nextZoom) {
    final vm = _vm;
    if (vm == null) return;
    final clamped = nextZoom
        .clamp(LocationService.minMapZoom, LocationService.maxMapZoom)
        .toDouble();
    final currentCenter = vm.mapReady ? _mapController.camera.center : vm.center;
    if (vm.mapReady) {
      _mapController.move(currentCenter, clamped);
      vm.applyCamera(_mapController.camera);
    } else {
      vm.focusCamera(currentCenter, clamped);
    }
  }

  Future<void> _handleSearchSubmit(
    String value,
    Bilingual tr,
    MapViewState state, {
    required bool isDesktop,
  }) async {
    final vm = _vm;
    if (vm == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final outcome = await vm.search(value, tr);
    if (!mounted) return;

    switch (outcome) {
      case MapSearchReportMatch(:final report):
        _moveCamera(
          report.coordinates,
          16,
          avoidOverlays: !isDesktop,
          state: state,
        );
        unawaited(ReportScope.read(context).loadReportDetail(report.id));
        if (isDesktop) {
          vm.openDetail(report.id);
        } else {
          _openIncidentSheet(report, tr);
        }
      case MapSearchPlaceFound(:final point):
        _moveCamera(point, 15.8);
      case MapSearchNotFound(:final query):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr.primary(
                'រកមិនឃើញ "$query" នៅក្នុងប្រទេសកម្ពុជាទេ',
                'No matching reports or places in Cambodia for "$query".',
              ),
            ),
          ),
        );
    }
  }

  Future<void> _handleLocateMe(Bilingual tr) async {
    final vm = _vm;
    if (vm == null || vm.isLocating) return;
    HapticFeedback.selectionClick();
    final outcome = await vm.locate();
    if (!mounted) return;

    switch (outcome) {
      case MapLocateSuccess(:final point):
        if (vm.mapReady) {
          _mapController.move(point, 16.5);
          vm.applyCamera(_mapController.camera);
        }
        unawaited(vm.updatePinLabel(point));
      case MapLocateOutsideCambodia(:final point):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr.primary(
                'GPS ឧបករណ៍នៅក្រៅប្រទេសកម្ពុជា (${point.latitude.toStringAsFixed(3)}, ${point.longitude.toStringAsFixed(3)})',
                'Device GPS is outside Cambodia (${point.latitude.toStringAsFixed(3)}, ${point.longitude.toStringAsFixed(3)}) — likely emulator default.',
              ),
            ),
            action: SnackBarAction(
              label: tr.primary('ទៅភ្នំពេញ', 'Phnom Penh'),
              onPressed: _centerOnPhnomPenh,
            ),
          ),
        );
      case MapLocateSpoofBlocked(
        :final detectedLabel,
        :final detailKhmer,
        :final detailEnglish,
      ):
      case MapLocateMockDetected(
        :final detectedLabel,
        :final detailKhmer,
        :final detailEnglish,
      ):
        await Navigator.push<void>(
          context,
          MaterialPageRoute<void>(
            builder: (_) => FakeGpsPage(
              detectedAppLabel: detectedLabel,
              detailKhmer: detailKhmer,
              detailEnglish: detailEnglish,
              onOpenSettings: widget.locationService.openLocationSettings,
              onTryAgain: () => Navigator.pop(context),
            ),
          ),
        );
      case MapLocateServiceDisabled():
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr.primary(
                'សូមបើកសេវាកម្មទីតាំង (GPS)',
                'Please enable GPS location services.',
              ),
            ),
          ),
        );
      case MapLocatePermissionDenied():
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr.primary(
                'ត្រូវការសិទ្ធិចូលប្រើទីតាំង GPS',
                'Location permission is required.',
              ),
            ),
          ),
        );
      case MapLocateFailed():
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr.primary(
                'មិនអាចរកទីតាំង GPS បានទេ សូមចុចលើផែនទីដើម្បីដាក់ម្ជុល',
                'Could not acquire GPS fix — tap the map to drop a pin.',
              ),
            ),
          ),
        );
    }
  }

  void _centerOnPhnomPenh() {
    final vm = _vm;
    if (vm == null) return;
    vm.centerOnPhnomPenh();
    if (vm.mapReady) {
      _mapController.move(MapViewModel.phnomPenhCenter, 15.5);
      vm.applyCamera(_mapController.camera);
    }
    unawaited(vm.updatePinLabel(MapViewModel.phnomPenhCenter));
  }

  Future<void> _openSort(Bilingual tr) async {
    final vm = _vm;
    if (vm == null) return;
    final picked = await showMapSortSheet(
      context: context,
      tr: tr,
      selectedSort: vm.selectedSort,
    );
    if (picked == null || !mounted || picked == vm.selectedSort) return;
    vm.setSort(picked);
    if (_carouselController.hasClients) {
      _carouselController.jumpToPage(0);
    }
  }

  Future<void> _openProvinceJump(ReportRepository repo, Bilingual tr) async {
    final vm = _vm;
    if (vm == null) return;
    await showMapProvinceJumpSheet(
      context: context,
      repo: repo,
      tr: tr,
      currentZoom: vm.zoom,
      currentCenter: vm.center,
      onFlyToAllCambodia: _flyToAllCambodia,
      onFlyToPoint: (center, zoom) => _moveCamera(center, zoom),
    );
  }

  void _openIncidentSheet(CivicReport report, Bilingual tr) {
    FocusManager.instance.primaryFocus?.unfocus();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.paper,
      builder: (sheetContext) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: MapReportDetail(
              report: report,
              tr: tr,
              locationService: widget.locationService,
              geocodingService: _geocodingService,
              closeButtonKey: const Key('map-sheet-close-btn'),
              onClose: () => Navigator.pop(sheetContext),
              onTrack: (live) {
                Navigator.pop(sheetContext);
                _pushTracking(live.id);
              },
            ),
          ),
        );
      },
    );
  }

  void _pushTracking(String reportId) {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => TrackingPage(
          reportId: reportId,
          locationService: widget.locationService,
        ),
      ),
    );
  }

  void _openReportAtPin(LatLng pin) {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ReportWizardPage(initialCoordinates: pin),
      ),
    );
  }

  void _handleBack() {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      widget.onBack?.call();
    }
  }

  Widget _buildMapCanvas({
    required MapViewModel vm,
    required MapViewState state,
    required Bilingual tr,
    required bool isDesktop,
  }) {
    return Semantics(
      label: tr.primary(
        'ផែនទីបញ្ហាសាធារណៈកម្ពុជា',
        'Cambodia civic issues map',
      ),
      child: FlutterMap(
        mapController: _mapController,
        options: MapOptions(
          initialCenter: vm.center,
          initialZoom: vm.zoom,
          minZoom: LocationService.minMapZoom,
          maxZoom: LocationService.maxMapZoom,
          backgroundColor: MapTileConfig.mapBackgroundColor,
          cameraConstraint: CameraConstraint.contain(
            bounds: LocationService.cambodiaMapBounds,
          ),
          interactionOptions: const InteractionOptions(
            flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
          ),
          onMapReady: () {
            if (widget.focusedReportId != null) {
              final focused = ReportScope.read(
                context,
              ).findById(widget.focusedReportId!);
              if (focused != null) {
                _mapController.move(
                  focused.coordinates,
                  MapTileConfig.streetFocusZoom,
                );
              }
            }
            vm.markMapReady(_mapController.camera);
          },
          onPositionChanged: (camera, hasGesture) =>
              vm.cameraChanged(camera, hasGesture: hasGesture),
          onTap: (_, point) {
            if (state.isFocusedResolvedMode) return;
            HapticFeedback.selectionClick();
            vm.dropPin(point);
            unawaited(vm.updatePinLabel(point));
          },
        ),
        children: [
          MapTileConfig.buildTileLayer(),
          MarkerLayer(
            markers: buildMapMarkers(
              clusterItems: state.clusterItems,
              customPin: vm.customPin,
              highlightedId: state.highlightedId,
              currentZoom: vm.zoom,
              tr: tr,
              onZoomToCluster: (position, targetZoom) =>
                  _moveCamera(position, targetZoom),
              onTapReport: (report) {
                unawaited(ReportScope.read(context).loadReportDetail(report.id));
                if (isDesktop) {
                  vm.openDetail(report.id);
                  _moveCamera(
                    report.coordinates,
                    math.max(vm.zoom, 15.6),
                    resetCarousel: false,
                  );
                } else {
                  vm.selectReport(report.id);
                  _moveCamera(
                    report.coordinates,
                    math.max(vm.zoom, 15.6),
                    avoidOverlays: true,
                    state: state,
                    resetCarousel: false,
                  );
                  _openIncidentSheet(report, tr);
                }
              },
            ),
          ),
          MapTileConfig.buildAttributionBadge(),
        ],
      ),
    );
  }

  Widget _buildOutsideCambodiaBanner(MapViewModel vm, Bilingual tr) {
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.saffronSoft,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.saffron.withValues(alpha: 0.6)),
          boxShadow: AppColors.cardShadow,
        ),
        child: Row(
          children: [
            const Icon(
              Icons.public_off_outlined,
              color: AppColors.saffronInk,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                tr.primary(
                  'GPS ឧបករណ៍នៅក្រៅកម្ពុជា (${vm.rawOutsidePoint!.latitude.toStringAsFixed(2)}, ${vm.rawOutsidePoint!.longitude.toStringAsFixed(2)})',
                  'Emulator / GPS outside Cambodia (${vm.rawOutsidePoint!.latitude.toStringAsFixed(2)}, ${vm.rawOutsidePoint!.longitude.toStringAsFixed(2)})',
                ),
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.saffronInk,
                ),
              ),
            ),
            TextButton(
              onPressed: _centerOnPhnomPenh,
              child: Text(
                tr.primary('ភ្នំពេញ', 'Phnom Penh'),
                style: const TextStyle(
                  color: AppColors.teal,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopLayout({
    required BuildContext context,
    required ReportRepository repo,
    required MapViewModel vm,
    required MapViewState state,
    required Bilingual tr,
    required bool canPop,
  }) {
    final detailReport = vm.detailReportId == null
        ? null
        : repo.findById(vm.detailReportId!) ??
              (state.focusedReport?.id == vm.detailReportId
                  ? state.focusedReport
                  : null);

    return LayoutBuilder(
      builder: (context, constraints) {
        final panelWidth = (constraints.maxWidth * 0.36).clamp(340.0, 400.0);
        return Row(
          key: const Key('map-desktop-layout'),
          children: [
            SizedBox(
              width: panelWidth,
              child: MapDesktopPanel(
                tr: tr,
                state: state,
                detailReport: detailReport,
                showBackButton: canPop,
                onBack: _handleBack,
                searchController: _searchController,
                query: vm.query,
                isSearchingPlace: vm.isSearchingPlace,
                selectedSort: vm.selectedSort,
                selectedCategory: vm.selectedCategory,
                locationService: widget.locationService,
                geocodingService: _geocodingService,
                onQueryChanged: vm.setQuery,
                onClearQuery: () {
                  _searchController.clear();
                  vm.clearQuery();
                },
                onSearchSubmitted: (value) =>
                    _handleSearchSubmit(value, tr, state, isDesktop: true),
                onOpenProvinceJump: () => _openProvinceJump(repo, tr),
                onOpenSort: () => _openSort(tr),
                onSelectCategory: vm.selectCategory,
                onTapReport: (report) {
                  unawaited(
                    ReportScope.read(context).loadReportDetail(report.id),
                  );
                  vm.openDetail(report.id);
                  _moveCamera(
                    report.coordinates,
                    math.max(vm.zoom, 15.6),
                    resetCarousel: false,
                  );
                },
                onCloseDetail: vm.closeDetail,
                onTrackReport: (live) => _pushTracking(live.id),
                onFlyToAllCambodia: _flyToAllCambodia,
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  _buildMapCanvas(vm: vm, state: state, tr: tr, isDesktop: true),
                  if (vm.outsideCambodiaDetected && vm.rawOutsidePoint != null)
                    Positioned(
                      top: 16,
                      left: 16,
                      right: 16,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          child: _buildOutsideCambodiaBanner(vm, tr),
                        ),
                      ),
                    ),
                  Positioned(
                    right: 16,
                    bottom: 24,
                    child: SafeArea(
                      top: false,
                      child: MapZoomLocateControls(
                        tr: tr,
                        isLocating: vm.isLocating,
                        onZoomIn: () => _setZoom(vm.zoom + 1),
                        onZoomOut: () => _setZoom(vm.zoom - 1),
                        onLocateMe: () => _handleLocateMe(tr),
                      ),
                    ),
                  ),
                  if (vm.customPin != null)
                    Positioned(
                      left: 16,
                      right: 84,
                      bottom: 24,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: MapPinActionCard(
                            pin: vm.customPin!,
                            label: vm.customPinLabel,
                            accuracyMeters: vm.lastAccuracyMeters,
                            tr: tr,
                            onDismiss: vm.dismissPin,
                            onReportAtPin: () => _openReportAtPin(vm.customPin!),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildMobileLayout({
    required BuildContext context,
    required ReportRepository repo,
    required MapViewModel vm,
    required MapViewState state,
    required Bilingual tr,
    required bool canPop,
  }) {
    final topInset = MediaQuery.paddingOf(context).top;

    return Stack(
      children: [
        _buildMapCanvas(vm: vm, state: state, tr: tr, isDesktop: false),

        // Subtle scrim keeps floating top controls legible over dense street labels
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: topInset + 132,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppColors.paper.withValues(alpha: 0.85),
                    AppColors.paper.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Floating Search Bar, Category Chips & Collapsible Priority Legend
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    if (canPop) ...[
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: AppColors.cardShadow,
                        ),
                        child: IconButton(
                          tooltip: tr.primary('ត្រឡប់', 'Back'),
                          onPressed: _handleBack,
                          icon: const Icon(Icons.arrow_back),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    if (state.isFocusedResolvedMode &&
                        state.focusedReport != null)
                      Expanded(
                        child: Material(
                          color: Colors.white,
                          elevation: 3,
                          borderRadius: BorderRadius.circular(999),
                          child: InkWell(
                            key: const Key('map-focused-resolved-pill'),
                            borderRadius: BorderRadius.circular(999),
                            onTap: () =>
                                _openIncidentSheet(state.focusedReport!, tr),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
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
                        ),
                      )
                    else
                      Expanded(
                        child: MapSearchField(
                          controller: _searchController,
                          tr: tr,
                          query: vm.query,
                          isSearchingPlace: vm.isSearchingPlace,
                          showLegendToggle: true,
                          showLegend: vm.showLegend,
                          onToggleLegend: vm.toggleLegend,
                          onChanged: vm.setQuery,
                          onClear: () {
                            _searchController.clear();
                            vm.clearQuery();
                          },
                          onSubmitted: (value) => _handleSearchSubmit(
                            value,
                            tr,
                            state,
                            isDesktop: false,
                          ),
                        ),
                      ),
                  ],
                ),
                if (!state.isFocusedResolvedMode) ...[
                  const SizedBox(height: 10),
                  MapFilterChips(
                    tr: tr,
                    currentProvince: state.currentProvince,
                    selectedSort: vm.selectedSort,
                    selectedCategory: vm.selectedCategory,
                    openCount: state.openReports.length,
                    onOpenProvinceJump: () => _openProvinceJump(repo, tr),
                    onOpenSort: () => _openSort(tr),
                    onSelectCategory: (cat) {
                      vm.selectCategory(cat);
                      if (_carouselController.hasClients) {
                        _carouselController.jumpToPage(0);
                      }
                    },
                    wrap: false,
                  ),
                  if (vm.showLegend)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: MapPriorityLegend(tr: tr),
                    ),
                ],
                if (vm.outsideCambodiaDetected && vm.rawOutsidePoint != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: _buildOutsideCambodiaBanner(vm, tr),
                  ),
              ],
            ),
          ),
        ),

        // Right-hand Zoom & Locate FAB Stack
        AnimatedPositioned(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          right: 16,
          bottom: vm.customPin != null
              ? 30
              : state.showBottomCarousel
              ? 148
              : state.showEmptyAreaBanner
              ? 92
              : 30,
          child: SafeArea(
            top: false,
            child: MapZoomLocateControls(
              tr: tr,
              isLocating: vm.isLocating,
              onZoomIn: () => _setZoom(vm.zoom + 1),
              onZoomOut: () => _setZoom(vm.zoom - 1),
              onLocateMe: () => _handleLocateMe(tr),
            ),
          ),
        ),

        // Bottom Action Card (Custom Pin) OR Swipeable Nearby Incidents Carousel
        if (vm.customPin != null)
          Positioned(
            left: 16,
            right: 84,
            bottom: 30,
            child: SafeArea(
              top: false,
              child: MapPinActionCard(
                pin: vm.customPin!,
                label: vm.customPinLabel,
                accuracyMeters: vm.lastAccuracyMeters,
                tr: tr,
                onDismiss: vm.dismissPin,
                onReportAtPin: () => _openReportAtPin(vm.customPin!),
              ),
            ),
          )
        else
          Positioned(
            left: 0,
            right: 0,
            bottom: 30,
            child: SafeArea(
              top: false,
              child: Builder(
                builder: (context) {
                  final reduceMotion = MediaQuery.disableAnimationsOf(context);
                  return AnimatedSwitcher(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) {
                      if (reduceMotion) return child;
                      return FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.25),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      );
                    },
                    child: state.showBottomCarousel
                        ? Column(
                            key: const ValueKey('map-carousel-visible'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 440,
                                    ),
                                    child: Container(
                                      key: const Key('map-viewport-count-pill'),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 11,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(
                                          alpha: 0.94,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        border: Border.all(
                                          color: AppColors.border,
                                        ),
                                        boxShadow: AppColors.cardShadow,
                                      ),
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
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.ink,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(
                                height: MediaQuery.textScalerOf(
                                  context,
                                ).scale(102).clamp(102.0, 172.0),
                                child: PageView.builder(
                                  key: const Key('map-nearby-carousel'),
                                  controller: _carouselController,
                                  itemCount: state.viewportReports.length,
                                  onPageChanged: (index) {
                                    if (index < 0 ||
                                        index >= state.viewportReports.length) {
                                      return;
                                    }
                                    HapticFeedback.selectionClick();
                                    final report = state.viewportReports[index];
                                    vm.selectReport(report.id);
                                    if (vm.mapReady) {
                                      final targetZoom =
                                          vm.zoom <
                                              MapClusterService
                                                  .provinceClusterMaxZoom
                                          ? vm.zoom
                                          : (vm.zoom >= 13.4 ? vm.zoom : 15.6);
                                      _mapController.move(
                                        report.coordinates,
                                        targetZoom,
                                        offset: _focusOffset(context, state),
                                      );
                                    }
                                  },
                                  itemBuilder: (context, index) {
                                    final report = state.viewportReports[index];
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      child: Center(
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxWidth: 440,
                                          ),
                                          child: MapReportCard(
                                            report: report,
                                            tr: tr,
                                            highlighted:
                                                state.highlightedId ==
                                                report.id,
                                            onTap: () =>
                                                _openIncidentSheet(report, tr),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          )
                        : state.showEmptyAreaBanner
                        ? Semantics(
                            container: true,
                            liveRegion: true,
                            child: Padding(
                              key: const ValueKey('map-empty-area-visible'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 440,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 11,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: AppColors.border,
                                      ),
                                      boxShadow: AppColors.cardShadow,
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
                                          key: const Key(
                                            'map-empty-area-all-cambodia-btn',
                                          ),
                                          onPressed: _flyToAllCambodia,
                                          child: Text(
                                            tr.primary(
                                              'ទូទាំងកម្ពុជា',
                                              'All Cambodia',
                                            ),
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
                              ),
                            ),
                          )
                        : const SizedBox.shrink(
                            key: ValueKey('map-bottom-hidden'),
                          ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = ReportScope.of(context);
    final vm = _vm!;
    final tr = Bilingual(repo.settings.englishFirst);
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    final isDesktop =
        MediaQuery.sizeOf(context).width >= kDesktopWebBreakpoint;

    return Scaffold(
      body: ListenableBuilder(
        listenable: vm,
        builder: (context, _) {
          final state = vm.derive();
          return isDesktop
              ? _buildDesktopLayout(
                  context: context,
                  repo: repo,
                  vm: vm,
                  state: state,
                  tr: tr,
                  canPop: canPop,
                )
              : _buildMobileLayout(
                  context: context,
                  repo: repo,
                  vm: vm,
                  state: state,
                  tr: tr,
                  canPop: canPop,
                );
        },
      ),
    );
  }
}
