# 分层架构与依赖规则

本文记录 2026-12-31 对 `flutter_app/lib` 的依赖关系梳理与分层解耦结果。
规则由 `flutter_app/test/architecture/layer_dependency_test.dart` 自动守护，
`flutter analyze` / `flutter test` 任一失败即阻断合并。

## 目标分层

自下而上，箭头只能指向自己或更低的层：

```
┌──────────────────────────────────────────────────────────────┐
│  app.dart / main.dart            组合根（唯一可跨层装配的位置） │
├──────────────────────────────────────────────────────────────┤
│  features/work  features/ledger  features/mine  onboarding   │  功能模块：互不依赖
├──────────────────────────────────────────────────────────────┤
│  features/shared                 跨功能共享的业务面板         │
├──────────────────────────────────────────────────────────────┤
│  state（Riverpod 状态与写操作）   ui（设计系统原语）           │
│  platform（文件/分享/返回键，业务无关）                        │
├──────────────────────────────────────────────────────────────┤
│  data（纯 Dart 领域逻辑，零 Flutter 依赖）                     │
├──────────────────────────────────────────────────────────────┤
│  core（主题令牌、动效、格式化、设置、calendar.dart）           │
└──────────────────────────────────────────────────────────────┘
```

| 层 | 职责 | 允许依赖 |
| --- | --- | --- |
| `core/` | 主题令牌、动效常量、格式化、设置、计量单位、`calendar.dart` 日历工具 | 仅 `core` |
| `data/` | 模型、记录、账目、统计、备份、持久化（纯 Dart） | 仅 `data` 与 `core/calendar.dart`，禁止任何 `package:` |
| `state/` | `AppController`、计时器、派生 Provider | `core`、`data`、`state` |
| `ui/` | 卡片/弹层/日期滚轮/月份选择/实体图标/图表基元 | 仅 `core`、`ui` |
| `platform/` | 系统文件选择、分享、返回键 | 仅 `platform`（不感知任何内部层） |
| `features/shared/` | 预算面板、工资/工作面板、分类管理、导出面板、记账编辑器 | `core`、`data`、`state`、`ui`、`platform`、`features/shared` |
| `features/<x>/` | `work` 记工、`ledger` 记账、`mine` 我的、`onboarding` 引导 | 下层 + `features/shared` + 自身；**禁止依赖其他具体功能** |
| `app.dart`、`main.dart` | 组合根：ProviderScope、页面装配、启动流程 | 任意层 |

## 解耦前的依赖问题

梳理 `lib/` 的 66 个文件后，发现四类反向 / 横向耦合：

| # | 问题 | 涉及位置 |
| --- | --- | --- |
| 1 | **ui → data / platform**：设计系统原语反向依赖领域模型与平台服务 | `ui/date_wheel.dart`、`ui/month_picker.dart`、`ui/prism_widgets.dart`、`ui/widgets.dart` → `data/constants.dart`、`data/dates.dart`；`ui/entity_icon.dart` → `data/models.dart`；`ui/export_sheet.dart` → `data/backup.dart`、`data/models.dart`、`platform/export_service.dart` |
| 2 | **platform → data**：平台适配层抛出备份业务异常、读取备份业务上限 | `platform/export_service.dart` → `data/backup.dart` |
| 3 | **feature → feature**：功能模块互相 import，形成环形耦合 | `ledger_view → work/budget_panel`、`month_view → ledger/ledger_view`、`my_view → ledger/category_manager + work/budget_panel + work/wage_panel`、`stats_page → work/budget_panel + charts/charts`、`budget_panel / wage_panel → charts/charts` |
| 4 | **日历工具放错层**：`data/dates.dart` 是纯日期工具，却被 ui 层与 data 层同时依赖 | `data/dates.dart`、`data/constants.dart` 中的年份范围与日期正则 |

## 解耦措施

1. **日历基元下沉 `core/calendar.dart`**
   `data/dates.dart` 整体迁移为 `core/calendar.dart`，并把 `datePattern`、
   `minSupportedYear`、`maxSupportedYear` 从 `data/constants.dart` 移入。
   ui 层只依赖 core 即可使用日期滚轮与月份选择器；data 层依赖的仍是纯 Dart 文件。
2. **图表基元上升 `ui/charts.dart`**
   `features/charts/charts.dart` 只依赖 core，被 work / mine 两个功能与共享面板复用，
   因此归入设计系统层，而不是作为一个平级 feature。
