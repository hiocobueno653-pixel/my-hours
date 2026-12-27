import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../../core/motion.dart';
import '../../core/settings.dart';
import '../../core/theme_tokens.dart';
import '../../data/constants.dart';
import '../../data/dates.dart';
import '../../ui/dialog.dart';
import '../../ui/glass_menu.dart';
import '../../ui/prism_glyphs.dart';
import '../../ui/prism_widgets.dart';
import '../../ui/toast.dart';
import 'custom_color_sheet.dart';

/// 主题与外观：prism 预览、主题色、排版、动效与玻璃档位。
class ThemePage extends ConsumerWidget {
  const ThemePage({super.key, required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) {
        final palette = settings.accentPalette;
        final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
        return PrismPageScaffold(
          title: '主题',
          leading: PrismIconAction(
            glyph: prismGlyphFor(Icons.arrow_back_ios_new_rounded),
            tooltip: '返回',
            onPressed: onBack,
          ),
          body: PrismPageList(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: pu.ListInsets.of(context).margin,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ThemePreview(settings: settings),
                    const SizedBox(height: 8),
                    const SectionHeading(title: '主题模式'),
                    PrismCard(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
                      child: Column(
                        children: [
                          Segmented<ThemeMode>(
                            values: const [
                              ThemeMode.system,
                              ThemeMode.light,
                              ThemeMode.dark,
                            ],
                            selected: settings.themeMode,
                            labelOf: (mode) => switch (mode) {
                              ThemeMode.system => '自动',
                              ThemeMode.light => '浅色',
                              ThemeMode.dark => '深色',
                            },
                            onChanged: settings.setThemeMode,
                          ),
                          const SizedBox(height: 8),
                          const pu.Divider(height: 1, thickness: 0.5),
                          LiquidSwitchRow(
                            title: '纯黑模式',
                            subtitle: settings.themeMode == ThemeMode.light
                                ? '仅深色模式生效'
                                : '深色模式下使用纯黑页面与深色卡片',
                            leading: const PrismIconBadge(
                              icon: Icons.contrast_rounded,
                            ),
                            value: settings.pureBlack,
                            onChanged: settings.themeMode == ThemeMode.light
                                ? null
                                : settings.setPureBlack,
                            onDisabledTap: () => AppToast.show(
                              context,
                              '纯黑模式仅在深色模式下生效',
                              icon: Icons.contrast_rounded,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    SectionHeading(
                      title: '主题色彩',
                      trailing: AnimatedSwitcher(
                        duration: motionDuration(
                          Timings.fast,
                          disableAnimations: disable,
                        ),
                        child: settings.isDefaultThemeColor
                            ? const SizedBox.shrink(
                                key: ValueKey('reset-hidden'),
                              )
                            : TextActionButton(
                                key: const ValueKey('reset-shown'),
                                label: '恢复默认',
                                onPressed: () =>
                                    _confirmResetColors(context, settings),
                              ),
                      ),
                    ),
                    PrismCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              for (final color in palette)
                                _ColorDot(
                                  color: color,
                                  selected:
                                      color.toARGB32() ==
                                      settings.accentColor.toARGB32(),
                                  onTap: () => settings.setAccentColor(color),
                                  onLongPress: (pos) => _showSwatchMenu(
                                    context,
                                    settings: settings,
                                    color: color,
                                    canDelete: palette.length > 1,
                                    globalPosition: pos,
                                  ),
                                ),
                              _AddColorDot(
                                onTap: () =>
                                    _showCustomColor(context, settings),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '点「+」可按网格、光谱、滑块或 HEX 自由取色；长按色块可编辑或删除',
                            style: pu.AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: context.colors.text3),
                          ),
                          const SizedBox(height: 12),
                          const pu.Divider(height: 1, thickness: 0.5),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Text(
                                '配色风格',
                                style: pu.AppTextStyle.subheadline.of(
                                  context,
                                  emphasized: true,
                                ),
                              ),
                              const Spacer(),
                              GlassSelectMenu<AppColorStyle>(
                                values: AppColorStyle.values,
                                selected: settings.colorStyle,
                                labelOf: (style) => switch (style) {
                                  AppColorStyle.vivid => '鲜明',
                                  AppColorStyle.atmospheric => '氛围',
                                  AppColorStyle.soft => '柔和',
                                  AppColorStyle.monochrome => '单色',
                                },
                                onChanged: settings.setColorStyle,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    const SectionHeading(title: '布局与动效'),
                    PrismCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const _ControlLabel('选项卡动画'),
                          const SizedBox(height: 8),
                          Segmented<AppTabTransition>(
                            values: AppTabTransition.values,
                            selected: settings.tabTransition,
                            labelOf: (style) =>
                                style == AppTabTransition.slide ? '滑动' : '淡入',
                            onChanged: settings.setTabTransition,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    const SectionHeading(title: '字体与阅读'),
                    PrismGroupCard(
                      children: [
                        ListRow(
                          title: '字体',
                          subtitle: '系统默认字体 · 保持现有字形不变',
                          leading: const PrismIconBadge(
                            icon: Icons.text_fields_rounded,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    PrismCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _ControlLabel(
                            settings.largeText
                                ? '大字模式 · 112%'
                                : '文本缩放 · ${(settings.textScale * 100).round()}%',
                          ),
                          const SizedBox(height: 8),
                          Segmented<bool>(
                            values: const [true, false],
                            selected: settings.followSystemText,
                            labelOf: (follow) => follow ? '跟随系统' : '自定义',
                            onChanged: (follow) {
                              if (settings.largeText) {
                                settings.setLargeText(false);
                              }
                              settings.setFollowSystemText(follow);
                            },
                          ),
                          if (!settings.followSystemText) ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Text(
                                  'A',
                                  style: pu.AppTextStyle.caption1.of(context),
                                ),
                                Expanded(
                                  child: pu.Slider(
                                    value: settings.customTextScale,
                                    min: 0.9,
                                    max: 1.3,
                                    divisions: 8,
                                    label:
                                        '${(settings.customTextScale * 100).round()}%',
                                    onChanged: (value) {
                                      if (settings.largeText) {
                                        settings.setLargeText(false);
                                      }
                                      settings.setCustomTextScale(value);
                                    },
                                  ),
                                ),
                                Text(
                                  'A',
                                  style: pu.AppTextStyle.title3.of(context),
                                ),
                              ],
                            ),
                            Text(
                              settings.largeText
                                  ? '大字模式已覆盖当前缩放（112%），拖动滑块可切回自定义'
                                  : '应用内文字缩放比例为 ${(settings.customTextScale * 100).round()}%',
                              style: pu.AppTextStyle.caption1
                                  .of(context)
                                  .copyWith(color: context.colors.text3),
                            ),
                          ] else
                            Text(
                              settings.largeText
                                  ? '大字模式当前覆盖系统字号；切换缩放会关闭大字模式'
                                  : '跟随系统字体大小；可在系统设置中调整',
                              style: pu.AppTextStyle.caption1
                                  .of(context)
                                  .copyWith(color: context.colors.text3),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    const SectionHeading(title: '液态玻璃与底栏'),
                    PrismCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const _ControlLabel('玻璃材质档位'),
                          const SizedBox(height: 8),
                          Segmented<AppGlassPreference>(
                            values: AppGlassPreference.values,
                            selected: settings.glassPreference,
                            labelOf: (pref) => switch (pref) {
                              AppGlassPreference.none => '纯色',
                              AppGlassPreference.standard => '标准',
                              AppGlassPreference.extreme => '极致折射',
                            },
                            onChanged: settings.setGlassPreference,
                          ),
                          const SizedBox(height: 16),
                          const _ControlLabel('底部导航样式'),
                          const SizedBox(height: 8),
                          Segmented<AppDockStyle>(
                            values: AppDockStyle.values,
                            selected: settings.dockStyle,
                            labelOf: (style) => style == AppDockStyle.floating
                                ? '悬浮玻璃'
                                : '固定底栏',
                            onChanged: settings.setDockStyle,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showCustomColor(
    BuildContext context,
    AppSettings settings,
  ) async {
    await showCustomColorSheet(
      context,
      initialColor: settings.accentColor,
      colorStyle: settings.colorStyle,
      pureBlack: settings.pureBlack,
      floatingDock: settings.dockStyle == AppDockStyle.floating,
      onConfirmed: (color) => unawaited(settings.addAccentColor(color)),
    );
  }

  Future<void> _showEditColor(
    BuildContext context,
    AppSettings settings,
    Color color,
  ) async {
    await showCustomColorSheet(
      context,
      title: '编辑主题色',
      initialColor: color,
      colorStyle: settings.colorStyle,
      pureBlack: settings.pureBlack,
      floatingDock: settings.dockStyle == AppDockStyle.floating,
      onConfirmed: (next) => unawaited(settings.editAccentColor(color, next)),
    );
  }

  Future<void> _confirmDeleteColor(
    BuildContext context,
    AppSettings settings,
    Color color,
  ) async {
    final ok = await showConfirmDialog(
      context,
      title: '删除这个主题色？',
      description: '删除后不会影响已记录的数据。',
      confirmLabel: '删除',
      danger: true,
    );
    if (ok == true) await settings.removeAccentColor(color);
  }

  Future<void> _confirmResetColors(
    BuildContext context,
    AppSettings settings,
  ) async {
    final ok = await showConfirmDialog(
      context,
      title: '恢复默认主题色？',
      description: '会清除自定义色板，但不会改动任何记录。',
      confirmLabel: '恢复默认',
    );
    if (ok == true) await settings.resetThemeColors();
  }

  void _showSwatchMenu(
    BuildContext context, {
    required AppSettings settings,
    required Color color,
    required bool canDelete,
    required Offset globalPosition,
  }) {
    HapticFeedback.mediumImpact();
    unawaited(
      showDropletGlassMenu(
        context,
        anchorOffset: globalPosition,
        preferRightAlign: false,
        items: [
          GlassMenuAction(
            label: '编辑颜色',
            icon: Icons.tune_rounded,
            onSelected: () =>
                unawaited(_showEditColor(context, settings, color)),
          ),
          if (canDelete)
            GlassMenuAction(
              label: '删除颜色',
              icon: Icons.delete_outline_rounded,
              danger: true,
              onSelected: () =>
                  unawaited(_confirmDeleteColor(context, settings, color)),
            ),
        ],
      ),
    );
  }
}

class _ThemePreview extends StatefulWidget {
  const _ThemePreview({required this.settings});

  final AppSettings settings;

  @override
  State<_ThemePreview> createState() => _ThemePreviewState();
}

class _ThemePreviewState extends State<_ThemePreview> {
  int _tabIndex = 0;

  List<pu.NavigationDockDestination> get _destinations => [
    const pu.NavigationDockDestination(glyph: PrismGlyphs.work, label: '工时'),
    if (!kHoursOnly)
      const pu.NavigationDockDestination(
        glyph: PrismGlyphs.ledger,
        label: '账本',
      ),
    const pu.NavigationDockDestination(glyph: PrismGlyphs.stats, label: '统计'),
    const pu.NavigationDockDestination(glyph: PrismGlyphs.mine, label: '我的'),
  ];

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final colors = context.colors;
    final scheme = pu.Theme.of(context).colorScheme;
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final isSlide = settings.tabTransition == AppTabTransition.slide;
    final nowMonth = parseMonthKey(currentMonthKey());
    final previewMonthLabel = nowMonth == null ? '12月' : '${nowMonth.month}月';
    return PrismCard(
      padding: const EdgeInsets.all(12),
      child: AnimatedContainer(
        duration: motionDuration(Timings.base, disableAnimations: disable),
        curve: Curves.easeOutCubic,
        height: 236,
        decoration: ShapeDecoration(
          color: colors.page,
          shape: pu.AppShape.all(pu.AppCorner.xl),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(pu.AppCorner.xl),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 4),
                child: Row(
                  children: [
                    Text(
                      '时页',
                      style: pu.AppTextStyle.title2.of(
                        context,
                        emphasized: true,
                      ),
                    ),
                    const Spacer(),
                    pu.Chip(label: previewMonthLabel),
                    const SizedBox(width: 6),
                    Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: scheme.primary,
                        shape: pu.AppShape.full,
                      ),
                      child: PrismGlyphOrIcon(
                        Icons.add_rounded,
                        size: 14,
                        color: scheme.onPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: AnimatedSwitcher(
                    duration: motionDuration(
                      isSlide ? Timings.slow : Timings.fast,
                      disableAnimations: disable,
                    ),
                    switchInCurve: isSlide
                        ? Curves.easeOutCubic
                        : Curves.easeInOut,
                    switchOutCurve: isSlide
                        ? Curves.easeOutCubic
                        : Curves.easeInOut,
                    transitionBuilder: (child, animation) {
                      if (!isSlide) {
                        return FadeTransition(opacity: animation, child: child);
                      }
                      return FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(
                          scale: Tween(
                            begin: 0.96,
                            end: 1.0,
                          ).animate(animation),
                          child: child,
                        ),
                      );
                    },
                    child: _previewBody(context, scheme, _tabIndex),
                  ),
                ),
              ),
              MediaQuery.removePadding(
                context: context,
                removeBottom: true,
                child: pu.NavigationDock(
                  destinations: _destinations,
                  selectedIndex: _tabIndex.clamp(0, _destinations.length - 1),
                  onSelected: (index) {
                    if (index == _tabIndex) return;
                    HapticFeedback.selectionClick();
                    setState(() => _tabIndex = index);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _previewBody(BuildContext context, pu.ColorScheme scheme, int index) {
    final colors = context.colors;
    final accent = switch (index) {
      1 => colors.income,
      2 => colors.warning,
      _ => scheme.primary,
    };
    return Column(
      key: ValueKey('preview-tab-$index'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 6),
        Expanded(
          child: PrismCard(
            padding: const EdgeInsets.all(12),
            radius: pu.AppCorner.lg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      width: 56,
                      height: 6,
                      decoration: BoxDecoration(
                        color: scheme.onSurface.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      width: 34,
                      height: 6,
                      decoration: BoxDecoration(
                        color: colors.income.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final height in [18.0, 30.0, 24.0, 42.0, 34.0, 50.0])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: FractionallySizedBox(
                              alignment: Alignment.bottomCenter,
                              heightFactor: height / 54,
                              child: DecoratedBox(
                                decoration: ShapeDecoration(
                                  color: accent.withValues(
                                    alpha: height >= 42 ? 0.88 : 0.28,
                                  ),
                                  shape: pu.AppShape.all(4),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 5,
                      decoration: BoxDecoration(
                        color: scheme.onSurface.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Container(
                      width: 24,
                      height: 5,
                      decoration: BoxDecoration(
                        color: scheme.onSurface.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
      ],
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({
    required this.color,
    required this.selected,
    required this.onTap,
    this.onLongPress,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final void Function(Offset globalPosition)? onLongPress;

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final checkColor = color.computeLuminance() >= 0.42
        ? const Color(0xFF18181C)
        : Colors.white;
    final hex =
        '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
    return Semantics(
      button: true,
      selected: selected,
      label: '主题色 $hex${selected ? '，已选中' : ''}',
      hint: onLongPress == null ? null : '长按可编辑或删除',
      onTap: onTap,
      excludeSemantics: true,
      customSemanticsActions: onLongPress == null
          ? null
          : <CustomSemanticsAction, VoidCallback>{
              const CustomSemanticsAction(label: '编辑或删除颜色'): () {
                final box = context.findRenderObject();
                final origin = box is RenderBox && box.hasSize
                    ? box.localToGlobal(box.size.center(Offset.zero))
                    : Offset.zero;
                onLongPress!(origin);
              },
            },
      child: GestureDetector(
        onLongPressStart: onLongPress == null
            ? null
            : (details) => onLongPress!(details.globalPosition),
        child: Pressable(
          onTap: onTap,
          shape: const CircleBorder(),
          pressedScale: .88,
          child: AnimatedContainer(
            duration: motionDuration(Timings.micro, disableAnimations: disable),
            curve: Curves.easeOutCubic,
            width: 36,
            height: 36,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? color : Colors.transparent,
                width: 2,
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: color.computeLuminance() > 0.82
                      ? const Color(0xFF0F172A).withValues(alpha: 0.18)
                      : Colors.white.withValues(alpha: selected ? .9 : .55),
                  width: 1.5,
                ),
              ),
              child: AnimatedScale(
                duration: motionDuration(
                  Timings.micro,
                  disableAnimations: disable,
                ),
                curve: Curves.easeOutCubic,
                scale: selected ? 1.0 : 0.0,
                child: Icon(Icons.check_rounded, size: 16, color: checkColor),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AddColorDot extends StatelessWidget {
  const _AddColorDot({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      label: '添加主题色',
      child: Pressable(
        onTap: onTap,
        shape: const CircleBorder(),
        pressedScale: .88,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colors.inset,
            border: Border.all(color: colors.divider),
          ),
          child: PrismGlyphOrIcon(
            Icons.add_rounded,
            size: 18,
            color: colors.text2,
          ),
        ),
      ),
    );
  }
}

class _ControlLabel extends StatelessWidget {
  const _ControlLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: pu.AppTextStyle.subheadline.of(context, emphasized: true),
    );
  }
}
