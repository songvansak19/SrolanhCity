import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/models/cambodia_locations.dart';
import '../../../domain/models/report_models.dart';
import '../../core/l10n.dart';
import '../../core/report_scope.dart';
import '../../core/theme.dart';
import '../../core/widgets/atmospheric_top_backdrop.dart';
import '../../core/widgets/bilingual_text.dart';
import '../../core/widgets/bottom_padding.dart';
import '../../core/widgets/user_avatar.dart';
import '../auth/auth_page.dart';
import '../help/help_center_page.dart';
import '../news/area_news_page.dart';
import '../staff/staff_console_page.dart';
import '../welcome/welcome_page.dart';
import 'edit_profile_page.dart';
import 'my_reports_page.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key, this.scrollController});

  final ScrollController? scrollController;

  void _showPrivacyDialog(BuildContext context, Bilingual tr) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(
          Icons.shield_outlined,
          color: AppColors.teal,
          size: 32,
        ),
        title: Text(tr.primary('ឯកជនភាព និងសុវត្ថិភាព', 'Privacy-by-Design')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _PrivacyPoint(
                icon: Icons.public_off_outlined,
                text: tr.primary(
                  'ផែនទីសាធារណៈមិនបង្ហាញឈ្មោះ លេខទូរស័ព្ទ ឬលេខសម្គាល់អ្នករាយការណ៍ឡើយ។',
                  'Public map pins never expose reporter name, phone, or user ID.',
                ),
              ),
              const SizedBox(height: 8),
              _PrivacyPoint(
                icon: Icons.photo_filter_outlined,
                text: tr.primary(
                  'ទិន្នន័យ EXIF ក្នុងរូបថតត្រូវបានលុបចេញដោយស្វ័យប្រវត្តិមុនពេលរក្សាទុក។',
                  'Camera EXIF metadata is stripped automatically on upload.',
                ),
              ),
              const SizedBox(height: 8),
              _PrivacyPoint(
                icon: Icons.lock_outline,
                text: tr.primary(
                  'ព័ត៌មានគណនីត្រូវបានអ៊ិនគ្រីប TLS ទាំងពេលបញ្ជូន និងពេលរក្សាទុក។',
                  'Phone numbers and credentials are encrypted in transit (TLS) and at rest.',
                ),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr.primary('យល់ព្រម', 'Got it')),
          ),
        ],
      ),
    );
  }

  void _openHelpCenter(BuildContext context) {
    HapticFeedback.selectionClick();
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(builder: (_) => const HelpCenterPage()),
    );
  }

  void _openEditProfile(BuildContext context) {
    HapticFeedback.selectionClick();
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(builder: (_) => const EditProfilePage()),
    );
  }

  void _openAuthPage(
    BuildContext context, {
    AuthAudience audience = AuthAudience.citizen,
  }) {
    HapticFeedback.selectionClick();
    Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => AuthPage(
          initialAudience: audience,
          returnOnSuccess: true,
        ),
      ),
    );
  }

  void _openStaffConsole(BuildContext context) {
    HapticFeedback.selectionClick();
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(builder: (_) => const StaffConsolePage()),
    );
  }

  Future<void> _confirmSignOut(BuildContext context, Bilingual tr) async {
    HapticFeedback.selectionClick();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        icon: const Icon(
          Icons.logout_rounded,
          color: AppColors.danger,
          size: 30,
        ),
        title: Text(tr.primary('ចាកចេញពីគណនី?', 'Sign out of account?')),
        content: Text(
          tr.primary(
            'អ្នកអាចចូលគណនីម្តងទៀតគ្រប់ពេលដើម្បីមើលរបាយការណ៍ដែលបានរក្សាទុក។',
            'You can sign back in anytime to access your saved civic reports.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: Text(tr.primary('បោះបង់', 'Cancel')),
          ),
          FilledButton(
            key: const Key('confirm-sign-out-btn'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: Text(tr.primary('ចាកចេញ', 'Sign Out')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final repo = ReportScope.read(context);
    await repo.signOut();
    if (!context.mounted) return;
    Navigator.pushAndRemoveUntil<void>(
      context,
      MaterialPageRoute<void>(builder: (_) => const WelcomePage()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = ReportScope.of(context);
    final settings = repo.settings;
    final profile = repo.profile;
    final tr = Bilingual(settings.englishFirst);
    final topInset = MediaQuery.viewPaddingOf(context).top;
    final bottomInset = BottomPadding.of(context, minimum: 28);
    final hasCustomName =
        profile.realDisplayName(englishFirst: settings.englishFirst) != null;
    final isSignedIn = repo.isSignedIn;
    final isMember = isSignedIn || hasCustomName || profile.hasHomeArea;
    final statusLabel = switch (repo.authRole) {
      UserRole.ministryAdmin => tr.primary(
        'អ្នកគ្រប់គ្រងក្រសួង',
        'Ministry Admin',
      ),
      UserRole.agencyStaff => repo.authAgencyCode != null
          ? '${tr.primary('មន្ត្រីស្ថាប័ន', 'Agency Staff')} · ${repo.authAgencyCode}'
          : tr.primary('មន្ត្រីស្ថាប័ន', 'Agency Staff'),
      UserRole.citizen => tr.primary(
        'ពលរដ្ឋបានផ្ទៀងផ្ទាត់',
        'Verified Citizen',
      ),
      UserRole.guest =>
        isMember
            ? tr.primary('ពលរដ្ឋសកម្ម', 'Civic Member')
            : tr.primary('គណនីភ្ញៀវ', 'Guest account'),
    };
    final contactTag = profile.maskedPhone.isNotEmpty
        ? profile.maskedPhone
        : profile.email.trim();
    final area = repo.resolvedNewsArea;
    final areaLabel = CambodiaLocationCatalog.formatSelection(
      province: area.province,
      khan: area.khan,
      sangkat: area.sangkat,
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        const Positioned.fill(
          child: AtmosphericTopBackdrop(showSaffronBloom: false),
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Scrollbar(
              controller: scrollController,
              child: ListView(
                controller: scrollController,
                padding: EdgeInsets.fromLTRB(
                  20,
                  topInset + 14,
                  20,
                  bottomInset,
                ),
                children: [
                  // Top Header Row: Account Title + Citizen Status Pill
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      BilingualText(
                        bilingual: tr,
                        khmer: 'គណនី',
                        english: 'Account',
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                        isHeader: true,
                      ),
                      Container(
                        key: const Key('profile-status-badge'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: isMember
                              ? AppColors.tealSoft
                              : Colors.white.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: isMember
                                ? AppColors.teal.withValues(alpha: 0.28)
                                : AppColors.border,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isMember
                                  ? Icons.verified_user_outlined
                                  : Icons.person_outline_rounded,
                              size: 14,
                              color: isMember
                                  ? AppColors.tealDark
                                  : AppColors.ink,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                statusLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: isMember
                                      ? AppColors.tealDark
                                      : AppColors.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Framed Avatar matching EditProfilePage
                  Center(
                    child: Semantics(
                      button: true,
                      excludeSemantics: true,
                      label: tr.primary('កែប្រែព័ត៌មានគណនី', 'Edit profile'),
                      child: InkWell(
                        onTap: () => _openEditProfile(context),
                        customBorder: const CircleBorder(),
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: AppColors.cardShadow,
                          ),
                          child: UserAvatar(
                            profile: profile,
                            radius: 44,
                            showEditBadge: true,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  Center(
                    child: BilingualText(
                      bilingual: tr,
                      khmer: profile.khmerName,
                      english: contactTag.isEmpty
                          ? profile.englishName
                          : '${profile.englishName} · $contactTag',
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: profile.hasHomeArea
                            ? AppColors.tealSoft
                            : Colors.white.withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: profile.hasHomeArea
                              ? AppColors.teal.withValues(alpha: 0.2)
                              : AppColors.border,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            size: 13.5,
                            color: profile.hasHomeArea
                                ? AppColors.teal
                                : AppColors.muted,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              profile.hasHomeArea
                                  ? tr.primary(
                                      profile.khmerHomeArea,
                                      profile.englishHomeArea,
                                    )
                                  : tr.primary(
                                      'មិនទាន់កំណត់តំបន់រស់នៅ',
                                      'Home area not set',
                                    ),
                              key: profile.hasHomeArea
                                  ? null
                                  : const Key('profile-empty-area-hint'),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: profile.hasHomeArea
                                    ? AppColors.tealDark
                                    : AppColors.muted,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                fontStyle: profile.hasHomeArea
                                    ? FontStyle.normal
                                    : FontStyle.italic,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),

                    // Unified Floating Citizen Impact Card
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: AppColors.border),
                        boxShadow: AppColors.cardShadow,
                      ),
                      child: IntrinsicHeight(
                        child: Row(
                          children: [
                            _ImpactMetricColumn(
                              icon: Icons.assignment_outlined,
                              value: '${repo.myReports.length}',
                              label: tr.primary(
                                'របាយការណ៍ខ្ញុំ',
                                'My reports',
                              ),
                              color: AppColors.teal,
                              badgeColor: AppColors.tealSoft,
                            ),
                            const VerticalDivider(
                              width: 1,
                              thickness: 1,
                              indent: 6,
                              endIndent: 6,
                              color: AppColors.border,
                            ),
                            _ImpactMetricColumn(
                              icon: Icons.groups_outlined,
                              value: '${repo.totalCitizensHelped}',
                              label: tr.primary(
                                'អ្នករងផលប៉ះពាល់',
                                'Citizens helped',
                              ),
                              color: const Color(0xFFB35300),
                              badgeColor: AppColors.saffronSoft,
                            ),
                            const VerticalDivider(
                              width: 1,
                              thickness: 1,
                              indent: 6,
                              endIndent: 6,
                              color: AppColors.border,
                            ),
                            _ImpactMetricColumn(
                              icon: Icons.verified_outlined,
                              value: '${repo.myResolvedCount}',
                              label: tr.primary(
                                'ជួសជុលរួច',
                                'Verified fixes',
                              ),
                              color: AppColors.success,
                              badgeColor: AppColors.successSoft,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),

                    // Section 1: My Activity
                    _SectionHeader(
                      title: tr.paired('សកម្មភាពរបស់ខ្ញុំ', 'My Activity'),
                    ),
                    const SizedBox(height: 8),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          ListTile(
                            minVerticalPadding: 10,
                            leading: const _RowIconBadge(
                              icon: Icons.description_outlined,
                              color: AppColors.teal,
                              backgroundColor: AppColors.tealSoft,
                            ),
                            title: Text(
                              tr.primary('របាយការណ៍របស់ខ្ញុំ', 'My Reports'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14.5,
                              ),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.tealSoft,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '${repo.myReports.length}',
                                    style: AppFonts.displayStyle(
                                      fontSize: 12,
                                      color: AppColors.tealDark,
                                    ).copyWith(
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(
                                  Icons.chevron_right,
                                  color: AppColors.muted,
                                ),
                              ],
                            ),
                            onTap: () => Navigator.push<void>(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => const MyReportsPage(),
                              ),
                            ),
                          ),
                          const Divider(height: 1, color: AppColors.border),
                          ListTile(
                            minVerticalPadding: 10,
                            leading: const _RowIconBadge(
                              icon: Icons.newspaper_outlined,
                              color: AppColors.teal,
                              backgroundColor: AppColors.tealSoft,
                            ),
                            title: Text(
                              tr.primary('ព័ត៌មានតំបន់', 'Area News'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14.5,
                              ),
                            ),
                            subtitle: Text(
                              tr.primary(areaLabel.khmer, areaLabel.english),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: const Icon(
                              Icons.chevron_right,
                              color: AppColors.muted,
                            ),
                            onTap: () => Navigator.push<void>(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => const AreaNewsPage(),
                              ),
                            ),
                          ),
                          const Divider(height: 1, color: AppColors.border),
                          ListTile(
                            key: const Key('edit-profile-btn'),
                            minVerticalPadding: 10,
                            leading: const _RowIconBadge(
                              icon: Icons.person_outline_rounded,
                              color: AppColors.teal,
                              backgroundColor: AppColors.tealSoft,
                            ),
                            title: Text(
                              tr.primary(
                                'ព័ត៌មានផ្ទាល់ខ្លួន',
                                'Personal Information',
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14.5,
                              ),
                            ),
                            subtitle: Text(
                              tr.primary(
                                'ឈ្មោះ លេខទូរស័ព្ទ និងតំបន់រស់នៅ',
                                'Name, phone number & home district',
                              ),
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.tealSoft,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    tr.primary('កែប្រែ', 'Edit'),
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.tealDark,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(
                                  Icons.chevron_right,
                                  color: AppColors.muted,
                                ),
                              ],
                            ),
                            onTap: () => _openEditProfile(context),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Account & Access (Sign In / Upgrade / Staff Console / Sign Out)
                    _SectionHeader(
                      title: tr.paired(
                        'គណនី និងការចូលប្រើប្រាស់',
                        'Account & Access',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Card(
                      key: const Key('profile-account-access-card'),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          if (!isSignedIn) ...[
                            ListTile(
                              key: const Key('profile-sign-in-btn'),
                              minVerticalPadding: 10,
                              leading: const _RowIconBadge(
                                icon: Icons.login_rounded,
                                color: AppColors.teal,
                                backgroundColor: AppColors.tealSoft,
                              ),
                              title: Text(
                                tr.primary(
                                  'ចូល ឬ បង្កើតគណនី',
                                  'Sign In or Create Account',
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14.5,
                                ),
                              ),
                              subtitle: Text(
                                tr.primary(
                                  'រក្សាទុករបាយការណ៍របស់អ្នកឆ្លងឧបករណ៍',
                                  'Back up your reports across devices',
                                ),
                                style: const TextStyle(fontSize: 12),
                              ),
                              trailing: const Icon(
                                Icons.chevron_right,
                                color: AppColors.muted,
                              ),
                              onTap: () => _openAuthPage(context),
                            ),
                            const Divider(height: 1, color: AppColors.border),
                            ListTile(
                              key: const Key('profile-staff-login-btn'),
                              minVerticalPadding: 10,
                              leading: const _RowIconBadge(
                                icon: Icons.admin_panel_settings_outlined,
                                color: Color(0xFFB35300),
                                backgroundColor: AppColors.saffronSoft,
                              ),
                              title: Text(
                                tr.primary(
                                  'ចូលផ្ទាំងមន្ត្រីអាជ្ញាធរ',
                                  'Authority Staff Sign-In',
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14.5,
                                ),
                              ),
                              subtitle: Text(
                                tr.primary(
                                  'សម្រាប់មន្ត្រីស្ថាប័ន និងក្រសួង',
                                  'Official portal for agency & ministry staff',
                                ),
                                style: const TextStyle(fontSize: 12),
                              ),
                              trailing: const Icon(
                                Icons.chevron_right,
                                color: AppColors.muted,
                              ),
                              onTap: () => _openAuthPage(
                                context,
                                audience: AuthAudience.authority,
                              ),
                            ),
                          ] else ...[
                            if (repo.isAuthority) ...[
                              ListTile(
                                key: const Key(
                                  'profile-open-staff-console-tile',
                                ),
                                minVerticalPadding: 10,
                                leading: const _RowIconBadge(
                                  icon: Icons.fact_check_outlined,
                                  color: AppColors.teal,
                                  backgroundColor: AppColors.tealSoft,
                                ),
                                title: Text(
                                  tr.primary(
                                    'ផ្ទាំងផ្ទៀងផ្ទាត់បុគ្គលិក',
                                    'Staff Review Console',
                                  ),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14.5,
                                  ),
                                ),
                                subtitle: Text(
                                  tr.primary(
                                    'ពិនិត្យជួររបាយការណ៍ និងចាត់ក្រុមជួសជុល',
                                    'Verify priority queue & dispatch crews',
                                  ),
                                  style: const TextStyle(fontSize: 12),
                                ),
                                trailing: const Icon(
                                  Icons.chevron_right,
                                  color: AppColors.muted,
                                ),
                                onTap: () => _openStaffConsole(context),
                              ),
                              const Divider(height: 1, color: AppColors.border),
                            ],
                            ListTile(
                              key: const Key('profile-sign-out-btn'),
                              minVerticalPadding: 10,
                              leading: const _RowIconBadge(
                                icon: Icons.logout_rounded,
                                color: AppColors.danger,
                                backgroundColor: AppColors.dangerSoft,
                              ),
                              title: Text(
                                tr.primary('ចាកចេញពីគណនី', 'Sign Out'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14.5,
                                  color: AppColors.danger,
                                ),
                              ),
                              subtitle: Text(
                                contactTag.isEmpty
                                    ? statusLabel
                                    : '$statusLabel · $contactTag',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12),
                              ),
                              trailing: const Icon(
                                Icons.chevron_right,
                                color: AppColors.muted,
                              ),
                              onTap: () => _confirmSignOut(context, tr),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Section 2: App Preferences
                    _SectionHeader(
                      title: tr.paired(
                        'ការកំណត់កម្មវិធី',
                        'App Preferences',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          SwitchListTile(
                            value: settings.englishFirst,
                            onChanged: (value) {
                              HapticFeedback.selectionClick();
                              repo.updateSettings(
                                settings.copyWith(englishFirst: value),
                              );
                            },
                            secondary: const _RowIconBadge(
                              icon: Icons.language,
                              color: AppColors.teal,
                              backgroundColor: AppColors.tealSoft,
                            ),
                            title: Text(
                              tr.primary(
                                'ប្រើភាសាអង់គ្លេសជាមុន',
                                'Use English First',
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14.5,
                              ),
                            ),
                            subtitle: Text(
                              tr.primary(
                                'ប្តូរភាសាចម្បងនៃកម្មវិធីភ្លាមៗ',
                                'Switches primary app language immediately',
                              ),
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          const Divider(height: 1, color: AppColors.border),
                          SwitchListTile(
                            value: settings.notificationsEnabled,
                            onChanged: (value) {
                              HapticFeedback.selectionClick();
                              repo.updateSettings(
                                settings.copyWith(notificationsEnabled: value),
                              );
                            },
                            secondary: const _RowIconBadge(
                              icon: Icons.notifications_outlined,
                              color: AppColors.teal,
                              backgroundColor: AppColors.tealSoft,
                            ),
                            title: Text(
                              tr.primary('ការជូនដំណឹង', 'Repair Notifications'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14.5,
                              ),
                            ),
                          ),
                          const Divider(height: 1, color: AppColors.border),
                          SwitchListTile(
                            value: settings.anonymousByDefault,
                            onChanged: (value) {
                              HapticFeedback.selectionClick();
                              repo.updateSettings(
                                settings.copyWith(anonymousByDefault: value),
                              );
                            },
                            secondary: const _RowIconBadge(
                              icon: Icons.visibility_off_outlined,
                              color: AppColors.teal,
                              backgroundColor: AppColors.tealSoft,
                            ),
                            title: Text(
                              tr.primary(
                                'របាយការណ៍អនាមិកជាលំនាំដើម',
                                'Anonymous Mode by Default',
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14.5,
                              ),
                            ),
                          ),
                          const Divider(height: 1, color: AppColors.border),
                          SwitchListTile(
                            key: const Key('assistant-bubble-toggle'),
                            value: settings.assistantBubbleEnabled,
                            onChanged: (value) {
                              HapticFeedback.selectionClick();
                              repo.updateSettings(
                                settings.copyWith(
                                  assistantBubbleEnabled: value,
                                ),
                              );
                            },
                            secondary: const _RowIconBadge(
                              icon: Icons.support_agent_rounded,
                              color: AppColors.teal,
                              backgroundColor: AppColors.tealSoft,
                            ),
                            title: Text(
                              tr.primary(
                                'បង្ហាញប៊ូតុងជំនួយការ AI',
                                'Show AI Assistant bubble',
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14.5,
                              ),
                            ),
                            subtitle: Text(
                              tr.primary(
                                'អូសដើម្បីផ្លាស់ទី · សង្កត់ឲ្យយូរដើម្បីលាក់',
                                'Drag to move · long-press to hide',
                              ),
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Section 3: Privacy & Support
                    _SectionHeader(
                      title: tr.paired(
                        'ឯកជនភាព និងជំនួយ',
                        'Privacy & Support',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          ListTile(
                            minVerticalPadding: 10,
                            leading: const _RowIconBadge(
                              icon: Icons.privacy_tip_outlined,
                              color: AppColors.teal,
                              backgroundColor: AppColors.tealSoft,
                            ),
                            title: Text(
                              tr.primary(
                                'ឯកជនភាព និងសុវត្ថិភាព',
                                'Privacy & Security',
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14.5,
                              ),
                            ),
                            trailing: const Icon(
                              Icons.chevron_right,
                              color: AppColors.muted,
                            ),
                            onTap: () => _showPrivacyDialog(context, tr),
                          ),
                          const Divider(height: 1, color: AppColors.border),
                          ListTile(
                            key: const Key('open-help-center-tile'),
                            minVerticalPadding: 10,
                            leading: const _RowIconBadge(
                              icon: Icons.emergency_outlined,
                              color: Color(0xFFB35300),
                              backgroundColor: AppColors.saffronSoft,
                            ),
                            title: Text(
                              tr.primary(
                                'មជ្ឈមណ្ឌលជំនួយ និង 1190',
                                'Help Center & Hotline 1190',
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14.5,
                              ),
                            ),
                            subtitle: Text(
                              tr.primary(
                                'ជំនួយការ AI · សំណួរញឹកញាប់ · 1190 / 1298',
                                'AI Assistant · FAQs · Hotlines 1190 / 1298',
                              ),
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: const Icon(
                              Icons.chevron_right,
                              color: AppColors.muted,
                            ),
                            onTap: () => _openHelpCenter(context),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Text(
          title,
          style: const TextStyle(
            color: AppColors.ink,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _RowIconBadge extends StatelessWidget {
  const _RowIconBadge({
    required this.icon,
    required this.color,
    required this.backgroundColor,
  });

  final IconData icon;
  final Color color;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(icon, size: 19, color: color),
    );
  }
}

class _ImpactMetricColumn extends StatelessWidget {
  const _ImpactMetricColumn({
    required this.icon,
    required this.value,
    required this.label,
    required this.color,
    required this.badgeColor,
  });

  final IconData icon;
  final String value;
  final String label;
  final Color color;
  final Color badgeColor;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: MergeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: badgeColor,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 15, color: color),
              ),
              const SizedBox(height: 6),
              Text(
                value,
                style: AppFonts.displayStyle(
                  fontSize: 19,
                  color: color,
                ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 10.8,
                  fontWeight: FontWeight.w600,
                  color: AppColors.muted,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrivacyPoint extends StatelessWidget {
  const _PrivacyPoint({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AppColors.teal),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
      ],
    );
  }
}
