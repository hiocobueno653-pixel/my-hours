import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as pu;
import 'package:my_hours/app.dart';
import 'package:my_hours/core/settings.dart';
import 'package:my_hours/core/theme_tokens.dart';
import 'package:my_hours/core/calendar.dart';
import 'package:my_hours/data/models.dart';
import 'package:my_hours/data/persistence.dart';
import 'package:my_hours/features/ledger/ledger_view.dart';
import 'package:my_hours/features/shared/ledger_editor.dart';
import 'package:my_hours/features/work/month_view.dart';
import 'package:my_hours/state/app_controller.dart';
import 'package:my_hours/ui/glass_menu.dart';
import 'package:my_hours/ui/prism_widgets.dart';
import 'package:my_hours/ui/sheet.dart';
import 'package:my_hours/ui/theme_cross_fade.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> _boot(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  bool hoursOnly = false,
  bool reduced = false,
  double scale = 1,
  AppDockStyle dock = AppDockStyle.fixed,
  String? month,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final settings = await AppSettings.load();
  final dir = Directory.systemTemp.createTempSync('timepage_flow_');
  final container = ProviderContainer(
    overrides: [
      storeProvider.overrideWithValue(LocalStore(dir)),
      settingsProvider.overrideWithValue(settings),
    ],
  );
  addTearDown(() async {
    await container.read(appControllerProvider.notifier).flushPendingPersist();
    container.dispose();
    settings.dispose();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  if (month != null) {
    container.read(selectedMonthProvider.notifier).setMonth(month);
  }
  final today = todayISO();
  await container
      .read(appControllerProvider.notifier)
      .replaceAll(
        ParsedBackupData(
          records: [WorkDayRecord(date: today, hours: 7.25, remark: '早班')],
          entries: [
            LedgerEntry(
              id: 'food',
              date: today,
              type: LedgerType.expense,
              category: '餐饮',
              amount: 1234.5,
              remark: '午饭团建',
              mood: ExpenseMood.joyful,
            ),
            LedgerEntry(
              id: 'gift',
              date: today,
              type: LedgerType.income,
              category: '奖金',
              amount: 1567,
              remark: '团建补贴',
            ),
            LedgerEntry(
              id: 'large',
              date: today,
              type: LedgerType.expense,
              category: '很长的分类名称',
              amount: 999999999.99,
              remark: '大额',
              mood: ExpenseMood.regret,
            ),
          ],
          customCategories: const [],
          workProfiles: const [],
          budgetTargets: const BudgetTargets(monthlyExpenseBudget: 50),
        ),
      );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reduced,
            textScaler: TextScaler.linear(scale),
          ),
          child: child!,
        ),
        home: AppShell(
          hoursOnly: hoursOnly,
          largeText: scale > 1,
          dockStyle: dock,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

final _add = find.byKey(const ValueKey('quick-add'));
final _close = find.byKey(const ValueKey('sheet-close-button'));
Finder _tab(String text) => find
    .descendant(
      of: find.byKey(const ValueKey('app-dock')),
      matching: find.text(text),
    )
    .first;

void main() {
  for (final reduced in [false, true]) {
    testWidgets('搜索自动聚焦、组合筛选、净额和返回优先级：减少动效=$reduced', (tester) async {
      await _boot(tester, reduced: reduced);
      await tester.tap(_tab('账本'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();
      final field = find.byType(pu.TextField);
      expect(tester.widget<pu.TextField>(field).focusNode!.hasFocus, isTrue);
      await tester.enterText(field, '团建');
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();
      expect(find.text('共 2 笔'), findsOneWidget);
      expect(find.text('净额 ¥332.5'), findsOneWidget);
      await tester.enterText(field, '餐饮 1234.50 超满足');
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();
      expect(find.text('共 1 笔'), findsOneWidget);
      expect(find.text('午饭团建'), findsOneWidget);
      expect(find.text('团建补贴'), findsNothing);
      await tester.enterText(field, '旧查询');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(LedgerView), findsOneWidget);
      expect(find.byTooltip('搜索'), findsOneWidget);
      expect(find.text('没有匹配的账目'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(MonthView), findsOneWidget);
    });
  }

  testWidgets('收起后台页搜索不会抢走其他页面的返回和焦点', (tester) async {
    await _boot(tester);
    await tester.tap(_tab('账本'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('搜索'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(_tab('我的'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(MonthView), findsOneWidget);
  });

  testWidgets('固定导航记一笔取消不切月，纯备注修改返回须先确认', (tester) async {
    final previous = shiftMonth(currentMonthKey(), -1);
    final container = await _boot(tester, month: previous);
    await tester.tap(_add);
    await tester.pumpAndSettle();
    final remark = find.byKey(const ValueKey('ledger-remark-field'));
    await tester.tap(remark);
    await tester.pumpAndSettle();
    await tester.enterText(remark, '临时草稿');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('放弃未保存的修改？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('临时草稿'), findsOneWidget);
    await tester.tap(_close);
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃'));
    await tester.pumpAndSettle();
    expect(find.byType(LedgerEditorSheet), findsNothing);
    expect(container.read(selectedMonthProvider), previous);
    expect(container.read(entriesProvider), hasLength(3));
  });

  testWidgets('纯工时加号编辑今日已有记录，平板侧栏同样可用', (tester) async {
    await _boot(tester, hoursOnly: true, size: const Size(800, 550));
    await tester.tap(_add);
    await tester.pumpAndSettle();
    expect(find.byType(DayEditorSheet), findsOneWidget);
    expect(
      tester.widget<DayEditorSheet>(find.byType(DayEditorSheet)).record?.hours,
      7.25,
    );
    expect(find.byType(LedgerEditorSheet), findsNothing);
  });

  testWidgets('小屏大字：导航重选、长金额及分类、内置键盘和系统键盘切换', (tester) async {
    await _boot(tester, reduced: true, size: const Size(320, 568), scale: 1.3);
    for (final tab in ['我的', '账本']) {
      await tester.tap(_tab(tab));
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(150, 380), const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(_tab(tab));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await tester.tap(_add);
    await tester.pumpAndSettle();
    for (final key in ['1', '2', '+', '5']) {
      await tester.tap(find.byKey(ValueKey('ledger-key-$key')));
      await tester.pump();
    }
    expect(find.text('12 + 5'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('ledger-result'))).data,
      '17',
    );
    final field = find.byKey(const ValueKey('ledger-remark-field'));
    await tester.tap(field);
    await tester.pump();
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    expect(field.hitTestable(), findsOneWidget);
    await tester.enterText(field, '早餐');
    await tester.tap(find.text('完成'));
    await tester.pump();
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(find.text('早餐'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ledger-key-ok')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('我的月度指标在窄屏大字下分行显示，金额不遮挡相邻项目', (tester) async {
    await _boot(tester, reduced: true, size: const Size(320, 568), scale: 1.3);
    await tester.tap(_tab('我的'));
    await tester.pumpAndSettle();

    final overview = find.byType(PrismCard).first;
    final labels = kHoursOnly ? ['工时', '出勤天数'] : ['工时', '工资', '结余'];
    final fields = [
      for (final label in labels)
        find.descendant(of: overview, matching: find.text(label)),
    ];
    for (final field in fields) {
      expect(field, findsOneWidget);
    }
    for (var i = 1; i < fields.length; i++) {
      expect(
        tester.getTopLeft(fields[i]).dy,
        greaterThan(tester.getBottomLeft(fields[i - 1]).dy),
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('水滴退场时触发按钮已经移除，不再执行回调', (tester) async {
    var visible = true;
    var calls = 0;
    late StateSetter rebuild;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, update) {
              rebuild = update;
              if (!visible) return const SizedBox.shrink();
              return GlassMenuButton(
                items: [
                  GlassMenuAction(label: '编辑项目', onSelected: () => calls++),
                ],
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑项目'));
    rebuild(() => visible = false);
    await tester.pumpAndSettle();
    expect(calls, 0);
  });

  testWidgets('内层弹层退场不会误关外层；只改备注也会触发保护', (tester) async {
    var dirty = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              child: const Text('打开'),
              onPressed: () => showAppSheet<void>(
                context: context,
                builder: (outer) => SheetScaffold(
                  title: '外层',
                  guard: () => dirty,
                  child: TextButton(
                    child: const Text('内层'),
                    onPressed: () => showAppSheet<void>(
                      context: outer,
                      builder: (_) =>
                          const SheetScaffold(title: '内页', child: Text('内容')),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('内层'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    dirty = true;
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('放弃未保存的修改？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('外层'), findsOneWidget);
  });

  testWidgets('主题淡出过程中开启减少动效立即释放旧画面', (tester) async {
    Widget host(int id, bool reduce) => MediaQuery(
      data: MediaQueryData(disableAnimations: reduce),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: ThemeCrossFade(
          signature: id,
          child: const ColoredBox(color: Colors.white),
        ),
      ),
    );
    await tester.pumpWidget(host(1, false));
    await tester.pumpWidget(host(2, false));
    expect(find.byType(RawImage), findsOneWidget);
    await tester.pumpWidget(host(2, true));
    expect(find.byType(RawImage), findsNothing);
  });
}
