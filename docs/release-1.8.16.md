# 时页 1.8.16

版本 `1.8.16+52`。

- 整站 UI 以 prism_ui 设计系统重做：`GlassCard` 全部改用 `prism_ui.Card`，分段选择改用
  `SegmentedControl`，开关采用 `Switch`，主/次操作按钮采用 `FilledButton` /
  `OutlinedButton`，分区标题采用 `AppTextStyle`。
- 玻璃材质统一为 `prism_ui.LiquidGlass`；`NavigationDock` 四入口 + 独立「记一笔」
  玻璃圆钮沿用同一档 `LiquidGlassStyle.pill`。
- 业务数据与功能保持不变；版式、圆角、文字层级统一按 prism_ui。

验证结果：`flutter analyze` 0 issue；完整版测试 245 项通过、1 项既有跳过。
