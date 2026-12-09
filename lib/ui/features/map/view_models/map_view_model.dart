import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../data/repositories/report_repository.dart';
import '../../../../data/services/location_service.dart';
import '../../../../data/services/reverse_geocoding_service.dart';
import '../../../../domain/models/cambodia_locations.dart';
import '../../../../domain/models/report_models.dart';
import '../../../../domain/services/anti_spoof_service.dart';
import '../../../../domain/services/gis_routing_service.dart';
import '../../../../domain/services/map_cluster_service.dart';
import '../../../core/l10n.dart';

enum MapReportSort { nearest, priorityHighToLow, priorityLowToHigh, newest }

final class MapViewState {
  const MapViewState({
    required this.openReports,
    required this.filteredReports,
    required this.viewportReports,
    required this.focusedReport,
    required this.isFocusedResolvedMode,
    required this.highlightedId,
    required this.clusterItems,
    required this.isOverviewZoom,
    required this.showBottomCarousel,
    required this.showEmptyAreaBanner,
    required this.currentProvince,
  });

  final List<CivicReport> openReports;
  final List<CivicReport> filteredReports;
  final List<CivicReport> viewportReports;
  final CivicReport? focusedReport;
  final bool isFocusedResolvedMode;
  final String? highlightedId;
  final List<MapClusterItem> clusterItems;
  final bool isOverviewZoom;
  final bool showBottomCarousel;
  final bool showEmptyAreaBanner;
  final ProvinceOption? currentProvince;
}

sealed class MapSearchOutcome {
  const MapSearchOutcome();
}

final class MapSearchReportMatch extends MapSearchOutcome {
  const MapSearchReportMatch(this.report);
  final CivicReport report;
}

final class MapSearchPlaceFound extends MapSearchOutcome {
  const MapSearchPlaceFound({required this.point, required this.label});
  final LatLng point;
  final String label;
}

final class MapSearchNotFound extends MapSearchOutcome {
  const MapSearchNotFound(this.query);
  final String query;
}

sealed class MapLocateOutcome {
  const MapLocateOutcome();
}

final class MapLocateSuccess extends MapLocateOutcome {
  const MapLocateSuccess(this.point);
  final LatLng point;
}

final class MapLocateOutsideCambodia extends MapLocateOutcome {
  const MapLocateOutsideCambodia(this.point);
  final LatLng point;
}

final class MapLocateSpoofBlocked extends MapLocateOutcome {
  const MapLocateSpoofBlocked({
    required this.detectedLabel,
    required this.detailKhmer,
    required this.detailEnglish,
  });

  final String detectedLabel;
  final String? detailKhmer;
  final String? detailEnglish;
}

final class MapLocateMockDetected extends MapLocateOutcome {
  const MapLocateMockDetected({
    required this.detectedLabel,
    required this.detailKhmer,
    required this.detailEnglish,
  });

  final String detectedLabel;
  final String? detailKhmer;
  final String? detailEnglish;
}

final class MapLocateServiceDisabled extends MapLocateOutcome {
  const MapLocateServiceDisabled();
}

final class MapLocatePermissionDenied extends MapLocateOutcome {
  const MapLocatePermissionDenied();
}

final class MapLocateFailed extends MapLocateOutcome {
  const MapLocateFailed();
}

/// Manages state, filtering, sorting, clustering, geocoding, and location
/// verification for [MapPage].
class MapViewModel extends ChangeNotifier {
  MapViewModel({
    required this.repository,
    required this.locationService,
    required this.geocodingService,
    String? focusedReportId,
  }) : _focusedReportId = focusedReportId {
    _initializeFocus(focusedReportId);
  }

  static const LatLng phnomPenhCenter = LocationService.phnomPenhCenter;

  final ReportRepository repository;
  final LocationService locationService;
  final ReverseGeocodingService geocodingService;

