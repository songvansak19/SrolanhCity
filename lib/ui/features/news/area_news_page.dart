import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/repositories/report_repository.dart';
import '../../../domain/models/cambodia_locations.dart';
import '../../../domain/models/report_models.dart';
import '../../core/l10n.dart';
import '../../core/report_scope.dart';
import '../../core/theme.dart';
import '../../core/widgets/atmospheric_top_backdrop.dart';
import '../../core/widgets/bilingual_text.dart';
import '../../core/widgets/bottom_padding.dart';
import '../../core/widgets/live_time_text.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/offline_sync_banner.dart';
import '../../core/widgets/priority_badge.dart';
import '../../core/widgets/report_photo.dart';
import '../report/views/report_wizard_page.dart';
import '../tracking/tracking_page.dart';

enum _NewsStatusFilter { all, active, done }

/// Standalone Sangkat / Khan Neighborhood News screen.
class AreaNewsPage extends StatelessWidget {
  const AreaNewsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = ReportScope.of(context);
    final tr = Bilingual(repo.settings.englishFirst);
    final topInset = MediaQuery.viewPaddingOf(context).top;

    return Scaffold(
      backgroundColor: AppColors.paper,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: AtmosphericTopBackdrop(showSaffronBloom: false),
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(18, topInset + 10, 18, 6),
                    child: Row(
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(color: AppColors.inputBorder),
                            boxShadow: AppColors.cardShadow,
                          ),
                          child: IconButton(
                            tooltip: tr.primary('ត្រឡប់', 'Back'),
                            icon: const Icon(Icons.arrow_back),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              Navigator.pop(context);
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: BilingualText(
                            bilingual: tr,
                            khmer: 'ព័ត៌មានតំបន់',
                            english: 'Area news',
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            isHeader: true,
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          key: const Key('news-quick-report-btn'),
                          tooltip: tr.primary('រាយការណ៍បញ្ហា', 'Report issue'),
                          style: IconButton.styleFrom(
                            backgroundColor: AppColors.tealSoft,
                            foregroundColor: AppColors.tealDark,
                            minimumSize: const Size(48, 48),
                          ),
                          icon: const Icon(
                            Icons.add_a_photo_outlined,
                            size: 20,
                          ),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            Navigator.push<void>(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => const ReportWizardPage(),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const Expanded(child: AreaNewsBody()),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Reusable Sangkat / Khan community news body shared by [AreaNewsPage] and
/// the Area News tab inside [MyReportsPage].
///
/// Displays live reports across Phnom Penh districts—including reports uploaded
/// by the citizen in My Reports and reports from neighbors across all Khans.
class AreaNewsBody extends StatefulWidget {
  const AreaNewsBody({super.key});

  @override
  State<AreaNewsBody> createState() => _AreaNewsBodyState();
}

class _AreaNewsBodyState extends State<AreaNewsBody> {
  IssueCategory? _selectedCategory;
  ReportSortOption _sort = ReportSortOption.newest;
  _NewsStatusFilter _statusFilter = _NewsStatusFilter.all;
  final GlobalKey _allCategoryKey = GlobalKey();
  final Map<IssueCategory, GlobalKey> _categoryKeys = {
    for (final cat in IssueCategory.values) cat: GlobalKey(),
  };

  void _scrollCategoryIntoView(GlobalKey key, bool reduceMotion) {
    final ctx = key.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      duration: reduceMotion ? Duration.zero : AppMotion.fast,
      curve: AppMotion.easeOut,
      alignment: 0.5,
    );
  }

  Future<void> _openAreaPicker(BuildContext context, Bilingual tr) async {
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.selectionClick();
    final repo = ReportScope.read(context);
    final current = repo.resolvedNewsArea;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.paper,
      builder: (sheetCtx) => _AreaLocationPickerSheet(
        repo: repo,
        initialProvince: current.province,
        initialKhan: current.khan,
        initialSangkat: current.sangkat,
        homeAreaLabel: tr.primary(
          repo.profile.khmerHomeArea,
          repo.profile.englishHomeArea,
        ),
        tr: tr,
        onUseHomeArea: () {
          HapticFeedback.selectionClick();
          repo.resetNewsAreaToHome();
          Navigator.pop(sheetCtx);
        },
        onSelectAllCambodia: () {
          HapticFeedback.selectionClick();
          repo.setNewsAreaAllCambodia();
          Navigator.pop(sheetCtx);
        },
        onSelect: (province, khan, sangkat) {
          HapticFeedback.selectionClick();
          repo.setNewsArea(province: province, khan: khan, sangkat: sangkat);
          Navigator.pop(sheetCtx);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = ReportScope.of(context);
    final tr = Bilingual(repo.settings.englishFirst);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final bottomInset = BottomPadding.of(context, minimum: 28);
    final activeArea = repo.resolvedNewsArea;
    final areaLabel = CambodiaLocationCatalog.formatSelection(
      province: activeArea.province,
      khan: activeArea.khan,
      sangkat: activeArea.sangkat,
    );
    final areaPrimary = tr.primary(areaLabel.khmer, areaLabel.english);
    final areaSecondary = tr.secondary(areaLabel.khmer, areaLabel.english);

    final allAreaReports = repo.newsReportsForArea(
      province: activeArea.province,
      khan: activeArea.khan,
      sangkat: activeArea.sangkat,
      category: null,
      sort: _sort,
    );
    final activeCount = allAreaReports
        .where((r) => r.status != ReportStatus.resolved)
        .length;
    final resolvedCount = allAreaReports
        .where((r) => r.status == ReportStatus.resolved)
        .length;
    final urgentCount = allAreaReports
        .where((r) => r.status != ReportStatus.resolved && r.priority.level >= 4)
        .length;

    final categoryFiltered = repo.newsReportsForArea(
      province: activeArea.province,
      khan: activeArea.khan,
      sangkat: activeArea.sangkat,
      category: _selectedCategory,
      sort: _sort,
    );
    final reports = switch (_statusFilter) {
      _NewsStatusFilter.all => categoryFiltered,
      _NewsStatusFilter.active =>
        categoryFiltered
            .where((r) => r.status != ReportStatus.resolved)
            .toList(growable: false),
      _NewsStatusFilter.done =>
        categoryFiltered
            .where((r) => r.status == ReportStatus.resolved)
            .toList(growable: false),
    };

    return RefreshIndicator(
      color: AppColors.teal,
      onRefresh: () async {
        HapticFeedback.selectionClick();
        if (repo.isOnline) {
          await repo.refreshFromBackend();
        } else {
          await Future<void>.delayed(const Duration(milliseconds: 220));
        }
      },
      child: Scrollbar(
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(top: 4, bottom: bottomInset),
          children: [
            // Sangkat / Khan Location Selector Card
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Semantics(
                button: true,
                label: tr.primary(
                  'ជ្រើសសង្កាត់ ឬខណ្ឌ',
                  'Select Sangkat or Khan',
                ),
                child: InkWell(
                  key: const Key('news-area-picker-btn'),
                  onTap: () => _openAreaPicker(context, tr),
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.border),
                      boxShadow: AppColors.cardShadow,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: AppColors.tealSoft,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.location_city_rounded,
                            color: AppColors.teal,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr.primary(
                                  'រាជធានី / ខេត្ត · តំបន់',
                                  'Province / District',
                                ),
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.muted,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                areaPrimary,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.ink,
                                ),
                              ),
                              Text(
                                areaSecondary,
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
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.tealSoft,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                tr.primary('ប្តូរ', 'Change'),
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.tealDark,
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
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Extra Component 1: Interactive Area Civic Pulse Strip
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
              child: Container(
                key: const Key('news-civic-pulse'),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.border),
                  boxShadow: AppColors.cardShadow,
                ),
                child: IntrinsicHeight(
                  child: Row(
                    children: [
                      _CivicPulseStat(
                        statKey: const Key('news-pulse-total'),
                        value: '${allAreaReports.length}',
                        label: tr.primary('សរុប', 'Total'),
                        color: AppColors.teal,
                        tintColor: AppColors.tealSoft,
                        selected: _statusFilter == _NewsStatusFilter.all,
                        onTap: () {
                          if (_statusFilter == _NewsStatusFilter.all) return;
                          HapticFeedback.selectionClick();
                          setState(
                            () => _statusFilter = _NewsStatusFilter.all,
                          );
                        },
                      ),
                      const VerticalDivider(
                        width: 1,
                        thickness: 1,
                        indent: 6,
                        endIndent: 6,
                        color: AppColors.border,
                      ),
                      _CivicPulseStat(
                        statKey: const Key('news-pulse-active'),
                        value: '$activeCount',
                        label: tr.primary('កំពុងជួសជុល', 'Active'),
                        color: const Color(0xFFB35300),
                        tintColor: AppColors.saffronSoft,
                        selected: _statusFilter == _NewsStatusFilter.active,
                        onTap: () {
                          if (_statusFilter == _NewsStatusFilter.active) return;
                          HapticFeedback.selectionClick();
                          setState(
                            () => _statusFilter = _NewsStatusFilter.active,
                          );
                        },
                      ),
                      const VerticalDivider(
                        width: 1,
                        thickness: 1,
                        indent: 6,
                        endIndent: 6,
                        color: AppColors.border,
                      ),
                      _CivicPulseStat(
                        statKey: const Key('news-pulse-resolved'),
                        value: '$resolvedCount',
                        label: tr.primary('ជួសជុលរួច', 'Resolved'),
                        color: AppColors.success,
                        tintColor: AppColors.successSoft,
                        selected: _statusFilter == _NewsStatusFilter.done,
                        onTap: () {
                          if (_statusFilter == _NewsStatusFilter.done) return;
                          HapticFeedback.selectionClick();
                          setState(
                            () => _statusFilter = _NewsStatusFilter.done,
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Sliding 3-Segment Status Switcher (matching AlertsPage)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
              child: Container(
                key: const Key('news-status-switcher'),
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppColors.mutedSurface,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: AnimatedAlign(
                        alignment: switch (_statusFilter) {
                          _NewsStatusFilter.all => Alignment.centerLeft,
                          _NewsStatusFilter.active => Alignment.center,
                          _NewsStatusFilter.done => Alignment.centerRight,
                        },
                        duration: reduceMotion ? Duration.zero : AppMotion.fast,
                        curve: AppMotion.easeInOut,
                        child: FractionallySizedBox(
                          widthFactor: 1 / 3,
                          heightFactor: 1.0,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(13),
                              boxShadow: AppColors.cardShadow,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: _NewsStatusPill(
                            pillKey: const Key('news-status-all'),
                            label: tr.paired('ទាំងអស់', 'All'),
                            selected: _statusFilter == _NewsStatusFilter.all,
                            onTap: () {
                              if (_statusFilter == _NewsStatusFilter.all) {
                                return;
                              }
                              HapticFeedback.selectionClick();
                              setState(
                                () => _statusFilter = _NewsStatusFilter.all,
                              );
                            },
                          ),
                        ),
                        Expanded(
                          child: _NewsStatusPill(
                            pillKey: const Key('news-status-active'),
                            label: tr.paired('កំពុងជួសជុល', 'Active'),
                            selected:
                                _statusFilter == _NewsStatusFilter.active,
                            onTap: () {
                              if (_statusFilter == _NewsStatusFilter.active) {
                                return;
                              }
                              HapticFeedback.selectionClick();
                              setState(
                                () => _statusFilter = _NewsStatusFilter.active,
                              );
                            },
                          ),
                        ),
                        Expanded(
                          child: _NewsStatusPill(
                            pillKey: const Key('news-status-done'),
                            label: tr.paired('រួចរាល់', 'Done'),
                            selected: _statusFilter == _NewsStatusFilter.done,
                            onTap: () {
                              if (_statusFilter == _NewsStatusFilter.done) {
                                return;
                              }
                              HapticFeedback.selectionClick();
                              setState(
                                () => _statusFilter = _NewsStatusFilter.done,
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // Edge-to-Edge Horizontal Category Filter Strip with ShaderMask Fade
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: ShaderMask(
                shaderCallback: (bounds) => const LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  stops: [0.0, 0.90, 1.0],
                  colors: [Colors.white, Colors.white, Colors.transparent],
                ).createShader(bounds),
                blendMode: BlendMode.dstIn,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    children: [
                      _NewsCategoryPill(
                        key: _allCategoryKey,
                        label: tr.primary('ទាំងអស់', 'All'),
                        selected: _selectedCategory == null,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedCategory = null);
                          _scrollCategoryIntoView(
                            _allCategoryKey,
                            reduceMotion,
                          );
                        },
                      ),
                      for (final cat in IssueCategory.values) ...[
                        const SizedBox(width: 8),
                        _NewsCategoryPill(
                          key: _categoryKeys[cat],
                          label: tr.categoryPrimary(cat),
                          selected: _selectedCategory == cat,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _selectedCategory = cat);
                            final key = _categoryKeys[cat];
                            if (key != null) {
                              _scrollCategoryIntoView(key, reduceMotion);
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),

            // Extra Component 2: Urgent Priority Callout Pill
            if (urgentCount > 0 && _statusFilter != _NewsStatusFilter.done)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
                child: Semantics(
                  button: true,
                  child: Material(
                    color: AppColors.saffronSoft,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      key: const Key('news-urgent-callout'),
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(
                          () => _sort = ReportSortOption.highestPriority,
                        );
                      },
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppColors.saffron.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.priority_high_rounded,
                              size: 17,
                              color: AppColors.saffronInk,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                tr.primary(
                                  'មានបញ្ហាបន្ទាន់ $urgentCount ករណី (P4–P5)',
                                  '$urgentCount high-priority issue(s) (P4–P5)',
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.saffronInk,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              _sort == ReportSortOption.highestPriority
                                  ? Icons.check_circle_rounded
                                  : Icons.sort_rounded,
                              size: 16,
                              color: AppColors.saffronInk,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              fit: FlexFit.loose,
                              child: Text(
                                _sort == ReportSortOption.highestPriority
                                    ? tr.primary('កំពុងតម្រៀប', 'Sorted')
                                    : tr.primary('តម្រៀបអាទិភាព', 'Sort top'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.saffronInk,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            // Compact Result Summary + Priority Score Sort Selector + All Districts toggle
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 18, 6),
              child: LayoutBuilder(
                builder: (context, _) {
                  final isLargeText =
                      MediaQuery.textScalerOf(context).scale(1.0) >= 1.5;
                  final summaryText = Text(
                    tr.primary(
                      'របាយការណ៍ (${reports.length})',
                      '${reports.length} report(s)',
                    ),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.muted,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  );
                  final sortMenu = PopupMenuButton<ReportSortOption>(
                    key: const Key('news-sort-btn'),
                    initialValue: _sort,
                    onSelected: (value) {
                      HapticFeedback.selectionClick();
                      setState(() => _sort = value);
                    },
                    itemBuilder: (_) => [
                      for (final option in ReportSortOption.values)
                        PopupMenuItem<ReportSortOption>(
                          key: Key('news-sort-${option.name}'),
                          value: option,
                          child: Row(
                            children: [
                              Icon(
                                option == ReportSortOption.highestPriority
                                    ? Icons.priority_high_rounded
                                    : option == ReportSortOption.mostAffected
                                    ? Icons.groups_outlined
                                    : Icons.schedule_rounded,
                                size: 17,
                                color: _sort == option
                                    ? AppColors.teal
                                    : AppColors.muted,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                tr.primary(
                                  option.khmerLabel,
                                  option.englishLabel,
                                ),
                                style: TextStyle(
                                  fontWeight: _sort == option
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: _sort == option
                                      ? AppColors.teal
                                      : AppColors.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: _sort == ReportSortOption.highestPriority
                                ? AppColors.saffronSoft
                                : AppColors.mutedSurface,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.sort_rounded,
                                size: 14,
                                color: _sort == ReportSortOption.highestPriority
                                    ? AppColors.saffronInk
                                    : AppColors.ink,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                tr.primary(
                                  _sort.khmerLabel,
                                  _sort.englishLabel,
                                ),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color:
                                      _sort == ReportSortOption.highestPriority
                                      ? AppColors.saffronInk
                                      : AppColors.ink,
                                ),
                              ),
                              const SizedBox(width: 2),
                              Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 15,
                                color: _sort == ReportSortOption.highestPriority
                                    ? AppColors.saffronInk
                                    : AppColors.muted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                  final allBtn = activeArea.khan != null
                      ? TextButton(
                          key: const Key('news-show-all-districts-btn'),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            repo.setNewsAreaAllPhnomPenh();
                          },
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            minimumSize: const Size(48, 48),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: Text(
                            tr.primary('គ្រប់ខណ្ឌ', 'All'),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.tealDark,
                            ),
                          ),
                        )
                      : null;

                  if (isLargeText) {
                    return Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        summaryText,
                        sortMenu,
                        ?allBtn,
                      ],
                    );
                  }

                  return Row(
                    children: [
                      Expanded(child: summaryText),
                      sortMenu,
                      if (allBtn != null) ...[
                        const SizedBox(width: 4),
                        allBtn,
                      ],
                    ],
                  );
                },
              ),
            ),

            // Animated Feed OR Elevated Empty Fallback (matching AlertsPage)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: AnimatedSwitcher(
                duration: reduceMotion ? Duration.zero : AppMotion.fast,
                switchInCurve: AppMotion.easeOut,
                switchOutCurve: AppMotion.easeOut,
                child: reports.isEmpty
                    ? Container(
                        key: ValueKey(
                          'news-empty-${activeArea.province?.code}-${activeArea.khan?.english}-${activeArea.sangkat?.english}-$_statusFilter-$_selectedCategory',
                        ),
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(22, 26, 22, 24),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: AppColors.border),
                          boxShadow: AppColors.cardShadow,
                        ),
                        child: Column(
                          children: [
                            Container(
                              width: 56,
                              height: 56,
                              decoration: const BoxDecoration(
                                color: AppColors.tealSoft,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.newspaper_rounded,
                                size: 28,
                                color: AppColors.teal,
                              ),
                            ),
                            const SizedBox(height: 12),
                            BilingualText(
                              bilingual: tr,
                              khmer:
                                  'មិនទាន់មានរបាយការណ៍នៅ ${areaLabel.khmer} ទេ',
                              english:
                                  'No reports in ${areaLabel.english} matching this filter',
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              alignment: WrapAlignment.center,
                              children: [
                                if (_statusFilter != _NewsStatusFilter.all ||
                                    _selectedCategory != null)
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(48, 48),
                                    ),
                                    onPressed: () {
                                      HapticFeedback.selectionClick();
                                      setState(() {
                                        _statusFilter = _NewsStatusFilter.all;
                                        _selectedCategory = null;
                                      });
                                    },
                                    icon: const Icon(
                                      Icons.filter_alt_off_outlined,
                                      size: 18,
                                    ),
                                    label: Text(
                                      tr.primary('បង្ហាញទាំងអស់', 'Reset filters'),
                                    ),
                                  ),
                                if (activeArea.sangkat != null)
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(48, 48),
                                    ),
                                    onPressed: () {
                                      HapticFeedback.selectionClick();
                                      repo.setNewsArea(
                                        khan: activeArea.khan,
                                        sangkat: null,
                                      );
                                    },
                                    icon: const Icon(
                                      Icons.layers_outlined,
                                      size: 18,
                                    ),
                                    label: Text(
                                      tr.primary(
                                        'មើលទាំងអស់ក្នុង${activeArea.khan!.khmer}',
                                        'All in ${activeArea.khan!.english}',
                                      ),
                                    ),
                                  )
                                else if (activeArea.khan != null)
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(48, 48),
                                    ),
                                    onPressed: () {
                                      HapticFeedback.selectionClick();
                                      repo.setNewsAreaAllPhnomPenh();
                                    },
                                    icon: const Icon(
                                      Icons.public_rounded,
                                      size: 18,
                                    ),
                                    label: Text(
                                      tr.primary(
                                        'មើលគ្រប់ខណ្ឌ',
                                        'Show all districts',
                                      ),
                                    ),
                                  ),
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(48, 48),
                                  ),
                                  onPressed: () {
                                    HapticFeedback.selectionClick();
                                    Navigator.push<void>(
                                      context,
                                      MaterialPageRoute<void>(
                                        builder: (_) => ReportWizardPage(
                                          initialCategory:
                                              _selectedCategory ??
                                              IssueCategory.pothole,
                                        ),
                                      ),
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.add_a_photo_outlined,
                                    size: 18,
                                  ),
                                  label: Text(
                                    tr.primary('រាយការណ៍បញ្ហា', 'Report issue'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      )
                    : Column(
                        key: ValueKey(
                          'news-list-${activeArea.province?.code}-${activeArea.khan?.english}-${activeArea.sangkat?.english}-$_statusFilter-$_selectedCategory-$_sort',
                        ),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < reports.length; i++) ...[
                            if (i > 0) const SizedBox(height: 12),
                            _AreaNewsReportCard(
                              report: reports[i],
                              tr: tr,
                              showNumericScore:
                                  _sort == ReportSortOption.highestPriority,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                Navigator.push<void>(
                                  context,
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        TrackingPage(reportId: reports[i].id),
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AreaNewsReportCard extends StatelessWidget {
  const _AreaNewsReportCard({
    required this.report,
    required this.tr,
    required this.onTap,
    this.showNumericScore = false,
  });

  final CivicReport report;
  final Bilingual tr;
  final VoidCallback onTap;
  final bool showNumericScore;

  @override
  Widget build(BuildContext context) {
    final stage = report.status.stageNumber;
    final photoAsset = report.status == ReportStatus.resolved
        ? (report.resolvedAfterAssetPath ?? report.photoAssetPath)
        : report.photoAssetPath;

    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.border),
          boxShadow: AppColors.cardShadow,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ReportPhoto(
              category: report.category,
              localPhotoPath: report.localPhotoPath,
              assetPath: photoAsset,
              width: 74,
              height: 74,
              borderRadius: 16,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          tr.primary(report.khmerTitle, report.englishTitle),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (report.isMine) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.tealSoft,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            tr.primary('របស់ខ្ញុំ', 'Mine'),
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: AppColors.tealDark,
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                      ],
                      if (report.syncStatus != SyncStatus.synced) ...[
                        SyncStatusBadge(
                          status: report.syncStatus,
                          bilingual: tr,
                        ),
                        const SizedBox(width: 5),
                      ],
                      PriorityBadge(
                        breakdown: report.priority,
                        bilingual: tr,
                        compact: true,
                      ),
                      if (showNumericScore) ...[
                        const SizedBox(width: 4),
                        Text(
                          report.priority.rawScore.toStringAsFixed(1),
                          style: AppFonts.displayStyle(
                            fontSize: 11,
                            color: AppColors.ink,
                          ).copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    tr.primary(report.khmerLocation, report.englishLocation),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.muted,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          report.hasDescription
                              ? report.description.trim()
                              : tr.primary('គ្មានមតិបន្ថែម', 'No comment'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontStyle: report.hasDescription
                                ? FontStyle.normal
                                : FontStyle.italic,
                            color: report.hasDescription
                                ? AppColors.ink.withValues(alpha: 0.78)
                                : AppColors.muted,
                          ),
                        ),
                      ),
                      if (report.extraCommentCount > 0) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.tealSoft,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.forum_outlined,
                                size: 10.5,
                                color: AppColors.tealDark,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                '+${report.extraCommentCount}',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.tealDark,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      for (var i = 1; i <= 4; i++) ...[
                        Expanded(
                          child: Container(
                            height: 4,
                            decoration: BoxDecoration(
                              color: i <= stage
                                  ? (report.status == ReportStatus.resolved
                                        ? AppColors.success
                                        : (i == stage &&
                                                  report.status ==
                                                      ReportStatus
                                                          .crewDispatched
                                              ? const Color(0xFFB35300)
                                              : AppColors.teal))
                                  : AppColors.inputBorder,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                        if (i < 4) const SizedBox(width: 4),
                      ],
                    ],
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr.primary(
                            report.status.khmerLabel,
                            report.status.englishLabel,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: report.status == ReportStatus.resolved
                                ? AppColors.success
                                : AppColors.teal,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.groups_outlined,
                        size: 13,
                        color: AppColors.muted,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '${report.affectedCitizens}',
                        style: const TextStyle(
                          fontFamily: AppFonts.display,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.muted,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 8),
                      LiveRelativeTimeText(
                        timestamp: report.createdAt,
                        englishFirst: tr.englishFirst,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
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

class _CivicPulseStat extends StatelessWidget {
  const _CivicPulseStat({
    required this.statKey,
    required this.value,
    required this.label,
    required this.color,
    required this.tintColor,
    required this.selected,
    required this.onTap,
  });

  final Key statKey;
  final String value;
  final String label;
  final Color color;
  final Color tintColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: MergeSemantics(
        child: Semantics(
          button: true,
          selected: selected,
          child: InkWell(
            key: statKey,
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : AppMotion.fast,
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              decoration: BoxDecoration(
                color: selected
                    ? tintColor.withValues(alpha: 0.6)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    value,
                    style: AppFonts.displayStyle(
                      fontSize: 17,
                      color: color,
                    ).copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: selected ? AppColors.ink : AppColors.muted,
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

class _NewsStatusPill extends StatelessWidget {
  const _NewsStatusPill({
    required this.pillKey,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Key pillKey;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        key: pillKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? AppColors.ink : AppColors.muted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NewsCategoryPill extends StatelessWidget {
  const _NewsCategoryPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : AppMotion.fast,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: selected ? AppColors.ink : Colors.white,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: selected ? AppColors.ink : AppColors.inputBorder,
                ),
              ),
              child: Text(
                label,
                style: TextStyle(
                  color: selected ? AppColors.paper : AppColors.ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AreaLocationPickerSheet extends StatefulWidget {
  const _AreaLocationPickerSheet({
    required this.repo,
    required this.initialProvince,
    required this.initialKhan,
    required this.initialSangkat,
    required this.homeAreaLabel,
    required this.tr,
    required this.onUseHomeArea,
    required this.onSelectAllCambodia,
    required this.onSelect,
  });

  final ReportRepository repo;
  final ProvinceOption? initialProvince;
  final KhanOption? initialKhan;
  final SangkatOption? initialSangkat;
  final String homeAreaLabel;
  final Bilingual tr;
  final VoidCallback onUseHomeArea;
  final VoidCallback onSelectAllCambodia;
  final void Function(
    ProvinceOption? province,
    KhanOption? khan,
    SangkatOption? sangkat,
  )
  onSelect;

  @override
  State<_AreaLocationPickerSheet> createState() =>
      _AreaLocationPickerSheetState();
}

class _AreaLocationPickerSheetState extends State<_AreaLocationPickerSheet> {
  late ProvinceOption? _selectedProvince = widget.initialProvince;
  late KhanOption? _selectedKhan = widget.initialKhan;
  late SangkatOption? _selectedSangkat = widget.initialSangkat;
  String _provinceQuery = '';

  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    final needle = _provinceQuery.trim().toLowerCase();
    final visibleProvinces = CambodiaLocationCatalog.provinces
        .where((p) {
          if (needle.isEmpty) return true;
          return p.english.toLowerCase().contains(needle) ||
              p.khmer.toLowerCase().contains(needle) ||
              p.aliases.any((a) => a.toLowerCase().contains(needle));
        })
        .toList(growable: false);
    final activeProvince = _selectedProvince;
    final isCapital = activeProvince?.isCapital ?? true;

    final bottomInset = BottomPadding.of(context, minimum: 20);

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.82,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BilingualText(
              bilingual: tr,
              khmer: 'ជ្រើសរើសរាជធានី / ខេត្ត និងតំបន់',
              english: 'Choose Province, District & Commune',
              fontSize: 17,
              isHeader: true,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    button: true,
                    child: InkWell(
                      onTap: widget.onUseHomeArea,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.tealSoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.home_outlined,
                              color: AppColors.teal,
                              size: 16,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                tr.primary('តំបន់ខ្ញុំ', 'My home area'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.tealDark,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    button: true,
                    child: InkWell(
                      key: const Key('picker-all-cambodia-btn'),
                      onTap: widget.onSelectAllCambodia,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.saffronSoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.public_rounded,
                              color: AppColors.saffronInk,
                              size: 16,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                tr.primary(
                                  'ទូទាំងកម្ពុជា (${widget.repo.reports.length})',
                                  'All Cambodia (${widget.repo.reports.length})',
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.saffronInk,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('picker-province-search'),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: tr.primary(
                  'ស្វែងរករាជធានី ឬខេត្ត (២៥)...',
                  'Search all 25 provinces...',
                ),
                prefixIcon: const Icon(Icons.search, size: 18),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _provinceQuery = v),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: Scrollbar(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr.paired(
                          'រាជធានី / ខេត្ត (២៥)',
                          'Capital / Province (25)',
                        ),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final province in visibleProvinces) ...[
                              Builder(
                                builder: (_) {
                                  final count = widget.repo
                                      .reportCountForProvince(province);
                                  final label = count > 0
                                      ? '${tr.primary(province.shortKhmer, province.english)} ($count)'
                                      : tr.primary(
                                          province.shortKhmer,
                                          province.english,
                                        );
                                  return ChoiceChip(
                                    key: Key(
                                      'picker-province-${province.code}',
                                    ),
                                    label: Text(label),
                                    selected:
                                        _selectedProvince?.code ==
                                        province.code,
                                    onSelected: (_) {
                                      HapticFeedback.selectionClick();
                                      setState(() {
                                        _selectedProvince = province;
                                        _selectedKhan = null;
                                        _selectedSangkat = null;
                                      });
                                    },
                                  );
                                },
                              ),
                              const SizedBox(width: 8),
                            ],
                          ],
                        ),
                      ),
                      if (activeProvince != null) ...[
                        const SizedBox(height: 14),
                        Text(
                          isCapital
                              ? tr.paired('ខណ្ឌ', 'Khan')
                              : tr.paired(
                                  'ក្រុង / ស្រុក',
                                  'Municipality / District',
                                ),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              ChoiceChip(
                                key: const Key('picker-all-in-province-btn'),
                                label: Text(
                                  isCapital
                                      ? tr.primary('គ្រប់ខណ្ឌ', 'All Khans')
                                      : tr.primary(
                                          'គ្រប់ស្រុក-ក្រុង',
                                          'All districts',
                                        ),
                                ),
                                selected: _selectedKhan == null,
                                onSelected: (_) {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    _selectedKhan = null;
                                    _selectedSangkat = null;
                                  });
                                },
                              ),
                              const SizedBox(width: 8),
                              for (final khan in activeProvince.districts) ...[
                                ChoiceChip(
                                  label: Text(
                                    '${tr.primary(khan.khmer, khan.english)} (${widget.repo.reportCountForKhan(khan, province: activeProvince)})',
                                  ),
                                  selected:
                                      _selectedKhan?.english == khan.english,
                                  onSelected: (_) {
                                    HapticFeedback.selectionClick();
                                    setState(() {
                                      _selectedKhan = khan;
                                      _selectedSangkat = null;
                                    });
                                  },
                                ),
                                const SizedBox(width: 8),
                              ],
                            ],
                          ),
                        ),
                      ],
                      if (_selectedKhan != null) ...[
                        const SizedBox(height: 14),
                        Text(
                          isCapital
                              ? tr.paired('សង្កាត់', 'Sangkat')
                              : tr.paired('សង្កាត់ / ឃុំ', 'Sangkat / Khum'),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ChoiceChip(
                              label: Text(tr.primary('ទាំងអស់', 'All')),
                              selected: _selectedSangkat == null,
                              onSelected: (_) {
                                HapticFeedback.selectionClick();
                                setState(() => _selectedSangkat = null);
                              },
                            ),
                            for (final sangkat in _selectedKhan!.sangkats)
                              ChoiceChip(
                                label: Text(
                                  tr.primary(sangkat.khmer, sangkat.english),
                                ),
                                selected:
                                    _selectedSangkat?.english ==
                                    sangkat.english,
                                onSelected: (_) {
                                  HapticFeedback.selectionClick();
                                  setState(() => _selectedSangkat = sangkat);
                                },
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 50),
                child: FilledButton(
                  key: const Key('confirm-news-area-btn'),
                  onPressed: () => widget.onSelect(
                    _selectedProvince,
                    _selectedKhan,
                    _selectedSangkat,
                  ),
                  child: Text(
                    tr.paired('បង្ហាញព័ត៌មានតំបន់នេះ', 'Show this area'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
