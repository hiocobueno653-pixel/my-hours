# 时页 1.8.21

## 顶栏与主题

- 底部 NavigationDock 的选中底色不再借用收入绿色，恢复由 prism_ui `seededColorScheme` 随当前动态主题色、四套配色风格与深浅模式自然生成。
- 首页、账本、统计和二级页顶栏统一使用 prism_ui 的页级标题层级（主页面 24dp、二级页 20dp），改善大标题压过返回键和月份控件的比例。
- 加大按钮与屏幕边界及胶囊内壁的留白：常规手机顶栏标题、返回键与右侧动作胶囊保持 20dp 外边距（极窄屏 16dp），胶囊内左右留 6dp 缓冲；底部快捷加号按钮外边距从 16dp 调至 21dp，与左侧 NavigationDock 对称。
- 月份胶囊优先收缩年月文字，常规宽度下左右切换、搜索和更多操作保持完整的 44dp 点按区，极窄屏大字模式自动防溢出。
- 顶栏背景继续使用 prism_ui FloatingHeader 多段渐隐遮罩。

## 验证

- `flutter analyze --no-pub`：No issues found。
- `flutter test --no-pub`：252 通过，1 跳过。
- `flutter test --no-pub --dart-define=HOURS_ONLY=true`：248 通过，4 跳过。
- 签名 APK 由 GitHub Actions 构建并附到本版本 Release。
