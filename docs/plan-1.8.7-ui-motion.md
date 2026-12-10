# 时页 1.8.7 · 视觉收口与动效提活 · 执行计划

> 执行者：DeepSeek V4.1 Flash。
> 基线：`main@cc9b5af`（v1.8.6），`dart analyze` 零 issue（已实测）。
> 依据：2026-12-10 23:11 真机 37 秒录屏逐帧诊断 + v1.8.6 代码核验（全部锚点与 API 已实测确认）。

---

## 0. 必读：环境、红线、工作方式

### 0.1 环境（本机真实情况）
- 仓库：`/root/workspace/my-hours`，Flutter 代码在 `flutter_app/`，分支 `main` 已同步到 `origin/main`（`cc9b5af`）。
- **本机无可用 `flutter` 命令**（aarch64 proot，x64 `flutter_tester` 在 qemu 下会因 `/proc/self/maps` 崩）。
- 静态分析用原生 arm64 Dart（与 `flutter analyze` 等价，同一 analyzer 与 `package_config.json`）：
  ```bash
  cd /root/workspace/my-hours/flutter_app
  FLUTTER_ROOT=/root/sdk/flutter /root/sdk/dart-arm64/dart-sdk/bin/dart analyze
  ```
- **Widget 测试交给 GitHub CI**：推分支开 Draft PR 到 `main`，`.github/workflows/flutter.yml` 的 `check` job 会跑 `flutter analyze` + 完整版与只记工时版两轮 `flutter test`。用 `gh run watch` 盯结果（`gh` 已登录）。

### 0.2 红线（违反任何一条必须回滚）
1. **不加依赖**：`pubspec.yaml` 只允许改 `version:` 这一行。
2. **不动数据层**：不碰 `lib/data/`，不改任何金额、工时计算口径。provider 只读不改语义。
3. **动效令牌纪律**：组件里禁止裸 `Duration(milliseconds: …)` 与裸 `Cubic(...)`，一律使用 `lib/core/motion.dart` 里的 `Timings`、`Curves2`、`LiquidSprings`。
4. **尊重「移除动画」**：时长走 `motionDuration(...)`，或在 `MediaQuery.maybeDisableAnimationsOf(context) == true` 时直接落终态。
5. **透明度严禁过冲**：`FadeTransition` 的动画曲线**绝对不能**直接传会过冲 > 1.0 的 `SpringCurve`（否则 debug/test 模式会触发 `opacity <= 1.0` 断言崩掉）；位移/缩放用弹簧，透明度用 `Curves2.out`。
6. **禁止盲改整文件**：改前先按本文锚点 `grep` 核对上下文，只做精准局部修改。
7. **每完成一个任务跑一次 `dart analyze`**，零 issue 再进下一项。
8. **兼顾 `kHoursOnly` 变体**：凡涉及收入/支出/金额 UI，必须保留 `kHoursOnly` 分支。

### 0.3 分支与提交节奏
- 新建分支：`git checkout -b ui/1.8.7-polish`
- 每完成一个阶段（P0 / P1 / P2 / P3 / P4）提交一次，格式 `feat(ui): …` / `fix(ui): …`。
- P0 完成后立即 push 并建 Draft PR：
  ```bash
  gh pr create --draft --base main \
    --title "时页 1.8.7 视觉收口与动效提活" \
    --body "执行计划见 docs/plan-1.8.7-ui-motion.md"
  ```
- 之后每阶段推一次，保持 CI `check` 全绿。最终把 Draft PR 改为 Ready，**不要自行合并，也不要打 tag**。

---

## 1. 录屏逐帧诊断（问题清单 A–I）

