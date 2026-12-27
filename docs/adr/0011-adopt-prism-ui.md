# ADR-0011：直接采用 prism_ui（GitHub 最新源码）

- 状态：已采纳
- 日期：2026-12-19
- 相关：`docs/adr/0002-licensing-prism-ui.md`（被本 ADR 取代）

## 背景

用户明确要求从 GitHub 拉取 `chen08209/prism_ui` 的最新版本，并用它重新优化时页 UI。
2026-12-19 获取的 main 为 `56c7cde`（0.1.3，2026-12-17）。
prism_ui 采用 GPL-3.0；此前 ADR-0002 为了规避 GPL 传染而禁止引入。本 ADR 以用户
的明确决定为准：**不再走自研近似路线，直接把 prism_ui 作为依赖使用**。

## 决策

1. 将 GitHub main 源码放入 `flutter_app/third_party/prism_ui/`（保留 LICENSE、NOTICE）。
2. `flutter_app/pubspec.yaml` 使用 `path: third_party/prism_ui` 依赖。
3. 本地兼容补丁：`prism_list.dart`、`route_motion_hold.dart` 增加
   `package:flutter/rendering.dart show ScrollCacheExtent` 的 import（Flutter 3.47
   的 widgets.dart 没有导出这个类型）。不改任何逻辑。
   另为 `SheetProps` / `SnapSheetRoute` / `ModalSideSheetRoute` 新增可选的
   `barrierDismissible`（默认 true，完全保持上游行为），让表单类弹层可以
   禁止点遮罩与下拉拖拽误关（时页 1.8.19）。
   `FloatingHeader` 与 `ScaffoldBar` 保持 prism_ui 上游的渐变起点、页面色透明度
   和 16dp 渐隐外延；时页不额外覆盖遮罩参数。
4. 通过 `lib/ui/prism_scope.dart` 的 `PrismUiScope` 把 AppColors 接到
   prism_ui 的 `seededColorScheme`（soft 风格）与 `LiquidGlassScope/LiquidGlassHost`。
5. 内容卡片全面采用 `prism_ui.LiquidGlass`（除「我的」页显式关闭外），
   悬浮底栏与顶栏胶囊也使用 prism 玻璃表面；玻璃由根 `PrismApp` 的
   `LiquidGlassHost` 统一采集与着色。
6. 悬浮底栏在玻璃可用时改用 `prism_ui.NavigationDock`，四个原有入口 +「记一笔」
   独立玻璃圆钮。
7. 全站按钮与列表交互统一使用 `ElasticPress`（封装为 `PrismElasticPress`）、
   `PressSurface`、`Switch`、`SegmentedControl`、`TextField`、`Chip`、`GlyphBadge`。

## 后果

- **直接后果**：项目分发整体落入 GPL-3.0；若要分发，需要提供完整对应源码并保留
  `third_party/prism_ui/LICENSE` 与 `NOTICE`。
- 视觉上：玻璃边缘 / 折射 / 高光由 prism_ui 的着色器统一提供，底栏为透镜跟随的
  弹性 dock。
- 与 Flutter 3.47 的兼容点集中在 ScrollCacheExtent import；升级 Flutter 后可移除。

## 验收

- `flutter analyze --no-pub` 无 issue。
- `flutter test --no-pub` 通过。
- 实机（模拟器）：首页玻璃表面由 prism_ui 绘制，底栏为 NavigationDock 五入口。
