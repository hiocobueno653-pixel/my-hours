import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../core/settings.dart';
import '../../core/theme_tokens.dart';
import '../../data/constants.dart';
import '../../data/dates.dart';
import '../../data/models.dart';
import '../../data/profiles.dart';
import '../../data/records.dart';
import '../../data/stats.dart';
import '../../state/app_controller.dart';
import '../../ui/entity_icon.dart';
import '../../ui/sheet.dart';
import '../../ui/toast.dart';
import '../../ui/prism_widgets.dart';
import '../../ui/dialog.dart';
import '../../core/measure_unit.dart';

/// 工资面板：应得 / 已结算 / 按工作分组 / 批量结算 + 工作管理入口。
Future<void> showWagePanel(BuildContext context, String month) {
  return showAppSheet<void>(
    context: context,
    builder: (_) => WagePanelSheet(month: month),
  );
}

class WagePanelSheet extends ConsumerStatefulWidget {
  const WagePanelSheet({super.key, required this.month});

  final String month;

  @override
  ConsumerState<WagePanelSheet> createState() => _WagePanelSheetState();
}

class _WagePanelSheetState extends ConsumerState<WagePanelSheet>
    with TickerProviderStateMixin {
  late final AnimationController _stamp = AnimationController(
    vsync: this,
    duration: Timings.slow,
  );
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: Timings.sheet + Timings.base,
  );
  late final CurvedAnimation _stampCurved = CurvedAnimation(
    parent: _stamp,
    curve: Curves2.out,
  );
  bool _stamped = false;
  double _settledMomentAmount = 0;
  Timer? _closeTimer;

  @override
  void dispose() {
    _closeTimer?.cancel();
    _stampCurved.dispose();
    _stamp.dispose();
    _sweep.dispose();
    super.dispose();
  }

  void _completePaydaySettle(double pendingAmount) {
    if (_stamped || pendingAmount <= 0) return;
    if (ref.read(archiveReadOnlyProvider)) {
      showArchiveReadOnlyMessage(context);
      return;
    }
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    HapticFeedback.heavyImpact();
    ref.read(appControllerProvider.notifier).settleMonth(widget.month, true);
    setState(() {
      _stamped = true;
      _settledMomentAmount = pendingAmount;
    });
    if (disable) {
      _stamp.value = 1.0;
    } else {
      unawaited(_stamp.forward(from: 0));
      unawaited(_sweep.forward(from: 0));
    }
    final rootContext = Navigator.of(context, rootNavigator: true).context;
    _closeTimer?.cancel();
    _closeTimer = Timer(
      disable
          ? const Duration(milliseconds: 320)
          : const Duration(milliseconds: 1050),
      () {
        if (mounted) Navigator.of(context).pop();
        if (rootContext.mounted) {
          AppToast.show(
            rootContext,
            '${formatAmount(_settledMomentAmount, withSymbol: true)} 已落袋，本月收入已更新',
            tone: AppToastTone.warm,
            icon: Icons.verified_rounded,
          );
        }
      },
    );
  }

  Future<void> _confirmTapSettle(double pendingAmount) async {
    if (_stamped || pendingAmount <= 0) return;
    if (ref.read(archiveReadOnlyProvider)) {
      showArchiveReadOnlyMessage(context);
      return;
    }
    final confirmed = await showConfirmDialog(
      context,
      title: '确认落袋结算？',
      description:
          '将待结算的 ${formatAmount(pendingAmount, withSymbol: true)} 全部标记已结算并汇入本月收入。',
      confirmLabel: '落袋结算',
    );
    if (confirmed == true && mounted) {
      _completePaydaySettle(pendingAmount);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final records = ref.watch(recordsProvider);
    final workProfiles = ref.watch(workProfilesProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final summary = getSettlementSummary(records, widget.month, workProfiles);
    final breakdown = getMonthWorkBreakdown(
      records,
      workProfiles,
      widget.month,
    );
    final ratio = summary.total <= 0 ? 0.0 : summary.settled / summary.total;

    // 固定在 SheetScaffold.header 槽位：绝不随内容轻滑滚飞腰斩，
    // 也不再用贴边圆角 ClipRRect 裁切右侧「待结算 ¥21.94」末位数字。
    final summaryHeader = RepaintBoundary(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: Gaps.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.bottomLeft,
                        child: Text(
                          formatAmount(summary.total, withSymbol: true),
                          style: TextStyle(
                            fontSize: 34,
                            height: 1,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0,
                            color: colors.income,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 5, bottom: 4),
                      child: Text(
                        '应得工资',
                        style: TextStyle(fontSize: 12.5, color: colors.text2),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Gaps.md),
                pu.LinearProgressIndicator(value: ratio, minHeight: 6),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '已结算 ${formatAmount(summary.settled, withSymbol: true)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colors.text2,
                          fontFeatures: tabularFigures,
                        ),
                      ),
                    ),
                    const SizedBox(width: Gaps.md),
                    Text(
                      '待结算 ${formatAmount(summary.pending, withSymbol: true)}',
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.text2,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_stamped && !disable)
            Positioned.fill(
              child: IgnorePointer(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.sm),
                  child: CustomPaint(
                    painter: _PaydayChampagneSweepPainter(animation: _sweep),
                  ),
                ),
              ),
            ),
          if (_stamped)
            Positioned(
              top: -2,
              right: 4,
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _stampCurved,
                  builder: (context, child) {
                    final t = disable ? 1.0 : _stampCurved.value;
                    final scale = disable ? 1.0 : (1.42 - 0.42 * t);
                    return Opacity(
                      opacity: t.clamp(0.0, 1.0),
                      child: Transform.scale(scale: scale, child: child),
                    );
                  },
                  child: const _EtchedSettledStamp(),
                ),
              ),
            ),
        ],
      ),
    );

    return SheetScaffold(
      title: '${formatMonthLabel(widget.month)} 工资',
      header: summaryHeader,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: Gaps.sm),
          if (breakdown.isEmpty)
            const EmptyState(title: '本月还没有可结算的工资')
          else
            for (final row in breakdown)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            row.name,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: colors.text,
                            ),
                          ),
                          Text(
                            '${formatHoursValue(row.hours)} ${context.unit.name}',
                            style: TextStyle(fontSize: 12, color: colors.text2),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      formatAmount(row.pay, withSymbol: true),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colors.text,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
          const SizedBox(height: Gaps.xl),
          if (breakdown.isNotEmpty && summary.total <= 0) ...[
            Container(
              padding: const EdgeInsets.fromLTRB(14, 11, 8, 11),
              decoration: ShapeDecoration(
                color: context.colors.warningSoft,
                shape: Radii.shape(Radii.md),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '本月有${context.unit.quantity}记录但未设置${context.unit.rateName}，应得工资为 0。',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: context.colors.text,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  TextActionButton(
                    label: '去设置${context.unit.rateName}',
                    onPressed: _stamped
                        ? null
                        : () {
                            Navigator.of(context).pop();
                            showWorkManager(context);
                          },
                  ),
                ],
              ),
            ),
            const SizedBox(height: Gaps.md),
          ],
          _PaydaySettleButton(
            enabled: summary.pending > 0 && !_stamped,
            settledDone:
                _stamped || (summary.total > 0 && summary.pending <= 0),
            pendingAmount: summary.pending,
            onTapConfirm: () => unawaited(_confirmTapSettle(summary.pending)),
            onHoldComplete: () => _completePaydaySettle(summary.pending),
          ),
          const SizedBox(height: Gaps.md),
          Row(
            children: [
              Expanded(
                child: GhostButton(
                  label: '撤销本月结算',
                  expand: true,
                  onPressed: summary.settled <= 0 || _stamped
                      ? null
                      : () async {
                          if (ref.read(archiveReadOnlyProvider)) {
                            showArchiveReadOnlyMessage(context);
                            return;
                          }
                          final confirmed = await showConfirmDialog(
                            context,
                            title: '撤销本月全部结算？',
                            description: '已生成的工资收入账目会被移除，账本结余会同步变化。',
                            confirmLabel: '撤销结算',
                          );
                          if (confirmed != true || !context.mounted) return;
                          unawaited(HapticFeedback.lightImpact());
                          controller.settleMonth(widget.month, false);
                          if (context.mounted) Navigator.of(context).pop();
                        },
                ),
              ),
              const SizedBox(width: Gaps.md),
              Expanded(
                child: GhostButton(
                  label: '工作与${context.unit.rateName}',
                  icon: Icons.work_outline_rounded,
                  expand: true,
                  onPressed: _stamped
                      ? null
                      : () {
                          Navigator.of(context).pop();
                          showWorkManager(context);
                        },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 发薪日落袋长按盖章按钮：支持轻点确认或长按 0.45s 蓄力（香槟金/主题进度涌动 + 渐强触感）。
class _PaydaySettleButton extends StatefulWidget {
  const _PaydaySettleButton({
    required this.enabled,
    required this.settledDone,
    required this.pendingAmount,
    required this.onTapConfirm,
    required this.onHoldComplete,
  });

  final bool enabled;
  final bool settledDone;
  final double pendingAmount;
  final VoidCallback onTapConfirm;
  final VoidCallback onHoldComplete;

  @override
  State<_PaydaySettleButton> createState() => _PaydaySettleButtonState();
}

class _PaydaySettleButtonState extends State<_PaydaySettleButton>
    with SingleTickerProviderStateMixin {
  static const Duration _holdDuration = Duration(milliseconds: 450);

  late final AnimationController _charge = AnimationController(
    vsync: this,
    duration: _holdDuration,
  );
  bool _holding = false;
  bool _midFired = false;
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    _charge.addListener(_onChargeTick);
    _charge.addStatusListener(_onChargeStatus);
  }

  void _onChargeTick() {
    if (_holding && !_midFired && _charge.value >= 0.50) {
      _midFired = true;
      HapticFeedback.mediumImpact();
    }
  }

  void _onChargeStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _holding && !_completed) {
      _completed = true;
      _holding = false;
      widget.onHoldComplete();
    }
  }

  void _onDown(TapDownDetails details) {
    if (!widget.enabled) return;
    _holding = true;
    _midFired = false;
    _completed = false;
    HapticFeedback.lightImpact();
    unawaited(_charge.forward(from: 0));
  }

  void _onUp(TapUpDetails details) {
    if (!_holding) return;
    _holding = false;
    if (!_completed) {
      unawaited(_charge.reverse());
      // 未蓄满就松手一律按轻点处理：之前 0.16–0.45 秒之间松手既不确认
      // 也没反馈，是一段让人以为按钮坏了的死区。
      if (widget.enabled) widget.onTapConfirm();
    }
  }

  void _onCancel() {
    if (!_holding) return;
    _holding = false;
    if (!_completed) {
      unawaited(_charge.reverse());
    }
  }

  @override
  void dispose() {
    _charge.removeListener(_onChargeTick);
    _charge.removeStatusListener(_onChargeStatus);
    _charge.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled = widget.enabled;
    final shape = Radii.pillShape;
    final baseStart = enabled
        ? Color.lerp(colors.primary, Colors.white, 0.08)!
        : colors.block;
    final baseEnd = enabled
        ? Color.lerp(colors.primary, Colors.black, 0.12)!
        : colors.block;
    final fg = enabled ? colors.onPrimary : colors.text3;

    return Semantics(
      button: true,
      enabled: enabled,
      label: enabled
          ? '落袋结算，轻点或长按蓄力盖章'
          : widget.settledDone
          ? '本月工资已全部结算'
          : '暂无可结算工资',
      onTap: enabled ? widget.onTapConfirm : null,
      child: PrismElasticPress(
        enabled: enabled,
        maxGrowth: 9,
        maxPull: 3.5,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? _onDown : null,
          onTapUp: enabled ? _onUp : null,
          onTapCancel: enabled ? _onCancel : null,
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _charge,
              builder: (context, _) {
                final progress = _charge.value.clamp(0.0, 1.0);
                return ClipPath(
                  clipper: ShapeBorderClipper(shape: shape),
                  child: Container(
                    height: 52,
                    decoration: ShapeDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [baseStart, baseEnd],
                      ),
                      shape: shape.copyWith(
                        side: BorderSide(
                          color: enabled
                              ? Colors.white.withValues(alpha: 0.20)
                              : colors.cardBorder,
                          width: 0.75,
                        ),
                      ),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (enabled && progress > 0.005)
                          FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: progress,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                  colors: [
                                    const Color(0xFFE5C17B)
                                        .withValues(alpha: 0.35),
                                    const Color(0xFFF3D598)
                                        .withValues(alpha: 0.78),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                widget.settledDone
                                    ? Icons.verified_rounded
                                    : Icons.workspace_premium_rounded,
                                size: 18,
                                color: fg,
                              ),
                              const SizedBox(width: 7),
                              Text(
                                widget.settledDone
                                    ? '已落袋结算'
                                    : progress > 0.08
                                    ? '蓄力盖章中…'
                                    : '落袋结算',
                                style: TextStyle(
                                  color: fg,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (enabled && progress <= 0.08) ...[
                                const SizedBox(width: 8),
                                Text(
                                  '长按蓄力 · 轻点确认',
                                  style: TextStyle(
                                    color: fg.withValues(alpha: 0.78),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// 蚀刻风「已落袋」香槟金印章。
class _EtchedSettledStamp extends StatelessWidget {
  const _EtchedSettledStamp();

  static const Color _gold = Color(0xFFD6A856);

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: -12 * 3.1415926 / 180,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: _gold.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _gold.withValues(alpha: 0.85), width: 1.6),
          boxShadow: [
            BoxShadow(color: _gold.withValues(alpha: 0.22), blurRadius: 10),
          ],
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: _gold.withValues(alpha: 0.45),
              width: 0.7,
            ),
          ),
          child: const Text(
            '已落袋',
            style: TextStyle(
              color: _gold,
              fontSize: 14,
              fontWeight: FontWeight.w800,
              letterSpacing: 2.2,
            ),
          ),
        ),
      ),
    );
  }
}

class _PaydayChampagneSweepPainter extends CustomPainter {
  _PaydayChampagneSweepPainter({required this.animation})
    : super(repaint: animation);

  static const Color _champagne = Color(0xFFE8C98A);
  final Animation<double> animation;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    if (t <= 0 || t >= 1) return;
    final bandW = size.width * 0.44;
    final left = -bandW + (size.width + bandW * 2) * t;
    final rect = Rect.fromLTWH(left, 0, bandW, size.height);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          colors: [
            _champagne.withValues(alpha: 0),
            _champagne.withValues(alpha: 0.34),
            _champagne.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_PaydayChampagneSweepPainter old) =>
      old.animation != animation;
}

/// 工作管理：增删改，删除时关联记录归回默认工作（保留时薪快照）。
Future<void> showWorkManager(BuildContext context) {
  return showAppSheet<void>(
    context: context,
    dismissible: false,
    builder: (_) => const WorkManagerSheet(),
  );
}

class WorkManagerSheet extends ConsumerStatefulWidget {
  const WorkManagerSheet({super.key});

  @override
  ConsumerState<WorkManagerSheet> createState() => _WorkManagerSheetState();
}

class _WorkManagerSheetState extends ConsumerState<WorkManagerSheet> {
  late final TextEditingController _name;
  late final TextEditingController _rate;

  /// 正在内联编辑的工作 id；null 表示没有。
  String? _editingId;
  late final TextEditingController _editName;
  late final TextEditingController _editRate;

  /// 新增工作时挑选的 3D 图标键（未挑选则按名称派生）。
  String? _pendingIcon;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController();
    _rate = TextEditingController();
    _editName = TextEditingController();
    _editRate = TextEditingController();
  }

  @override
  void dispose() {
    _name.dispose();
    _rate.dispose();
    _editName.dispose();
    _editRate.dispose();
    super.dispose();
  }

  void _toast(String message) {
    if (!mounted) return;
    AppToast.show(context, message, tone: AppToastTone.warning);
  }

  void _add() {
    if (ref.read(archiveReadOnlyProvider)) {
      _toast('存档当前为只读，请先导入备份恢复');
      return;
    }
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final profileId = createWorkProfileId();
    final parsed = parseRateInput(_rate.text);
    if (parsed is! RateInputOk) {
      _toast((parsed as RateInputError).message);
      return;
    }
    final ok = ref
        .read(appControllerProvider.notifier)
        .saveWorkProfile(
          WorkProfile(id: profileId, name: name, hourlyRate: parsed.rate),
        );
    if (!ok) {
      _toast('已有同名工作');
      return;
    }
    final icon = _pendingIcon;
    final settings = maybeReadSettings(ref);
    if (icon != null && settings != null) {
      unawaited(settings.setEntityIconKey(workEntityId(profileId), icon));
    }
    _pendingIcon = null;
    _name.clear();
    _rate.clear();
  }

  Future<void> _pickNewIcon() async {
    final picked = await showEntityIconPicker(context, current: _pendingIcon);
    if (picked == null || !mounted) return;
    setState(() => _pendingIcon = picked);
  }

  Future<void> _pickProfileIcon(WorkProfile profile) async {
    final settings = maybeReadSettings(ref);
    final current =
        settings?.entityIconKey(workEntityId(profile.id)) ??
        resolveWorkIconKey(profile.name);
    final picked = await showEntityIconPicker(context, current: current);
    if (picked == null || !mounted) return;
    if (settings != null) {
      await settings.setEntityIconKey(workEntityId(profile.id), picked);
    }
    if (mounted) setState(() {});
  }

  /// 进入编辑态：默认工作也允许改名与改时薪（只是不允许删除）。
  void _startEdit(WorkProfile profile) {
    setState(() {
      _editingId = profile.id;
      _editName.text = profile.name;
      _editRate.text = profile.hourlyRate > 0
          ? formatRate(profile.hourlyRate)
          : '';
    });
  }

  void _cancelEdit() {
    setState(() => _editingId = null);
  }

  void _saveEdit(WorkProfile profile) {
    if (ref.read(archiveReadOnlyProvider)) {
      _toast('存档当前为只读，请先导入备份恢复');
      return;
    }
    final name = _editName.text.trim();
    if (name.isEmpty) {
      _toast('工作名称不能为空');
      return;
    }
    final parsed = parseRateInput(_editRate.text);
    if (parsed is! RateInputOk) {
      _toast((parsed as RateInputError).message);
      return;
    }
    final ok = ref
        .read(appControllerProvider.notifier)
        .saveWorkProfile(profile.copyWith(name: name, hourlyRate: parsed.rate));
    if (!ok) {
      _toast('已有同名工作');
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _editingId = null);
  }

  Future<void> _deleteProfile(WorkProfile profile) async {
    if (ref.read(archiveReadOnlyProvider)) {
      _toast('存档当前为只读，请先导入备份恢复');
      return;
    }
    final confirmed = await showConfirmDialog(
      context,
      title: '删除「${profile.name}」？',
      description: kHoursOnly
          ? '关联记录会归回默认工作。'
          : '关联记录会归回默认工作，历史${context.unit.rateName}快照保留。',
      confirmLabel: '删除',
      danger: true,
    );
    if (confirmed == true && mounted) {
      ref.read(appControllerProvider.notifier).deleteWorkProfile(profile.id);
      setState(() => _editingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final workProfiles = ref.watch(workProfilesProvider);
    final settings = maybeWatchSettings(ref);
    Widget buildSheet(BuildContext context) => SheetScaffold(
      title: kHoursOnly ? '工作类型管理' : '工作与${context.unit.rateName}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            kHoursOnly
                ? '可维护常用工作类型，点任意一行修改名称与图标。'
                : '每条记录会保存当时的${context.unit.rateName}快照；'
                      '之后改${context.unit.rateName}不影响历史工资。'
                      '点任意一行可改名称与${context.unit.rateName}。',
            style: TextStyle(fontSize: 12.5, color: colors.text2, height: 1.6),
          ),
          const SizedBox(height: Gaps.lg),
          for (final profile in workProfiles)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: _editingId == profile.id
                  ? _editBlock(profile, settings)
                  : _profileRow(profile, settings),
            ),
          const SizedBox(height: Gaps.xl),
          Text(
            '新增工作',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: colors.text2,
            ),
          ),
          const SizedBox(height: Gaps.sm),
          Row(
            children: [
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _name,
                builder: (context, value, _) {
                  final query = value.text.trim();
                  return Semantics(
                    button: true,
                    label: '选择图标',
                    excludeSemantics: true,
                    child: Pressable(
                      onTap: _pickNewIcon,
                      shape: Radii.pillShape,
                      pressedScale: 0.94,
                      child: EntityIcon(
                        iconKey:
                            _pendingIcon ??
                            resolveWorkIconKey(query.isEmpty ? '工作' : query),
                        size: 44,
                        selected: _pendingIcon != null,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(width: Gaps.sm),
              Expanded(
                flex: 3,
                child: PrismTextField(
                  controller: _name,
                  maxLength: maxWorkNameLength,
                  hintText: '名称',
                ),
              ),
              if (!kHoursOnly) ...[
                const SizedBox(width: Gaps.sm),
                Expanded(
                  flex: 2,
                  child: PrismTextField(
                    controller: _rate,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    hintText: context.unit.rateName,
                  ),
                ),
              ],
              const SizedBox(width: Gaps.sm),
              GhostButton(label: '添加', onPressed: _add),
            ],
          ),
        ],
      ),
    );
    if (settings == null) return buildSheet(context);
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => buildSheet(context),
    );
  }

  Widget _profileRow(WorkProfile profile, AppSettings? settings) {
    final colors = context.colors;
    final isDefault = profile.id == defaultWorkId;
    final iconKey =
        settings?.entityIconKey(workEntityId(profile.id)) ??
        resolveWorkIconKey(profile.name);
    return PrismCard(
      radius: pu.AppCorner.lg,
      onPressed: () => _startEdit(profile),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            EntityIcon(iconKey: iconKey, size: 38),
            const SizedBox(width: Gaps.md),
            Expanded(
              child: Semantics(
                button: true,
                label: '编辑${profile.name}',
                onTap: () => _startEdit(profile),
                excludeSemantics: true,
                child: Text(
                  profile.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: colors.text,
                  ),
                ),
              ),
            ),
            if (!kHoursOnly)
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    profile.hourlyRate > 0
                        ? '¥${formatRate(profile.hourlyRate)}/${context.unit.rateShort}'
                        : '未设${context.unit.rateName}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: profile.hourlyRate > 0
                          ? colors.text2
                          : colors.text3,
                      fontFeatures: tabularFigures,
                    ),
                  ),
                ),
              ),
            const SizedBox(width: 2),
            Icon(Icons.chevron_right_rounded, size: 18, color: colors.text3),
            if (isDefault)
              const SizedBox(width: 40)
            else
              Semantics(
                button: true,
                label: '删除${profile.name}',
                onTap: () => _deleteProfile(profile),
                excludeSemantics: true,
                child: Pressable(
                  onTap: () => _deleteProfile(profile),
                  pressedScale: 0.90,
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: colors.text3,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _editBlock(WorkProfile profile, AppSettings? settings) {
    final colors = context.colors;
    return PrismCard(
      radius: pu.AppCorner.lg,
      fill: context.colors.block,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Semantics(
                button: true,
                label: '更换图标',
                excludeSemantics: true,
                child: Pressable(
                  onTap: () => _pickProfileIcon(profile),
                  shape: Radii.pillShape,
                  pressedScale: 0.94,
                  child: EntityIcon(
                    iconKey:
                        settings?.entityIconKey(workEntityId(profile.id)) ??
                        resolveWorkIconKey(profile.name),
                    size: 40,
                    selected: true,
                  ),
                ),
              ),
              const SizedBox(width: Gaps.sm),
              Expanded(
                flex: 3,
                child: PrismTextField(
                  controller: _editName,
                  autofocus: true,
                  maxLength: maxWorkNameLength,
                  textInputAction: TextInputAction.done,
                  hintText: '名称',
                ),
              ),
              if (!kHoursOnly) ...[
                const SizedBox(width: Gaps.sm),
                Expanded(
                  flex: 2,
                  child: PrismTextField(
                    controller: _editRate,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.done,
                    hintText: context.unit.rateName,
                    onSubmitted: (_) => _saveEdit(profile),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            kHoursOnly
                ? (profile.id == defaultWorkId
                      ? '默认工作不可删除；点左侧图标可更换样式'
                      : '点左侧图标可更换样式')
                : (profile.id == defaultWorkId
                      ? '默认工作不可删除；改${context.unit.rateName}只影响未结算记录'
                      : '改${context.unit.rateName}只影响未结算记录，已结算保留旧价'),
            style: TextStyle(fontSize: 11.5, color: colors.text3, height: 1.4),
          ),
          const SizedBox(height: Gaps.sm),
          Row(
            children: [
              if (profile.id != defaultWorkId) ...[
                GhostButton(
                  label: '删除',
                  danger: true,
                  onPressed: () => _deleteProfile(profile),
                ),
                const SizedBox(width: Gaps.sm),
              ],
              const Spacer(),
              GhostButton(label: '取消', onPressed: _cancelEdit),
              const SizedBox(width: Gaps.sm),
              PrimaryButton(label: '保存', onPressed: () => _saveEdit(profile)),
            ],
          ),
        ],
      ),
    );
  }
}