| # | 录屏现象（时间点） | 已核实代码根因 | 阶段 |
|---|---|---|---|
| A | 统计页「全年工时」大卡与「年度成就」卡完全重复：0.13h、出勤 1 天在相邻两张卡各写一遍（00:17–00:23） | `stats_page.dart` 先渲染 `studioHeroDecoration` 全年工时大卡（含 `_YearActivityMatrix` 与收支三栏），紧接又放 `YearAchievementCard`（同款总工时 + 出勤/日均 + 12 月柱阵） | P0 |
| B | 工时页上滑时，蓝色 Hero 顶边钻到顶栏下方形成蓝色断带；关于页上滑时蓝标透出半透明切痕（00:05–00:09、00:32） | `HeaderChrome` 尾段 `kHeaderVeilTail = 30` 偏长且中段 alpha 仅 `0.62 / 0.28 / 0.08`，高饱和内容直接透出 | P1 |
| C | 顶栏 `< 12月 > ···` 胶囊随下方内容滚动被「染蓝」再被「染成灰黑」（00:05、00:09–00:14） | `GlassActionGroup` / `HeaderGlassSurface` 底层 `LiquidGlassSurface` 默认 `refract: true`，采样的是**顶栏遮罩之前**的 `BackdropLayer`，直接把蓝色 Hero 与黑色计时胶囊折射进顶栏按钮 | P1 |
| D | 工时 Hero 切换状态时（00:03–00:04「计时中 → 计时已暂停」）主数字 `0.13` 与副标题叠出双影 | `work_bento_header.dart` 两处 `AnimatedSwitcher` 都是 0→1 全程交叉淡化，中段新旧 child 各占 ~50% 透明度 | P2 |
| E | 整体动效「偏硬、不灵动」 | ① 切 Tab 是 100% 整屏横推 320ms（`app.dart`）；② 已写好的入场错峰组件 `RevealOnMount`（`widgets.dart`）**全站 0 处调用**；③ 绝大多数交互都压在无弹性短淡化 `Curves2.out` 上；④ 统计页切年份直接硬切数字无方向过渡 | P2 |
| F | 年度成就卡拖拽倾斜回弹存在监听泄漏 | `year_achievement_card.dart` 的 `_onPanEnd` 每次都重复 `_tiltX.addListener(_syncTilt)` / `_tiltY.addListener(_syncTilt)` 且从不移除，拖 N 次每帧多跑 N 倍回调 | P2 |
| G | 日历下半截未来日期全是实心灰块，视觉发闷（00:02–00:15） | `month_view.dart` 日格对 `isFuture` 仍画 `colors.block.withValues(alpha: 0.62)` 实底与白描边 | P3 |
| H | 记一笔弹层（00:35–00:36）：快捷金额条 `10 20 50 100 200 5` 右侧硬切且胶囊底色和弹层底色几乎融为一体；分类网格上滑时顶行被硬切半圆 | `QuickChipStrip` 在 **`lib/ui/sheet.dart`**（注意：不在 `widgets.dart`），无右缘渐隐、无边距收口，且 `colors.block` 与 sheet 底色对比度弱；`_CategoryGrid`（`ledger_view.dart`）无顶部呼吸间距 | P3 |
| I | （说明项）底栏 Dock 选中气泡与 `+` 球在切 Tab 时会折射下方元素（00:17–00:18） | 已核查 `/root/pubcache/fluid_glass-0.5.7/lib/src/components/liquid_bottom_tabs.dart`：**`LiquidBottomTabs` 无折射/倍率调节参数**。遵守「不 fork 第三方包」，**本项明确跳过** | 跳过 |

---

## 2. P0：统计页去重（最优先）

**目标**：保留「年度成就卡」为统计页唯一年度主视觉；删除旧的「全年工时」大卡；将全年收支三项拆为独立轻量的收支条。

