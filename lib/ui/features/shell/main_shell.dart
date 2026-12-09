import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/models/report_models.dart';
import '../../core/l10n.dart';
import '../../core/report_scope.dart';
import '../../core/theme.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/offline_sync_banner.dart';
import '../../core/widgets/user_avatar.dart';
import '../alerts/alerts_page.dart';
import '../home/home_page.dart';
import '../map/map_page.dart';
import '../profile/profile_page.dart';
import '../report/views/report_wizard_page.dart';

const double _wideLayoutBreakpoint = 600.0;

class MainShell extends StatefulWidget {
  const MainShell({super.key, this.initialIndex = 0});

  final int initialIndex;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  late int _index = widget.initialIndex;
  late final Set<int> _visitedTabs = {widget.initialIndex};
  final ScrollController _homeScrollController = ScrollController();
  final ScrollController _alertsScrollController = ScrollController();
  final ScrollController _profileScrollController = ScrollController();

  @override
  void dispose() {
    _homeScrollController.dispose();
    _alertsScrollController.dispose();
    _profileScrollController.dispose();
    super.dispose();
  }

  void _scrollActiveTabToTop(int index) {
    final controller = switch (index) {
      0 => _homeScrollController,
      2 => _alertsScrollController,
      3 => _profileScrollController,
      _ => null,
    };
    if (controller == null || !controller.hasClients || controller.offset <= 0) {
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.jumpTo(0);
    } else {
      controller.animateTo(
        0,
        duration: AppMotion.standard,
        curve: AppMotion.easeOut,
      );
    }
  }

  void _selectTab(int value) {
    HapticFeedback.selectionClick();
    if (_index == value) {
      _scrollActiveTabToTop(value);
      return;
    }
    setState(() {
      _index = value;
      _visitedTabs.add(value);
    });
  }

