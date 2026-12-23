import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_version.dart';
import '../../core/formatters.dart';
import '../../core/measure_unit.dart';
import '../../core/motion.dart';
import '../../core/theme_tokens.dart';
import '../../data/models.dart';
import '../../state/app_controller.dart';
import '../../ui/entity_icon.dart';
import '../../ui/pinned_header.dart';
import '../../ui/sheet.dart';
import '../../ui/toast.dart';
import '../../ui/prism_widgets.dart';

/// 应用包名（与 `android/app/build.gradle.kts` 的 `applicationId` 一致）。
const String kPackageName = 'com.myhours.app';

/// 项目仓库地址。
const String kRepoUrl = 'github.com/hiocobueno653-pixel/my-hours';

/// 关于时页：品牌区、版本与数据说明、开源致谢与隐私承诺。
class AboutPage extends ConsumerStatefulWidget {
  const AboutPage({super.key, required this.onBack});

  final VoidCallback onBack;

  @override
  ConsumerState<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends ConsumerState<AboutPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController.unbounded(
    vsync: this,
    value: 0.0,
  );
  int _tapCount = 0;
  DateTime? _lastTap;

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  String get _variantLabel => kHoursOnly ? '仅工时版' : '完整版';

  String get _buildSummary => '$_variantLabel · $kPackageName';

  void _copy(String text, String hint) {
    Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.selectionClick();
    AppToast.show(context, hint, tone: AppToastTone.success);
  }

  bool _imprintOpen = false;