### P0-1 重排 `lib/features/mine/stats_page.dart`
- **锚点**：`grep -n "studioHeroDecoration\|SectionHeading(title: '年度成就')\|YearAchievementCard(" lib/features/mine/stats_page.dart`
- **改法**：
  1. 删除整个 `Container(decoration: studioHeroDecoration(colors, radius: Radii.hero), …)` 块及其后 `const SizedBox(height: Gaps.lg)`。
  2. 删除 `const SectionHeading(title: '年度成就')` 及其后 `const SizedBox(height: Gaps.sm)`。
  3. 新布局顺序：
     ```dart
     if (isSubpage) ...[
       Align(
         alignment: Alignment.center,
         child: _YearSwitchPill(year: _year, onShift: _shiftYear),
       ),
       const SizedBox(height: Gaps.md),
     ],
     YearAchievementCard(
       key: const ValueKey('stats-year-hero'),
       year: _year,
     ),
     if (!kHoursOnly) ...[
       const SizedBox(height: Gaps.cardGap),
       _YearLedgerStrip(year: _year, summary: summary),
     ],
     if (!kHoursOnly) ...[
       const SizedBox(height: Gaps.cardGap),
       _MonthNarrativeCard(...), // 原样保留
     ],
     // 后续每月趋势 / 工作占比 / 分类卡片原样保留
     ```
  4. 在 `stats_page.dart` 内新建私有组件 `_YearLedgerStrip`：使用 `GlassCard`，顶部一行 12px `colors.text2` 小标题 `'$_year 收支'`，下方 `SizedBox(height: Gaps.sm)` + `Row` 放置原有的 3 个 `_YearMetric`（全年收入 / 全年支出 / 年度净结余，参数与颜色逻辑直接从删掉的块搬过来，`compact: true`）。
  5. 删除不再使用的 `_YearActivityMatrix` 类，以及变为未使用的局部变量 `totalWorkDays`。
  6. **注意**：`hasHoursData` 仍在下方 `TrendChart` 使用，**切勿误删**。
- **验收**：统计页总工时数字只出现一次；`kHoursOnly` 变体不显示 `_YearLedgerStrip`；`dart analyze` 零 warning。

### P0-2 成就卡补齐数字滚动动效
- **文件**：`lib/features/mine/year_achievement_card.dart`
- **锚点**：`grep -n "formatHoursValue(data.totalHours)" -B6 -A12 lib/features/mine/year_achievement_card.dart`
- **改法**：
  - 将 `_CardFront` 中主数字 `Text(formatHoursValue(data.totalHours), style: …)` 替换为：
    ```dart
    AnimatedNumericText(
      value: data.totalHours,
      formatter: (v) => formatHoursValue(v.toDouble()),
      style: TextStyle(
        color: palette.ink,
        fontSize: 46,
        height: 0.96,
        fontWeight: FontWeight.w700,
        letterSpacing: -1,
        fontFeatures: tabularFigures,
      ),
    )
    ```
  - 底部「累计收入 / 最长单日（`kHoursOnly`）」逻辑保持原样，不重复添加工资字段。

### P0-3 数据口径一致性守卫测试（新增）
- **背景（已预核实）**：
  - `yearStatsProvider(y)` 走 `lib/data/stats.dart` 的 `getYearSummary` + `getYearHoursTrend`。
  - `yearAchievementProvider(y)` 在 `lib/state/app_controller.dart` 第 1050 行过滤 `if (!record.date.startsWith(prefix) || record.hours <= 0) continue;`。
  - 这意味着常规记录下两者 `totalHours` 与 `workDays` 一致；但若存在 `hours == 0 && customPay > 0` 的特殊记录，`totalPay` 会有口径差异。
- **新建**：`test/state/year_achievement_consistency_test.dart`（参考 `test/state/derived_data_test.dart` 搭 `ProviderContainer`）：
  1. 写入跨月工时记录、0 工时无日薪记录、以及跨年记录，断言：
     - `achievement.totalHours == stats.summary.totalHours`
     - `achievement.workDays == stats.totalWorkDays`
     - 常规记录下 `achievement.totalPay == stats.summary.totalPay`
  2. 单独再测一条 `hours == 0, customPay == 200` 记录，**不要改 provider 或 `lib/data/`**，在测试注释和 PR 描述中明确记录两个 provider 的 `totalPay` 差异（若有），交用户拍板是否统一。

### P0-4 同步已有测试
- **文件**：`test/ui/redesign_navigation_test.dart`（第 75 行附近）
- 将 `expect(find.text('全年工时'), findsOneWidget);` 改为：
  `expect(find.byKey(const ValueKey('stats-year-hero')), findsOneWidget);`
- 执行 `grep -rn "全年工时\|年度成就\|_YearActivityMatrix" test/` 确认无残留引用。

---

## 3. P1：工时页与顶栏「怪」感收口

