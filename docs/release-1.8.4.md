# 时页 1.8.4

日期：2026-12-05

版本：`1.8.4+40`

包名：`com.myhours.app`

## 变更

### 顶底边缘遮罩与全站液态玻璃材质统一

- 新增统一玻璃令牌 `AppGlassTokens`：顶栏按钮组、返回钮、年月胶囊、搜索框与底部浮动 Dock 共用同一套 `chromeFill`（约 70% 柔光折射）与 `chromeBlur`（8px），关闭静态控件色散彩边并收敛折射半径，消除顶底浮岛材质割裂。
- 弹层（`SheetScaffold`）、弹窗（`Dialog`）、水滴菜单（`GlassMenu`）、撤销条（`UndoBar`）、固定底栏与返回退出提示条统一接入 `AppGlassTokens.overlayFill`、`outerStroke` 与 24px 磨砂。
- 顶栏与底部浮动 Dock 共用 `ScrollEdgeVeil`：改用五段几何渐进可变模糊（`ProgressiveBlur`）配合尾段柔羽化蒙版与七段页面色柔雾，消除单层模糊叠字导致的双影重影与硬切边。
- `LiquidBackdropScaffold` 新增 `PageScrollOffsetScope` 实时感知顶层垂直滚动偏移，顶栏遮罩静止在页首时完全透明不压糊首卡与分组标题，滚动后平滑浮现；底部 Dock 与其边缘柔雾同步共享 `GlassQualityScope`。

### 页面与控件细节打磨

- 统计页收支分类分段控件统一为 iOS 浅白浮起滑块样式并加宽至 118dp，年份切换步进按钮补足 44×44dp 触控区，子页模式补齐 `AppPageBackground`。
- 首页选中日卡片将「今天」角标统一为胶囊形、收紧空态文案避免孤字换行，并为行内「记账 / 记录」按钮补充细描边对比；账本筛选胶囊优化选中态渐变与描边。
- 主题页实时预览同步当前真实月份并还原液态玻璃悬浮底栏质感，`GlassSelectMenu` 触发器升级为可辨识的胶囊按钮样式；同步更新 `design.md` 规范。

## 验证

- `flutter analyze --no-pub` 与新增回归测试静态分析均为零问题。
- 完整版测试：184 项通过，1 项按变体跳过（新增顶栏 `ScrollEdgeVeil` 静止透明与滚动显露回归测试）。
- 纯工时版测试：181 项通过，4 项按变体跳过。
- Android 16 模拟器完成通用正式包覆盖安装与冷启动校验，无任何错误或崩溃日志。
- `apksigner`：V2 签名通过，证书 `CN=MyHours`，SHA-256 为 `e3d5ceec31ad55d92466778686c53ae76a8835077e1db139631438e60f05289b`。
- `aapt2`：`versionCode=40`、`versionName=1.8.4`、`targetSdk=36`。
- ARM64 包仅含 `arm64-v8a`；通用包含 `arm64-v8a`、`armeabi-v7a`、`x86_64`。
- 两个 APK 均通过 `zipalign` 4 字节对齐检查。

## 发布

- ARM64 APK：`26,695,797` 字节，SHA-256 `71F314DC25E1B440A58ACD145065B4F50AE33690CC6F3D6AB40308109D0418A5`。
- 通用 APK：`64,232,675` 字节，SHA-256 `D26ADA7CF2F48470CD3808F1F7CC8178118C2CF0A887DE9277076558C863D669`。
- 版本码从 39 增加到 40，沿用原有正式签名，支持直接覆盖升级。
