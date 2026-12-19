import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as pu;
import 'package:fluid_glass/fluid_glass.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core/glass_policy.dart';
import 'core/measure_unit.dart';
import 'core/motion.dart';
import 'core/motion_origin.dart';
import 'core/settings.dart';
import 'core/text_scaling.dart';
import 'core/theme_tokens.dart';
import 'data/persistence.dart';
import 'features/onboarding/welcome_screen.dart';
import 'state/app_controller.dart';
import 'ui/dialog.dart';
import 'ui/prism_l10n.dart';
import 'ui/prism_scope.dart';
import 'ui/theme_cross_fade.dart';
import 'ui/toast.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  unawaited(FluidGlass.ensureInitialized());
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
    ),
  );
  runApp(const _BootstrapRoot());
}

/// 首帧立即展示品牌加载；数据准备完成后淡出并启动应用。
class _BootstrapRoot extends StatefulWidget {
  const _BootstrapRoot();

  @override
  State<_BootstrapRoot> createState() => _BootstrapRootState();
}

class _BootstrapRootState extends State<_BootstrapRoot> {
  bool _started = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  Future<void> _boot() async {
    if (_started) return;
    _started = true;
    try {
      final data = await _loadBootData();
      if (mounted) runApp(_buildApp(data));
    } on Object {
      if (mounted) runApp(const _BootFailureApp());
    }
  }

  @override
  Widget build(BuildContext context) {
    // 首帧只铺一层页面底色：不再有品牌擦除动画，也没有「最低停留 650ms」。
    // 数据读完就切到真正界面，冷启动少掉一次等待 + 一次淡出。
    // 系统原生开屏仍然在，所以用户看到的是：系统 splash → 应用首页。
    final dark =
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
        Brightness.dark;
    return ColoredBox(
      color: (dark ? AppColors.dark : AppColors.light).page,
      child: const SizedBox.expand(),
    );
  }
}

class _BootData {
  const _BootData({
    required this.store,
    required this.settings,
    required this.startupLoad,
  });

  final LocalStore store;
  final AppSettings settings;
  final LoadResult startupLoad;
}

Future<_BootData> _loadBootData() async {
  final directoryFuture = getApplicationSupportDirectory();
  final settingsFuture = AppSettings.load();
  final directory = await directoryFuture;
  final settings = await settingsFuture;
  final store = LocalStore(directory);
  final startupLoad = store.load();
  if (startupLoad.status == LoadStatus.ok) {
    // 打开应用时先留一份「启动现场」，即使当天还没点保存也能回到这里。
    store.createDailySnapshot();
  }

  return _BootData(store: store, settings: settings, startupLoad: startupLoad);
}

Widget _buildApp(_BootData data) {
  return ProviderScope(
    overrides: [
      storeProvider.overrideWithValue(data.store),
      startupLoadProvider.overrideWithValue(data.startupLoad),
      settingsProvider.overrideWithValue(data.settings),
      startupCorruptionProvider.overrideWithValue(
        data.startupLoad.status == LoadStatus.corrupted,
      ),
      startupRecoveredProvider.overrideWithValue(
        recoveredFromBackup(data.startupLoad),
      ),
      startupDroppedItemsProvider.overrideWithValue(
        data.startupLoad.droppedItems,
      ),
    ],
    child: MyHoursApp(settings: data.settings),
  );
}

class _BootFailureApp extends StatefulWidget {
  const _BootFailureApp();

  @override
  State<_BootFailureApp> createState() => _BootFailureAppState();
}

class _BootFailureAppState extends State<_BootFailureApp> {
  bool _retrying = false;

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    try {
      final data = await _loadBootData();
      runApp(_buildApp(data));
    } on Object {
      if (mounted) setState(() => _retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '时页',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
      darkTheme: buildAppTheme(AppColors.dark, AppTokens.darkTokens),
      themeMode: ThemeMode.system,
      home: _BootErrorScreen(onRetry: _retry, retrying: _retrying),
    );
  }
}

class _BootErrorScreen extends StatelessWidget {
  const _BootErrorScreen({required this.onRetry, this.retrying = false});