### P1-1 顶栏所有玻璃控件统一停止折射底层画面（彻底消除染蓝/染黑）
- **文件**：`lib/ui/widgets.dart`、`lib/ui/pinned_header.dart`
- **锚点**：
  - `grep -n "class LiquidGlassSurface" -A25 lib/ui/widgets.dart`
  - `grep -n "final useLiquidShader =" -A15 lib/ui/widgets.dart`
  - `grep -n "class PinnedHeader\|class PinnedSubHeader\|class MorphingSearchHeader" lib/ui/pinned_header.dart`
- **改法**（覆盖所有顶栏玻璃控件，不只是 `GlassActionGroup`）：
  1. 在 `lib/ui/widgets.dart` 新增轻量作用域：
     ```dart
     /// 标记当前子树位于吸顶顶栏内：顶栏玻璃控件关闭 BackdropLayer 折射，
     /// 改用中性雾面填充，避免下方高饱和 Hero 或深色计时胶囊把顶栏胶囊染色。
     class HeaderGlassScope extends InheritedWidget {
       const HeaderGlassScope({super.key, required super.child});

       static bool of(BuildContext context) =>
           context.dependOnInheritedWidgetOfExactType<HeaderGlassScope>() != null;

       @override
       bool updateShouldNotify(HeaderGlassScope oldWidget) => false;
     }
     ```
  2. 在 `_LiquidGlassSurfaceState.build` 内读取 `final inHeader = HeaderGlassScope.of(context);`：
     - `useLiquidShader` 增加条件 `&& !inHeader`（强制走干净的模糊/雾面分支，不通过 `DrawBackdrop` 采样下方 `BackdropLayer`）。
     - `plainFill` 当 `inHeader && widget.tintColor == null` 时使用高遮盖中性雾色：
       `colors.page.withValues(alpha: colors.isDark ? 0.86 : 0.90)`（若 `selected` 则保留原有 `AppGlassTokens.chromeFill` 或轻微叠加主色）。
  3. 在 `lib/ui/pinned_header.dart` 中，用 `HeaderGlassScope` 包裹以下 3 处顶栏前景行（**不包 `_HeaderScrim`**）：
     - `PinnedHeader` 的 `Positioned(top: topInset, ...)` 内部 `Padding(...)`
     - `PinnedSubHeader` 的 `Positioned(top: topInset, ...)` 内部 `Padding(...)`
     - `MorphingSearchHeader` 的 `Positioned(top: topInset, ...)` 内部 `Padding(...)`
  4. **范围隔离**：底部 Dock 与悬浮 `+` 按钮不在 `HeaderGlassScope` 内，保持原液态折射不变。
- **验收**：工时页上滑经过蓝色 Hero 和黑色计时胶囊时，`< 12月 > ···` 始终保持干净雾白（深色模式雾黑），不再变蓝或变灰黑；搜索顶栏与二级页返回钮同样干净。

### P1-2 顶栏尾段遮罩加密收短，消除蓝色断带与关于页顶标切痕
- **文件**：`lib/ui/widgets.dart`
- **锚点**：`grep -n "kHeaderVeilTail\|class HeaderChrome" -A40 lib/ui/widgets.dart`
- **改法**（只调常数与渐变档位，不改结构）：
  1. `const double kHeaderVeilTail = 20;`（从 `30` 收紧到 `20`；`pinned_header_layout_test.dart` 全部引用常量 `kHeaderVeilTail`，自动兼容，不会失败）。
  2. `HeaderChrome.build` 中 `mask` 的渐变色 alpha 系数从 `0.62 / 0.28 / 0.08` 调实为 `0.82 / 0.48 / 0.14`：
     ```dart
     colors: <Color>[
       colors.page.withValues(alpha: tintAlpha),
       colors.page.withValues(alpha: tintAlpha),
       colors.page.withValues(alpha: tintAlpha * 0.82),
       colors.page.withValues(alpha: tintAlpha * 0.48),
       colors.page.withValues(alpha: tintAlpha * 0.14),
       colors.page.withValues(alpha: 0),
     ],
     ```
