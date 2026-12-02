import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/help/assistant_actions.dart';
import '../../features/help/assistant_chat_view.dart';
import '../../features/help/help_center_page.dart';
import '../l10n.dart';
import '../report_scope.dart';
import '../theme.dart';
import '../widgets/motion.dart';
import 'assistant_scope.dart';

const double _wideChatPanelBreakpoint = 600.0;

/// Opens the floating AI Civic Assistant chat panel over the current route:
/// - **Phone (< 600 dp)**: modal bottom sheet (~78% height) with drag handle
/// - **Desktop / Web (>= 600 dp)**: sleek corner chat card anchored to the
///   bubble's active side
Future<void> showAssistantChatPanel({
  required AssistantController controller,
  required Bilingual tr,
  required VoidCallback onHideBubble,
}) async {
  final navigator = controller.navigatorKey.currentState;
  if (navigator == null || controller.isPanelOpen) return;

  final navContext = navigator.context;
  final size = MediaQuery.sizeOf(navContext);
  final isWide = size.width >= _wideChatPanelBreakpoint;
  final reduceMotion = MediaQuery.disableAnimationsOf(navContext);

  controller.setPanelOpen(true);
  try {
    if (!isWide) {
      await showModalBottomSheet<void>(
        context: navContext,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        sheetAnimationStyle: reduceMotion
            ? AnimationStyle.noAnimation
            : const AnimationStyle(
                duration: AppMotion.sheet,
                reverseDuration: AppMotion.routeReverse,
                curve: AppMotion.drawer,
                reverseCurve: AppMotion.easeOut,
              ),
        builder: (sheetCtx) {
          final bottomInset = MediaQuery.viewInsetsOf(sheetCtx).bottom;
          final availableHeight = MediaQuery.sizeOf(sheetCtx).height;
          return Padding(
            padding: EdgeInsets.only(bottom: bottomInset),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: (availableHeight * 0.78).clamp(320.0, 680.0),
              ),
              child: Material(
                key: const Key('assistant-chat-panel'),
                color: Colors.white,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(26),
                ),
                clipBehavior: Clip.antiAlias,
                child: _AssistantPanelContent(
                  controller: controller,
                  navigator: navigator,
                  showDragHandle: true,
                  onHideBubble: onHideBubble,
                ),
              ),
            ),
          );
        },
      );
    } else {
      final repo = ReportScope.read(navContext);
      final alignLeft = repo.settings.assistantBubbleOnLeft;
      await showGeneralDialog<void>(
        context: navContext,
        barrierDismissible: true,
        barrierLabel: tr.primary('បិទជំនួយការ AI', 'Close AI assistant'),
        barrierColor: Colors.black.withValues(alpha: 0.22),
        transitionDuration: reduceMotion
            ? Duration.zero
            : AppMotion.standard,
        pageBuilder: (dialogCtx, _, _) {
          final bottomInset = MediaQuery.viewInsetsOf(dialogCtx).bottom;
          return SafeArea(
            child: Align(
              alignment: alignLeft
                  ? Alignment.bottomLeft
                  : Alignment.bottomRight,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  alignLeft ? 92 : 20,
                  20,
                  20,
                  20 + bottomInset,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: 380,
                    maxHeight: 560,
                  ),
                  child: Material(
                    key: const Key('assistant-chat-panel'),
                    color: Colors.white,
                    elevation: 12,
                    shadowColor: const Color(0x33000000),
                    borderRadius: BorderRadius.circular(24),
                    clipBehavior: Clip.antiAlias,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: AppColors.border),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: _AssistantPanelContent(
                        controller: controller,
                        navigator: navigator,
                        showDragHandle: false,
                        onHideBubble: onHideBubble,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
        transitionBuilder: (dialogCtx, animation, _, child) {
          final fade = FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: AppMotion.easeOut,
              reverseCurve: AppMotion.easeOut,
            ),
            child: child,
          );
          if (reduceMotion) return fade;
          final curved = CurvedAnimation(
            parent: animation,
            curve: AppMotion.easeOut,
            reverseCurve: AppMotion.easeOut,
          );
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
              alignment: alignLeft
                  ? Alignment.bottomLeft
                  : Alignment.bottomRight,
              child: child,
            ),
          );
        },
      );
    }
  } finally {
    controller.setPanelOpen(false);
  }
}

enum _PanelMenuAction { newChat, openHelpCenter, hideBubble }

class _AssistantPanelContent extends StatelessWidget {
  const _AssistantPanelContent({
    required this.controller,
    required this.navigator,
    required this.showDragHandle,
    required this.onHideBubble,
  });

  final AssistantController controller;
  final NavigatorState navigator;
  final bool showDragHandle;
  final VoidCallback onHideBubble;

