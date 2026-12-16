import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:my_hours/core/theme_tokens.dart';
import 'package:my_hours/features/charts/charts.dart';

void main() {
  testWidgets('柱状图点击按月份槽位回调，短序列也不会越界', (tester) async {
    int? selected;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 280,
              child: BarPairChart(
                labels: const ['1', '2', '3'],
                seriesA: const [12],
                seriesB: const [8],
                colorA: AppColors.light.income,
                colorB: AppColors.light.expense,
                selectedIndex: 0,
                onSelected: (index) => selected = index,
              ),
            ),
          ),
        ),
      ),
    );

    final chart = find.byType(BarPairChart);
    final topLeft = tester.getTopLeft(chart);
    await tester.tapAt(topLeft + const Offset(12, 48));
    await tester.pump();
    expect(selected, 0);

    await tester.tapAt(topLeft + const Offset(140, 48));
    await tester.pump();
    expect(selected, 1);
  });

  testWidgets('窄屏趋势图可选首尾月份，保留小数与单位', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppColors.dark, AppTokens.darkTokens),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(1.3),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 220,
              child: TrendChart(
                values: const [3.75, 0, 0, 7, 0, 0, 0, 0, 0, 0, 0, 21.25],
                labels: const [
                  '1',
                  '2',
                  '3',
                  '4',
                  '5',
                  '6',
                  '7',
                  '8',
                  '9',
                  '10',
                  '11',
                  '12',
                ],
                color: AppColors.dark.primary,
                valueFormatter: _hoursLabel,
              ),
            ),
          ),
        ),
      ),
    );
    final chart = find.byType(CustomPaint).hitTestable();
    final plot = find.descendant(of: find.byType(TrendChart), matching: chart);
    final bounds = tester.getRect(plot);
    expect(find.text('峰值 · 12月'), findsOneWidget);
    expect(find.text('21.25 h'), findsOneWidget);

    await tester.tapAt(bounds.topLeft + const Offset(8, 45));
    await tester.pump();
    expect(find.text('1月'), findsOneWidget);
    expect(find.text('3.75 h'), findsOneWidget);

    await tester.tapAt(bounds.topRight + const Offset(-10, 45));
    await tester.pump();
    expect(find.text('12月'), findsOneWidget);
    expect(find.text('21.25 h'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

String _hoursLabel(double value) => '$value h';