3. **跨功能业务面板收拢到 `features/shared/`**
   - `work/budget_panel.dart` → `shared/budget_panel.dart`
   - `work/wage_panel.dart` → `shared/wage_panel.dart`
   - `ledger/category_manager.dart` → `shared/category_manager.dart`
   - `ui/export_sheet.dart` → `shared/export_sheet.dart`（它依赖 data 与 platform，本就不属于 ui）
   - 从 `ledger/ledger_view.dart`（2998 行）拆出记账编辑器：`shared/ledger_editor.dart`
     （`showLedgerEditor`、`LedgerEditorSheet` 及其私有组件，约 1050 行）；
     `ledger_view.dart` 保留账本页本体（约 1950 行）。
     记工页与记账页都只依赖 shared，`work → ledger` 与 `ledger → work` 同时消除。
4. **`ui/entity_icon.dart` 去掉对 `data/models.dart` 的依赖**
   `categoryEntityId(LedgerType type, String name)` 改为
   `categoryEntityId(String name, {required bool isIncome})`，调用方传入收支方向即可。
5. **`platform/export_service.dart` 业务无关化**
   `pickBackupText()` 改为通用的 `pickTextFile({required int maxBytes})`，
   返回 `PickedTextFile`，失败抛平台层的 `FilePickException(PickFileFailure)`；
   备份大小上限由调用方 `backup_page.dart` 传入，错误文案也由上层映射（文案保持不变）。
6. **架构守护测试**
   `test/architecture/layer_dependency_test.dart` 解析所有 `lib/**/*.dart` 的
   import / export，校验层间规则、data 层纯 Dart 约束、组合根唯一性，并对每层实际
   依赖的目标层做快照断言。新增的反向依赖会在 `flutter test` 中直接失败并打印
   `源文件 -> 目标文件`。

## 解耦后依赖矩阵（内部 import 边数）

| 来源层 | 依赖目标层 |
| --- | --- |
| `core` | `core` |
| `data` | `data`、`core/calendar.dart` |
| `state` | `core`、`data`、`state` |
| `ui` | `core`、`ui` |
| `platform` | 无内部依赖 |
| `features/shared` | `core`、`data`、`state`、`ui`、`platform`、`features/shared`（仅 `ledger_editor → category_manager`） |
| `features/work` | 下层 + `features/shared` + 自身 |
| `features/ledger` | 下层 + `features/shared` + 自身 |
| `features/mine` | 下层 + `features/shared` + 自身 |
| `features/onboarding` | `core`、`data`、`ui` |
| `app.dart` / `main.dart` | 任意层（组合根） |

```mermaid
graph TD
  app[app.dart / main.dart 组合根] --> work[features/work]
  app --> ledger[features/ledger]
  app --> mine[features/mine]
  app --> onboarding[features/onboarding]
  work --> shared[features/shared]
  ledger --> shared
  mine --> shared
  work --> state[state]
  ledger --> state
  mine --> state
  shared --> state
  shared --> ui[ui]
  shared --> platform[platform]
  work --> ui
  ledger --> ui
  mine --> ui
  onboarding --> ui
  work --> data[data]
  ledger --> data
  mine --> data
  shared --> data
  state --> data
  data --> calendar[core/calendar.dart]
  ui --> core[core]
  state --> core
  shared --> core
  work --> core
  ledger --> core
  mine --> core
```

## 有意保留的耦合

- **features → `state/app_controller.dart`**：功能层通过 Riverpod 的
  `appControllerProvider` 读取状态、发起写操作，这是应用状态层规定的唯一入口，
  不属于跨层违规。若后续要按功能拆分写操作，可在此基础上为记账/记工/设置分别
  抽出面向用例的 Provider 接口。
- **features → `data/models.dart` 等只读模型**：领域模型是各层共享的语言，
  允许功能层直接引用；写操作仍然只走 `AppController`。
- **`state/app_controller.dart` 体量仍较大（约 1150 行）**：它同时承载状态、
  写操作与派生 Provider。本轮聚焦层间依赖方向，未拆分该文件；后续可按
  「写操作 Controller / 派生 Provider」拆分为多个文件而不改变本文章节规则。
- **`state/timer_controller.dart` → `state/app_controller.dart`**：收工恢复时
  计时控制器需要读取内存中的工时记录，判断上次收工是否已经写入，用于避免
  重启后重复记工；这是同一状态层内的单向依赖，依赖快照已相应加入 `state`。