  final VoidCallback onRetry;
  final bool retrying;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.page,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, size: 42, color: colors.text3),
              const SizedBox(height: 16),
              Text(
                '暂时无法打开时页',
                style: TextStyle(
                  color: colors.text,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '本地数据没有受到影响，请重试。',
                style: TextStyle(color: colors.text2, fontSize: 13),
              ),
              const SizedBox(height: 20),
              Pressable(
                onTap: retrying ? null : onRetry,
                shape: Radii.pillShape,
                pressedScale: 0.96,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  decoration: ShapeDecoration(
                    color: colors.primary,
                    shape: Radii.pillShape,
                  ),
                  child: Text(
                    retrying ? '正在重试…' : '重试',
                    style: TextStyle(
                      color: colors.onPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MyHoursApp extends StatefulWidget {
  const MyHoursApp({super.key, required this.settings});

  final AppSettings settings;

  @override
  State<MyHoursApp> createState() => _MyHoursAppState();
}

class _MyHoursAppState extends State<MyHoursApp> {
  int? _themeCacheKey;
  late ThemeData _lightTheme;
  late ThemeData _darkTheme;
  late pu.ThemeData _lightPrismTheme;
  late pu.ThemeData _darkPrismTheme;

  void _ensureThemes() {
    final settings = widget.settings;
    final key = Object.hash(
      settings.accentColor.toARGB32(),
      settings.colorStyle,
      settings.pureBlack,
      settings.fontFamily,
    );
    if (_themeCacheKey == key) return;
    _themeCacheKey = key;
    final lightColors = AppColors.light.withAccent(
      settings.accentColor,
      isDark: false,
      style: settings.colorStyle,
    );
    final darkColors =
        (settings.pureBlack ? AppColors.darkPureBlack : AppColors.dark)
            .withAccent(
              settings.accentColor,
              isDark: true,
              style: settings.colorStyle,
              pureBlack: settings.pureBlack,
            );
    _lightTheme = buildAppTheme(
      lightColors,
      AppTokens.lightTokens.copyWith(colors: lightColors),
      fontFamily: settings.fontFamily,
    );
    _darkTheme = buildAppTheme(
      darkColors,
      AppTokens.darkTokens.copyWith(colors: darkColors),
      fontFamily: settings.fontFamily,
    );
    _lightPrismTheme = prismThemeFor(lightColors);
    _darkPrismTheme = prismThemeFor(darkColors);
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) {
        _ensureThemes();
        final prismMode = switch (settings.themeMode) {
          ThemeMode.light => pu.ThemeMode.light,
          ThemeMode.dark => pu.ThemeMode.dark,
          ThemeMode.system => pu.ThemeMode.system,
        };
        return pu.PrismApp(
          title: kHoursOnly ? '时页·${settings.measureUnit.quantity}' : '时页',
          debugShowCheckedModeBanner: false,
          theme: _lightPrismTheme,
          darkTheme: _darkPrismTheme,
          themeMode: prismMode,
          liquidGlass: settings.glassPreference == AppGlassPreference.none
              ? null
              : pu.LiquidGlassQuality.standard,
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
          localizationsDelegates: const [
            ZhUiLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) {
            final isDark =
                pu.Theme.of(context).colorScheme.brightness == Brightness.dark;
            final size = MediaQuery.sizeOf(context);
            // prism_ui 的 AppBar / Sheet / 列表都要从 ViewScope 读尺寸与是否手机。
            return pu.ViewScope(
              size: size,
              isMobile: size.width < 600,
              child: Theme(
                data: isDark ? _darkTheme : _lightTheme,
                child: ScaffoldMessenger(
                  child: Builder(
                    builder: (context) {
                      final media = MediaQuery.of(context);
                      final colors = context.colors;
                      final reduceEffects =
                          media.disableAnimations || settings.reduceMotion;
                      final glassPreference = settings.glassPreference;
                      // 单位作用域包在 Navigator 之上：所有路由都能取到当前单位，
                      // 设置页切换后整棵树跟着更新。
                      final appContent = MeasureUnitScope(
                        unit: settings.measureUnit,
                        child: MediaQuery(
                          data: media.copyWith(
                            textScaler:
                                (!settings.followSystemText &&
                                    !settings.largeText)
                                ? TextScaler.linear(settings.customTextScale)
                                      .clamp(maxScaleFactor: 1.30)
                                : AppTextScaler(
                                    media.textScaler,
                                    settings.textScale,
                                  ).clamp(maxScaleFactor: 1.30),
                            disableAnimations: reduceEffects,
                            // 内容延伸到系统栏下方后，三页的吸顶栏自己消费 padding.top；
                            // 这里保留原始 padding，不做二次扣减。
                          ),
                          // 主题快照也要服从合并后的应用内「减少动效」。
                          child: ThemeCrossFade(
                            signature: Object.hash(
                              isDark,
                              settings.pureBlack,
                              settings.accentColor.toARGB32(),
                              settings.colorStyle,
                              settings.fontFamily,
                            ),
                            child: child ?? const SizedBox.shrink(),
                          ),
                        ),
                      );
                      final gestureAwareContent = Listener(
                        behavior: HitTestBehavior.translucent,
                        onPointerDown: (event) =>
                            MotionOrigin.record(event.position),
                        child: appContent,
                      );
                      // 状态栏图标颜色必须跟随主题，否则深色模式会出现"黑底黑字"。
                      return GlassLightScope(
                        child: LiquidGlassTheme(
                          colors:
                              LiquidGlassColors.forBrightness(
                                isDark ? Brightness.dark : Brightness.light,
                              ).copyWith(
                                accent: colors.primary,
                                toggleAccent: colors.income,
                                content: colors.text,
                                container: colors.isDark
                                    ? const Color(0xFF1C1E26)
                                          .withValues(alpha: 0.48)
                                    : Colors.white.withValues(alpha: 0.44),
                                track: colors.isDark
                                    ? const Color(0xFF787880)
                                          .withValues(alpha: 0.38)
                                    : const Color(0xFF787880)
                                          .withValues(alpha: 0.22),
                              ),
                          child: AnnotatedRegion<SystemUiOverlayStyle>(
                            value: SystemUiOverlayStyle(
                              statusBarColor: Colors.transparent,
                              statusBarIconBrightness: isDark
                                  ? Brightness.light
                                  : Brightness.dark,
                              statusBarBrightness: isDark
                                  ? Brightness.dark
                                  : Brightness.light,
                              systemNavigationBarColor: Colors.transparent,
                              systemNavigationBarDividerColor:
                                  Colors.transparent,
                              systemNavigationBarIconBrightness: isDark
                                  ? Brightness.light
                                  : Brightness.dark,
                              systemNavigationBarContrastEnforced: false,
                            ),
                            child: GlassMaterialScope(
                              opaque:
                                  glassPreference == AppGlassPreference.none,
                              child: GlassQualityScope(
                                quality: globalGlassQualityFor(
                                  glassPreference,
                                  reduceEffects: reduceEffects,
                                ),
                                child: PrismUiScope(
                                  enabled:
                                      glassPreference !=
                                          AppGlassPreference.none &&
                                      !reduceEffects,
                                  child: gestureAwareContent,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            );
          },
          home: _AppLaunchGate(settings: settings, hoursOnly: kHoursOnly),
        );
      },
    );
  }
}

/// 首次启动先展示欢迎页；写入标记后用淡入过渡进入记工主页。
class _AppLaunchGate extends ConsumerWidget {
  const _AppLaunchGate({required this.settings, required this.hoursOnly});

  final AppSettings settings;
  final bool hoursOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final corrupted = ref.watch(startupCorruptionProvider);
    final recovered = ref.watch(startupRecoveredProvider);
    final droppedItems = ref.watch(startupDroppedItemsProvider);
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) {
        final content = AnimatedSwitcher(
          duration: motionDuration(Timings.toast, disableAnimations: disable),
          switchInCurve: Curves2.linear,
          switchOutCurve: Curves2.linear,
          transitionBuilder: (child, animation) {
            final incomingShell = child.key == const ValueKey('app-shell');
            if (incomingShell) {
              final fade = animation.drive(
                CurveTween(curve: const Interval(0.30, 1, curve: Curves2.out)),
              );
              final scale = animation.drive(
                Tween<double>(
                  begin: 1.03,
                  end: 1,
                ).chain(CurveTween(curve: Curves2.out)),
              );
              return FadeTransition(
                opacity: fade,
                child: ScaleTransition(scale: scale, child: child),
              );
            }
            final fadeOut = animation.drive(
              CurveTween(curve: const Interval(0.50, 1, curve: Curves2.out)),
            );
            final scaleOut = Tween<double>(
              begin: 0.96,
              end: 1,
            ).animate(animation);
            return FadeTransition(
              opacity: fadeOut,
              child: ScaleTransition(scale: scaleOut, child: child),
            );
          },
          layoutBuilder: (current, previous) {
            final children = List<Widget>.of(previous);
            if (current != null) children.add(current);
            return Stack(fit: StackFit.expand, children: children);
          },
          child: settings.brandWelcomeSeen
              ? AppShell(
                  key: const ValueKey('app-shell'),
                  hoursOnly: hoursOnly,
                  largeText: settings.largeText,
                  dockStyle: settings.dockStyle,
                  tabTransition: settings.tabTransition,
                  glassPreference: settings.glassPreference,
                )
              : WelcomeScreen(
                  key: const ValueKey('welcome'),
                  onStart: settings.setWelcomeSeen,
                ),
        );
        return _StartupCorruptionGuard(
          corrupted: corrupted,
          recovered: recovered,
          droppedItems: droppedItems,
          child: content,
        );
      },
    );
  }
}

class _StartupCorruptionGuard extends StatefulWidget {
  const _StartupCorruptionGuard({
    required this.corrupted,
    required this.recovered,
    required this.droppedItems,
    required this.child,
  });

  final bool corrupted;

  /// 主文件不可读、已从备份回退：数据可用，但最近一次改动可能丢失。
  final bool recovered;

  /// 启动时逐条跳过的不合法记录数。
  final int droppedItems;
  final Widget child;

  @override
  State<_StartupCorruptionGuard> createState() =>
      _StartupCorruptionGuardState();
}

class _StartupCorruptionGuardState extends State<_StartupCorruptionGuard> {
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    if (widget.corrupted || widget.recovered || widget.droppedItems > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showNotice());
    }
  }

  @override
  void didUpdateWidget(covariant _StartupCorruptionGuard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final became =
        (!oldWidget.corrupted && widget.corrupted) ||
        (!oldWidget.recovered && widget.recovered) ||
        (oldWidget.droppedItems == 0 && widget.droppedItems > 0);
    if (became) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showNotice());
    }
  }

  Future<void> _showNotice() async {
    if (!mounted || _shown) return;
    _shown = true;
    if (widget.droppedItems > 0 && widget.recovered) {
      AppToast.show(
        context,
        '已从备份恢复，并跳过 ${widget.droppedItems} 条无法识别的记录',
        tone: AppToastTone.warning,
        duration: const Duration(seconds: 4),
      );
      return;
    }
    if (widget.droppedItems > 0) {
      AppToast.show(
        context,
        '已跳过 ${widget.droppedItems} 条无法识别的本地记录，其余数据正常打开',
        tone: AppToastTone.warning,
        duration: const Duration(seconds: 4),
      );
      return;
    }
    if (!widget.corrupted) {
      // 回退成功是「数据还在，但可能在旧版本」：轻提示，不打断。
      AppToast.show(
        context,
        '主文件未能读取，已从备份恢复；最近一次改动可能不在',
        tone: AppToastTone.warning,
        duration: const Duration(seconds: 4),
      );
      return;
    }
    await showConfirmDialog(
      context,
      title: '本地存档需要检查',
      description:
          '主文件与两代备份都未能读取，应用已进入空数据模式，原文件没有被删除。'
          '请先到「我的 → 数据与备份」恢复可用备份，再继续记录。',
      confirmLabel: '知道了',
      cancelLabel: '稍后',
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