  String? _focusedReportId;
  LatLng _center = phnomPenhCenter;
  LatLngBounds? _visibleBounds;
  LatLngBounds? _carouselBounds;
  LatLng? _customPin;
  String? _customPinLabel;
  double? _lastAccuracyMeters;
  bool _outsideCambodiaDetected = false;
  LatLng? _rawOutsidePoint;
  double _zoom = 13.8;
  MapClusterTier _clusterTier = MapClusterTier.single;
  int _areaGridZoomBucket = 28;
  Timer? _viewportDebounce;
  String _query = '';
  IssueCategory? _selectedCategory;
  MapReportSort _selectedSort = MapReportSort.nearest;
  String? _activeReportId;
  String? _detailReportId;
  bool _showLegend = false;
  bool _isSearchingPlace = false;
  bool _isLocating = false;
  bool _mapReady = false;
  bool _disposed = false;

  LatLng get center => _center;
  LatLngBounds? get visibleBounds => _visibleBounds;
  LatLngBounds? get carouselBounds => _carouselBounds;
  LatLng? get customPin => _customPin;
  String? get customPinLabel => _customPinLabel;
  double? get lastAccuracyMeters => _lastAccuracyMeters;
  bool get outsideCambodiaDetected => _outsideCambodiaDetected;
  LatLng? get rawOutsidePoint => _rawOutsidePoint;
  double get zoom => _zoom;
  MapClusterTier get clusterTier => _clusterTier;
  int get areaGridZoomBucket => _areaGridZoomBucket;
  String get query => _query;
  IssueCategory? get selectedCategory => _selectedCategory;
  MapReportSort get selectedSort => _selectedSort;
  String? get activeReportId => _activeReportId;
  String? get detailReportId => _detailReportId;
  bool get showLegend => _showLegend;
  bool get isSearchingPlace => _isSearchingPlace;
  bool get isLocating => _isLocating;
  bool get mapReady => _mapReady;

  void _initializeFocus(String? focusedReportId) {
    if (focusedReportId != null) {
      final focused = repository.findById(focusedReportId);
      if (focused != null) {
        _center = focused.coordinates;
        _activeReportId = focused.id;
        _zoom = MapTileConfigZoom.streetFocus;
        _clusterTier = MapClusterService.tierForZoom(_zoom);
        return;
      }
    }
    if (repository.profile.hasHomeArea) {
      final homeProvince = CambodiaLocationCatalog.matchFromProfileArea(
        khmerArea: repository.profile.khmerHomeArea,
        englishArea: repository.profile.englishHomeArea,
        provinceCode: repository.profile.homeProvinceCode,
      ).province;
      _center = homeProvince.center;
      _zoom = MapTileConfigZoom.cityFocus;
      _clusterTier = MapClusterService.tierForZoom(_zoom);
      return;
    }
    _center = phnomPenhCenter;
    _zoom = MapTileConfigZoom.cityFocus;
    _clusterTier = MapClusterService.tierForZoom(_zoom);
  }

  /// Updates the focused report if the widget's `focusedReportId` changed.
  /// Returns the resolved [CivicReport] if a valid new report was focused.
  CivicReport? updateFocusedReportId(String? nextId) {
    if (nextId == _focusedReportId) return null;
    _focusedReportId = nextId;
    if (nextId == null) {
      notifyListeners();
      return null;
    }
    final focused = repository.findById(nextId);
    if (focused == null) return null;
    _center = focused.coordinates;
    _activeReportId = focused.id;
    _zoom = MapTileConfigZoom.streetFocus;
    _clusterTier = MapClusterService.tierForZoom(_zoom);
    _areaGridZoomBucket = (_zoom * 2).round();
    notifyListeners();
    return focused;
  }