  Future<void> _openReport({
    IssueCategory initialCategory = IssueCategory.pothole,
    ReportDraft? draft,
  }) async {
    HapticFeedback.mediumImpact();
    await Navigator.of(context).push<void>(
      SrolanhSlideUpRoute<void>(
        builder: (_) => ReportWizardPage(
          initialCategory: draft?.category ?? initialCategory,
          initialDraft: draft,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = ReportScope.of(context);
    final tr = Bilingual(repo.settings.englishFirst);
    final unreadCount = repo.unreadAlertCount;

    final pages = [
      HomePage(
        scrollController: _homeScrollController,
        onReport: () => _openReport(),
        onOpenMap: () => _selectTab(1),
      ),
      if (_visitedTabs.contains(1))
        MapPage(onBack: () => _selectTab(0))
      else
        const SizedBox.shrink(),
      AlertsPage(scrollController: _alertsScrollController),
      ProfilePage(scrollController: _profileScrollController),
    ];

    Widget alertsIcon(bool selected) {
      final icon = Icon(
        selected ? Icons.notifications : Icons.notifications_outlined,
      );
      if (unreadCount <= 0) return icon;
      return Badge.count(
        count: unreadCount,
        backgroundColor: AppColors.saffron,
        textColor: AppColors.saffronInk,
        child: icon,
      );
    }

    final showBanner = OfflineSyncBanner.shouldShow(context);
    final statusBarStyle = !repo.isOnline
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark;

    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    Widget buildBodyStack() {
      return Column(
        children: [
          OfflineSyncBanner(
            onResumeDraft: (draft) => _openReport(draft: draft),
          ),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: showBanner,
              child: IndexedStack(
                index: _index,
                children: [
                  for (var i = 0; i < pages.length; i++)
                    AnimatedOpacity(
                      opacity: _index == i ? 1.0 : 0.0,
                      duration: reduceMotion ? Duration.zero : AppMotion.fast,
                      curve: AppMotion.easeOut,
                      child: pages[i],
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= kDesktopWebBreakpoint;
        final isWide = constraints.maxWidth > _wideLayoutBreakpoint;

        if (isDesktop) {
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: statusBarStyle,
            child: Scaffold(
              body: Row(
                children: [
                  _DesktopWebSidebar(
                    selectedIndex: _index,
                    unreadCount: unreadCount,
                    tr: tr,
                    profile: repo.profile,
                    onSelectTab: _selectTab,
                    onTapReport: () => _openReport(),
                    onToggleLanguage: () {
                      HapticFeedback.selectionClick();
                      repo.updateSettings(
                        repo.settings.copyWith(
                          englishFirst: !repo.settings.englishFirst,
                        ),
                      );
                    },
                  ),
                  const VerticalDivider(width: 1, color: AppColors.border),
                  Expanded(child: buildBodyStack()),
                ],
              ),
            ),
          );
        }

        if (isWide) {
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: statusBarStyle,
            child: Scaffold(
              body: Row(
                children: [
                  NavigationRail(
                    selectedIndex: _index,
                    onDestinationSelected: _selectTab,
                    backgroundColor: Colors.white,
                    labelType: NavigationRailLabelType.all,
                    indicatorColor: AppColors.tealSoft,
                    leading: Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 16),
                      child: FloatingActionButton.small(
                        heroTag: 'rail-report',
                        backgroundColor: AppColors.teal,
                        foregroundColor: Colors.white,
                        tooltip: tr.primary('រាយការណ៍ថ្មី', 'New Report'),
                        onPressed: () => _openReport(),
                        child: const Icon(Icons.camera_alt_rounded),
                      ),
                    ),
                    destinations: [
                      NavigationRailDestination(
                        icon: const Icon(Icons.home_outlined),
                        selectedIcon: const Icon(
                          Icons.home,
                          color: AppColors.teal,
                        ),
                        label: Text(tr.primary('ទំព័រដើម', 'Home')),
                      ),
                      NavigationRailDestination(
                        icon: const Icon(Icons.map_outlined),
                        selectedIcon: const Icon(
                          Icons.map,
                          color: AppColors.teal,
                        ),
                        label: Text(tr.primary('ផែនទី', 'Map')),
                      ),
                      NavigationRailDestination(
                        icon: alertsIcon(false),
                        selectedIcon: alertsIcon(true),
                        label: Text(tr.primary('ដំណឹង', 'Alerts')),
                      ),
                      NavigationRailDestination(
                        icon: const Icon(Icons.person_outline),
                        selectedIcon: const Icon(
                          Icons.person,
                          color: AppColors.teal,
                        ),
                        label: Text(tr.primary('គណនី', 'Profile')),
                      ),
                    ],
                  ),
                  const VerticalDivider(width: 1, color: AppColors.border),
                  Expanded(child: buildBodyStack()),
                ],
              ),
            ),
          );
        }

        // Mobile 5-slot bottom bar with center Mekong Teal camera Report CTA
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: statusBarStyle,
          child: Scaffold(
            body: buildBodyStack(),
            bottomNavigationBar: _SrolanhBottomBar(
              selectedIndex: _index,
              unreadCount: unreadCount,
              tr: tr,
              onSelectTab: _selectTab,
              onTapReport: () => _openReport(),
            ),
          ),
        );
      },
    );
  }
}

class _SrolanhBottomBar extends StatelessWidget {
  const _SrolanhBottomBar({
    required this.selectedIndex,
    required this.unreadCount,
    required this.tr,
    required this.onSelectTab,
    required this.onTapReport,
  });

  final int selectedIndex;
  final int unreadCount;
  final Bilingual tr;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onTapReport;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Row(
            children: [
              _NavSlot(
                icon: Icons.home_outlined,
                selectedIcon: Icons.home_rounded,
                label: tr.primary('ទំព័រដើម', 'Home'),
                selected: selectedIndex == 0,
                tr: tr,
                onTap: () => onSelectTab(0),
              ),
              _NavSlot(
                icon: Icons.map_outlined,
                selectedIcon: Icons.map_rounded,
                label: tr.primary('ផែនទី', 'Map'),
                selected: selectedIndex == 1,
                tr: tr,
                onTap: () => onSelectTab(1),
              ),
              Expanded(
                child: Tooltip(
                  message: tr.primary('រាយការណ៍បញ្ហា', 'Report issue'),
                  excludeFromSemantics: true,
                  child: Semantics(
                    button: true,
                    excludeSemantics: true,
                    label: tr.primary('រាយការណ៍បញ្ហា', 'Report issue'),
                    child: PressableScale(
                      child: InkWell(
                        key: const Key('center-report-fab'),
                        onTap: onTapReport,
                        borderRadius: BorderRadius.circular(14),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 68),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 6,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: AppColors.teal,
                                    shape: BoxShape.circle,
                                    boxShadow: AppColors.fabShadow,
                                  ),
                                  child: const Icon(
                                    Icons.camera_alt_rounded,
                                    color: Colors.white,
                                    size: 21,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  tr.primary('រាយការណ៍', 'Report'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppColors.teal,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              _NavSlot(
                icon: Icons.notifications_outlined,
                selectedIcon: Icons.notifications_rounded,
                label: tr.primary('ដំណឹង', 'Alerts'),
                selected: selectedIndex == 2,
                badgeCount: unreadCount,
                tr: tr,
                onTap: () => onSelectTab(2),
              ),
              _NavSlot(
                icon: Icons.person_outline_rounded,
                selectedIcon: Icons.person_rounded,
                label: tr.primary('គណនី', 'Profile'),
                selected: selectedIndex == 3,
                tr: tr,
                onTap: () => onSelectTab(3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavSlot extends StatelessWidget {
  const _NavSlot({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.tr,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final Bilingual tr;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.teal : AppColors.muted;
    Widget iconWidget = Icon(
      selected ? selectedIcon : icon,
      color: color,
      size: 23,
    );
    if (badgeCount > 0) {
      iconWidget = Badge.count(
        count: badgeCount,
        backgroundColor: AppColors.saffron,
        textColor: AppColors.saffronInk,
        child: iconWidget,
      );
    }

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final semanticLabel = badgeCount > 0
        ? tr.primary(
            '$label ($badgeCount មិនទាន់អាន)',
            '$label ($badgeCount unread)',
          )
        : label;

    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        excludeSemantics: true,
        label: semanticLabel,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 68),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AnimatedContainer(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 190),
                    curve: Curves.easeOutCubic,
                    padding: EdgeInsets.symmetric(
                      horizontal: selected ? 14 : 6,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: selected ? AppColors.tealSoft : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: AnimatedScale(
                      scale: selected ? 1.06 : 1.0,
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 190),
                      curve: Curves.easeOutCubic,
                      child: iconWidget,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: 10.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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

class _DesktopWebSidebar extends StatelessWidget {
  const _DesktopWebSidebar({
    required this.selectedIndex,
    required this.unreadCount,
    required this.tr,
    required this.profile,
    required this.onSelectTab,
    required this.onTapReport,
    required this.onToggleLanguage,
  });

  final int selectedIndex;
  final int unreadCount;
  final Bilingual tr;
  final UserProfile profile;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onTapReport;
  final VoidCallback onToggleLanguage;

  @override
  Widget build(BuildContext context) {
    final displayName = tr.primary(profile.khmerName, profile.englishName);
    final areaLabel = profile.hasHomeArea
        ? tr.primary(profile.khmerHomeArea, profile.englishHomeArea)
        : tr.primary('គណនីភ្ញៀវ', 'Guest account');

    return Container(
      key: const Key('desktop-web-sidebar'),
      width: 248,
      color: Colors.white,
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      'assets/srolanhcity-logo.png',
                      width: 38,
                      height: 38,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        width: 38,
                        height: 38,
                        color: AppColors.tealSoft,
                        child: const Icon(
                          Icons.location_city_rounded,
                          color: AppColors.teal,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr.primary('ស្រឡាញ់ទីក្រុង', 'SrolanhCity'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AppColors.ink,
                          ),
                        ),
                        Text(
                          tr.primary('ប្រព័ន្ធរាយការណ៍ពលរដ្ឋ', 'Civic Web'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: FilledButton.icon(
                key: const Key('desktop-sidebar-report-btn'),
                onPressed: onTapReport,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.teal,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.camera_alt_rounded, size: 18),
                label: Text(
                  tr.primary('រាយការណ៍បញ្ហា', 'Report Issue'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  _DesktopSidebarNavItem(
                    key: const Key('desktop-nav-home'),
                    icon: Icons.home_outlined,
                    selectedIcon: Icons.home_rounded,
                    label: tr.primary('ទំព័រដើម', 'Home'),
                    selected: selectedIndex == 0,
                    onTap: () => onSelectTab(0),
                  ),
                  const SizedBox(height: 4),
                  _DesktopSidebarNavItem(
                    key: const Key('desktop-nav-map'),
                    icon: Icons.map_outlined,
                    selectedIcon: Icons.map_rounded,
                    label: tr.primary('ផែនទី', 'Map'),
                    selected: selectedIndex == 1,
                    onTap: () => onSelectTab(1),
                  ),
                  const SizedBox(height: 4),
                  _DesktopSidebarNavItem(
                    key: const Key('desktop-nav-alerts'),
                    icon: Icons.notifications_outlined,
                    selectedIcon: Icons.notifications_rounded,
                    label: tr.primary('ដំណឹង', 'Alerts'),
                    selected: selectedIndex == 2,
                    badgeCount: unreadCount,
                    onTap: () => onSelectTab(2),
                  ),
                  const SizedBox(height: 4),
                  _DesktopSidebarNavItem(
                    key: const Key('desktop-nav-profile'),
                    icon: Icons.person_outline_rounded,
                    selectedIcon: Icons.person_rounded,
                    label: tr.primary('គណនី', 'Profile'),
                    selected: selectedIndex == 3,
                    onTap: () => onSelectTab(3),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    button: true,
                    excludeSemantics: true,
                    label: tr.primary('ប្តូរភាសា', 'Switch language'),
                    child: InkWell(
                      key: const Key('desktop-sidebar-lang-btn'),
                      onTap: onToggleLanguage,
                      borderRadius: BorderRadius.circular(12),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.language,
                                size: 18,
                                color: AppColors.teal,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  tr.englishFirst
                                      ? 'English · ខ្មែរ'
                                      : 'ភាសាខ្មែរ · EN',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12.5,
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
                  const SizedBox(height: 4),
                  Semantics(
                    button: true,
                    excludeSemantics: true,
                    label: displayName,
                    child: InkWell(
                      key: const Key('desktop-sidebar-user-card'),
                      onTap: () => onSelectTab(3),
                      borderRadius: BorderRadius.circular(14),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 52),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              UserAvatar(profile: profile, radius: 17),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      displayName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.ink,
                                      ),
                                    ),
                                    Text(
                                      areaLabel,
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
                              const Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: AppColors.muted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DesktopSidebarNavItem extends StatelessWidget {
  const _DesktopSidebarNavItem({
    super.key,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.tealDark : AppColors.ink;
    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      label: badgeCount > 0 ? '$label ($badgeCount)' : label,
      child: Material(
        color: selected ? AppColors.tealSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    selected ? selectedIcon : icon,
                    size: 20,
                    color: selected ? AppColors.teal : AppColors.muted,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight:
                            selected ? FontWeight.w800 : FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ),
                  if (badgeCount > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.saffron,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$badgeCount',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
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
    );
  }
}