  @override
  Widget build(BuildContext context) {
    final repo = ReportScope.of(context);
    final tr = Bilingual(repo.settings.englishFirst);
    final isAiBackendLive =
        repo.isOnline && controller.chatController.isBackendAiConfigured;
    final isOffline = !repo.isOnline;

    return Column(
      mainAxisSize: MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showDragHandle)
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 2),
            child: Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFF8C867B),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(14, showDragHandle ? 6 : 12, 8, 10),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  gradient: AppColors.heroGradient,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.support_agent_rounded,
                  color: Colors.white,
                  size: 21,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        tr.primary(
                          'ជំនួយការ SrolanhCity',
                          'SrolanhCity Assistant',
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: isOffline
                            ? AppColors.saffronSoft
                            : isAiBackendLive
                            ? AppColors.tealSoft
                            : AppColors.mutedSurface,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        isOffline
                            ? tr.primary(
                                'ក្រៅបណ្តាញ · ឆ្លើយតបលើឧបករណ៍',
                                'Offline · On-device answers',
                              )
                            : isAiBackendLive
                            ? tr.primary(
                                'SrolanhCity AI · ផ្ទាល់',
                                'SrolanhCity AI · Live',
                              )
                            : tr.primary(
                                'ជំនួយការលើឧបករណ៍ · ប្រើក្រៅបណ្តាញបាន',
                                'On-device · Offline-ready',
                              ),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: isOffline
                              ? AppColors.saffronInk
                              : isAiBackendLive
                              ? AppColors.tealDark
                              : AppColors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<_PanelMenuAction>(
                key: const Key('assistant-panel-menu-btn'),
                tooltip: tr.primary('ជម្រើសបន្ថែម', 'More options'),
                icon: const Icon(Icons.more_vert_rounded, color: AppColors.ink),
                onSelected: (action) {
                  HapticFeedback.selectionClick();
                  switch (action) {
                    case _PanelMenuAction.newChat:
                      controller.chatController.clearConversation();
                    case _PanelMenuAction.openHelpCenter:
                      if (navigator.canPop()) navigator.pop();
                      navigator.push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => const HelpCenterPage(),
                        ),
                      );
                    case _PanelMenuAction.hideBubble:
                      if (navigator.canPop()) navigator.pop();
                      onHideBubble();
                  }
                },
                itemBuilder: (menuCtx) => [
                  PopupMenuItem<_PanelMenuAction>(
                    key: const Key('assistant-menu-new-chat'),
                    value: _PanelMenuAction.newChat,
                    child: Row(
                      children: [
                        const Icon(
                          Icons.refresh_rounded,
                          size: 18,
                          color: AppColors.teal,
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            tr.primary('សន្ទនាថ្មី', 'New chat'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem<_PanelMenuAction>(
                    key: const Key('assistant-menu-help-center'),
                    value: _PanelMenuAction.openHelpCenter,
                    child: Row(
                      children: [
                        const Icon(
                          Icons.help_outline_rounded,
                          size: 18,
                          color: AppColors.teal,
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            tr.primary(
                              'មជ្ឈមណ្ឌលជំនួយ និង 1190',
                              'Help Center & hotlines',
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem<_PanelMenuAction>(
                    key: const Key('assistant-menu-hide-bubble'),
                    value: _PanelMenuAction.hideBubble,
                    child: Row(
                      children: [
                        const Icon(
                          Icons.visibility_off_outlined,
                          size: 18,
                          color: AppColors.muted,
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            tr.primary('លាក់ប៊ូតុងជំនួយការ', 'Hide bubble'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              IconButton(
                key: const Key('assistant-panel-close-btn'),
                tooltip: tr.primary('បិទ', 'Close'),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: const Icon(Icons.close_rounded, color: AppColors.ink),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  Navigator.of(context).pop();
                },
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: AppColors.border),
        _AssistantSosHotlinesBar(tr: tr),
        const Divider(height: 1, color: AppColors.border),
        Expanded(
          child: AssistantChatView(
            controller: controller.chatController,
            compact: true,
            closePopupOnAction: true,
            navigatorOverride: navigator,
            inputKey: const Key('assistant-panel-input'),
            sendButtonKey: const Key('assistant-panel-send-btn'),
            promptKeyPrefix: 'assistant-panel-prompt',
          ),
        ),
      ],
    );
  }
}

class _SosHotlineSpec {
  const _SosHotlineSpec({
    required this.keyValue,
    required this.number,
    required this.khmerName,
    required this.englishName,
    required this.khmerChipLabel,
    required this.englishChipLabel,
    required this.icon,
    required this.backgroundColor,
    required this.foregroundColor,
    this.borderColor,
  });

  final String keyValue;
  final String number;
  final String khmerName;
  final String englishName;
  final String khmerChipLabel;
  final String englishChipLabel;
  final IconData icon;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color? borderColor;
}

class _AssistantSosHotlinesBar extends StatelessWidget {
  const _AssistantSosHotlinesBar({required this.tr});

  final Bilingual tr;

  static const _hotlines = <_SosHotlineSpec>[
    _SosHotlineSpec(
      keyValue: 'assistant-hotline-117',
      number: '117',
      khmerName: 'ប៉ូលិសសង្គ្រោះបន្ទាន់ (SOS)',
      englishName: 'Emergency Police (SOS)',
      khmerChipLabel: 'SOS 117 ប៉ូលិស',
      englishChipLabel: 'SOS 117 Police',
      icon: Icons.local_police_rounded,
      backgroundColor: AppColors.danger,
      foregroundColor: Colors.white,
    ),
    _SosHotlineSpec(
      keyValue: 'assistant-hotline-118',
      number: '118',
      khmerName: 'ពន្លត់អគ្គិភ័យ',
      englishName: 'Fire Rescue',
      khmerChipLabel: '118 អគ្គិភ័យ',
      englishChipLabel: '118 Fire',
      icon: Icons.local_fire_department_rounded,
      backgroundColor: AppColors.dangerSoft,
      foregroundColor: Color(0xFF8F1B16),
      borderColor: Color(0xFFF3B5B1),
    ),
    _SosHotlineSpec(
      keyValue: 'assistant-hotline-119',
      number: '119',
      khmerName: 'រថយន្តសង្គ្រោះបន្ទាន់',
      englishName: 'Ambulance',
      khmerChipLabel: '119 សង្គ្រោះ',
      englishChipLabel: '119 Med',
      icon: Icons.medical_services_outlined,
      backgroundColor: AppColors.dangerSoft,
      foregroundColor: Color(0xFF8F1B16),
      borderColor: Color(0xFFF3B5B1),
    ),
    _SosHotlineSpec(
      keyValue: 'assistant-hotline-1298',
      number: '1298',
      khmerName: 'អគ្គិសនីកម្ពុជា (EDC)',
      englishName: 'EDC Power',
      khmerChipLabel: '1298 EDC',
      englishChipLabel: '1298 EDC',
      icon: Icons.bolt_rounded,
      backgroundColor: AppColors.saffronSoft,
      foregroundColor: Color(0xFF8A4300),
      borderColor: Color(0xFFF0D090),
    ),
    _SosHotlineSpec(
      keyValue: 'assistant-hotline-1190',
      number: '1190',
      khmerName: 'ក្រសួងសាធារណការ និងដឹកជញ្ជូន (MPWT)',
      englishName: 'MPWT Roads',
      khmerChipLabel: '1190 ផ្លូវថ្នល់',
      englishChipLabel: '1190 Roads',
      icon: Icons.add_road_rounded,
      backgroundColor: AppColors.tealSoft,
      foregroundColor: AppColors.tealDark,
      borderColor: Color(0xFFA7DFD2),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    return Container(
      color: AppColors.paper,
      padding: const EdgeInsets.fromLTRB(14, 8, 0, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Semantics(
              header: true,
              child: Text(
                tr.primary(
                  'SOS & លេខបន្ទាន់កម្ពុជា',
                  'SOS & Cambodia Hotlines',
                ),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.muted,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(right: 14),
            child: Row(
              children: [
                for (var i = 0; i < _hotlines.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  _SosHotlineChip(
                    spec: _hotlines[i],
                    tr: tr,
                    onTap: () => AssistantActions.callHotline(
                      number: _hotlines[i].number,
                      khmerName: _hotlines[i].khmerName,
                      englishName: _hotlines[i].englishName,
                      tr: tr,
                      messenger: messenger,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SosHotlineChip extends StatelessWidget {
  const _SosHotlineChip({
    required this.spec,
    required this.tr,
    required this.onTap,
  });

  final _SosHotlineSpec spec;
  final Bilingual tr;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = tr.primary(spec.khmerChipLabel, spec.englishChipLabel);
    final semanticName = tr.primary(
      'ហៅ ${spec.khmerName} ${spec.number}',
      'Call ${spec.englishName} ${spec.number}',
    );
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: semanticName,
      child: PressableScale(
        pressedScale: 0.96,
        duration: AppMotion.press,
        child: Material(
          color: spec.backgroundColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
            side: spec.borderColor != null
                ? BorderSide(color: spec.borderColor!)
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: Key(spec.keyValue),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(spec.icon, size: 15, color: spec.foregroundColor),
                    const SizedBox(width: 5),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: spec.foregroundColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