- **验收**：`pinned_header_layout_test.dart` 全部通过（末档 `alpha` 仍为 `0`，stops 仍为 `[0.0, …, 1.0]`）；Hero 顶边滑入顶栏时不再切出明显蓝色横带。

### P1-3 鲜明风格 Hero 温和降饱和（同时保住白字对比度）
- **文件**：`lib/core/theme_tokens.dart`
- **锚点**：`grep -n "HeroSurface _saturatedHero" -A20 lib/core/theme_tokens.dart`
- **改法**：
  - 原渐变顶部 `Color.lerp(primary, Colors.white, 0.08)!` 如果加更多白会**降低**白字对比度！
  - 改为用 HSL 温和降饱和（同时稳住明度、保住白字对比度 ≥ 4.5）：
    ```dart
    HeroSurface _saturatedHero(AppColors colors) {
      final primary = colors.primary;
      final ink = colors.onPrimary;
      final hsl = HSLColor.fromColor(primary);
      final toned = hsl
          .withSaturation((hsl.saturation * 0.80).clamp(0.0, 1.0))
          .toColor();
      return HeroSurface(
        gradient: [
          Color.lerp(toned, Colors.white, 0.06)!,
          Color.lerp(toned, const Color(0xFF0B1220), 0.18)!,
        ],
        ...
        shadow: Color.lerp(toned, Colors.black, 0.24)!.withValues(alpha: 0.20),
        onSaturated: true,
      );
    }
    ```
  - **不要改** `onSaturated`、前景色 `foreground` 逻辑或 `AppColors` 表面色。
- **验收**：`test/core/theme_surfaces_test.dart` 全绿；整页灰白底上蓝色 Hero 不再扎眼刺目，且白字对比度更高更耐看。

---

## 4. P2：动效提活（让交互真正「灵」起来）

### P2-0 更新动效纪律注释
- **文件**：`lib/core/motion.dart`（顶部「动效纪律」注释）、`lib/ui/widgets.dart`（`RevealOnMount` 构造函数上方 `// R06` 注释）。
- 在 `motion.dart` 增加第 6 条：
  > 6. **位置与缩放允许轻弹**：主交互（切 Tab、区块入场落位、数字切换、按压回弹）使用 `LiquidSprings.snappy` / `bouncy`（bounce ≤ 0.22）；透明度仍严格不做过冲（`Curves2.out`）。R06「总长 < 300ms」仅约束纯淡化，物理弹簧按其参数自然落定。

### P2-1 切 Tab：14% 短距视差 + 干脆淡化（替换 100% 整屏横推）
- **文件**：`lib/app.dart`
- **锚点**：`grep -n "class _FlClashTabPageState\|_pageController.animateToPage" -A60 lib/app.dart`
- **改法**：
  1. `_FlClashTabViewState._navigateTo` 中 `animateToPage` 参数：
     - `duration: widget.slide ? Timings.base : Timings.fast`
     - `curve: LiquidSprings.snappyCurve`（两种模式统一使用干脆轻弹曲线）
  2. `_FlClashTabPageState._syncMotion`：
     - 当 `_disableAnimations` 时 `_fadeAnimation.setValue(1.0)`。
     - 当 `!_disableAnimations` 时：
       - `fadeMode`：`(1.0 - absDelta).clamp(0.0, 1.0)`（保持原样）
       - `slide` 模式：先把 `snappyCurve` 尾部微小过冲（`absDelta < 0.03`）归零，避免落定瞬间透明度抖动：
         ```dart
         final effectiveDelta = ((absDelta - 0.03) / 0.97).clamp(0.0, 1.0);
         _fadeAnimation.setValue(
           math.pow(1.0 - effectiveDelta, 1.6).toDouble(),
         );
         ```
  3. `_FlClashTabPageState.build`：
     - 将 `if (!widget.fadeMode || disable) return gated;` 改为 `if (disable) return gated;`。
     - `FractionalTranslation` 的 `translation` 改为：
       `Offset(_currentDelta() * (widget.fadeMode ? 1.0 : 0.86), 0)`
       （PageView 移动 100%，反向抵消 86% → 净位移 14% 方向视差；淡入模式抵消 100% → 原地纯淡入）。
  4. **禁止改动** `_order` 非相邻 Tab 槽位交换逻辑。