  MapViewState derive() {
    final openReports = repository.reports
        .where((r) => r.status != ReportStatus.resolved)
        .toList(growable: false);
    final focusedReport = _focusedReportId == null
        ? null
        : repository.findById(_focusedReportId!);
    final isFocusedResolvedMode =
        focusedReport != null && focusedReport.status == ReportStatus.resolved;
    final filteredReports = isFocusedResolvedMode
        ? <CivicReport>[focusedReport]
        : _filterReports(openReports);
    final highlightedId = _activeReportId ?? _focusedReportId;
    final clusterItems = isFocusedResolvedMode
        ? <MapClusterItem>[SingleReportPinItem(report: focusedReport)]
        : MapClusterService.clusterForZoom(
            reports: filteredReports,
            zoom: _zoom,
            visibleBounds: _visibleBounds,
          );
    final isOverviewZoom = _zoom < MapClusterService.provinceClusterMaxZoom;
    final viewportReports = isFocusedResolvedMode
        ? const <CivicReport>[]
        : _sortReports(
            isOverviewZoom || _query.trim().isNotEmpty
                ? filteredReports
                : MapClusterService.reportsInViewport(
                    reports: filteredReports,
                    bounds: _carouselBounds ?? _visibleBounds,
                    center: _center,
                  ),
          );
    final showBottomCarousel =
        !isFocusedResolvedMode &&
        _customPin == null &&
        (!isOverviewZoom || _query.trim().isNotEmpty) &&
        viewportReports.isNotEmpty;
    final showEmptyAreaBanner =
        !isFocusedResolvedMode &&
        _customPin == null &&
        !isOverviewZoom &&
        viewportReports.isEmpty &&
        filteredReports.isNotEmpty;
    final currentProvince = isOverviewZoom
        ? null
        : CambodiaLocationCatalog.nearestProvinceForPoint(_center);

    return MapViewState(
      openReports: openReports,
      filteredReports: filteredReports,
      viewportReports: viewportReports,
      focusedReport: focusedReport,
      isFocusedResolvedMode: isFocusedResolvedMode,
      highlightedId: highlightedId,
      clusterItems: clusterItems,
      isOverviewZoom: isOverviewZoom,
      showBottomCarousel: showBottomCarousel,
      showEmptyAreaBanner: showEmptyAreaBanner,
      currentProvince: currentProvince,
    );
  }

  List<CivicReport> _filterReports(List<CivicReport> reports) {
    final q = _query.trim().toLowerCase();
    return reports
        .where((report) {
          if (report.status == ReportStatus.resolved) return false;
          if (_selectedCategory != null &&
              report.category != _selectedCategory) {
            return false;
          }
          if (q.isEmpty) return true;
          return report.id.toLowerCase().contains(q) ||
              report.khmerTitle.toLowerCase().contains(q) ||
              report.englishTitle.toLowerCase().contains(q) ||
              report.khmerLocation.toLowerCase().contains(q) ||
              report.englishLocation.toLowerCase().contains(q) ||
              report.khmerProvince.toLowerCase().contains(q) ||
              report.englishProvince.toLowerCase().contains(q) ||
              report.khmerAgency.toLowerCase().contains(q) ||
              report.englishAgency.toLowerCase().contains(q);
        })
        .toList(growable: false);
  }

  List<CivicReport> _sortReports(List<CivicReport> reports) {
    if (_selectedSort == MapReportSort.nearest || reports.length <= 1) {
      return reports;
    }
    final sorted = List<CivicReport>.of(reports);
    sorted.sort((a, b) {
      switch (_selectedSort) {
        case MapReportSort.nearest:
          return 0;
        case MapReportSort.priorityHighToLow:
          final scoreCmp = b.priority.rawScore.compareTo(a.priority.rawScore);
          if (scoreCmp != 0) return scoreCmp;
          final countCmp = b.affectedCitizens.compareTo(a.affectedCitizens);
          if (countCmp != 0) return countCmp;
          return b.createdAt.compareTo(a.createdAt);
        case MapReportSort.priorityLowToHigh:
          final scoreCmp = a.priority.rawScore.compareTo(b.priority.rawScore);
          if (scoreCmp != 0) return scoreCmp;
          return b.createdAt.compareTo(a.createdAt);
        case MapReportSort.newest:
          return b.createdAt.compareTo(a.createdAt);
      }
    });
    return sorted;
  }

  void setQuery(String value) {
    if (_query == value) return;
    _query = value;
    _notify();
  }

  void clearQuery() {
    if (_query.isEmpty) return;
    _query = '';
    _notify();
  }

  void selectCategory(IssueCategory? category) {
    if (_selectedCategory == category) return;
    _selectedCategory = category;
    _notify();
  }

