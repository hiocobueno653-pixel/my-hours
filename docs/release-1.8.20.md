# 时页 1.8.20

## 顶栏与遮罩

- 工时、账本搜索、统计和二级页顶栏统一使用 prism_ui 原生 ScaffoldBar。
- 移除本地的完全不透明标题区、24dp 渐隐外延和 scrimOpacity 扩展，恢复上游 FloatingHeader 实现。
- 使用页面色、最大 90% 不透明度、8 段 easeInOut 渐隐；渐隐起点按状态栏占顶栏总高度的比例计算，外延 16dp。
- 保留列表的初始安全留白；顶部背景不添加全宽高斯模糊。

## 上游依据

- chen08209/prism_ui，提交 9e728349ffc6c33b910be5fe602f8060d8cdc590。
- 对照文件：lib/sheet_header.dart、lib/scaffold.dart。本次只恢复顶栏相关实现。

## 验证

- 顶栏测试覆盖窄屏、大字、滚动、搜索、初始内容留白，以及浅深色和不同状态栏高度。
- `flutter analyze --no-pub`：No issues found。
- `flutter test --no-pub`：249 通过，1 跳过。
- `flutter test --no-pub --dart-define=HOURS_ONLY=true`：245 通过，4 跳过。
- 签名 APK 由 GitHub Actions 构建。