- **验收**：切 Tab 干脆利落（250ms 轻弹短距视差 + 旧页迅速让位无糊感）；「主题 → 选项卡动画：滑动 / 淡入」两个选项均正常；`redesign_navigation_test.dart` 通过。

### P2-2 启用全站闲置的 `RevealOnMount`（首进错峰浮入）
- **文件**：`lib/ui/widgets.dart` + 5 个主页面文件
- **锚点**：`grep -n "class RevealOnMount" -A80 lib/ui/widgets.dart`
- **第 1 步（改造 `RevealOnMount`，务必拆分双曲线防断言崩溃！）**：
  - 默认参数改为：`this.duration = Timings.base`、`this.offset = 14`。
  - 将原单一 `_curve` 拆成两条独立 `CurvedAnimation`（且 `dispose()` 两条都要 dispose）：
    ```dart
    late final CurvedAnimation _fadeCurve = CurvedAnimation(
      parent: _controller,
      curve: Curves2.out, // 严禁过冲，防止 FadeTransition 触发 opacity <= 1.0 断言
    );
    late final CurvedAnimation _slideCurve = CurvedAnimation(
      parent: _controller,
      curve: LiquidSprings.snappyCurve, // 位移带轻微回弹感
    );
    ```
  - `build()` 中 `FadeTransition(opacity: _fadeCurve, ...)`，`AnimatedBuilder(animation: _slideCurve, ...)` 计算 `dy = widget.offset * (1 - _slideCurve.value)`。
- **第 2 步（按区块接入，最多 4 档错峰：`Duration.zero` / `Timings.instant`(80ms) / `Timings.micro`(180ms) / `Timings.base`(250ms)）**：

| 文件 | 第 1 档 (`Duration.zero`) | 第 2 档 (`Timings.instant`) | 第 3 档 (`Timings.micro`) | 第 4 档 (`Timings.base`) |
|---|---|---|---|---|
| `features/work/work_bento_header.dart` | `_TodayWorkspaceCard`（外层已有 `RepaintBoundary`） | `metricWidgets` 第一项（本月工时/工资双卡行） | `metricWidgets` 后续项（如今日账目条） | — |
| `features/work/month_view.dart` | — | — | — | 本月日历卡容器（`grep -n "'本月日历'"` 所在的 `GlassCard`） |
| `features/mine/stats_page.dart` | `YearAchievementCard`（或包在 P2-4 的外层） | `_YearLedgerStrip` | `_MonthNarrativeCard` | 每月趋势 `GlassCard` |
| `features/ledger/ledger_view.dart` | 月度结余 `GlassCard`（第一个 `SliverToBoxAdapter` 的 child） | 筛选胶囊行 | 空态卡片（**不要**包进明细 `SliverList` 每一行） | — |
| `features/mine/my_view.dart` | 顶部月度总览卡 | 「记工与账务」功能宫格 | 「数据与安全」分组卡 | 「个性化与系统」分组卡 |

- **铁律**：绝不把 `RevealOnMount` 放进 `SliverList`/`ListView.builder` 的 itemBuilder 里；只包在区块级 widget 上。检查 `test/ui/motion_widgets_test.dart`（如有 `RevealOnMount` 断言同步确认）。

### P2-3 消除工时 Hero 状态切换双影
- **文件**：`lib/features/work/work_bento_header.dart`
- **锚点**：`grep -n "AnimatedSwitcher(" lib/features/work/work_bento_header.dart`（共两处：约 590 行状态胶囊文案、约 745 行主读数区）
- **改法**：两处统一使用错开区间的 `transitionBuilder`（旧内容在前 50% 退净，新内容在后 50% 浮入，**零叠字重影**）：
  ```dart
  transitionBuilder: (child, animation) {
    if (disable) return child;
    final fade = CurvedAnimation(
      parent: animation,
      curve: const Interval(0.50, 1.0, curve: Curves2.out),
    );
    final slide = Tween<Offset>(
      begin: const Offset(0, 0.16),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: animation,
        curve: LiquidSprings.snappyCurve,
      ),
    );
    return FadeTransition(
      opacity: fade,
      child: SlideTransition(position: slide, child: child),
    );
  },
  ```
  第一处（590 行状态文案）同步补齐 `layoutBuilder`（`Stack(alignment: Alignment.centerLeft, children: [...previousChildren, ?currentChild])`）避免宽度跳动。

