import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/core/theme_tokens.dart';
import 'package:my_hours/ui/widgets.dart';

void main() {
  testWidgets('玻璃胶囊压扁、跟手拉伸，松手后回到原位', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        home: const Scaffold(
          body: Center(
            child: LiquidGlassSurface(
              width: 120,
              height: 44,
              interactive: true,
              child: Center(child: Text('玻璃胶囊')),
            ),
          ),
        ),
      ),
    );
    final surface = find.byType(LiquidGlassSurface);
    Transform visual() => tester.widget<Transform>(
      find.descendant(of: surface, matching: find.byType(Transform)),
    );
    final origin = tester.getCenter(surface);
    final gesture = await tester.startGesture(origin);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 96));
    final pressed = visual().transform;
    expect(pressed.entry(0, 0), greaterThan(1.02));
    expect(pressed.entry(1, 1), lessThan(0.96));
    expect(visual().transformHitTests, isFalse);

    await gesture.moveBy(const Offset(35, 0));
    await tester.pump();
    final dragged = visual().transform;
    expect(dragged.entry(0, 0), greaterThan(pressed.entry(0, 0)));
    expect(dragged.getTranslation().x, inExclusiveRange(0, 14));
    expect(tester.getCenter(surface), origin);

    await gesture.up();
    await tester.pump();
    var rebounded = false;
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (visual().transform.entry(1, 1) > 1.003) rebounded = true;
    }
    expect(rebounded, isTrue);
    await tester.pumpAndSettle();
    expect(visual().transform.isIdentity(), isTrue);
  });

  testWidgets('可按压面向无障碍服务暴露可点击动作', (tester) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        home: Scaffold(
          body: Pressable(
            onTap: () => taps += 1,
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: Text('保存'),
            ),
          ),
        ),
      ),
    );

    final node = tester.getSemantics(find.text('保存'));
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

    tester.semantics.tap(find.semantics.byLabel('保存'));
    await tester.pump();
    expect(taps, 1);
    semantics.dispose();
  });

  testWidgets('按压立即收缩，滑动接管后回弹且不触发点击', (tester) async {
    var taps = 0;
    final scroll = ScrollController();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        home: Scaffold(
          body: ListView(
            controller: scroll,
            children: [
              Pressable(
                pressedScale: 0.94,
                onTap: () => taps += 1,
                child: const SizedBox(
                  height: 80,
                  child: Center(child: Text('确认')),
                ),
              ),
              const SizedBox(height: 900),
            ],
          ),
        ),
      ),
    );

    double scale() => tester
        .widget<ScaleTransition>(
          find.descendant(
            of: find.byType(Pressable),
            matching: find.byType(ScaleTransition),
          ),
        )
        .scale
        .value;

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('确认')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(scale(), lessThan(0.99));

    await gesture.moveBy(const Offset(0, -30));
    await gesture.moveBy(const Offset(0, -20));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(scale(), closeTo(1, 0.0001));
    expect(scroll.offset, greaterThan(0));
    expect(taps, 0);
  });

  testWidgets('滚动起手不震动，真正点击才震动一次', (tester) async {
    final haptics = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') haptics.add(call);
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        home: Scaffold(
          body: Pressable(
            onTap: () {},
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: Text('保存'),
            ),
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('保存')),
    );
    await tester.pump();
    expect(haptics, isEmpty);

    await gesture.up();
    await tester.pump();
    expect(haptics, hasLength(1));
  });
}