  void setSort(MapReportSort sort) {
    if (_selectedSort == sort) return;
    _selectedSort = sort;
    _notify();
  }

  void toggleLegend() {
    _showLegend = !_showLegend;
    _notify();
  }

  void selectReport(String reportId) {
    _activeReportId = reportId;
    _customPin = null;
    _notify();
  }

  void openDetail(String reportId) {
    _activeReportId = reportId;
    _detailReportId = reportId;
    _customPin = null;
    _notify();
  }

  void closeDetail() {
    if (_detailReportId == null) return;
    _detailReportId = null;
    _notify();
  }

  void dropPin(LatLng point) {
    _customPin = point;
    _outsideCambodiaDetected = false;
    _detailReportId = null;
    _notify();
  }

  void dismissPin() {
    if (_customPin == null) return;
    _customPin = null;
    _notify();
  }

  void markMapReady(MapCamera camera) {
    _mapReady = true;
    _visibleBounds = camera.visibleBounds;
    _carouselBounds = _visibleBounds;
    _notify();
  }

  void cameraChanged(MapCamera camera, {required bool hasGesture}) {
    _center = camera.center;
    _zoom = camera.zoom;
    _visibleBounds = camera.visibleBounds;

    final nextTier = MapClusterService.tierForZoom(_zoom);
    final nextBucket = (_zoom * 2).round();
    final tierChanged = nextTier != _clusterTier;
    final gridBucketChanged =
        nextTier == MapClusterTier.area && nextBucket != _areaGridZoomBucket;

    if (tierChanged || gridBucketChanged) {
      _viewportDebounce?.cancel();
      _clusterTier = nextTier;
      _areaGridZoomBucket = nextBucket;
      if (hasGesture) {
        _carouselBounds = camera.visibleBounds;
      }
      _notify();
      return;
    }

    // Only rebuild the bottom viewport list/carousel when the user explicitly
    // drags/pinches the map — never on programmatic pans triggered by swiping
    // carousel cards (which previously caused a 2-card ping-pong loop).
    if (!hasGesture) return;

    _viewportDebounce?.cancel();
    _viewportDebounce = Timer(const Duration(milliseconds: 150), () {
      if (_disposed) return;
      _carouselBounds = camera.visibleBounds;
      _notify();
    });
  }

  void focusCamera(LatLng target, double targetZoom) {
    final clampedZoom = targetZoom
        .clamp(LocationService.minMapZoom, LocationService.maxMapZoom)
        .toDouble();
    _center = target;
    _zoom = clampedZoom;
    _clusterTier = MapClusterService.tierForZoom(clampedZoom);
    _areaGridZoomBucket = (clampedZoom * 2).round();
    _customPin = null;
    _outsideCambodiaDetected = false;
    _notify();
  }

  void applyCamera(MapCamera camera) {
    _center = camera.center;
    _zoom = camera.zoom;
    _visibleBounds = camera.visibleBounds;
    _carouselBounds = camera.visibleBounds;
    _clusterTier = MapClusterService.tierForZoom(_zoom);
    _areaGridZoomBucket = (_zoom * 2).round();
    _notify();
  }

  Future<void> updatePinLabel(LatLng point) async {
    final fallback = GisRoutingService.resolve(
      coordinates: point,
      category: IssueCategory.pothole,
    );
    _customPinLabel = fallback.englishRoadName;
    _notify();

    final place = await geocodingService.reverseGeocode(point);
    if (_disposed || _customPin != point || place == null) return;
    final parts = [
      if (place.roadName != null) place.roadName!,
      if (place.sangkat != null) place.sangkat!,
      if (place.khan != null) place.khan!,
    ];
    if (parts.isNotEmpty) {
      _customPinLabel = parts.take(2).join(' · ');
      _notify();
    }
  }