### P2-4 统计页切年份的方向过渡
- **文件**：`lib/features/mine/stats_page.dart`
- **改法**：
  1. `_StatsPageState` 增加字段 `int _yearDir = 0;`。
  2. `_shiftYear(int delta)` 中计算 `next = (_year + delta).clamp(_minYear, _maxYear).toInt()`，仅当 `next != _year` 时 `setState(() { _yearDir = delta.sign; _year = next; })`。
  3. 确认 Tab 模式顶栏 `PinnedHeader` 与二级页 `_YearSwitchPill` 都走 `_shiftYear`（已核实：均调用 `_shiftYear`）。
  4. 用 `AnimatedSwitcher` 包裹 `YearAchievementCard`：
     - `duration: motionDuration(Timings.base, disableAnimations: disable)`
     - `layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current])`
     - `transitionBuilder` 使用 `Interval(0.50, 1.0, curve: Curves2.out)` 错开淡化 + 水平位移 `Offset(0.08 * _yearDir, 0) → Offset.zero`（`LiquidSprings.snappyCurve`）。
     - `child: YearAchievementCard(key: ValueKey('stats-year-hero-$_year'), year: _year)`，外层 `AnimatedSwitcher` 挂 `key: const ValueKey('stats-year-hero')`（这样测试 `find.byKey(const ValueKey('stats-year-hero'))` 永远稳定找到唯一节点！）。

### P2-5 修复年度成就卡倾斜回弹监听泄漏
- **文件**：`lib/features/mine/year_achievement_card.dart`
- **锚点**：`grep -n "_onPanUpdate\|_onPanEnd\|_syncTilt" lib/features/mine/year_achievement_card.dart`
- **改法**：
  1. 在 `_YearAchievementCardState` 新增 `initState()`：
     ```dart
     @override
     void initState() {
       super.initState();
       _tiltX.addListener(_syncTilt);
       _tiltY.addListener(_syncTilt);
     }
     ```
  2. `dispose()` 中先 `_tiltX.removeListener(_syncTilt); _tiltY.removeListener(_syncTilt);` 再 `dispose()`。
  3. `_onPanEnd` 中删除重复的两行 `addListener(_syncTilt)`。
  4. `_onPanUpdate` 开头加上 `_tiltX.stop(); _tiltY.stop();`，支持回弹途中手势立刻无缝接管。

---

## 5. P3：细节打磨（录屏可见）

### P3-1 日历未来日期减重（去除整片灰砖感）
- **文件**：`lib/features/work/month_view.dart`
- **锚点**：`grep -n "final raised = hasRecord" -A25 lib/features/work/month_view.dart`（约 1364–1426 行）
- **改法**：
  1. `cellBg` 当 `isFuture && !raised` 时改为 `Colors.transparent`（不再画灰块）；其余状态不变。
  2. `ShapeDecoration.shape.side` 当 `isFuture && !raised` 时改为 `BorderSide.none`（去掉多余白描边）。
  3. `dayColor` 当 `isFuture` 时设为 `colors.text3.withValues(alpha: 0.55)`（清透但不隐身）。
- **验收**：日历下半截未来日期通透明快，视觉焦点立刻回到「今天」和已记录日期上。

