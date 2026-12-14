import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluid_glass/fluid_glass.dart';
import 'package:my_hours/core/theme_tokens.dart';
import 'package:my_hours/data/dates.dart';
import 'package:my_hours/ui/glass_menu.dart';
import 'package:my_hours/ui/pinned_header.dart';
import 'package:my_hours/ui/widgets.dart';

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

    final previousMonth = find.bySemanticsLabel('上个月');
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

  testWidgets('顶栏标题随主内容滚动收紧，并始终保留标题语义', (tester) async {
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

    Text title() => tester.widget<Text>(find.text('工时'));
    final expandedSize = title().style!.fontSize!;
    expect(
      tester.getSemantics(find.text('工时')),
      isSemantics(isHeader: true, label: '工时'),
    );

    await tester.dragFrom(const Offset(195, 420), const Offset(0, -90));
    await tester.pump();

    expect(title().style!.fontSize, lessThan(expandedSize));
    expect(scroll.offset, greaterThan(0));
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

  testWidgets('顶栏材质覆盖标题行并向下淡出，减少动效时不含模糊层', (tester) async {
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

    final chrome = find.byType(HeaderChrome);
    expect(chrome, findsOneWidget);
    expect(
      tester.getSize(chrome).height,
      PinnedSubHeader.totalHeight(
            tester.element(find.byType(PinnedSubHeader)),
          ) +
          kHeaderVeilTail,
    );
    // 减少动效档位：顶栏背景层不得挂载任何高斯模糊。
    for (final forbidden in <Finder>[
      find.byType(BackdropFilter),
      find.byType(ProgressiveBlur),
      find.byType(DrawBackdrop),
    ]) {
      expect(find.descendant(of: chrome, matching: forbidden), findsNothing);
    }

    await tester.dragFrom(const Offset(195, 500), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(chrome, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('顶栏模糊半径恒定且只覆盖标题行', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        home: const Scaffold(
          body: Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: HeaderChrome(chromeExtent: 104),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    final chrome = find.byType(HeaderChrome);
    expect(tester.getSize(chrome).height, 104 + kHeaderVeilTail);

    // 模糊半径是编译期常量，不随滚动逐帧变化。
    expect(HeaderChrome.blurSigma, lessThanOrEqualTo(16));
    final blur = find.descendant(
      of: chrome,
      matching: find.byType(BackdropFilter),
    );
    if (blur.evaluate().isNotEmpty) {
      // 模糊只覆盖标题行，绝不向下延伸到尾段。
      expect(tester.getSize(blur).height, 104);
    }

    final mask =
        tester
                .widget<DecoratedBox>(
                  find.descendant(
                    of: chrome,
                    matching: find.byType(DecoratedBox),
                  ),
                )
                .decoration
            as BoxDecoration;
    final linear = mask.gradient! as LinearGradient;
    expect(linear.colors.last.a, 0.0);
    expect(linear.stops!.first, 0.0);
    expect(linear.stops!.last, 1.0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('顶栏主列表顶部内边距覆盖渐变遮罩全长', (tester) async {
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
      greaterThanOrEqualTo(
        PinnedHeader.totalHeight(captured) + kHeaderVeilTail,
      ),
    );
    expect(
      PinnedHeader.contentTopPadding(captured),
      greaterThanOrEqualTo(topInset + Gaps.headerHeight),
    );
    expect(
      PinnedSubHeader.contentTopPadding(captured),
      greaterThanOrEqualTo(
        PinnedSubHeader.totalHeight(captured) + kHeaderVeilTail,
      ),
    );
    expect(
      MorphingSearchHeader.contentTopPadding(captured),
      greaterThanOrEqualTo(
        MorphingSearchHeader.totalHeight(captured) + kHeaderVeilTail,
      ),
    );
  });

  testWidgets('底部胶囊外围遮罩为纯渐变，不含任何高斯模糊', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        home: const Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: DockEdgeMask(dockOffset: 14, dockHeight: 60, fadeAbove: 20),
          ),
        ),
      ),
    );
    await tester.pump();

    final mask = find.byType(DockEdgeMask);
    expect(mask, findsOneWidget);
    expect(tester.getSize(mask).height, 94);
    expect(
      find.descendant(of: mask, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
    expect(
      find.descendant(of: mask, matching: find.byType(ProgressiveBlur)),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('顶栏胶囊菜单按钮按住超过一帧后抬手，首次点击即可立刻展开水滴菜单', (tester) async {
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

    // 模拟真机正常按压（按下停留 40ms 让交互形变推进后再抬手）：
    // 绝不能因 Transform 切树卸载 Pressable 导致首次点击失效。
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

    final trackRect = tester.getRect(find.byType(Segmented<int>));
    await tester.tap(find.text('极致折射'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 25));
      final positioned = tester.widget<AnimatedPositioned>(
        find.byType(AnimatedPositioned),
      );
      expect(positioned.left!, greaterThanOrEqualTo(0));
      expect(
        positioned.left! + positioned.width!,
        lessThanOrEqualTo(trackRect.width),
      );
    }
    await tester.pumpAndSettle();
    expect(selected, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MorphingSearchHeader 展开与收起走双水滴水平分裂形变且零叠字', (tester) async {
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
    await tester.pump();
    // 中段（~160ms）：双水滴融合拉伸中（搜索胶囊 + 分裂出的关闭圆珠），标题已退净。
    await tester.pump(const Duration(milliseconds: 160));
    final openFusion = tester.widget<LiquidFusion>(find.byType(LiquidFusion));
    expect(openFusion.blobs.length, 2);
    expect(openFusion.smoothing, greaterThan(10));
    expect(find.text('账本'), findsNothing);

    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('header-search-active')), findsOneWidget);
    expect(find.byType(LiquidFusion), findsNothing);

    await tester.tap(find.byTooltip('关闭搜索'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    expect(find.byType(LiquidFusion), findsOneWidget);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('header-search-idle')), findsOneWidget);
    expect(find.text('账本'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

void _noop() {}