  /// 图标连点 5 次触发「时光印记」彩蛋；日常点击只做一次轻弹。
  void _onIconTap() {
    final now = DateTime.now();
    final last = _lastTap;
    if (last == null || now.difference(last) > const Duration(seconds: 2)) {
      _tapCount = 0;
    }
    _lastTap = now;
    _tapCount++;
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_tapCount < 5) {
      HapticFeedback.lightImpact();
      _rotate(_spin.value + 0.10, disable);
      return;
    }
    _tapCount = 0;
    if (_imprintOpen) return;
    _imprintOpen = true;
    HapticFeedback.mediumImpact();
    _rotate(_spin.value + 1.0, disable);
    final delay = motionDuration(Timings.slow, disableAnimations: disable);
    unawaited(
      Future<void>.delayed(delay, () async {
        if (!mounted) {
          _imprintOpen = false;
          return;
        }
        unawaited(HapticFeedback.heavyImpact());
        try {
          await _showTimeImprint();
        } finally {
          _imprintOpen = false;
        }
      }),
    );
  }

  void _rotate(double target, bool disable) {
    if (disable) {
      _spin.value = target;
      return;
    }
    _spin.animateWith(
      SpringSimulation(LiquidSprings.bouncy, _spin.value, target, 0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.page,
      body: AppPageBackground(
        child: LiquidBackdropScaffold(
          body: ListView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: EdgeInsets.only(
              top: PinnedSubHeader.contentTopPadding(context) + Gaps.lg,
              bottom: MediaQuery.paddingOf(context).bottom + 40,
            ),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gaps.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _BrandBlock(
                      spin: _spin,
                      onIconTap: _onIconTap,
                      variantLabel: _variantLabel,
                      onVersionTap: () => _copy(
                        '时页 TIMEPAGE v$kAppVersion · $_buildSummary',
                        '已复制版本信息',
                      ),
                      onChangelog: _showChangelog,
                    ),
                    const SizedBox(height: Gaps.xl),
                    const SectionHeading(title: '版本与数据'),
                    GlassCard(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        children: [
                          ListRow(
                            title: '本地存储机制',
                            subtitle: '应用私有 JSON · 三代容错备份 · 7 天每日快照',
                            leading: const LineIconBadge(
                              icon: Icons.shield_outlined,
                            ),
                            showChevron: true,
                            onTap: _showStorageInfo,
                          ),
                          Divider(
                            height: 1,
                            color: colors.divider,
                            indent: 64,
                            endIndent: 16,
                          ),
                          ListRow(
                            title: '当前构建信息',
                            subtitle: _buildSummary,
                            leading: const LineIconBadge(
                              icon: Icons.memory_rounded,
                            ),
                            trailing: Icon(
                              Icons.copy_rounded,
                              size: 16,
                              color: colors.text3,
                            ),
                            onTap: () => _copy(_buildSummary, '已复制构建信息'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: Gaps.lg),
                    const SectionHeading(title: '更多'),
                    GlassCard(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        children: [
                          ListRow(
                            title: '项目仓库',
                            subtitle: kRepoUrl,
                            leading: const LineIconBadge(
                              icon: Icons.code_rounded,
                            ),
                            showChevron: true,
                            onTap: () => _copy('https://$kRepoUrl', '已复制仓库链接'),
                          ),
                          Divider(
                            height: 1,
                            color: colors.divider,
                            indent: 64,
                            endIndent: 16,
                          ),
                          ListRow(
                            title: '开源许可',
                            subtitle:
                                'Flutter、Riverpod、FluidGlass、Fluent Emoji',
                            leading: const LineIconBadge(
                              icon: Icons.article_outlined,
                            ),
                            showChevron: true,
                            onTap: _showLicenses,
                          ),
                          Divider(
                            height: 1,
                            color: colors.divider,
                            indent: 64,
                            endIndent: 16,
                          ),
                          ListRow(
                            title: '隐私承诺',
                            subtitle: '数据 100% 留存本机，零追踪、零上传',
                            leading: const LineIconBadge(
                              icon: Icons.lock_outline_rounded,
                            ),
                            showChevron: true,
                            onTap: _showPrivacy,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          overlays: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: PinnedSubHeader(title: '关于', onBack: widget.onBack),
            ),
          ],
        ),
      ),
    );
  }

  void _showInfoSheet(String title, List<Widget> children) {
    showAppSheet<void>(
      context: context,
      builder: (sheetContext) => SheetScaffold(
        title: title,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      ),
    );
  }

  void _showChangelog() {
    _showInfoSheet('更新日志', [
      for (final entry in _changelog) ...[
        _ChangelogEntry(version: entry.$1, notes: entry.$2),
        const SizedBox(height: Gaps.md),
      ],
    ]);
  }

  void _showStorageInfo() {
    _showInfoSheet('本地存储机制', [
      _InfoParagraph(
        title: '应用私有 JSON',
        body: '所有记录写入应用私有目录下的单个 JSON 文件，不经过任何服务器。',
      ),
      const SizedBox(height: Gaps.md),
      _InfoParagraph(title: '三代容错备份', body: '每次写盘后保留最近三代完整备份，写到一半被中断也能从上一代恢复。'),
      const SizedBox(height: Gaps.md),
      _InfoParagraph(
        title: '7 天每日快照',
        body: '每天首次启动自动留一份快照，误删或覆盖后可以回到 7 天内的任意一天。',
      ),
    ]);
  }

  void _showLicenses() {
    _showInfoSheet('开源许可', [
      for (final entry in _licenses) ...[
        _InfoParagraph(title: entry.$1, body: entry.$2),
        const SizedBox(height: Gaps.md),
      ],
    ]);
  }

  void _showPrivacy() {
    _showInfoSheet('隐私承诺', [
      _InfoParagraph(
        title: '数据 100% 留存本机',
        body: '时页不申请账号、不联网、不收集设备信息；导出与分享完全由你手动触发。',
      ),
      const SizedBox(height: Gaps.md),
      _InfoParagraph(title: '删除即删除', body: '卸载应用或清空数据后，本机不再保留任何记录；备份文件由你自己保管。'),
    ]);
  }

  /// 时光印记彩蛋：相伴天数、历史总工时与等价换算。
  Future<void> _showTimeImprint() {
    final records = ref.read(recordsProvider);
    final entries = kHoursOnly
        ? const <LedgerEntry>[]
        : ref.read(entriesProvider);
    DateTime? earliest;
    var totalHours = 0.0;
    for (final record in records) {
      final date = DateTime.tryParse(record.date);
      if (date != null && (earliest == null || date.isBefore(earliest))) {
        earliest = date;
      }
      totalHours += record.hours;
    }
    for (final entry in entries) {
      final date = DateTime.tryParse(entry.date);
      if (date != null && (earliest == null || date.isBefore(earliest))) {
        earliest = date;
      }
    }
    final now = DateTime.now();
    final days = earliest == null
        ? 0
        : now
                  .difference(
                    DateTime(earliest.year, earliest.month, earliest.day),
                  )
                  .inDays +
              1;
    final unit = context.unit;
    final equivalences = (totalHours <= 0 || unit.id != 'hours')
        ? const <String>[]
        : <String>[
            '≈ ${(totalHours / 8).toStringAsFixed(1)} 个标准工作日',
            '≈ ${(totalHours / 2).round()} 部电影的时间',
          ];
    return showAppSheet<void>(
      context: context,
      builder: (sheetContext) => SheetScaffold(
        title: '时光印记',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              earliest == null ? '时间正等你落笔。' : '我们已经相伴 $days 天。',
              style: TextStyle(
                fontSize: TypeScale.title,
                fontWeight: FontWeight.w700,
                color: sheetContext.colors.text,
              ),
            ),
            const SizedBox(height: Gaps.sm),
            Text(
              totalHours <= 0
                  ? '还没有记录——第一条记录会是最好的开始。'
                  : '历史累计 ${formatHoursValue(totalHours)}${unit.name}。',
              style: TextStyle(
                fontSize: TypeScale.label,
                color: sheetContext.colors.text2,
              ),
            ),
            if (equivalences.isNotEmpty) ...[
              const SizedBox(height: Gaps.md),
              for (final line in equivalences) ...[
                Row(
                  children: [
                    Icon(
                      Icons.tune_rounded,
                      size: 15,
                      color: sheetContext.colors.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        line,
                        style: TextStyle(
                          fontSize: TypeScale.label,
                          color: sheetContext.colors.text2,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

const List<(String, List<String>)> _changelog = [
  (
    '1.8.21',
    [
      '底部导航选中态恢复为 prism_ui 按主题生成的同色系底色，不再显示收入绿色',
      '顶栏标题收敛至页级比例（主页面 24dp、二级页 20dp），加大顶栏按钮与底部加号按钮的边界留白',
      '窄屏优先压缩月份文字，并保留左右切换、搜索、更多的 44dp 触控区',
    ],
  ),
  (
    '1.8.19',
    [
      '优化首页、账本与统计页面的卡片间距和信息层级',
      '顶栏采用完整遮挡和 24dp 渐隐，滚动时文字不再透过标题',
      '窄屏大字时，“我的”月度指标自动分行显示',
    ],
  ),
  (
    '1.8.18',
    [
      '我的、主题、设置、备份与首页工作台全面改用 prism_ui 组件、超椭圆卡片和统一文字层级',
      '底部导航改为 prism_ui NavigationDock 四入口 + 独立液态玻璃记一笔圆钮，固定底栏与减少动效自动降级为纯表面',
      '顶栏、菜单、弹层全部切到 prism_ui：FloatingHeader 纯渐变遮罩、锚点菜单、可拖拽底部弹层与键盘让位',
      '修复首页快捷工时无法点击、空内容弹层宽度塌陷、小屏记一笔键盘遮挡与溢出',
    ],
  ),
  (
    '1.8.17',
    [
      '应用根改用 prism_ui.PrismApp：主题、ViewScope 与单一 LiquidGlassHost 全部由其提供',
      '确认弹窗、底部弹层、二级页路由与顶栏分别改用 AlertDialog / showSheet / HomeRoute / AppBar',
      '补充 prism_ui 中文 UiLocalizations，避免组件文案断言与英文残留',
    ],
  ),
  (
    '1.8.16',
    [
      '整站 UI 按 prism_ui 设计系统重做：卡片、分段选择、开关、按钮与标题统一采用其组件与文字层级',
      '玻璃材质统一为 prism_ui LiquidGlass；NavigationDock 与独立记一笔圆钮同档 pill 材质',
      '业务数据与功能保持不变，版本 1.8.16+52',
    ],
  ),
  (
    '1.8.15',
    [
      '接入 prism_ui 液态玻璃与 NavigationDock：透镜随指滑动、弹性放大回弹',
      '「记一笔」独立为右侧玻璃圆钮，与底栏共用同一档 pill 玻璃材质',
      '引入 prism_ui 0.1.3（GPL-3.0）适配 Flutter 3.47，保留原数据与功能',
    ],
  ),
  (
    '1.8.14',
    [
      '顶栏按钮、弹出菜单、底部导航和新增按钮统一中性玻璃材质与边缘光泽',
      '首页调整为今日工作台、本月概览、月历与日期详情，日期详情并入月历卡片',
      '纯色与减少动效模式使用一致的实底导航表面，跳过模糊与折射',
    ],
  ),
  (
    '1.8.13',
    [
      '首页日目标改为横向进度条，直接显示目标、完成比例与超额状态',
      '计时胶囊统一开始、暂停与收工的弹性切换，支持滑动开工',
      '优化玻璃边缘、按钮触感和日历详情切换，支持减少动态效果',
    ],
  ),
  (
    '1.8.12',
    [
      '账本检索升级：空格组合条件（分类 / 备注 / 金额 / 日期 / 心情）即时收窄，筛选后显示笔数与净额，搜索时收起月概览把空间留给流水',
      '记一笔计算器改为「算式 + 超大结果」两行显示，支持退格撤销运算符；短屏把金额与分类并入同一滚动区，输入法收起后才放回数字键盘',
      '快捷「+」在悬浮、固定、平板侧栏三套导航中统一可用，纯工时版直达今日记录；取消记账不再切换阅读月份',
      '卡片短屏与大字适配：月历抬头、单日净额、我的页结算、筛选小计、日期分组与分类网格均可换行或自适应列数，不再被截断',
      '交互健壮性：弹窗/弹层按返回先读实时草稿再确认，内层弹层退场不误关外层；隐藏页签不再抢返回与焦点；水滴菜单退场后回调失效自动跳过',
      '存储收敛：后台写队列只保留一笔完成；启动对账不再丢弃同轮新编辑；备份损坏回退后重试绝不轮转坏主文件；导入与清空前先冲刷并等待写入',
      '统计与动效：年度成就卡正文不再被表盘刻纹压住，短屏常驻翻面/隐藏金额/保存操作，内嵌卡横向倾斜让出竖向滚动；减少动效下主题快照立即释放',
    ],
  ),
  (
    '1.8.11',
    [
      '实装苹果 iOS 26 级液态水滴拉丝动效：全站水滴菜单（首页/账本/长按/主题下拉）采用 GPU SDF 融合场，从触发钮出芽拉丝绽放、动态高斯去模糊显字、边缘光学折射并对称倒吸回钮',
      '账本页搜索栏升级水平水滴细胞分裂形变：搜索胶囊向左拉伸同时右端吐芽分裂出独立关闭圆钮，中段凹面玻璃水桥自然绷断，全程零叠字且静止零功耗',
    ],
  ),
  (
    '1.8.10',
    [
      '首页秩序重铸：去除多余彩色线框描边、默认双列对称月指标卡、紧致 Hero 与打卡滑轨，让整月日历自然浮现于首屏',
      '月历美学升级：补齐未来日期统一浅底网格、修复蓝底橙字红点撞色、为左右滑月增加清晰分页间距、历史月自动隐藏「今日账目」',
      '修复账本退出搜索顶栏叠字、分段滑块（Segmented）白胶囊冲出轨道边界、单边支出刺眼红杠与统计页「累计工资」口径混淆',
      '优化分类管理底部安全区留白、纯黑模式浅色禁用灰化呈现与水滴子菜单呼吸间距',
    ],
  ),
  (
    '1.8.9',
    [
      '修复顶栏按钮首次点击失灵与记一笔点备注栏被卸载，补齐水滴菜单张力动效与全局按钮质感',
      '修复日期滚轮遮挡选中项、主题二次切换快照失效、搜索栏弹簧断言、图表窄屏裁切与多处焦点双边框',
      '精修账本页与工资结算面板排版，统一负金额显示与计量单位口径，去除冗余 AI 文案与图标',
      '全面降功耗优化：移除闲置 BackdropLayer/BackdropFilter、后台冻结计时器与动效、合批金属纹理与图表缓存',
    ],
  ),
  (
    '1.8.8',
    [
      '首页 Hero 工作台双态变身（待机瓷白 ↔ 专注深曜）与物理打卡滑轨',
      '真金属多层光学 3D 年度成就实体卡、沉浸舞台微光与四档锻造阶梯',
      '新增收工回执、语境陪伴、发薪日长按盖章、微光热力月历、本月心愿与消费心情',
      '全站轻量悬浮胶囊提示、顶栏实底防穿帮、主题下拉与分类图标全面精修',
    ],
  ),
  (
    '1.8.7',
    [
      '统计页去重，年度成就卡成为唯一年度主视觉',
      '顶栏玻璃停止折射底层画面，遮罩收口不再切出蓝带',
      '切 Tab 短距视差、全站错峰入场与切年方向过渡',
      '日历未来日期减重，快捷金额条右缘渐隐',
    ],
  ),
  ('1.8.6', ['Hero 卡与流体计时胶囊', '3D 分类图标', '年度成就实体卡与关于页']),
  ('1.8.5', ['轻秩序视觉重构与双轨图标体系', '内置计算器键盘记账', '异步串行落盘与防抖写入']),
  ('1.8.4', ['统一顶底渐进柔雾遮罩', '全站液态玻璃材质令牌', '修复顶栏与底栏遮罩硬切线']),
  ('1.8.3', ['弹簧形变计时按钮与光晕', '固定顶底 Sheet 与日期胶囊', '无障碍点击热区放大']),
  ('1.8.0', ['iOS 26 液态玻璃全站改版', '水滴弹簧动效体系', '减少动效模式支持']),
];

const List<(String, String)> _licenses = [
  ('Flutter', 'BSD-3-Clause · Google'),
  ('Riverpod', 'MIT · Remi Rousselet'),
  ('FluidGlass', 'Apache-2.0'),
  ('Fluent Emoji（3D 图标）', 'MIT · Microsoft'),
  ('Outfit 字体', 'SIL Open Font License 1.1'),
];

class _BrandBlock extends StatelessWidget {
  const _BrandBlock({
    required this.spin,
    required this.onIconTap,
    required this.onVersionTap,
    required this.onChangelog,
    required this.variantLabel,
  });

  final Animation<double> spin;
  final VoidCallback onIconTap;
  final VoidCallback onVersionTap;
  final VoidCallback onChangelog;
  final String variantLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final iconShape = Radii.shape(26);
    return Column(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onIconTap,
          child: AnimatedBuilder(
            animation: spin,
            builder: (context, child) =>
                Transform.rotate(angle: spin.value * 2 * math.pi, child: child),
            child: Container(
              width: 88,
              height: 88,
              decoration: ShapeDecoration(
                color: colors.card,
                shape: iconShape,
                shadows: context.floatingShadows,
              ),
              child: ClipPath(
                clipper: ShapeBorderClipper(shape: iconShape),
                child: Image.asset(
                  'assets/brand/app_icon.png',
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) => Icon(
                    Icons.schedule_rounded,
                    size: 40,
                    color: colors.primary,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: Gaps.lg),
        Text(
          '时页 TIMEPAGE',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: TypeScale.section,
            fontWeight: FontWeight.w700,
            color: colors.text,
          ),
        ),
        const SizedBox(height: Gaps.sm),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Pressable(
              onTap: onVersionTap,
              shape: Radii.pillShape,
              pressedScale: 0.96,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: ShapeDecoration(
                  color: colors.primary,
                  shape: Radii.pillShape,
                ),
                child: Text(
                  'v$kAppVersion',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: colors.onPrimary,
                    fontFeatures: tabularFigures,
                  ),
                ),
              ),
            ),
            const SizedBox(width: Gaps.sm),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: ShapeDecoration(
                color: colors.block,
                shape: Radii.pillShape,
              ),
              child: Text(
                variantLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.text2,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: Gaps.md),
        Text(
          '记录时间，记下生活。',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: TypeScale.label, color: colors.text2),
        ),
        const SizedBox(height: 2),
        Text(
          '纯本地离线存储，无账号、无广告。',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: TypeScale.label, color: colors.text2),
        ),
        const SizedBox(height: Gaps.lg),
        Pressable(
          onTap: onChangelog,
          shape: Radii.pillShape,
          pressedScale: 0.97,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: ShapeDecoration(
              color: colors.card,
              shape: Radii.pillShape.copyWith(
                side: BorderSide(color: colors.cardBorder, width: 0.5),
              ),
              shadows: context.shadows,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.history_rounded, size: 16, color: colors.text2),
                const SizedBox(width: 6),
                Text(
                  '查看更新日志',
                  style: TextStyle(
                    fontSize: TypeScale.label,
                    fontWeight: FontWeight.w600,
                    color: colors.text,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ChangelogEntry extends StatelessWidget {
  const _ChangelogEntry({required this.version, required this.notes});

  final String version;
  final List<String> notes;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'v$version',
              style: TextStyle(
                fontSize: TypeScale.label,
                fontWeight: FontWeight.w700,
                color: colors.text,
                fontFeatures: tabularFigures,
              ),
            ),
            if (version == kAppVersion) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: ShapeDecoration(
                  color: colors.primaryContainer,
                  shape: Radii.pillShape,
                ),
                child: Text(
                  '当前',
                  style: TextStyle(
                    fontSize: TypeScale.micro,
                    fontWeight: FontWeight.w600,
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        for (final note in notes)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('· ', style: TextStyle(color: colors.text3, fontSize: 13)),
                Expanded(
                  child: Text(
                    note,
                    style: TextStyle(
                      fontSize: TypeScale.label,
                      color: colors.text2,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _InfoParagraph extends StatelessWidget {
  const _InfoParagraph({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: TypeScale.label,
            fontWeight: FontWeight.w700,
            color: colors.text,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          body,
          style: TextStyle(
            fontSize: TypeScale.label,
            color: colors.text2,
            height: 1.45,
          ),
        ),
      ],
    );
  }
}
