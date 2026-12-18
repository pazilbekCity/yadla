import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/database/app_database.dart';
import 'data/repositories/app_settings_repository.dart';
import 'data/services/network_time_service.dart';
import 'ui/access_gate_overlay.dart';
import 'ui/app_scope.dart';
import 'ui/catalog_screens.dart';
import 'ui/common.dart';
import 'ui/strings.dart';
import 'ui/theme.dart';

typedef DatabaseOpener = Future<AppDatabase> Function();

void main() {
  runApp(
    YadlaApp(
      openDatabase: AppDatabase.openDefault,
      fetchNetworkTime: fetchNetworkTimeUtc,
    ),
  );
}

class _AppInitData {
  const _AppInitData(
    this.database,
    this.language,
    this.themeMode,
    this.accessState,
  );

  final AppDatabase database;
  final AppLanguage language;
  final ThemeMode themeMode;
  final ApkAccessState accessState;
}

class YadlaApp extends StatefulWidget {
  const YadlaApp({
    super.key,
    required this.openDatabase,
    this.fetchNetworkTime,
  });

  final DatabaseOpener openDatabase;
  final NetworkTimeFetcher? fetchNetworkTime;

  @override
  State<YadlaApp> createState() => _YadlaAppState();
}

class _YadlaAppState extends State<YadlaApp> with WidgetsBindingObserver {
  late Future<_AppInitData> _initFuture = _initialize();
  AppDatabase? _db;
  ApkAccessState? _overrideAccessState;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final db = _db;
      if (db != null) {
        _refreshAccessState(db);
        _syncNetworkTime(db);
      }
    }
  }

  Future<void> _refreshAccessState(AppDatabase db) async {
    final updated = await db.settings.evaluateApkAccess();
    if (!mounted) return;
    if (_overrideAccessState?.phase != updated.phase ||
        _overrideAccessState?.skipCount != updated.skipCount) {
      setState(() => _overrideAccessState = updated);
    }
  }

  Future<void> _syncNetworkTime(AppDatabase db) async {
    final fetcher = widget.fetchNetworkTime;
    if (fetcher == null) return;
    final utcTime = await fetcher();
    if (utcTime == null || !mounted) return;
    await db.settings.recordObservedTime(utcTime);
    final updated = await db.settings.evaluateApkAccess();
    if (!mounted) return;
    setState(() => _overrideAccessState = updated);
  }

  Future<_AppInitData> _initialize() async {
    final db = await widget.openDatabase();
    _db = db;
    final storedCode = await db.settings.getInterfaceLanguage();
    final storedTheme = await db.settings.getThemeMode();
    final accessState = await db.settings.evaluateApkAccess();
    final lang = AppLanguage.fromCode(storedCode);
    final themeMode = AppScope.themeModeFromCode(storedTheme);
    S.setLanguage(lang);
    // Fire-and-forget network time check so offline users are never blocked.
    _syncNetworkTime(db);
    return _AppInitData(db, lang, themeMode, accessState);
  }

  void _retry() => setState(() {
        _overrideAccessState = null;
        _initFuture = _initialize();
      });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_AppInitData>(
      future: _initFuture,
      builder: (context, snapshot) {
        final initData = snapshot.data;
        if (initData != null) {
          final activeState = _overrideAccessState ?? initData.accessState;
          final isHardExpired = activeState.phase == ApkAccessPhase.hardExpired;
          return AppScope(
            database: initData.database,
            initialLanguage: initData.language,
            initialThemeMode: initData.themeMode,
            child: Builder(
              builder: (ctx) {
                final activeThemeMode = AppScope.themeModeOf(ctx);
                return MaterialApp(
                  debugShowCheckedModeBanner: false,
                  title: S.appTitle,
                  theme: YadlaTheme.light(),
                  darkTheme: YadlaTheme.dark(),
                  themeMode: activeThemeMode,
                  builder: isHardExpired
                      ? null
                      : (ctx, child) {
                          if (child == null) return const SizedBox.shrink();
                          return AccessGateOverlay(
                            db: initData.database,
                            accessState: activeState,
                            onHardExpired: () =>
                                _refreshAccessState(initData.database),
                            onAccessStateChanged: (updated) {
                              if (mounted) {
                                setState(() => _overrideAccessState = updated);
                              }
                            },
                            child: child,
                          );
                        },
                  home: isHardExpired
                      ? const ExpiredVersionScreen()
                      : const SubjectsScreen(),
                );
              },
            ),
          );
        }
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: S.appTitle,
          theme: YadlaTheme.light(),
          darkTheme: YadlaTheme.dark(),
          home: Scaffold(
            appBar: AppBar(title: const Text(S.appTitle)),
            body: AsyncView<_AppInitData>(
              future: _initFuture,
              onRetry: _retry,
              builder: (_, _) => const SizedBox.shrink(),
            ),
          ),
        );
      },
    );
  }
}

/// Full-screen lock displayed once 20 days have elapsed since the APK was
/// installed, blocking access until an updated build is obtained from Admin.
class ExpiredVersionScreen extends StatelessWidget {
  const ExpiredVersionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return PopScope(
      canPop: false,
      child: Scaffold(
        key: const Key('expired-version-screen'),
        appBar: AppBar(
          title: const Text(S.appTitle),
          automaticallyImplyLeading: false,
          actions: const [
            ThemeModeButton(),
            LanguageSelectorButton(),
          ],
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(color: cs.error.withValues(alpha: 0.35)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 28,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: cs.errorContainer.withValues(alpha: 0.6),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.lock_clock_outlined,
                          size: 34,
                          color: cs.error,
                        ),
                      ),
                      const SizedBox(height: 20),
                      SelectableText(
                        S.expiredVersionFullMessage,
                        key: const Key('expired-version-message'),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: cs.secondaryContainer.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          S.expiredVersionDataSafeNote,
                          key: const Key('expired-data-safe-note'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            height: 1.4,
                            color: cs.onSecondaryContainer,
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      FilledButton.tonalIcon(
                        key: const Key('copy-admin-link-button'),
                        onPressed: () async {
                          await Clipboard.setData(
                            const ClipboardData(text: S.adminTelegramUrl),
                          );
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(S.adminLinkCopied)),
                          );
                        },
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: Text(S.copyAdminLink),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
