import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../../core/app_version.dart';
import '../../core/measure_unit.dart';
import '../../core/settings.dart';
import '../../core/theme_tokens.dart';
import '../../core/calendar.dart';
import '../../state/app_controller.dart';
import '../../state/live_update_capability.dart';
import '../../state/timer_controller.dart';
import '../../ui/dialog.dart';
import '../../ui/prism_widgets.dart';
import '../../ui/sheet.dart';
import '../../ui/toast.dart';

/// 使用设置：计量单位、通知、大字/动效与数据清理。
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key, required this.onBack});

  final VoidCallback onBack;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(liveUpdateCapabilityProvider);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      ref.invalidate(liveUpdateCapabilityProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) {
        final liveUpdate = ref.watch(liveUpdateCapabilityProvider);
        final canOpenNotificationSettings = liveUpdate.maybeWhen(
          data: (cap) => cap.sdkInt > 0,
          orElse: () => false,
        );
        return PrismPageScaffold(
          title: '使用设置',
          leading: PrismIconAction(
            glyph: prismGlyphFor(Icons.arrow_back_ios_new_rounded),
            tooltip: '返回',
            onPressed: widget.onBack,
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
                    const SectionHeading(title: '记录与通知'),
                    PrismGroupCard(
                      children: [
                        ListRow(
                          title: '计量单位',
                          subtitle: '决定「${context.unit.quantity}」与短单位显示方式',
                          leading: const PrismIconBadge(
                            icon: Icons.straighten_rounded,
                          ),
                          trailing: pu.Chip(label: context.unit.name),
                          showChevron: true,
                          onTap: () => _pickUnit(context),
                        ),
                        ListRow(
                          title: '实况通知',
                          subtitle: liveUpdate.maybeWhen(
                            data: (cap) => cap.summary,
                            orElse: () => '检测中…',
                          ),
                          showChevron: canOpenNotificationSettings,
                          leading: const PrismIconBadge(
                            icon: Icons.notifications_active_outlined,
                          ),
                          onTap: canOpenNotificationSettings
                              ? () => unawaited(openAppNotificationSettings())
                              : null,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const SectionHeading(title: '显示与交互'),
                    PrismGroupCard(
                      children: [
                        LiquidSwitchRow(
                          title: '大字模式',
                          subtitle: '整体字号放大约 12%',
                          leading: const PrismIconBadge(
                            icon: Icons.format_size_rounded,
                          ),
                          value: settings.largeText,
                          onChanged: settings.setLargeText,
                        ),
                        LiquidSwitchRow(
                          title: '减少动效',
                          subtitle: '关闭过渡位移动画，页面响应更直接',
                          leading: const PrismIconBadge(
                            icon: Icons.motion_photos_off_outlined,
                          ),
                          value: settings.reduceMotion,
                          onChanged: settings.setReduceMotion,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const SectionHeading(title: '数据管理'),
                    PrismGroupCard(
                      children: [
                        ListRow(
                          title: '清空全部数据',
                          subtitle: kHoursOnly
                              ? '删除全部${context.unit.quantity}与工作记录，不可恢复'
                              : '删除全部${context.unit.quantity}、账目、分类、工作与预算，不可恢复',
                          leading: const PrismIconBadge(
                            icon: Icons.delete_outline_rounded,
                            danger: true,
                          ),
                          danger: true,
                          onTap: () => _clearAll(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Center(
                      child: Text(
                        '时页 TIMEPAGE · $kAppVersion · 数据全部保存在本机',
                        style: pu.AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: context.colors.text3),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _clearAll(BuildContext context) async {
    final confirmed = await showConfirmDialog(
      context,
      title: '清空全部数据？',
      description: kHoursOnly
          ? '将删除全部${context.unit.quantity}记录，并结束进行中的计时。\n建议先导出备份。'
          : '将删除全部${context.unit.quantity}与账目，并结束进行中的计时。\n建议先导出备份。',
      confirmLabel: '清空',
      danger: true,
    );
    if (confirmed != true || !context.mounted) return;
    final controller = ref.read(appControllerProvider.notifier);
    await controller.flushPendingPersist();
    if (!context.mounted || ModalRoute.isCurrentOf(context) == false) return;
    ref.read(timerProvider.notifier).discard();
    final cleared = await controller.clearAll();
    if (!context.mounted) return;
    ref.read(selectedMonthProvider.notifier).setMonth(currentMonthKey());
    if (context.mounted) {
      AppToast.show(
        context,
        cleared ? '已清空全部数据，进行中的计时已结束' : '本地文件已清空，但新存档写入失败，请重试',
        tone: cleared ? AppToastTone.success : AppToastTone.warning,
      );
    }
  }

  Future<void> _pickUnit(BuildContext context) async {
    final settings = ref.read(settingsProvider);
    final current = context.unit;
    final picked = await showAppSheet<MeasureUnit>(
      context: context,
      builder: (sheetContext) => SheetScaffold(
        title: '计量单位',
        child: PrismGroupCard(
          children: [
            for (final unit in MeasureUnit.presets)
              ListRow(
                title: unit.name,
                subtitle: '本月${unit.quantity} · 数字旁的短单位「${unit.short}」',
                trailing: unit.id == current.id
                    ? const PrismGlyphOrIcon(Icons.check_rounded, size: 20)
                    : null,
                onTap: () => Navigator.of(sheetContext).pop(unit),
              ),
          ],
        ),
      ),
    );
    if (picked != null && picked.id != current.id) {
      await settings.setMeasureUnit(picked);
    }
  }
}
