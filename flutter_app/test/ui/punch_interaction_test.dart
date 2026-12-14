import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/core/motion.dart';
import 'package:my_hours/core/theme_tokens.dart';
import 'package:my_hours/data/constants.dart';
import 'package:my_hours/features/work/punch_in_track.dart';
import 'package:my_hours/state/timer_controller.dart';

final _hero = focusHeroSurface(
  AppColors.light,
  AppColorStyle.vivid,
  paused: false,
);
final _pill = find.byKey(const ValueKey('chronograph-pill'));

Widget _host(
  Widget child, {
  double width = 300,
  double scale = 1,
  bool reduced = true,
  bool visible = true,
}) {
  return MaterialApp(
    theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
    home: MediaQuery(
      data: MediaQueryData(
        disableAnimations: reduced,
        textScaler: TextScaler.linear(scale),
      ),
      child: TickerMode(
        enabled: visible,
        child: Scaffold(
          body: Center(
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    ),
  );
}

PunchInTrack _track({
  ActiveTimer? timer,
  VoidCallback? start,
  VoidCallback? toggle,
  VoidCallback? finish,
  bool disabled = false,
}) {
  return PunchInTrack(
    active: timer != null,
    running: timer?.running ?? false,
    disabled: disabled,
    idleSemanticsLabel: disabled ? '已锁定' : '开始计时',
    disabledLabel: '今日已结算锁定',
    timer: timer,
    hero: _hero,
    onStart: start,
    onTogglePause: toggle,
    onFinish: finish,
    finishLabel: '完成',
    finishPositive: true,
  );
}

// 不依赖宿主机时钟；可直接模拟后台经过的时长。
class _Clock extends ActiveTimer {
  _Clock() : super(date: '2026-01-02', startedAt: DateTime(2026));

  Duration sample = Duration.zero;

  @override
  Duration get elapsed => sample;
}

void main() {
  testWidgets('轻点、读屏和连点只开工一次；未切态时自动复位并允许重试', (tester) async {
    var starts = 0;
    await tester.pumpWidget(_host(_track(start: () => starts++)));
    final puck = find.byIcon(Icons.play_arrow_rounded);
    final initial = tester.getCenter(puck);

    tester.semantics.tap(find.semantics.byLabel('开始计时'));
    await tester.tap(_pill);
    await tester.tap(_pill);
    await tester.pump();
    expect(starts, 1);
    expect(tester.getCenter(puck).dx, greaterThan(initial.dx));

    await tester.pump(Timings.slow);
    expect(tester.getCenter(puck), initial);
    await tester.tap(_pill);
    expect(starts, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('未达阈值取消复位；右滑越线后继续拖动、松手和补点均不重复触发', (tester) async {
    var starts = 0;
    await tester.pumpWidget(_host(_track(start: () => starts++)));
    final puck = find.byIcon(Icons.play_arrow_rounded);
    final initial = tester.getCenter(puck);
    final short = await tester.startGesture(initial);
    await short.moveBy(const Offset(60, 0));
    await short.cancel();
    await tester.pump();
    expect(starts, 0);
    expect(tester.getCenter(puck), initial);

    final drag = await tester.startGesture(initial);
    await drag.moveBy(const Offset(205, 0));
    expect(starts, 1, reason: '首段拖动也要计入 75% 行程');
    await drag.moveBy(const Offset(25, 0));
    await drag.up();
    await tester.tap(_pill);
    expect(starts, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('拖动中切为只读会解除拖动，解锁后从原点重新开始', (tester) async {
    var starts = 0;
    Widget build(bool disabled) =>
        _host(_track(start: () => starts++, disabled: disabled));
    await tester.pumpWidget(build(false));
    final puck = find.byIcon(Icons.play_arrow_rounded);
    final initial = tester.getCenter(puck);
    final drag = await tester.startGesture(initial);
    await drag.moveBy(const Offset(90, 0));
    await tester.pump();
    expect(tester.getCenter(puck).dx, greaterThan(initial.dx));
    await tester.pumpWidget(build(true));
    await drag.moveBy(const Offset(135, 0));
    await drag.up();
    final data = tester
        .getSemantics(find.bySemanticsLabel('已锁定'))
        .getSemanticsData();
    expect(data.hasAction(SemanticsAction.tap), isFalse);
    expect(starts, 0);
    await tester.pumpWidget(build(false));
    expect(tester.getCenter(puck), initial);
  });

  testWidgets('减少动效下跨态连点不会误收工，双控按钮分别只触发一次', (tester) async {
    var finishes = 0;
    var toggles = 0;
    await tester.pumpWidget(_host(_track(start: () {})));
    await tester.tap(_pill);
    await tester.pumpWidget(
      _host(
        _track(
          timer: _Clock(),
          toggle: () => toggles++,
          finish: () => finishes++,
        ),
        width: 152,
        scale: 2.2,
      ),
    );
    final done = find.bySemanticsLabel('收工完成');
    final pause = find.bySemanticsLabel('暂停计时');
    await tester.tapAt(tester.getCenter(done));
    expect(finishes, 0);
    await tester.pump(Timings.slow);
    await tester.tap(pause);
    await tester.tap(pause);
    expect(toggles, 1);
    await tester.pump(Timings.slow);
    tester.semantics.tap(find.semantics.byLabel('收工完成'));
    await tester.tap(done);
    expect(finishes, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('形变中切换减少动效直接落到恢复的暂停态，仅有继续按钮可点', (tester) async {
    const timer = ActiveTimer(date: '2026-01-02', accumulatedMs: 60000);
    var resumes = 0;
    final active = _track(timer: timer, toggle: () => resumes++);
    await tester.pumpWidget(_host(_track(start: () {}), reduced: false));
    await tester.pumpWidget(_host(active, reduced: false));
    await tester.pumpWidget(_host(active));
    expect(find.text('轻点或右滑开工'), findsNothing);
    final done = tester.getSemantics(find.bySemanticsLabel('收工完成'));
    expect(done.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    await tester.tap(find.bySemanticsLabel('继续计时'));
    expect(resumes, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('隐藏页签冻结局部读数，恢复立即追上；减少动效仍每秒走时', (tester) async {
    final timer = _Clock();
    final readout = FocusTimerHeroReadout(
      timer: timer,
      activeRate: 0,
      crossDay: false,
      hero: _hero,
    );
    await tester.pumpWidget(_host(readout));
    timer.sample = const Duration(seconds: 1);
    await tester.pump(timer.sample);
    expect(find.text('00:00:01'), findsOneWidget);
    await tester.pumpWidget(_host(readout, visible: false));
    timer.sample = const Duration(hours: 3);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('00:00:01'), findsOneWidget);
    await tester.pumpWidget(_host(readout));
    expect(find.text('03:00:00'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('窄屏大字完整显示百小时与跨日归属，隐藏收益后不泄露金额', (tester) async {
    const timer = ActiveTimer(date: '2026-01-02', accumulatedMs: 360184000);
    final readout = FocusTimerHeroReadout(
      timer: timer,
      activeRate: 99999,
      crossDay: true,
      whisper: '早安',
      hero: _hero,
    );
    await tester.pumpWidget(_host(readout, width: 192, scale: 2));
    expect(find.text('100:03:04'), findsOneWidget);
    expect(find.text('归属 1月2日 · 已暂停'), findsOneWidget);
    if (!kHoursOnly) {
      tester.semantics.tap(find.semantics.byLabel('隐藏实时收益'));
      await tester.pump();
      expect(find.text('+¥•••'), findsOneWidget);
      final node = tester.getSemantics(find.bySemanticsLabel('显示实时收益'));
      expect(node.value, isEmpty);
    }
    expect(tester.takeException(), isNull);
  });
}