  Future<MapSearchOutcome> search(String value, Bilingual tr) async {
    final openReports = repository.reports
        .where((r) => r.status != ReportStatus.resolved)
        .toList(growable: false);
    final matches = _filterReports(openReports);
    if (matches.isNotEmpty) {
      final target = matches.first;
      _activeReportId = target.id;
      _customPin = null;
      _notify();
      return MapSearchReportMatch(target);
    }

    final landmark = GisRoutingService.findLandmarkByQuery(value);
    if (landmark != null) {
      final label = tr.primary(landmark.khmerRoad, landmark.englishRoad);
      _customPin = landmark.center;
      _customPinLabel = label;
      _detailReportId = null;
      _notify();
      return MapSearchPlaceFound(point: landmark.center, label: label);
    }

    _isSearchingPlace = true;
    _notify();
    try {
      final result = await geocodingService.searchPlaceInCambodia(value);
      if (_disposed) return MapSearchNotFound(value);
      if (result != null) {
        _customPin = result.point;
        _customPinLabel = result.title;
        _detailReportId = null;
        _notify();
        return MapSearchPlaceFound(point: result.point, label: result.title);
      }
      return MapSearchNotFound(value);
    } finally {
      if (!_disposed) {
        _isSearchingPlace = false;
        _notify();
      }
    }
  }

  Future<MapLocateOutcome> locate() async {
    if (_isLocating) return const MapLocateFailed();
    _isLocating = true;
    _notify();
    try {
      final result = await locationService.getCurrentLocation();
      if (_disposed) return const MapLocateFailed();

      switch (result) {
        case LocationSuccess(
          :final point,
          :final accuracyMeters,
          :final isOutsideCambodia,
        ):
          if (isOutsideCambodia) {
            _outsideCambodiaDetected = true;
            _rawOutsidePoint = point;
            _lastAccuracyMeters = accuracyMeters;
            _notify();
            return MapLocateOutsideCambodia(point);
          }

          final spoofCheck = AntiSpoofService.evaluateGpsFix(
            current: result.toReadingSample(),
            lastCheckpoint: repository.lastVerifiedGpsCheckpoint,
          );
          if (spoofCheck.isBlocked) {
            return MapLocateSpoofBlocked(
              detectedLabel:
                  spoofCheck.detectedLabel ?? 'Mock GPS / Spoofing Provider',
              detailKhmer: spoofCheck.khmerSummary,
              detailEnglish: spoofCheck.englishSummary,
            );
          }

          repository.recordVerifiedGpsCheckpoint(
            point,
            timestamp: result.timestamp,
          );
          _outsideCambodiaDetected = false;
          _rawOutsidePoint = null;
          _center = point;
          _customPin = point;
          _detailReportId = null;
          _lastAccuracyMeters = accuracyMeters;
          _zoom = 16.5;
          _clusterTier = MapClusterService.tierForZoom(_zoom);
          _areaGridZoomBucket = (_zoom * 2).round();
          _notify();
          return MapLocateSuccess(point);

        case LocationMockDetected(
          :final detectedLabel,
          :final reasonKhmer,
          :final reasonEnglish,
        ):
          return MapLocateMockDetected(
            detectedLabel: detectedLabel,
            detailKhmer: reasonKhmer,
            detailEnglish: reasonEnglish,
          );
        case LocationServiceDisabled():
          return const MapLocateServiceDisabled();
        case LocationPermissionDenied():
          return const MapLocatePermissionDenied();
        case LocationFailure():
          return const MapLocateFailed();
      }
    } finally {
      if (!_disposed) {
        _isLocating = false;
        _notify();
      }
    }
  }

  void centerOnPhnomPenh() {
    _outsideCambodiaDetected = false;
    _center = phnomPenhCenter;
    _customPin = phnomPenhCenter;
    _detailReportId = null;
    _zoom = 15.5;
    _clusterTier = MapClusterService.tierForZoom(_zoom);
    _areaGridZoomBucket = (_zoom * 2).round();
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _viewportDebounce?.cancel();
    super.dispose();
  }
}

/// Mirror constants of [MapTileConfig] zoom defaults without pulling UI imports
/// into the ViewModel.
abstract final class MapTileConfigZoom {
  static const double cityFocus = 13.8;
  static const double streetFocus = 16.4;
}
