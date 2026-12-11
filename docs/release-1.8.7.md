# 时页 1.8.7

日期：2026-12-11
版本：`1.8.7+43`
包名：`com.myhours.app`
基线：`main@cc9b5af`（v1.8.6）
执行计划：`docs/plan-1.8.7-ui-motion.md`

## 变更

### P0 · 统计页去重（录屏问题 A）
- 删除「全年工时」大卡及其后的「年度成就」标题，`YearAchievementCard` 成为统计页唯一年度主视觉，总工时数字全页只出现一次。
- 全年收支三项（收入 / 支出 / 净结余）从大卡底部拆出，改为独立轻量的 `_YearLedgerStrip`，标题 `YYYY 收支`，仅在非 `kHoursOnly` 变体显示。
- 删除不再使用的 `_YearActivityMatrix` 与局部变量 `totalWorkDays`；`hasHoursData` 仍服务于下方趋势卡，保持不动。
- 成就卡主数字改为 `AnimatedNumericText`，切年时数值滚动而不是硬跳。
- 新增 `test/state/year_achievement_consistency_test.dart`：锁定 `yearStatsProvider` 与 `yearAchievementProvider` 的 `totalHours` / `workDays` 口径一致，并显式记录 `hours == 0 且 fixedPay > 0` 场景下两者 `totalPay` 的差异（成就卡过滤 `hours <= 0`，年度汇总不过滤），不改 `lib/data/`、不改 provider，交产品拍板。

### P1 · 工时页与顶栏「怪」感收口（录屏问题 B、C）
- 新增 `HeaderGlassScope`：顶栏内所有 `LiquidGlassSurface` 强制关闭 `DrawBackdrop` 折射，改用中性雾面填充（浅色 `page @0.90`、深色 `page @0.86`，选中态沿用 `chromeFill`），下方蓝色 Hero 与深色计时胶囊不再把 `< 12月 > ···` 胶囊染蓝 / 染黑。底部 Dock 与悬浮 `+` 球不在作用域内，液态折射保持不变。
- `kHeaderVeilTail` 从 30 收紧到 20，遮罩渐变的中间三档 alpha 从 `0.62 / 0.28 / 0.08` 调实为 `0.82 / 0.48 / 0.14`，消除 Hero 顶边滑入顶栏时的蓝色断带与关于页顶标半透明切痕。
- `_saturatedHero` 改用 HSL 温和降饱和（饱和度 ×0.80，明度不变），不再靠掺白，白字对比度反而更高；阴影透明度 0.30 → 0.20。

### P2 · 动效提活（录屏问题 D、E、F）
- `motion.dart` 新增动效纪律第 6 条：位置与缩放允许轻弹（`snappy` / `bouncy`，bounce ≤ 0.22），透明度严格不做过冲。
- 切 Tab 从 100% 整屏横推改为 14% 短距视差（`FractionalTranslation` 反向抵消 86%）+ 干脆淡化，两种模式统一走 `LiquidSprings.snappyCurve`；滑动模式把弹簧尾部 < 0.03 的残留归零，落定瞬间透明度不再抖动。
- 全站启用 `RevealOnMount`（此前全站 0 处调用）：透明度走 `Curves2.out`、位移走 `LiquidSprings.snappyCurve` 的双曲线实现，杜绝 `FadeTransition` 的 `opacity <= 1.0` 断言风险。接入 5 个主页面，最多 4 档错峰（0 / 80 / 180 / 250ms），全部只包区块级 widget，明细 `SliverList` 行内不包。
- 工时 Hero 的两处 `AnimatedSwitcher` 改为错开区间过渡（旧内容前 50% 退净、新内容后 50% 浮入），状态切换零叠字双影；状态胶囊补 `layoutBuilder` 防宽度跳动。
- 统计页切年份加方向感：`_yearDir` 记录方向，成就卡外层 `AnimatedSwitcher` 用 `Offset(0.08 × dir, 0) → 0` 水平位移 + 错开淡化；外层 key 恒为 `stats-year-hero`，测试永远只命中一个节点。
- 修复年度成就卡倾斜回弹的监听泄漏：`_tiltX` / `_tiltY` 的 `addListener` 移到 `initState` 并只在 `dispose` 移除，`_onPanEnd` 不再重复叠加；`_onPanUpdate` 开头 `stop()`，支持回弹途中手势立刻接管。

### P3 · 细节打磨（录屏问题 G、H）
- 日历未来日期减重：未记录的未来日格不再画实心灰底与白描边，日期文字透明度 0.48 → 0.55，日历下半截通透明快。
- 记一笔弹层快捷金额条：胶囊高度 34 → 32、水平内边距 16 → 13，底色改为 `card`（深色 `inset`）+ `cardBorder` 细描边，与弹层灰底拉开层次；外层加 `ShaderMask` 右缘 20% 渐隐（`BlendMode.dstIn`，stops `0.0 / 0.84 / 1.0`）并给滚动区补 24px 右内边距，最末项能完整滚入。
- 分类网格上边距 0 → `top: 6, bottom: 8`，首行选中蓝圈不再被硬切。

### P4 · 版本收口
- `pubspec.yaml` → `1.8.7+43`，`kAppVersion` → `1.8.7`，关于页更新日志补 `1.8.7` 条目（并回填缺失的 `1.8.6`）。

## 录屏问题 A–I 处理结果

| # | 现象 | 处理 |
|---|---|---|
| A | 统计页全年工时大卡与年度成就卡重复 | 已修（P0） |
| B | 顶栏下拉蓝色断带 / 关于页顶标切痕 | 已修（P1-2） |
| C | 顶栏胶囊被染蓝 / 染黑 | 已修（P1-1） |
| D | Hero 状态切换数字双影 | 已修（P2-3） |
| E | 整体动效偏硬、`RevealOnMount` 闲置 | 已修（P2-1、P2-2、P2-4） |
| F | 成就卡倾斜监听泄漏 | 已修（P2-5） |
| G | 日历未来日期整片灰砖 | 已修（P3-1） |
| H | 快捷金额条硬切、分类网格顶切 | 已修（P3-2） |
| I | 底栏 Dock 选中气泡折射 | **跳过**：`fluid_glass 0.5.7` 的 `LiquidBottomTabs` 未暴露折射率 / 倍率参数，遵守「不 fork 第三方包」原则 |

## 红线核对
- `pubspec.yaml` 仅 `version:` 一行变动，无新增依赖。
- `lib/data/` 零改动（`git diff --stat main -- flutter_app/lib/data` 为空）。
- 组件内无裸 `Duration(milliseconds:)` / 裸 `Cubic(`，全部走 `Timings` / `Curves2` / `LiquidSprings`。
- `FadeTransition` 一律接 `Curves2.out` 或 `Interval(0.50, 1.0, curve: Curves2.out)`，无一接过冲弹簧。
- `kHoursOnly` 变体：`_YearLedgerStrip` 与收支三项仍在 `if (!kHoursOnly)` 分支内，成就卡底部字段逻辑未改。

## 验证
- 本机原生 arm64 Dart 静态分析（等价 `flutter analyze`）：**零 issue**。
- GitHub Actions `check` job：`flutter analyze` + 完整版 `flutter test` + `HOURS_ONLY=true` 变体两轮，结果见 PR。
- 未合并、未打 tag，等待人工验收。
