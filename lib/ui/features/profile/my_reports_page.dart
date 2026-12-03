import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/repositories/report_repository.dart';
import '../../../domain/models/report_models.dart';
import '../../../domain/services/relative_time_formatter.dart';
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
import '../news/area_news_page.dart';
import '../report/views/report_wizard_page.dart';
import '../tracking/tracking_page.dart';

enum ReportsHubTab { myReports, news }

enum _ReportFilter { all, active, resolved }

class MyReportsPage extends StatefulWidget {
  const MyReportsPage({super.key, this.initialTab = ReportsHubTab.myReports});

  final ReportsHubTab initialTab;

  @override
  State<MyReportsPage> createState() => _MyReportsPageState();
}

class _MyReportsPageState extends State<MyReportsPage> {
  late ReportsHubTab _tab = widget.initialTab;
  _ReportFilter _filter = _ReportFilter.all;
  ReportSortOption _sort = ReportSortOption.newest;

  Future<void> _confirmRemoveReport(
    BuildContext context,
    CivicReport report,
    Bilingual tr,
  ) async {
    final repo = ReportScope.read(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        icon: const Icon(
          Icons.delete_outline_rounded,
          color: AppColors.danger,
          size: 30,
        ),
        title: Text(
          tr.primary(
            'លុបរបាយការណ៍ ${report.id}?',
            'Remove report ${report.id}?',
          ),
        ),
        content: Text(
          tr.primary(
            'របាយការណ៍នេះនឹងត្រូវដកចេញពីប្រព័ន្ធ ហើយឈប់បញ្ជូនទៅអាជ្ញាធរ។',
            'This report will be withdrawn and cancelled from agency routing.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: Text(tr.primary('បោះបង់', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
            ),
            child: Text(tr.primary('លុបរបាយការណ៍', 'Remove')),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;
    HapticFeedback.mediumImpact();
    final result = repo.withdrawUserReport(report.id);
    final message = switch (result) {
      ReportRemoved() => tr.primary(
        'បានលុបរបាយការណ៍ ${report.id} រួចរាល់',
        'Removed report ${report.id}.',
      ),
      RemovalWindowExpired() => tr.primary(
        'ផុតរយៈពេល ១៥ នាទីសម្រាប់ការលុបរបាយការណ៍ហើយ',
        'The 15-minute removal window has expired.',
      ),
      RemovalLockedByAuthority() => tr.primary(
        'អាជ្ញាធរបានចាប់ផ្តើមដំណើរការហើយ — មិនអាចលុបបានទេ',
        'Already under agency review — cannot be removed.',
      ),
      RemovalNotAllowed() => tr.primary(
        'មិនអាចលុបរបាយការណ៍នេះបានទេ',
        'This report cannot be removed.',
      ),
    };
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final repo = ReportScope.of(context);
    final tr = Bilingual(repo.settings.englishFirst);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final topInset = MediaQuery.viewPaddingOf(context).top;
    final bottomInset = BottomPadding.of(context, minimum: 28);
    final allMine = repo.myReports;
    final filtered = switch (_filter) {
      _ReportFilter.all => List<CivicReport>.of(allMine),
      _ReportFilter.active =>
        allMine.where((r) => r.status != ReportStatus.resolved).toList(),
      _ReportFilter.resolved =>
        allMine.where((r) => r.status == ReportStatus.resolved).toList(),
    };
    ReportRepository.sortReportsInPlace(filtered, _sort);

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
                    padding: EdgeInsets.fromLTRB(18, topInset + 8, 18, 6),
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
                            khmer: _tab == ReportsHubTab.myReports
                                ? 'របាយការណ៍របស់ខ្ញុំ'
                                : 'ព័ត៌មានតំបន់',
                            english: _tab == ReportsHubTab.myReports
                                ? 'My reports'
                                : 'Area news',
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            isHeader: true,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Sliding 2-Tab Hub Switcher: My Reports | Area News
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE7EEEC),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.teal.withValues(alpha: 0.55),
                        ),
                      ),
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: AnimatedAlign(
                              alignment: _tab == ReportsHubTab.myReports
                                  ? Alignment.centerLeft
                                  : Alignment.centerRight,
                              duration: reduceMotion
                                  ? Duration.zero
                                  : AppMotion.fast,
                              curve: AppMotion.easeInOut,
                              child: FractionallySizedBox(
                                widthFactor: 0.5,
                                heightFactor: 1.0,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: AppColors.teal,
                                    borderRadius: BorderRadius.circular(13),
                                    boxShadow: [
                                      BoxShadow(
                                        color: AppColors.teal.withValues(
                                          alpha: 0.24,
                                        ),
                                        blurRadius: 8,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Row(
                            children: [
                              Expanded(
                                child: _HubTabButton(
                                  key: const Key('reports-hub-my-reports'),
                                  icon: Icons.assignment_outlined,
                                  label: tr.primary(
                                    'របាយការណ៍ខ្ញុំ (${allMine.length})',
                                    'My Reports (${allMine.length})',
                                  ),
                                  selected: _tab == ReportsHubTab.myReports,
                                  onTap: () {
                                    if (_tab == ReportsHubTab.myReports) return;
                                    HapticFeedback.selectionClick();
                                    setState(
                                      () => _tab = ReportsHubTab.myReports,
                                    );
                                  },
                                ),
                              ),
                              Expanded(
                                child: _HubTabButton(
                                  key: const Key('reports-hub-news'),
                                  icon: Icons.newspaper_outlined,
                                  label: tr.primary(
                                    'ព័ត៌មានតំបន់',
                                    'Area News',
                                  ),
                                  selected: _tab == ReportsHubTab.news,
                                  onTap: () {
                                    if (_tab == ReportsHubTab.news) return;
                                    HapticFeedback.selectionClick();
                                    setState(() => _tab = ReportsHubTab.news);
                                  },
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  if (_tab == ReportsHubTab.news)
                    const Expanded(child: AreaNewsBody())
                  else
                    Expanded(
                      child: RefreshIndicator(
                        color: AppColors.teal,
                        onRefresh: () async {
                          HapticFeedback.selectionClick();
                          if (repo.isOnline) {
                            await repo.refreshFromBackend();
                          } else {
                            await Future<void>.delayed(
                              const Duration(milliseconds: 220),
                            );
                          }
                        },
                        child: Scrollbar(
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: EdgeInsets.only(top: 2, bottom: bottomInset),
                            children: [
                              // Sliding 3-Segment Status Switcher (matching AreaNewsPage & AlertsPage)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                ),
                                child: Container(
                                  key: const Key('my-reports-status-switcher'),
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFE7EEEC),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: AppColors.teal.withValues(
                                        alpha: 0.55,
                                      ),
                                    ),
                                  ),
                                  child: Stack(
                                    children: [
                                      Positioned.fill(
                                        child: AnimatedAlign(
                                          alignment: switch (_filter) {
                                            _ReportFilter.all =>
                                              Alignment.centerLeft,
                                            _ReportFilter.active =>
                                              Alignment.center,
                                            _ReportFilter.resolved =>
                                              Alignment.centerRight,
                                          },
                                          duration: reduceMotion
                                              ? Duration.zero
                                              : AppMotion.fast,
                                          curve: AppMotion.easeInOut,
                                          child: FractionallySizedBox(
                                            widthFactor: 1 / 3,
                                            heightFactor: 1.0,
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                color: AppColors.teal,
                                                borderRadius:
                                                    BorderRadius.circular(13),
                                                boxShadow: [
                                                  BoxShadow(
                                                    color: AppColors.teal
                                                        .withValues(
                                                          alpha: 0.24,
                                                        ),
                                                    blurRadius: 8,
                                                    offset: const Offset(0, 2),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: _MyReportStatusPill(
                                              label: tr.paired(
                                                'ទាំងអស់',
                                                'All',
                                              ),
                                              selected:
                                                  _filter == _ReportFilter.all,
                                              onTap: () {
                                                if (_filter ==
                                                    _ReportFilter.all) {
                                                  return;
                                                }
                                                HapticFeedback.selectionClick();
                                                setState(
                                                  () => _filter =
                                                      _ReportFilter.all,
                                                );
                                              },
                                            ),
                                          ),
                                          Expanded(
                                            child: _MyReportStatusPill(
                                              label: tr.paired(
                                                'កំពុងជួសជុល',
                                                'Active',
                                              ),
                                              selected:
                                                  _filter ==
                                                  _ReportFilter.active,
                                              onTap: () {
                                                if (_filter ==
                                                    _ReportFilter.active) {
                                                  return;
                                                }
                                                HapticFeedback.selectionClick();
                                                setState(
                                                  () => _filter =
                                                      _ReportFilter.active,
                                                );
                                              },
                                            ),
                                          ),
                                          Expanded(
                                            child: _MyReportStatusPill(
                                              label: tr.paired(
                                                'រួចរាល់',
                                                'Done',
                                              ),
                                              selected:
                                                  _filter ==
                                                  _ReportFilter.resolved,
                                              onTap: () {
                                                if (_filter ==
                                                    _ReportFilter.resolved) {
                                                  return;
                                                }
                                                HapticFeedback.selectionClick();
                                                setState(
                                                  () => _filter =
                                                      _ReportFilter.resolved,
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

                              // Compact Result Summary + Sort Menu
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  4,
                                  18,
                                  4,
                                ),
                                child: LayoutBuilder(
                                  builder: (context, _) {
                                    final isLargeText =
                                        MediaQuery.textScalerOf(
                                          context,
                                        ).scale(1.0) >=
                                        1.5;
                                    final summaryText = Text(
                                      tr.primary(
                                        'របាយការណ៍ (${filtered.length})',
                                        '${filtered.length} report(s)',
                                      ),
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.muted,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    );
                                    final sortMenu =
                                        PopupMenuButton<ReportSortOption>(
                                          key: const Key('my-reports-sort-btn'),
                                          initialValue: _sort,
                                          onSelected: (value) {
                                            HapticFeedback.selectionClick();
                                            setState(() => _sort = value);
                                          },
                                          itemBuilder: (_) => [
                                            for (final option
                                                in ReportSortOption.values)
                                              PopupMenuItem<ReportSortOption>(
                                                key: Key(
                                                  'my-reports-sort-${option.name}',
                                                ),
                                                value: option,
                                                child: Row(
                                                  children: [
                                                    Icon(
                                                      option ==
                                                              ReportSortOption
                                                                  .highestPriority
                                                          ? Icons
                                                                .priority_high_rounded
                                                          : option ==
                                                                ReportSortOption
                                                                    .mostAffected
                                                          ? Icons
                                                                .groups_outlined
                                                          : Icons
                                                                .schedule_rounded,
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
                                                        fontWeight:
                                                            _sort == option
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
                                            constraints: const BoxConstraints(
                                              minHeight: 48,
                                            ),
                                            child: Center(
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 7,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color:
                                                      _sort ==
                                                          ReportSortOption
                                                              .highestPriority
                                                      ? AppColors.saffronSoft
                                                      : AppColors.mutedSurface,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        999,
                                                      ),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      Icons.sort_rounded,
                                                      size: 14,
                                                      color:
                                                          _sort ==
                                                              ReportSortOption
                                                                  .highestPriority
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
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color:
                                                            _sort ==
                                                                ReportSortOption
                                                                    .highestPriority
                                                            ? AppColors
                                                                  .saffronInk
                                                            : AppColors.ink,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 2),
                                                    Icon(
                                                      Icons
                                                          .keyboard_arrow_down_rounded,
                                                      size: 15,
                                                      color:
                                                          _sort ==
                                                              ReportSortOption
                                                                  .highestPriority
                                                          ? AppColors.saffronInk
                                                          : AppColors.muted,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        );

                                    if (isLargeText) {
                                      return Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [summaryText, sortMenu],
                                      );
                                    }

                                    return Row(
                                      children: [
                                        Expanded(child: summaryText),
                                        sortMenu,
                                      ],
                                    );
                                  },
                                ),
                              ),

                              // Animated Feed OR Elevated Empty Fallback (matching AreaNewsPage & AlertsPage)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                ),
                                child: AnimatedSwitcher(
                                  duration: reduceMotion
                                      ? Duration.zero
                                      : AppMotion.fast,
                                  switchInCurve: AppMotion.easeOut,
                                  switchOutCurve: AppMotion.easeOut,
                                  child: filtered.isEmpty
                                      ? Container(
                                          key: ValueKey(
                                            'my-reports-empty-$_filter',
                                          ),
                                          width: double.infinity,
                                          padding: const EdgeInsets.fromLTRB(
                                            22,
                                            26,
                                            22,
                                            24,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius: BorderRadius.circular(
                                              24,
                                            ),
                                            border: Border.all(
                                              color: AppColors.border,
                                            ),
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
                                                  Icons.assignment_outlined,
                                                  size: 28,
                                                  color: AppColors.teal,
                                                ),
                                              ),
                                              const SizedBox(height: 12),
                                              BilingualText(
                                                bilingual: tr,
                                                khmer:
                                                    'មិនទាន់មានរបាយការណ៍នៅផ្នែកនេះទេ',
                                                english:
                                                    'No reports in this filter yet',
                                                fontSize: 14.5,
                                                fontWeight: FontWeight.w700,
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.center,
                                                textAlign: TextAlign.center,
                                              ),
                                              const SizedBox(height: 16),
                                              Wrap(
                                                spacing: 10,
                                                runSpacing: 10,
                                                alignment: WrapAlignment.center,
                                                children: [
                                                  if (_filter !=
                                                      _ReportFilter.all)
                                                    OutlinedButton.icon(
                                                      style:
                                                          OutlinedButton.styleFrom(
                                                            minimumSize:
                                                                const Size(
                                                                  48,
                                                                  48,
                                                                ),
                                                          ),
                                                      onPressed: () {
                                                        HapticFeedback.selectionClick();
                                                        setState(
                                                          () => _filter =
                                                              _ReportFilter.all,
                                                        );
                                                      },
                                                      icon: const Icon(
                                                        Icons
                                                            .filter_alt_off_outlined,
                                                        size: 18,
                                                      ),
                                                      label: Text(
                                                        tr.primary(
                                                          'បង្ហាញទាំងអស់',
                                                          'Reset filter',
                                                        ),
                                                      ),
                                                    ),
                                                  FilledButton.icon(
                                                    style: FilledButton.styleFrom(
                                                      minimumSize: const Size(
                                                        48,
                                                        48,
                                                      ),
                                                    ),
                                                    onPressed: () {
                                                      HapticFeedback.selectionClick();
                                                      Navigator.push<void>(
                                                        context,
                                                        MaterialPageRoute<void>(
                                                          builder: (_) =>
                                                              const ReportWizardPage(),
                                                        ),
                                                      );
                                                    },
                                                    icon: const Icon(
                                                      Icons
                                                          .add_a_photo_outlined,
                                                      size: 18,
                                                    ),
                                                    label: Text(
                                                      tr.paired(
                                                        'រាយការណ៍បញ្ហា',
                                                        'Report issue',
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        )
                                      : Column(
                                          key: ValueKey(
                                            'my-reports-list-$_filter-$_sort',
                                          ),
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            for (
                                              var i = 0;
                                              i < filtered.length;
                                              i++
                                            ) ...[
                                              if (i > 0)
                                                const SizedBox(height: 12),
                                              _MyReportCard(
                                                report: filtered[i],
                                                stage: filtered[i]
                                                    .status
                                                    .stageNumber,
                                                tr: tr,
                                                onTap: () {
                                                  HapticFeedback.selectionClick();
                                                  Navigator.push<void>(
                                                    context,
                                                    MaterialPageRoute<void>(
                                                      builder: (_) =>
                                                          TrackingPage(
                                                            reportId:
                                                                filtered[i].id,
                                                          ),
                                                    ),
                                                  );
                                                },
                                                onRemove: () =>
                                                    _confirmRemoveReport(
                                                      context,
                                                      filtered[i],
                                                      tr,
                                                    ),
                                              ),
                                            ],
                                          ],
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MyReportCard extends StatelessWidget {
  const _MyReportCard({
    required this.report,
    required this.stage,
    required this.tr,
    required this.onTap,
    required this.onRemove,
  });

  final CivicReport report;
  final int stage;
  final Bilingual tr;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return LiveWithdrawalCountdown(
      report: report,
      builder: (context, canWithdraw, remaining) {
        return Semantics(
          button: true,
          container: true,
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
            child: Column(
              children: [
                Row(
                  children: [
                    Hero(
                      tag: 'report-photo-${report.id}',
                      child: ReportPhoto(
                        category: report.category,
                        localPhotoPath: report.localPhotoPath,
                        assetPath: report.status == ReportStatus.resolved
                            ? (report.resolvedAfterAssetPath ??
                                  report.photoAssetPath)
                            : report.photoAssetPath,
                        width: 68,
                        height: 68,
                        borderRadius: 16,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr.primary(
                              report.khmerTitle,
                              report.englishTitle,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              color: AppColors.ink,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (report.syncStatus != SyncStatus.synced)
                                SyncStatusBadge(
                                  status: report.syncStatus,
                                  bilingual: tr,
                                ),
                              PriorityBadge(
                                breakdown: report.priority,
                                bilingual: tr,
                                compact: true,
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${report.id} · ${tr.primary(report.khmerLocation, report.englishLocation)}',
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
                                      : tr.primary(
                                          'គ្មានមតិបន្ថែម',
                                          'No comment',
                                        ),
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
                          const SizedBox(height: 7),
                          Semantics(
                            label: tr.primary(
                              'ដំណាក់កាល $stage នៃ 4៖ ${tr.statusPrimary(report.status)}',
                              'Stage $stage of 4: ${tr.statusPrimary(report.status)}',
                            ),
                            child: Row(
                              children: [
                                for (var i = 1; i <= 4; i++) ...[
                                  Expanded(
                                    child: Container(
                                      height: 4.5,
                                      decoration: BoxDecoration(
                                        color: i <= stage
                                            ? (report.status ==
                                                      ReportStatus.resolved
                                                  ? AppColors.success
                                                  : (i == stage &&
                                                            report.status ==
                                                                ReportStatus
                                                                    .crewDispatched
                                                        ? const Color(0xFFB35300)
                                                        : AppColors.teal))
                                            : AppColors.inputBorder,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (i < 4) const SizedBox(width: 4),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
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
                                    color:
                                        report.status == ReportStatus.resolved
                                        ? AppColors.success
                                        : AppColors.teal,
                                  ),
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
                    const Icon(Icons.chevron_right, color: AppColors.muted),
                  ],
                ),
                if (canWithdraw) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.dangerSoft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.timer_outlined,
                          size: 15,
                          color: AppColors.danger,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            tr.primary(
                              'អាចលុបបានក្នុង ${RelativeTimeFormatter.formatCompactRemaining(remaining, englishFirst: false)}',
                              'Removable for ${RelativeTimeFormatter.formatCompactRemaining(remaining, englishFirst: true)}',
                            ),
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.danger,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          key: Key('remove-report-${report.id}'),
                          onPressed: onRemove,
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.danger,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            minimumSize: const Size(48, 48),
                          ),
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 16,
                          ),
                          label: Text(
                            tr.primary('លុប', 'Remove'),
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        );
      },
    );
  }
}

class _HubTabButton extends StatelessWidget {
  const _HubTabButton({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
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
        borderRadius: BorderRadius.circular(13),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: selected
                      ? Colors.white
                      : AppColors.ink.withValues(alpha: 0.78),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: selected
                          ? Colors.white
                          : AppColors.ink.withValues(alpha: 0.78),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MyReportStatusPill extends StatelessWidget {
  const _MyReportStatusPill({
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
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected
                      ? Colors.white
                      : AppColors.ink.withValues(alpha: 0.78),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
