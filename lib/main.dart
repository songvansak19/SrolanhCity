import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'data/repositories/report_repository.dart';
import 'data/services/connectivity_service.dart';
import 'data/services/local_storage_service.dart';
import 'domain/services/help_assistant_service.dart';
import 'ui/core/assistant/assistant_bubble_host.dart';
import 'ui/core/assistant/assistant_scope.dart';
import 'ui/core/report_scope.dart';
import 'ui/core/theme.dart';
import 'ui/features/shell/main_shell.dart';
import 'ui/features/welcome/welcome_page.dart';

void main() => runApp(const SrolanhCityApp());

class SrolanhCityApp extends StatefulWidget {
  const SrolanhCityApp({
    super.key,
    ReportRepository? repository,
    this.connectivityService,
    this.assistantService,
  }) : _providedRepository = repository;

  final ReportRepository? _providedRepository;
  final ConnectivityService? connectivityService;
  final HelpAssistantService? assistantService;

  @override
  State<SrolanhCityApp> createState() => _SrolanhCityAppState();
}

class _SrolanhCityAppState extends State<SrolanhCityApp> {
  late final ReportRepository _repository;
  late final AssistantController _assistant;
  late final bool _ownsRepository;
  late bool _isHydrated;
  late bool _startInMainShell;
  ConnectivityService? _connectivity;
  StreamSubscription<bool>? _connectivitySub;

  @override
  void initState() {
    super.initState();
    _assistant = AssistantController(assistant: widget.assistantService);
    if (widget._providedRepository != null) {
      _repository = widget._providedRepository!;
      _ownsRepository = false;
      _isHydrated = true;
      _startInMainShell = _repository.isSignedIn;
      _connectivity = widget.connectivityService;
    } else {
      _repository = ReportRepository(storage: const LocalStorageService());
      _ownsRepository = true;
      _isHydrated = false;
      _startInMainShell = false;
      _connectivity = widget.connectivityService ?? PlusConnectivityService();
      unawaited(_hydrateAndRoute());
    }

    final connectivity = _connectivity;
    if (connectivity != null) {
      unawaited(_initConnectivity(connectivity));
    }
  }

  Future<void> _hydrateAndRoute() async {
    try {
      await _repository.hydrate();
    } finally {
      if (mounted) {
        setState(() {
          _startInMainShell = _repository.isSignedIn;
          _isHydrated = true;
        });
      }
    }
  }

  Future<void> _initConnectivity(ConnectivityService connectivity) async {
    final online = await connectivity.checkOnline();
    if (!mounted) return;
    _repository.setOnlineStatus(online);
    _connectivitySub = connectivity.onOnlineChanged.listen((isOnline) {
      if (mounted) {
        _repository.setOnlineStatus(isOnline);
      }
    });
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    _assistant.dispose();
    if (_ownsRepository) {
      _repository.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget homeWidget;
    if (!_isHydrated) {
      homeWidget = const Scaffold(
        backgroundColor: AppColors.paper,
        body: Center(
          child: CircularProgressIndicator(color: AppColors.teal),
        ),
      );
    } else if (_startInMainShell) {
      homeWidget = const MainShell();
    } else {
      homeWidget = const WelcomePage();
    }

    return ReportScope(
      repository: _repository,
      child: AssistantScope(
        controller: _assistant,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'SrolanhCity',
          navigatorKey: _assistant.navigatorKey,
          navigatorObservers: [_assistant.routeObserver],
          scrollBehavior: const _SrolanhScrollBehavior(),
          theme: buildSrolanhCityTheme(),
          builder: (context, child) =>
              Stack(children: [?child, const AssistantBubbleHost()]),
          home: homeWidget,
        ),
      ),
    );
  }
}

class _SrolanhScrollBehavior extends MaterialScrollBehavior {
  const _SrolanhScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.unknown,
  };
}
