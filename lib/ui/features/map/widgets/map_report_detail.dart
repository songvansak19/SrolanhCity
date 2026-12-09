import 'package:material_ui/material_ui.dart';

import '../../../../data/services/location_service.dart';
import '../../../../data/services/reverse_geocoding_service.dart';
import '../../../../domain/models/cambodia_locations.dart';
import '../../../../domain/models/report_models.dart';
import '../../../core/l10n.dart';
import '../../../core/report_scope.dart';
import '../../../core/support_action_coordinator.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/bilingual_text.dart';
import '../../../core/widgets/photo_lightbox_page.dart';
import '../../../core/widgets/priority_badge.dart';
import '../../../core/widgets/report_photo.dart';

/// Shared incident detail body used inside both the mobile bottom sheet and
/// the desktop left panel.
class MapReportDetail extends StatefulWidget {
  const MapReportDetail({
    super.key,
    required this.report,
    required this.tr,
    required this.locationService,
    required this.geocodingService,
    required this.onTrack,
    this.onClose,
    this.closeButtonKey,
  });

  final CivicReport report;
  final Bilingual tr;
  final LocationService locationService;
  final ReverseGeocodingService geocodingService;
  final void Function(CivicReport liveReport) onTrack;
  final VoidCallback? onClose;
  final Key? closeButtonKey;

  @override
  State<MapReportDetail> createState() => _MapReportDetailState();
}

class _MapReportDetailState extends State<MapReportDetail> {
  bool _isCheckingSupport = false;
  SupportActionOutcome? _supportOutcome;