### P3-2 记一笔弹层：快捷金额条视觉辨识 + 右缘渐隐 + 分类网格防顶切
- **文件 1**：**`lib/ui/sheet.dart`**（`QuickChipStrip`，约 608–663 行）
- **改法**：
  1. 胶囊 `Container` 提升在弹层背景上的可辨识度：`height: 32`，`padding: const EdgeInsets.symmetric(horizontal: 13)`，`decoration` 使用 `color: colors.isDark ? colors.inset : colors.card`，描边 `side: BorderSide(color: colors.cardBorder, width: 0.8)`（不再与弹层灰底融在一起）。
  2. `SingleChildScrollView` 加 `padding: const EdgeInsets.only(right: 24)`（让最末项 `500` 能滚出渐隐区），外层包 `ShaderMask` 实现右缘 20% 柔和渐隐（`BlendMode.dstIn`，`stops: [0.0, 0.84, 1.0]`，`colors: [Colors.white, Colors.white, Colors.transparent]`）。
- **文件 2**：`lib/features/ledger/ledger_view.dart`（`_CategoryGrid`，约 2093–2104 行）
- **改法**：`GridView.builder` 的 `padding` 从 `EdgeInsets.zero` 改为 `const EdgeInsets.only(top: 6, bottom: 8)`，避免首行图标选中蓝圈贴边被硬切。
- **验收**：`test/ui/ledger_editor_keypad_test.dart` 全通过；快捷金额清晰可点、右侧柔和渐隐不硬切 `5`。

### P3-3 底栏选中透镜折射（明确跳过）
- 已预查 `fluid_glass 0.5.7` 源码，`LiquidBottomTabs` 未暴露折射率/放大倍率参数；按不 fork 第三方依赖原则跳过，在交付报告中说明即可。

---

## 6. P4：版本与发布收口

1. **版本号升级到 `1.8.7+43`**：
   - `flutter_app/pubspec.yaml`：`version: 1.8.7+43`
   - `flutter_app/lib/core/app_version.dart`：`const String kAppVersion = '1.8.7';`（该文件仅此一个常量，`test/core/app_version_test.dart` 会自动校验与 pubspec 主版本一致）
   - 检查 `lib/features/mine/about_page.dart` 中内置更新日志列表（`grep -n "1\.8\.6" lib/features/mine/about_page.dart`），若存在版本列表则补一条 `1.8.7` 更新摘要。
2. **新增发布说明**：新建 `docs/release-1.8.7.md`（参考 `docs/release-1.8.4.md` 格式），列出 P0–P3 改动及录屏问题编号 A–H 对照表。
3. **最终验证**：
   - 本机 `dart analyze` 零 issue
   - `git diff --stat main -- flutter_app/lib/data` 输出为空
   - `git diff main -- flutter_app/pubspec.yaml` 仅 `version:` 变动
   - Push → 等 GitHub CI `check` job 两个变体全绿 → 将 Draft PR 改为 Ready（**不合并、不打 tag**）。

---

## 7. 完成定义（DoD）

- [ ] 统计页总工时只出现一次；`stats-year-hero` 测试与 `year_achievement_consistency_test.dart` CI 全绿
- [ ] 工时页上滑时，顶栏胶囊不再被染蓝/染黑，顶栏下方无明显蓝色断带
- [ ] 切 Tab 为 14% 短距视差 + 干脆淡化；5 个主页面首次进入具备错峰入场且关闭动效时直达终态
- [ ] Hero 状态切换零双影；统计页切年份具备左右方向感
- [ ] 成就卡 `_tiltX`/`_tiltY` 监听泄漏已修，回弹可中途手势打断
- [ ] 日历未来日期减重；记一笔快捷金额条清晰可点且右缘渐隐，分类网格首行不被切圈
- [ ] `dart analyze` 零 issue；CI `check`（完整版 + 只记工时版）全绿；无新增依赖；`lib/data/` 零改动
- [ ] PR 描述附录屏问题 A–I 处理结果，Ready 状态待用户验收

## 8. 交付汇报清单（DeepSeek V4.1 Flash 完成后向用户汇报）
1. PR 链接与 GitHub CI 两个变体的运行结果。
2. 逐项任务状态（已完成 / 跳过及原因）。
3. P0-3 一致性测试结果（特别是 `hours == 0 && customPay > 0` 场景下 `totalPay` 口径差异说明）。
4. 真机验收建议重点关注 4 处：工时页上滑顶栏与 Hero、切 Tab 与首进浮入、统计页去重与切年份、记一笔快捷金额条。
