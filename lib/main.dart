// ignore_for_file: deprecated_member_use

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tray_manager/legacy.dart' as tray;
import 'package:window_manager/legacy.dart' as wm;

import 'src/app_state.dart';
import 'src/pages/relay_page.dart';
import 'src/pages/remote_page.dart';
import 'src/theme.dart';
import 'src/update_widgets.dart';
import 'src/widgets.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  final startRdp = args.firstWhere(
    (a) => a.toLowerCase().endsWith('.rdp'),
    orElse: () => '',
  );
  final startRelay = args.contains('--relay');

  if (Platform.isWindows) {
    await wm.windowManager.ensureInitialized();
    await wm.windowManager.waitUntilReadyToShow(
      const wm.WindowOptions(
        size: Size(1200, 780),
        minimumSize: Size(900, 620),
        center: true,
        title: 'WoL Relay',
        backgroundColor: Color(0xFFF7F4FB),
      ),
      () async {
        await wm.windowManager.show();
        await wm.windowManager.focus();
      },
    );
  } else if (Platform.isAndroid) {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: M3.bg,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
    );
  }

  runApp(WolRelayApp(startRdp: startRdp, startRelay: startRelay));
}

class WolRelayApp extends StatefulWidget {
  final String startRdp;
  final bool startRelay;

  const WolRelayApp({super.key, this.startRdp = '', this.startRelay = false});

  @override
  State<WolRelayApp> createState() => _WolRelayAppState();
}

class _WolRelayAppState extends State<WolRelayApp> {
  final AppState _app = AppState();
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    await _app.init(startRdp: widget.startRdp, startRelay: widget.startRelay);
    if (mounted) setState(() => _ready = true);
  }

  @override
  void dispose() {
    _app.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'WoL Relay',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      theme: buildM3Theme(),
      home: _ready
          ? HomeShell(app: _app)
          : const Scaffold(body: Center(child: CircularProgressIndicator())),
    );
  }
}

// -----------------------------------------------------------------------------
// 主殼層：寬螢幕左側導覽列、窄螢幕底部導覽列
// -----------------------------------------------------------------------------

class HomeShell extends StatefulWidget {
  final AppState app;

  const HomeShell({super.key, required this.app});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell>
    with wm.WindowListener, tray.TrayListener, WidgetsBindingObserver {
  int _page = 0;
  bool _quitting = false;
  bool _closeDialogOpen = false;
  tray.Menu? _trayMenu;
  tray.MenuItem? _trayToggleItem;

  AppState get app => widget.app;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (Platform.isWindows) {
      app.addListener(_onAppChanged);
      WidgetsBinding.instance.addPostFrameCallback((_) => _setupWindows());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (Platform.isWindows) {
      app.removeListener(_onAppChanged);
      wm.windowManager.removeListener(this);
      tray.trayManager.removeListener(this);
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      app.onResume();
    }
  }

  // ---------------------------------------------------------------------------
  // Windows：關閉攔截 + 系統匣
  // ---------------------------------------------------------------------------

  Future<void> _setupWindows() async {
    await wm.windowManager.setPreventClose(true);
    wm.windowManager.addListener(this);

    final toggle = tray.MenuItem(key: 'toggle', label: _toggleLabel());
    _trayToggleItem = toggle;
    _trayMenu = tray.Menu(
      items: [
        tray.MenuItem(key: 'open', label: '開啟主視窗'),
        toggle,
        tray.MenuItem.separator(),
        tray.MenuItem(key: 'quit', label: '退出程式'),
      ],
    );

    tray.trayManager.addListener(this);
    try {
      await tray.trayManager.setIcon('assets/tray_icon.ico');
      await tray.trayManager.setToolTip(_trayTooltip());
      await tray.trayManager.setContextMenu(_trayMenu!);
    } catch (_) {
      // 系統匣建立失敗不影響主程式運作
    }
  }

  String _toggleLabel() => app.relayRunning ? '停止中繼服務' : '啟動中繼服務';

  String _trayTooltip() =>
      'WoL Relay — ${app.relayRunning ? '中繼服務執行中' : '中繼服務未啟動'}';

  void _onAppChanged() {
    final label = _toggleLabel();
    if (_trayToggleItem?.label != label) {
      _trayToggleItem?.label = label;
    }
    if (Platform.isWindows) {
      tray.trayManager.setToolTip(_trayTooltip());
    }
  }

  Future<void> _restoreWindow() async {
    try {
      await wm.windowManager.show();
      await wm.windowManager.focus();
    } catch (_) {}
  }

  Future<void> _toggleRelayFromTray() async {
    if (app.relayRunning) {
      await app.stopRelay();
    } else {
      await app.startRelay();
    }
    _onAppChanged();
  }

  Future<void> _quitApp() async {
    if (_quitting) return;
    _quitting = true;
    try {
      await app.shutdown();
    } catch (_) {}
    try {
      await tray.trayManager.destroy();
    } catch (_) {}
    try {
      await wm.windowManager.destroy();
    } catch (_) {}
    exit(0);
  }

  @override
  void onWindowClose() {
    if (_quitting) return;
    _askCloseAction();
  }

  @override
  void onTrayIconMouseDown() {
    _restoreWindow();
  }

  @override
  void onTrayIconRightMouseDown() {
    // Windows 右鍵會由系統匣套件自動彈出選單
  }

  @override
  void onTrayMenuItemClick(tray.MenuItem menuItem) {
    switch (menuItem.key) {
      case 'open':
        _restoreWindow();
      case 'toggle':
        _toggleRelayFromTray();
      case 'quit':
        _quitApp();
    }
  }

  Future<void> _askCloseAction() async {
    if (_closeDialogOpen) return;
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;
    _closeDialogOpen = true;
    final action = await showDialog<String>(
      context: ctx,
      builder: (dctx) => AlertDialog(
        title: const Text('要關閉 WoL Relay 嗎？'),
        content: const Text(
          '縮到系統匣後，中繼服務會繼續在背景執行，遙控端仍可連線。\n'
          '直接退出程式則會停止中繼服務。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dctx, 'cancel'),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dctx, 'tray'),
            child: const Text('最小化到系統匣'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: M3.err),
            onPressed: () => Navigator.pop(dctx, 'quit'),
            child: const Text('直接退出程式'),
          ),
        ],
      ),
    );
    _closeDialogOpen = false;
    if (!mounted) return;
    if (action == 'tray') {
      try {
        await wm.windowManager.hide();
      } catch (_) {}
    } else if (action == 'quit') {
      await _quitApp();
    }
  }