  @override
  void didUpdateWidget(covariant MapReportDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.report.id != widget.report.id) {
      _isCheckingSupport = false;
      _supportOutcome = null;
    }
  }

  Future<void> _handleSupport(CivicReport live) async {
    final repo = ReportScope.read(context);
    if (_isCheckingSupport || live.isContributedByCurrentUser) return;
    setState(() {
      _isCheckingSupport = true;
      _supportOutcome = null;
    });
    final outcome = await SupportActionCoordinator.requestSupport(
      context: context,
      repository: repo,
      report: live,
      locationService: widget.locationService,
      geocodingService: widget.geocodingService,
      bilingual: widget.tr,
      onLocationResolved: () {
        if (mounted) {
          setState(() => _isCheckingSupport = false);
        }
      },
    );
    if (!mounted) return;
    setState(() {
      _isCheckingSupport = false;
      _supportOutcome = outcome;
    });
  }

  @override
  Widget build(BuildContext context) {
    final repo = ReportScope.of(context);
    final tr = widget.tr;

    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final live = repo.findById(widget.report.id) ?? widget.report;
        final priority = live.priority;
        final isResolved = live.status == ReportStatus.resolved;
        final sheetAssetPath = isResolved
            ? (live.resolvedAfterAssetPath ?? live.photoAssetPath)
            : live.photoAssetPath;
        final sheetLocalPath = isResolved && live.resolvedAfterAssetPath != null
            ? null
            : live.localPhotoPath;
        final sheetHasPhoto =
            (sheetLocalPath != null && sheetLocalPath.isNotEmpty) ||
            (sheetAssetPath != null && sheetAssetPath.isNotEmpty);
        final alreadyContributed = live.isContributedByCurrentUser;
        final isOwnReport =
            live.createdByCurrentUser ||
            (live.isMine && !live.joinedByCurrentUser);

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  button: sheetHasPhoto,
                  excludeSemantics: sheetHasPhoto,
                  label: sheetHasPhoto
                      ? tr.primary('មើលរូបភាពពេញអេក្រង់', 'View full photo')
                      : tr.primary('គ្មានរូបភាពភ្ជាប់', 'No photo attached'),
                  child: InkWell(
                    onTap: sheetHasPhoto
                        ? () => PhotoLightboxPage.open(
                            context,
                            category: live.category,
                            bilingual: tr,
                            localPhotoPath: sheetLocalPath,
                            assetPath: sheetAssetPath,
                            title: tr.primary(
                              live.khmerTitle,
                              live.englishTitle,
                            ),
                            subtitle: live.id,
                          )
                        : null,
                    borderRadius: BorderRadius.circular(16),
                    child: ReportPhoto(
                      category: live.category,
                      localPhotoPath: sheetLocalPath,
                      assetPath: sheetAssetPath,
                      width: 76,
                      height: 76,
                      borderRadius: 16,
                      bilingual: tr,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            live.id,
                            style: AppFonts.displayStyle(
                              fontSize: 13,
                              color: AppColors.teal,
                            ),
                          ),
                          PriorityBadge(
                            breakdown: priority,
                            bilingual: tr,
                            compact: true,
                          ),
                          if (isResolved)
                            Container(
                              key: const Key('map-sheet-resolved-badge'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.successSoft,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                tr.primary('✓ បានដោះស្រាយ', '✓ Resolved'),
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.success,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      BilingualText(
                        bilingual: tr,
                        khmer: live.khmerTitle,
                        english: live.englishTitle,
                        fontSize: 16,
                        isHeader: true,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tr.primary(live.khmerLocation, live.englishLocation),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.onClose != null)
                  IconButton(
                    key: widget.closeButtonKey,
                    tooltip: tr.primary('បិទ', 'Close'),
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              key: const Key('map-sheet-description'),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.notes_rounded,
                      size: 15,
                      color: AppColors.teal,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          live.hasDescription
                              ? live.description.trim()
                              : tr.primary('គ្មានមតិបន្ថែម', 'No comment'),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            color: live.hasDescription
                                ? AppColors.ink
                                : AppColors.muted,
                            fontStyle: live.hasDescription
                                ? FontStyle.normal
                                : FontStyle.italic,
                          ),
                        ),
                        if (live.extraCommentCount > 0) ...[
                          const SizedBox(height: 5),
                          Container(
                            key: const Key('map-sheet-more-comments-pill'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.tealSoft,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              tr.primary(
                                '+${live.extraCommentCount} មតិផ្សេងទៀត',
                                '+${live.extraCommentCount} more comment(s)',
                              ),
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.tealDark,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                Chip(
                  avatar: const Icon(
                    Icons.groups_outlined,
                    size: 16,
                    color: AppColors.teal,
                  ),
                  label: Text(
                    tr.primary(
                      '${live.affectedCitizens} នាក់រងផលប៉ះពាល់',
                      '${live.affectedCitizens} affected',
                    ),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                Chip(
                  avatar: const Icon(
                    Icons.account_balance_outlined,
                    size: 15,
                    color: AppColors.muted,
                  ),
                  label: Text(
                    tr.primary(live.khmerAgency, live.englishAgency),
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                if (live.provinceCode != CambodiaLocationCatalog.phnomPenhCode)
                  Chip(
                    avatar: const Icon(
                      Icons.public_rounded,
                      size: 15,
                      color: AppColors.teal,
                    ),
                    label: Text(
                      tr.primary(live.khmerProvince, live.englishProvince),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.shield_outlined,
                  size: 14,
                  color: AppColors.ink.withValues(alpha: 0.72),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    tr.primary(
                      'ផែនទីសាធារណៈ · អត្តសញ្ញាណអ្នករាយការណ៍ត្រូវបានលាក់ដោយស្វ័យប្រវត្តិ',
                      'Public map · Reporter identity is anonymized automatically.',
                    ),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.ink.withValues(alpha: 0.72),
                    ),
                  ),
                ),
              ],
            ),
            if (_supportOutcome?.message != null) ...[
              const SizedBox(height: 10),
              Semantics(
                container: true,
                liveRegion: true,
                child: Container(
                  key: const Key('map-support-feedback-banner'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: _supportOutcome!.isError
                        ? AppColors.saffronSoft
                        : AppColors.tealSoft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _supportOutcome!.isError
                          ? AppColors.saffron.withValues(alpha: 0.65)
                          : AppColors.teal.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _supportOutcome!.isError
                            ? Icons.location_off_outlined
                            : Icons.verified_rounded,
                        size: 16,
                        color: _supportOutcome!.isError
                            ? AppColors.saffronInk
                            : AppColors.teal,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _supportOutcome!.message!,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: _supportOutcome!.isError
                                ? AppColors.saffronInk
                                : AppColors.tealDark,
                          ),
                        ),
                      ),
                      if (_supportOutcome!.canOpenLocationSettings)
                        TextButton(
                          onPressed: widget.locationService.openLocationSettings,
                          child: Text(
                            tr.primary('បើក GPS', 'GPS'),
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                if (live.status != ReportStatus.resolved) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('map-support-btn'),
                      onPressed: (alreadyContributed || _isCheckingSupport)
                          ? null
                          : () => _handleSupport(live),
                      icon: _isCheckingSupport
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              alreadyContributed
                                  ? Icons.check
                                  : Icons.thumb_up_alt_outlined,
                              size: 17,
                            ),
                      label: Text(
                        _isCheckingSupport
                            ? tr.primary('កំពុងផ្ទៀងផ្ទាត់...', 'Verifying...')
                            : isOwnReport
                            ? tr.primary('របាយការណ៍របស់អ្នក', 'Your report')
                            : alreadyContributed
                            ? tr.primary('បានគាំទ្រ', 'Supported')
                            : tr.primary('ខ្ញុំក៏ប៉ះពាល់', 'Affects me'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => widget.onTrack(live),
                    icon: const Icon(Icons.route, size: 17),
                    label: Text(
                      tr.primary('តាមដានការជួសជុល', 'Track Repair'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
