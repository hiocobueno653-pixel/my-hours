import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/core/theme_tokens.dart';
import 'package:my_hours/core/calendar.dart';
import 'package:my_hours/ui/glass_menu.dart';
import 'package:my_hours/ui/pinned_header.dart';
import 'package:my_hours/ui/prism_widgets.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

void main() {
  testWidgets('窄屏大字模式顶栏不溢出', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(1.2),
          ),
          child: Scaffold(
            body: PinnedHeader(
              title: '记工',
              actions: [
                const SizedBox(width: 174, height: 44),
                GlassIconButton(
                  icon: Icons.download_rounded,
                  onTap: () {},
                  tooltip: '导出',
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('记工'), findsOneWidget);
  });

  testWidgets('首页标题保持页级比例，动作胶囊留出系统屏幕边距', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final width in [320.0, 361.0, 390.0, 430.0]) {
      final expectedEdge = width >= 360
          ? (pu.ListInsets.forWidth(width).margin > 20.0
                ? pu.ListInsets.forWidth(width).margin
                : 20.0)
          : pu.ListInsets.forWidth(width).margin;
      await tester.binding.setSurfaceSize(Size(width, 720));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(width, 720),
              textScaler: width == 320
                  ? const TextScaler.linear(1.2)
                  : TextScaler.noScaling,
            ),
            child: Scaffold(
              body: Stack(
                children: [
                  const Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: PinnedHeader(
                      title: '工时',
                      actions: [
                        GlassActionGroup(
                          children: [
                            MonthSwitchPill(
                              month: '2026-12',
                              embedded: true,
                              onChanged: _noopMonth,
                              onPick: _noop,
                            ),
                            GlassGroupIconAction(
                              icon: Icons.search_rounded,
                              onTap: _noop,
                            ),
                            GlassMenuButton(items: []),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final titleStyle = tester
          .widget<DefaultTextStyle>(
            find
                .ancestor(
                  of: find.text('工时'),
                  matching: find.byType(DefaultTextStyle),
                )
                .first,
          )
          .style;
      expect(titleStyle.fontSize, pu.AppTextStyle.pageTitle.size);
      expect(tester.getTopLeft(find.text('工时')).dx, expectedEdge);
      expect(
        tester.getSize(find.byType(GlassActionGroup)).height,
        greaterThanOrEqualTo(pu.listRowMinHeight),
      );
      expect(
        width - tester.getRect(find.byType(GlassActionGroup)).right,
        greaterThanOrEqualTo(expectedEdge),
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('二级页标题采用轻量层级，返回按钮与屏幕左边界保持间距', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const width = 361.0;
    await tester.binding.setSurfaceSize(const Size(width, 720));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        home: Scaffold(
          body: PinnedSubHeader(title: '主题', onBack: _noop),
        ),
      ),
    );
    await tester.pump();

    final titleStyle = tester
        .widget<DefaultTextStyle>(
          find
              .ancestor(
                of: find.text('主题'),
                matching: find.byType(DefaultTextStyle),
              )
              .first,
        )
        .style;
    expect(titleStyle.fontSize, pu.AppTextStyle.title3.size);
    final backRect = tester.getRect(find.byTooltip('返回'));
    expect(backRect.left, greaterThanOrEqualTo(20.0));
    expect(
      tester.getTopLeft(find.text('主题')).dx,
      greaterThanOrEqualTo(backRect.right),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('月份与操作共享顶栏材质且保留44dp触控区', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    var month = '2026-11';
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => PinnedHeader(
              title: '工时',
              actions: [
                GlassActionGroup(
                  height: 44,
                  children: [
                    MonthSwitchPill(
                      month: month,
                      embedded: true,
                      onChanged: (value) => setState(() => month = value),
                      onPick: () {},
                    ),
                    GlassGroupIconAction(
                      icon: Icons.search_rounded,
                      tooltip: '搜索',
                      onTap: () {},
                    ),
                    GlassMenuButton(clustered: true, items: const []),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final previousMonth = find.byTooltip('上个月');
    expect(tester.getSize(previousMonth).width, greaterThanOrEqualTo(44));
    expect(tester.getSize(previousMonth).height, greaterThanOrEqualTo(44));
    expect(
      tester.getSize(find.byTooltip('搜索')).width,
      greaterThanOrEqualTo(44),
    );
    expect(find.byType(GlassActionGroup), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(previousMonth);
    await tester.pumpAndSettle();
    expect(month, '2026-10');
  });

  testWidgets('顶栏标题随主内容滚动保持语义与可读性', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final scroll = ScrollController();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        home: PrimaryScrollController(
          controller: scroll,
          child: Scaffold(
            body: Stack(
              children: [
                ListView(children: const [SizedBox(height: 1400)]),
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: PinnedHeader(title: '工时'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      tester.getSemantics(find.text('工时')),
      isSemantics(isHeader: true, label: '工时'),
    );

    await tester.dragFrom(const Offset(195, 420), const Offset(0, -90));
    await tester.pump();

    expect(find.text('工时'), findsOneWidget);
    expect(scroll.offset, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('月份胶囊在当前年省略年份，跨年保留完整年月', (tester) async {
    Widget host(String month) => MaterialApp(
      theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
      home: Scaffold(
        body: Center(
          child: MonthSwitchPill(
            month: month,
            onChanged: (_) {},
            onPick: () {},
          ),
        ),
      ),
    );

    final current = parseMonthKey(currentMonthKey())!;
    await tester.pumpWidget(host(currentMonthKey()));
    await tester.pumpAndSettle();
    expect(find.text('${current.month}月'), findsOneWidget);

    final previousYear = DateTime.now().year - 1;
    await tester.pumpWidget(host('$previousYear-${current.month}'));
    await tester.pumpAndSettle();
    expect(find.text('$previousYear年${current.month}月'), findsOneWidget);
  });

  testWidgets('顶栏仅用页面色渐变遮罩，不挂载全宽高斯模糊', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            disableAnimations: true,
          ),
          child: Scaffold(
            body: LiquidBackdropScaffold(
              body: ListView(children: const [SizedBox(height: 1600)]),
              overlays: const [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: PinnedSubHeader(title: '使用设置', onBack: _noop),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final header = find.byType(PinnedSubHeader);
    expect(header, findsOneWidget);
    expect(
      find.descendant(of: header, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
    expect(
      tester.getSize(header).height,
      PinnedSubHeader.totalHeight(tester.element(header)),
    );

    await tester.dragFrom(const Offset(195, 500), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(header, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('顶栏沿用 Prism 原生渐隐，首张卡片处于清晰区', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            padding: EdgeInsets.only(top: 24),
          ),
          child: Scaffold(
            body: Builder(
              builder: (context) => LiquidBackdropScaffold(
                body: ListView(
                  padding: EdgeInsets.only(
                    top: PinnedHeader.contentTopPadding(context),
                  ),
                  children: const [
                    SizedBox(key: ValueKey('first-card'), height: 100),
                  ],
                ),
                overlays: const [
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: PinnedHeader(title: '工时'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final header = find.byType(PinnedHeader);
    final scrim = find.descendant(
      of: header,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).gradient is LinearGradient,
      ),
    );
    final gradient =
        (tester.widget<DecoratedBox>(scrim.first).decoration as BoxDecoration)
                .gradient!
            as LinearGradient;
    expect(gradient.colors.first.a, closeTo(0.9, 0.001));
    expect(gradient.colors.last.a, 0);
    final totalHeight = tester.getSize(header).height + 16;
    expect(gradient.stops![1], closeTo(24 / totalHeight, 0.001));
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('first-card'))).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(header).dy + 24),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('主页面、固定顶栏与搜索顶栏共享 Prism 原生遮罩', (tester) async {
    final search = TextEditingController();
    addTearDown(search.dispose);
    final headers = [
      const PinnedHeader(title: '工时'),
      const PinnedSubHeader(title: '关于', onBack: _noop),
      MorphingSearchHeader(
        title: '账本',
        searching: false,
        controller: search,
        hintText: '搜索',
        onSearchingChanged: (_) {},
        onQueryChanged: (_) {},
        onClearQuery: search.clear,
      ),
      const PrismPageScaffold(title: '主题', body: SizedBox()),
    ];
    for (final colors in [AppColors.light, AppColors.dark]) {
      for (final topInset in [0.0, 47.0]) {
        for (final header in headers) {
          await tester.pumpWidget(
            MaterialApp(
              theme: buildAppTheme(
                colors,
                colors.isDark ? AppTokens.darkTokens : AppTokens.lightTokens,
              ),
              home: MediaQuery(
                data: MediaQueryData(
                  size: const Size(390, 844),
                  padding: EdgeInsets.only(top: topInset),
                  disableAnimations: true,
                ),
                child: Scaffold(body: header),
              ),
            ),
          );
          await tester.pump();
          final native = tester.widget<pu.FloatingHeader>(
            find.byType(pu.FloatingHeader),
          );
          expect(
            native.fadeStart,
            topInset / (topInset + pu.pageToolbarHeight),
          );
          expect(native.overhang, 16);
          expect(find.byType(pu.ScaffoldBar), findsOneWidget);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(tester.takeException(), isNull);
        }
      }
    }
  });

  testWidgets('顶栏主列表顶部内边距覆盖标题行与留白', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    await tester.pump();

    final topInset = MediaQuery.paddingOf(captured).top;
    expect(
      PinnedHeader.contentTopPadding(captured),
      greaterThanOrEqualTo(PinnedHeader.totalHeight(captured)),
    );
    expect(
      PinnedHeader.contentTopPadding(captured),
      greaterThanOrEqualTo(topInset + Gaps.headerHeight),
    );
    expect(
      PinnedSubHeader.contentTopPadding(captured),
      greaterThanOrEqualTo(PinnedSubHeader.totalHeight(captured)),
    );
    expect(
      MorphingSearchHeader.contentTopPadding(captured),
      greaterThanOrEqualTo(MorphingSearchHeader.totalHeight(captured)),
    );
  });

  testWidgets('顶栏胶囊菜单按钮按住超过一帧后抬手，首次点击即可展开菜单', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    var picked = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        home: Scaffold(
          body: PinnedHeader(
            title: '账本',
            actions: [
              GlassActionGroup(
                height: 44,
                children: [
                  GlassMenuButton(
                    clustered: true,
                    tooltip: '更多操作',
                    items: [
                      GlassMenuAction(
                        label: '预算设置',
                        onSelected: () => picked = true,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final center = tester.getCenter(find.byTooltip('更多操作'));
    final gesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 40));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('预算设置'), findsOneWidget);
    await tester.tap(find.text('预算设置'));
    await tester.pumpAndSettle();
    expect(picked, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Segmented 切换末项时滑块严密裁切在轨道内且文本可直接点击', (tester) async {
    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: StatefulBuilder(
                builder: (context, setState) => Segmented<int>(
                  values: const [0, 1, 2],
                  selected: selected,
                  labelOf: (v) => const ['纯色', '标准', '极致折射'][v],
                  onChanged: (v) => setState(() => selected = v),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('极致折射'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 25));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();
    expect(selected, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MorphingSearchHeader 展开与收起零叠字', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    var searching = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => MorphingSearchHeader(
              title: '账本',
              searching: searching,
              controller: controller,
              hintText: '搜索分类或备注',
              onSearchingChanged: (v) => setState(() => searching = v),
              onQueryChanged: (_) {},
              onClearQuery: controller.clear,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('账本'), findsOneWidget);

    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('header-search-active')), findsOneWidget);
    expect(find.text('账本'), findsNothing);

    await tester.tap(find.byTooltip('关闭搜索'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('header-search-idle')), findsOneWidget);
    expect(find.text('账本'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

void _noop() {}
void _noopMonth(String _) {}
