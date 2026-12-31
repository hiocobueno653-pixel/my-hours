import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../../core/app_version.dart';
import '../../core/formatters.dart';
import '../../core/measure_unit.dart';
import '../../core/motion.dart';
import '../../core/theme_tokens.dart';
import '../../data/models.dart';
import '../../state/app_controller.dart';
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
    return PrismPageScaffold(
      title: '关于',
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
                const SizedBox(height: Gaps.sm),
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
                const SizedBox(height: Gaps.lg),
                const SectionHeading(title: '版本与数据'),
                PrismGroupCard(
                  children: [
                    ListRow(
                      title: '本地存储机制',
                      subtitle: '应用私有 JSON · 三代容错备份 · 7 天每日快照',
                      leading: const PrismIconBadge(
                        icon: Icons.shield_outlined,
                      ),
                      showChevron: true,
                      onTap: _showStorageInfo,
                    ),
                    ListRow(
                      title: '当前构建信息',
                      subtitle: _buildSummary,
                      leading: const PrismIconBadge(icon: Icons.memory_rounded),
                      trailing: Icon(
                        Icons.copy_rounded,
                        size: 16,
                        color: colors.text3,
                      ),
                      onTap: () => _copy(_buildSummary, '已复制构建信息'),
                    ),
                  ],
                ),
                const SizedBox(height: Gaps.sm),
                const SectionHeading(title: '更多'),
                PrismGroupCard(
                  children: [
                    ListRow(
                      title: '项目仓库',
                      subtitle: kRepoUrl,
                      leading: const PrismIconBadge(icon: Icons.code_rounded),
                      showChevron: true,
                      onTap: () => _copy('https://$kRepoUrl', '已复制仓库链接'),
                    ),
                    ListRow(
                      title: '开源许可',
                      subtitle: 'Flutter、Riverpod、prism_ui (GPL-3.0)、FluidGlass、Fluent Emoji',
                      leading: const PrismIconBadge(
                        icon: Icons.article_outlined,
                      ),
                      showChevron: true,
                      onTap: _showLicenses,
                    ),
                    ListRow(
                      title: '隐私承诺',
                      subtitle: '数据 100% 留存本机，零追踪、零上传',
                      leading: const PrismIconBadge(
                        icon: Icons.lock_outline_rounded,
                      ),
                      showChevron: true,
                      onTap: _showPrivacy,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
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
    '1.8.25',
    [
      '修复保存失败后点击「重试」没有真正重新写入、错误提示提前消失或无法解除的问题；存储空间恢复后可以重新保存最新改动',
      '导入备份、恢复本机快照与清空数据会先等待之前的保存完成，旧的后台写入不再覆盖刚导入或刚清空的数据；导入前现场备份失败时会取消导入并保留原数据',
      '首页快捷记工、日历一键记工、日编辑器与计时收工等全部入口统一保存当时的时薪快照，切换工作时改用新工作的有效时薪',
      '收工时会先确认工时已写入本地再结束计时；新增中断恢复机制，应用在收工过程中被关闭也不会丢工时或重复记工',
      '工资对账更可靠：每个已结算日期只保留一条正确的工资账目，重复启动不会重复生成收入',
      '备份导入区分合法空备份与损坏备份，重复记录与重复 ID 统一去重并计入跳过数量；导入后回读磁盘校验并展示对账结果',
      '性能与稳定性优化：工资对账改为线性处理，加固日期、备注与账目数据校验',
    ],
  ),
  (
    '1.8.24',
    [
      '分层解耦：日历工具下沉 core，图表上移 ui，预算、工资、分类、导出与记账编辑器收拢到 features/shared，功能模块之间不再互相依赖；新增分层架构守护测试',
      '全站卡片默认内边距 16→12，首页今日卡、月度指标卡、月历卡与账本「本月结余」卡整体压矮，留白更紧凑',
      '首页今日卡主数字与计时胶囊收小、账本结余数字 42→34，一屏即可看到今日卡、指标卡与整张月历',
      '修复窄屏大字下月历两位数日期与工时文字换行溢出',
    ],
  ),
  (
    '1.8.23',
    [
      '基于 1.8.21 重新打磨：除页面原始纯色背景外，全站所有页面卡片（含「我的」、工时、账本、统计、设置、主题、备份、关于、欢迎页与全部弹层）统一升级为 prism_ui LiquidGlass 液态玻璃材质',
      '全站按钮与可点击面统一使用 prism_ui ElasticPress 弹簧弹性动画与 PressSurface 按压反馈，覆盖主/次按钮、图标键、设置与列表开关行、筛选胶囊、芯片、数字键盘、底部 Dock 与侧栏',
      '弹层骨架改为 SheetToolBar 顺序布局，修复标题与内容叠放截断；dismissible: false 表单弹层在 prism 正式路径生效；输入框统一 pu.TextField；日详情删除改用 prism 撤销条',
      '统计页内嵌年度成就卡玻璃化；修复计时收益胶囊在浅色玻璃上的对比度；保留 1.8.21 顶栏比例、20dp 边距、Dock 配色与原生 FloatingHeader 遮罩',
    ],
  ),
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
  ('prism_ui', 'GPL-3.0 · chen08209'),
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
    return Column(
      children: [
        Pressable(
          onTap: onIconTap,
          shape: Radii.shape(26),
          pressedScale: 0.92,
          child: AnimatedBuilder(
            animation: spin,
            builder: (context, child) =>
                Transform.rotate(angle: spin.value * 2 * math.pi, child: child),
            child: SizedBox.square(
              dimension: 92,
              child: ClipRSuperellipse(
                borderRadius: BorderRadius.circular(26),
                child: Image.asset(
                  'assets/brand/app_icon.png',
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) => PrismCard(
                    radius: 26,
                    padding: EdgeInsets.zero,
                    child: Icon(
                      Icons.schedule_rounded,
                      size: 40,
                      color: colors.primary,
                    ),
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
                color: colors.primaryContainer.withValues(alpha: 0.55),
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
              color: colors.primaryContainer.withValues(alpha: 0.45),
              shape: Radii.pillShape,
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
