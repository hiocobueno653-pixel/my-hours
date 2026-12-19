# 时页 1.8.15

版本 `1.8.15+51`。

- 接入 `prism_ui` 最新 main（`56c7cde`，0.1.3）的 iOS 液态玻璃与弹性 `NavigationDock`。
- 悬浮底栏改由 `NavigationDock` 绘制：透镜随指滑动、逐项放大、弹性回弹。
- 「记一笔」从底栏槽位中独立出来，成为右侧 56×56 玻璃圆钮，与底栏使用同一档
  `LiquidGlassStyle.pill` 材质；纯工时版对应「记工时」。
- 全站 `LiquidGlassSurface` 的折射、边缘高光与镜面厚度统一由
  `prism_ui.LiquidGlass` 绘制；原有无玻璃 / 减少动效 / 高对比 / 纯色模式继续走原回退路径。
- 适配 Flutter 3.47.9：为 `prism_ui` 的两个文件补 `ScrollCacheExtent` 的
  `package:flutter/rendering.dart` 导入；以 `third_party/prism_ui` 源码引入并保留
  GPL-3.0 `LICENSE` / `NOTICE`。

验证结果：`flutter analyze` 0 issue；完整版测试 245 项通过、1 项既有跳过；
仅工时版测试 241 项通过、4 项既有跳过。