  // ---------------------------------------------------------------------------
  // 版面
  // ---------------------------------------------------------------------------

  static const _titles = ['中繼端', '控制端'];
  static const _subtitles = [
    '讓這台裝置當家中轉機，代為發送開機封包；也可一起管理電腦清單與遠端桌面',
    '從遠端喚醒家中電腦，接著一鍵開啟遠端桌面',
  ];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final pages = IndexedStack(
              index: _page,
              children: [
                RelayPage(app: app),
                RemotePage(app: app),
              ],
            );
            if (wide) {
              return Scaffold(
                body: Row(
                  children: [
                    _buildRail(),
                    Expanded(
                      child: SafeArea(
                        left: false,
                        child: Column(
                          children: [
                            _buildHeader(context, narrow: false),
                            if (app.availableUpdate != null &&
                                !app.updateDismissed)
                              UpdateBanner(app: app),
                            Expanded(child: pages),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }
            return Scaffold(
              body: SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    _buildHeader(context, narrow: true),
                    if (app.availableUpdate != null && !app.updateDismissed)
                      UpdateBanner(app: app),
                    Expanded(child: pages),
                  ],
                ),
              ),
              bottomNavigationBar: NavigationBar(
                selectedIndex: _page,
                onDestinationSelected: (i) => setState(() => _page = i),
                backgroundColor: M3.surface,
                indicatorColor: M3.primaryContainer,
                surfaceTintColor: Colors.transparent,
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.power_settings_new_rounded),
                    selectedIcon: Icon(
                      Icons.power_settings_new_rounded,
                      color: M3.onPrimaryContainer,
                    ),
                    label: '中繼端',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.desktop_windows_outlined),
                    selectedIcon: Icon(
                      Icons.desktop_windows_rounded,
                      color: M3.onPrimaryContainer,
                    ),
                    label: '控制端',
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildRail() {
    return Container(
      width: 236,
      color: M3.rail,
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(
                      color: M3.primary,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.power_settings_new_rounded,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 11),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'WoL Relay',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: M3.onSurface,
                            letterSpacing: -0.2,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Wake on LAN · RDP',
                          style: TextStyle(
                            fontSize: 11,
                            color: M3.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                children: [
                  _RailTile(
                    icon: Icons.power_settings_new_rounded,
                    label: '中繼端',
                    selected: _page == 0,
                    onTap: () => setState(() => _page = 0),
                  ),
                  const SizedBox(height: 6),
                  _RailTile(
                    icon: Icons.desktop_windows_rounded,
                    label: '控制端',
                    selected: _page == 1,
                    onTap: () => setState(() => _page = 1),
                  ),
                ],
              ),
            ),
            const Spacer(),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'v${M3.version} · Material Design 3',
                    style: TextStyle(
                      fontSize: 11,
                      color: M3.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  SizedBox(height: 3),
                  Text(
                    'Android · Windows 共用介面',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: M3.onSurfaceVariant,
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

  Widget _buildHeader(BuildContext context, {required bool narrow}) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        narrow ? 20 : 28,
        narrow ? 14 : 22,
        narrow ? 20 : 28,
        narrow ? 10 : 14,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (narrow) ...[
            IconBadge(
              icon: _page == 0
                  ? Icons.power_settings_new_rounded
                  : Icons.desktop_windows_rounded,
              size: 38,
            ),
            const SizedBox(width: 11),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _titles[_page],
                  style: TextStyle(
                    fontSize: narrow ? 22 : 25,
                    fontWeight: FontWeight.w800,
                    color: M3.onSurface,
                    letterSpacing: -0.3,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _subtitles[_page],
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: M3.onSurfaceVariant,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '檢查更新',
            onPressed: app.checkingUpdate
                ? null
                : () async {
                    await app.refreshUpdate(showError: true);
                    if (!context.mounted || app.availableUpdate != null) return;
                    if (app.updateError != null) {
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(app.updateError!)));
                    }
                  },
            icon: app.checkingUpdate
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.system_update_alt_rounded),
          ),
        ],
      ),
    );
  }
}

class _RailTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _RailTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? M3.primaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Icon(
                icon,
                size: 21,
                color: selected ? M3.onPrimaryContainer : M3.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? M3.onPrimaryContainer : M3.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
