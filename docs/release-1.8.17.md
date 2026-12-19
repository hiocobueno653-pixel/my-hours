# 时页 1.8.17

版本 `1.8.17+53`。

- 应用根从 `MaterialApp` 换成 `prism_ui.PrismApp`，由它提供 `ThemeData`、`LiquidGlassHost`
  与 `LiquidGlassScope`；补上 `ViewScope` 与中文 `UiLocalizations`。
- 移除旧的两层液态玻璃宿主，只保留 `PrismApp` 提供的一层，避免重复整屏采样。
- 确认弹窗改由 `prism_ui.showFloatingDialog` + `AlertDialog` 呈现；通用底部弹层
  `showAppSheet` 改走 `prism_ui.showSheet`；我的页二级页改走 `prism_ui.HomeRoute`；
  主页面与二级页顶栏改用 `prism_ui.AppBar`。
- 卡片、分段选择、开关、主次按钮、玻璃表面与 NavigationDock 继续使用 prism_ui
  组件与 `AppTextStyle`；原有数据与业务功能不变。

验证结果：`flutter analyze` 0 issue；完整版测试 248 项通过、1 项既有跳过
（含新增 PrismApp 根启动、AlertDialog 与 showSheet 覆盖用例）。
