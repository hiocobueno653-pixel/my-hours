/// 图表：全部 `CustomPainter` 自绘，零第三方图表库。
///
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../core/theme_tokens.dart';

List<double> _lerpSeries(List<double> from, List<double> to, double t) {
  final count = to.length;
  if (count == 0) return const [];
  return List<double>.generate(count, (index) {
    final start = index < from.length ? from[index] : 0.0;
    final end = to[index];
    return start + (end - start) * t;
  });
}

void _disposeTextPainters(List<TextPainter> painters) {
  for (final painter in painters) {
    painter.dispose();
  }
}

TextPainter _layoutTextPainter(String text, TextStyle style) {
  return TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
}

double _plotWidth(double width, List<TextPainter> axisLabels) {
  if (axisLabels.isEmpty) return width;
  final widest = axisLabels.fold(
    0.0,
    (width, label) => math.max(width, label.width),
  );
  return width - math.min(widest + 9, width * 0.25);
}

/// 双序列柱状图（收入/支出）。
class BarPairChart extends StatefulWidget {
  const BarPairChart({
    super.key,
    required this.labels,
    required this.seriesA,
    required this.seriesB,
    required this.colorA,
    required this.colorB,
    this.height = 160,
    this.valueFormatter,
    this.semanticLabel,
    this.seriesAName = '系列 A',
    this.seriesBName = '系列 B',
    this.selectedIndex,
    this.onSelected,
  });

  final List<String> labels;
  final List<double> seriesA;
  final List<double> seriesB;
  final Color colorA;
  final Color colorB;
  final double height;
  final String Function(double)? valueFormatter;
  final String? semanticLabel;
  final String seriesAName;
  final String seriesBName;
  final int? selectedIndex;
  final ValueChanged<int>? onSelected;

  @override
  State<BarPairChart> createState() => _BarPairChartState();
}

class _BarPairChartState extends State<BarPairChart>
    with TickerProviderStateMixin {
  late final AnimationController _dataController = AnimationController(
    vsync: this,
    duration: Timings.slow,
  )..addStatusListener(_onAnimStatus);
  late final AnimationController _selectController = AnimationController(
    vsync: this,
    duration: Timings.fast,
    value: 1,
  )..addStatusListener(_onAnimStatus);

  void _onAnimStatus(AnimationStatus status) {
    if ((status == AnimationStatus.completed ||
            status == AnimationStatus.dismissed) &&
        mounted) {
      setState(() {});
    }
  }

  late final Listenable _repaint = Listenable.merge([
    _dataController,
    _selectController,
  ]);
  late List<double> _fromA = List<double>.filled(widget.seriesA.length, 0);
  late List<double> _fromB = List<double>.filled(widget.seriesB.length, 0);
  double? _fromSelected;
  double? _toSelected;
  bool _started = false;
  int? _xCacheKey;
  List<TextPainter> _xLabelPainters = const [];
  int? _yCacheKey;
  List<TextPainter> _yLabelPainters = const [];

  void _syncLabelCaches({
    required double targetMax,
    required Color labelColor,
    required Color selectedLabelColor,
    required String? fontFamily,
  }) {
    final xKey = Object.hash(
      Object.hashAll(widget.labels),
      widget.selectedIndex,
      labelColor.toARGB32(),
      selectedLabelColor.toARGB32(),
      fontFamily,
    );
    if (_xCacheKey != xKey) {
      _disposeTextPainters(_xLabelPainters);
      _xCacheKey = xKey;
      _xLabelPainters = [
        for (var i = 0; i < widget.labels.length; i++)
          _layoutTextPainter(
            widget.labels[i],
            TextStyle(
              fontSize: TypeScale.micro,
              color: i == widget.selectedIndex
                  ? selectedLabelColor
                  : labelColor,
              fontWeight: i == widget.selectedIndex
                  ? FontWeight.w600
                  : FontWeight.w400,
              fontFamily: fontFamily,
            ),
          ),
      ];
    }

    final yKey = Object.hash(targetMax, labelColor.toARGB32(), fontFamily);
    if (_yCacheKey != yKey) {
      _disposeTextPainters(_yLabelPainters);
      _yCacheKey = yKey;
      if (targetMax <= 0) {
        _yLabelPainters = const [];
      } else {
        final yStyle = TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w500,
          color: labelColor.withValues(alpha: 0.82),
          fontFamily: fontFamily,
          fontFeatures: tabularFigures,
        );
        _yLabelPainters = [
          for (var i = 0; i <= 4; i++)
            _layoutTextPainter(_axisNumber(targetMax * (4 - i) / 4), yStyle),
        ];
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _fromSelected = widget.selectedIndex?.toDouble();
    _toSelected = widget.selectedIndex?.toDouble();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!_started) {
      _started = true;
      if (disable) {
        _fromA = List<double>.of(widget.seriesA);
        _fromB = List<double>.of(widget.seriesB);
        _dataController.value = 1;
      } else {
        _dataController.forward(from: 0);
      }
    } else if (disable) {
      _dataController.value = 1;
      _selectController.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant BarPairChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!listEquals(oldWidget.seriesA, widget.seriesA) ||
        !listEquals(oldWidget.seriesB, widget.seriesB)) {
      final t = LiquidSprings.smoothCurve.transform(_dataController.value);
      _fromA = _lerpSeries(_fromA, oldWidget.seriesA, t);
      _fromB = _lerpSeries(_fromB, oldWidget.seriesB, t);
      if (disable) {
        _fromA = List<double>.of(widget.seriesA);
        _fromB = List<double>.of(widget.seriesB);
        _dataController.value = 1;
      } else {
        _dataController.forward(from: 0);
      }
    }
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      final next = widget.selectedIndex?.toDouble();
      if (disable || _toSelected == null || next == null) {
        _fromSelected = next;
        _toSelected = next;
        _selectController.value = 1;
      } else {
        final current = _currentSelectedSlot() ?? _toSelected!;
        _fromSelected = current;
        _toSelected = next;
        _selectController.forward(from: 0);
      }
    }
  }

  double? _currentSelectedSlot() {
    final target = _toSelected;
    if (target == null) return null;
    final start = _fromSelected ?? target;
    final t = LiquidSprings.snappyCurve.transform(_selectController.value);
    return start + (target - start) * t;
  }

  @override
  void dispose() {
    _disposeTextPainters(_xLabelPainters);
    _disposeTextPainters(_yLabelPainters);
    _dataController.dispose();
    _selectController.dispose();
    super.dispose();
  }

  String get _semanticText {
    final prefix = widget.semanticLabel ?? '柱状图';
    final formatter = widget.valueFormatter ?? (value) => _compactNumber(value);
    final parts = <String>[];
    for (var i = 0; i < widget.labels.length; i++) {
      final a = i < widget.seriesA.length ? formatter(widget.seriesA[i]) : '0';
      final b = i < widget.seriesB.length ? formatter(widget.seriesB[i]) : '0';
      parts.add(
        '${widget.labels[i]}：${widget.seriesAName} $a，${widget.seriesBName} $b',
      );
    }
    return parts.isEmpty ? '$prefix，暂无数据' : '$prefix。${parts.join('；')}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    var targetMax = 0.0;
    for (final v in widget.seriesA) {
      if (v > targetMax) targetMax = v;
    }
    for (final v in widget.seriesB) {
      if (v > targetMax) targetMax = v;
    }
    final axisMax = _niceAxisMax(targetMax, intervals: 4);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: _semanticText,
      hint: widget.onSelected == null ? null : '轻点柱子切换月份',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final fontFamily = DefaultTextStyle.of(context).style.fontFamily;
          _syncLabelCaches(
            targetMax: axisMax,
            labelColor: colors.text3,
            selectedLabelColor: colors.primary,
            fontFamily: fontFamily,
          );
          final plotWidth = _plotWidth(constraints.maxWidth, _yLabelPainters);
          void select(double localX, {bool skipSelected = false}) {
            if (plotWidth <= 0 || widget.labels.isEmpty) return;
            final slot = plotWidth / widget.labels.length;
            final index = (localX / slot).floor().clamp(
              0,
              widget.labels.length - 1,
            );
            if (skipSelected && index == widget.selectedIndex) return;
            HapticFeedback.selectionClick();
            widget.onSelected?.call(index);
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            // 改用 onTapUp 避免竖向滑动统计页时误触切换月份。
            onTapUp: widget.onSelected == null || widget.labels.isEmpty
                ? null
                : (details) => select(details.localPosition.dx),
            onHorizontalDragStart:
                widget.onSelected == null || widget.labels.isEmpty
                ? null
                : (details) =>
                      select(details.localPosition.dx, skipSelected: true),
            onHorizontalDragUpdate:
                widget.onSelected == null || widget.labels.isEmpty
                ? null
                : (details) =>
                      select(details.localPosition.dx, skipSelected: true),
            child: RepaintBoundary(
              child: CustomPaint(
                isComplex: true,
                willChange:
                    _dataController.isAnimating ||
                    _selectController.isAnimating,
                painter: _BarPairPainter(
                  repaint: _repaint,
                  dataAnimation: _dataController,
                  selectAnimation: _selectController,
                  labels: widget.labels,
                  fromA: _fromA,
                  toA: widget.seriesA,
                  fromB: _fromB,
                  toB: widget.seriesB,
                  targetMax: axisMax,
                  colorA: widget.colorA,
                  colorB: widget.colorB,
                  gridColor: colors.divider,
                  selectedIndex: widget.selectedIndex,
                  fromSelected: _fromSelected,
                  toSelected: _toSelected,
                  highlightColor: colors.primary.withValues(
                    alpha: colors.isDark ? 0.12 : 0.07,
                  ),
                  xLabelPainters: _xLabelPainters,
                  yLabelPainters: _yLabelPainters,
                  xCacheKey: _xCacheKey ?? 0,
                  yCacheKey: _yCacheKey ?? 0,
                ),
                child: SizedBox(height: widget.height, width: double.infinity),
              ),
            ),
          );
        },
      ),
    );
  }
}

String _compactNumber(double value) {
  if (value == value.roundToDouble()) return value.toInt().toString();
  return value.toStringAsFixed(1);
}

String _axisNumber(double value) {
  if (value >= 100000000) return '${formatHoursValue(value / 100000000)}亿';
  if (value >= 10000) return '${formatHoursValue(value / 10000)}万';
  if (value == 0) return '0';
  return value.toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '');
}

/// nice-number 步长：1 / 2 / 2.5 / 5 的整十整百倍。
double _niceStep(double rawStep) {
  if (rawStep <= 0 || !rawStep.isFinite) return 1;
  final exponent = (math.log(rawStep) / math.ln10).floor();
  final base = math.pow(10, exponent).toDouble();
  final fraction = rawStep / base;
  final nice = fraction <= 1
      ? 1.0
      : fraction <= 2
      ? 2.0
      : fraction <= 2.5
      ? 2.5
      : fraction <= 5
      ? 5.0
      : 10.0;
  return nice * base;
}

/// 轴上限 = nice 步长 × 区间数，保证刻度落在 0 / 50 / 100 / 150 / 200 这类整数上。
double _niceAxisMax(double rawMax, {required int intervals}) {
  if (rawMax <= 0 || !rawMax.isFinite) return 0;
  return _niceStep(rawMax / intervals) * intervals;
}

class _BarPairPainter extends CustomPainter {
  _BarPairPainter({
    required Listenable repaint,
    required this.dataAnimation,
    required this.selectAnimation,
    required this.labels,
    required this.fromA,
    required this.toA,
    required this.fromB,
    required this.toB,
    required this.targetMax,
    required this.colorA,
    required this.colorB,
    required this.gridColor,
    required this.selectedIndex,
    required this.fromSelected,
    required this.toSelected,
    required this.highlightColor,
    required this.xLabelPainters,
    required this.yLabelPainters,
    required this.xCacheKey,
    required this.yCacheKey,
  }) : super(repaint: repaint);

  final Animation<double> dataAnimation;
  final Animation<double> selectAnimation;
  final List<String> labels;
  final List<double> fromA;
  final List<double> toA;
  final List<double> fromB;
  final List<double> toB;
  final double targetMax;
  final Color colorA;
  final Color colorB;
  final Color gridColor;
  final int? selectedIndex;
  final double? fromSelected;
  final double? toSelected;
  final Color highlightColor;
  final List<TextPainter> xLabelPainters;
  final List<TextPainter> yLabelPainters;
  final int xCacheKey;
  final int yCacheKey;

  double _valueAt(List<double> from, List<double> to, int index, double t) {
    if (index >= to.length) return 0.0;
    final start = index < from.length ? from[index] : 0.0;
    final value = start + (to[index] - start) * t;
    if (targetMax <= 0) return 0.0;
    return value.clamp(0.0, targetMax);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (labels.isEmpty) return;
    const bottomInset = 20.0;
    const topInset = 7.0;
    final chartHeight = math.max(topInset, size.height - bottomInset);
    final plotWidth = _plotWidth(size.width, yLabelPainters);
    final plotHeight = chartHeight - topInset;
    final t = LiquidSprings.smoothCurve.transform(dataAnimation.value);
    final scale = targetMax <= 0 ? 0.0 : plotHeight / targetMax;

    final gridPaint = Paint()
      ..color = gridColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    final dashPath = Path();
    for (var i = 0; i <= 4; i++) {
      final y = topInset + plotHeight * i / 4;
      if (i == 4) {
        canvas.drawLine(Offset(0, y), Offset(plotWidth, y), gridPaint);
      } else {
        _addDashedLine(dashPath, Offset(0, y), Offset(plotWidth, y));
      }
    }
    canvas.drawPath(dashPath, gridPaint);

    if (yLabelPainters.length == 5) {
      for (var i = 0; i <= 4; i++) {
        final label = yLabelPainters[i];
        final y = topInset + plotHeight * i / 4;
        label.paint(
          canvas,
          Offset(
            math.max(0, size.width - label.width),
            math.max(0, y - label.height / 2),
          ),
        );
      }
    }

    final slot = plotWidth / labels.length;
    final barWidth = math.min(9.0, slot * 0.28);
    final radius = Radius.circular(barWidth / 2);
    final notchPaint = Paint()..color = gridColor.withValues(alpha: 0.72);

    final double? selectedSlot;
    if (toSelected == null) {
      selectedSlot = null;
    } else {
      final start = fromSelected ?? toSelected!;
      final st = LiquidSprings.snappyCurve.transform(selectAnimation.value);
      selectedSlot = start + (toSelected! - start) * st;
    }

    if (targetMax > 0 &&
        selectedSlot != null &&
        selectedSlot >= -0.5 &&
        selectedSlot <= labels.length - 0.5) {
      final clampedSlot = selectedSlot.clamp(
        0.0,
        (labels.length - 1).toDouble(),
      );
      final inset = math.min(2.0, slot / 4);
      final left = slot * clampedSlot + inset;
      final right = slot * (clampedSlot + 1) - inset;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(left, topInset, right, chartHeight),
          const Radius.circular(10),
        ),
        Paint()..color = highlightColor,
      );
    }

    final barPaint = Paint();
    final barGap = math.min(1.5, slot * 0.09);

    for (var i = 0; i < labels.length; i++) {
      final cx = slot * i + slot / 2;
      final a = _valueAt(fromA, toA, i, t) * scale;
      final b = _valueAt(fromB, toB, i, t) * scale;
      if (a <= 0 && b <= 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              cx - barWidth * 0.65,
              chartHeight - 3,
              barWidth * 1.3,
              3,
            ),
            const Radius.circular(999),
          ),
          notchPaint,
        );
      }
      if (a > 0) {
        final rectA = Rect.fromLTWH(
          cx - barWidth - barGap,
          chartHeight - a,
          barWidth,
          a,
        );
        barPaint.color = colorA.withValues(
          alpha: selectedIndex == i ? 1.0 : 0.76,
        );
        canvas.drawRRect(RRect.fromRectAndRadius(rectA, radius), barPaint);
      }
      if (b > 0) {
        final rectB = Rect.fromLTWH(cx + barGap, chartHeight - b, barWidth, b);
        barPaint.color = colorB.withValues(
          alpha: selectedIndex == i ? 1.0 : 0.76,
        );
        canvas.drawRRect(RRect.fromRectAndRadius(rectB, radius), barPaint);
      }
      if (i < xLabelPainters.length) {
        final tp = xLabelPainters[i];
        const edgePadding = 2.0;
        final maxLeft = math.max(
          edgePadding,
          size.width - tp.width - edgePadding,
        );
        final x = (cx - tp.width / 2).clamp(edgePadding, maxLeft).toDouble();
        tp.paint(canvas, Offset(x, chartHeight + 6));
      }
    }
  }

  @override
  bool shouldRepaint(_BarPairPainter old) =>
      !listEquals(old.fromA, fromA) ||
      !listEquals(old.toA, toA) ||
      !listEquals(old.fromB, fromB) ||
      !listEquals(old.toB, toB) ||
      !listEquals(old.labels, labels) ||
      old.targetMax != targetMax ||
      old.colorA != colorA ||
      old.colorB != colorB ||
      old.gridColor != gridColor ||
      old.selectedIndex != selectedIndex ||
      old.fromSelected != fromSelected ||
      old.toSelected != toSelected ||
      old.highlightColor != highlightColor ||
      old.xCacheKey != xCacheKey ||
      old.yCacheKey != yCacheKey;
}

/// 环形占比图。
class DonutChart extends StatefulWidget {
  const DonutChart({
    super.key,
    required this.values,
    required this.colors,
    required this.labels,
    this.size = 150,
    this.centerLabel,
    this.centerValue,
    this.semanticLabel,
  });

  final List<double> values;
  final List<Color> colors;
  final List<String> labels;
  final double size;
  final String? centerLabel;
  final String? centerValue;
  final String? semanticLabel;

  @override
  State<DonutChart> createState() => _DonutChartState();
}

class _DonutChartState extends State<DonutChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Timings.slow,
  )..addStatusListener(_onAnimStatus);

  void _onAnimStatus(AnimationStatus status) {
    if ((status == AnimationStatus.completed ||
            status == AnimationStatus.dismissed) &&
        mounted) {
      setState(() {});
    }
  }

  late List<double> _fromValues = List<double>.filled(widget.values.length, 0);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!_started) {
      _started = true;
      if (disable) {
        _fromValues = List<double>.of(widget.values);
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    } else if (disable) {
      _controller.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant DonutChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.values, widget.values)) {
      final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (disable) {
        _fromValues = List<double>.of(widget.values);
        _controller.value = 1;
      } else {
        final t = LiquidSprings.smoothCurve.transform(_controller.value);
        _fromValues = _lerpSeries(_fromValues, oldWidget.values, t);
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _semanticText {
    final prefix = widget.semanticLabel ?? '环形占比图';
    final total = widget.values.fold<double>(0, (sum, value) => sum + value);
    if (total <= 0) return '$prefix，暂无数据';
    final parts = <String>[];
    for (var i = 0; i < widget.labels.length; i++) {
      if (i >= widget.values.length || widget.values[i] <= 0) continue;
      final percent = (widget.values[i] / total * 100).round();
      parts.add('${widget.labels[i]} $percent%');
    }
    final center = widget.centerValue == null
        ? ''
        : '，中心 ${widget.centerLabel} ${widget.centerValue}';
    return '$prefix。${parts.join('，')}$center';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    final fromTotal = _fromValues.fold<double>(0, (s, v) => s + v);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: _semanticText,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: RepaintBoundary(
          child: CustomPaint(
            isComplex: true,
            willChange: _controller.isAnimating,
            painter: _DonutPainter(
              animation: _controller,
              fromValues: _fromValues,
              toValues: widget.values,
              fromTotal: fromTotal,
              colors: widget.colors,
              trackColor: tokens.inset,
            ),
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(widget.size * 0.17),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.centerValue != null)
                        Text(
                          widget.centerValue!,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: tokens.text,
                            letterSpacing: 0,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                      if (widget.centerLabel != null)
                        Text(
                          widget.centerLabel!,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: TypeScale.micro,
                            color: tokens.text3,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({
    required this.animation,
    required this.fromValues,
    required this.toValues,
    required this.fromTotal,
    required this.colors,
    required this.trackColor,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final List<double> fromValues;
  final List<double> toValues;
  final double fromTotal;
  final List<Color> colors;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final t = LiquidSprings.smoothCurve.transform(animation.value);
    final sweepProgress = fromTotal <= 0 ? t : 1.0;
    final count = toValues.length;
    var total = 0.0;
    for (var i = 0; i < count; i++) {
      final start = i < fromValues.length ? fromValues[i] : 0.0;
      total += start + (toValues[i] - start) * t;
    }
    final stroke = size.width * 0.14;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: (size.width - stroke) / 2,
    );
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = trackColor;
    canvas.drawArc(rect, 0, math.pi * 2, false, track);
    if (total <= 0 || sweepProgress <= 0 || colors.isEmpty) return;

    var start = -math.pi / 2;
    final maxArc = math.pi * 2 * sweepProgress.clamp(0.0, 1.0);
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    for (var i = 0; i < count; i++) {
      final fromVal = i < fromValues.length ? fromValues[i] : 0.0;
      final value = fromVal + (toValues[i] - fromVal) * t;
      final sweep = maxArc * (value / total);
      if (sweep <= 0) continue;
      arcPaint.color = colors[i % colors.length];
      final gap = sweep >= math.pi * 2 - 0.001
          ? 0.0
          : math.min(0.035, sweep * 0.22);
      canvas.drawArc(rect, start + gap / 2, sweep - gap, false, arcPaint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) =>
      !listEquals(old.fromValues, fromValues) ||
      !listEquals(old.toValues, toValues) ||
      old.fromTotal != fromTotal ||
      !listEquals(old.colors, colors) ||
      old.trackColor != trackColor;
}

/// 进度条（预算/目标）。
class ProgressBar extends StatelessWidget {
  const ProgressBar({
    super.key,
    required this.ratio,
    required this.color,
    this.height = 8,
    this.trackColor,
    this.completionSweep,
  });

  final double ratio;
  final Color color;
  final double height;
  final Color? trackColor;
  final Animation<double>? completionSweep;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final clamped = ratio.isNaN ? 0.0 : ratio.clamp(0.0, 1.0);
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final direction = Directionality.of(context);
    return Semantics(
      container: true,
      label: '进度',
      value: '${(clamped * 100).round()}%',
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: SizedBox(
            width: double.infinity,
            height: height,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: clamped, end: clamped),
              duration: motionDuration(
                Timings.base,
                disableAnimations: disable,
              ),
              curve: Curves2.out,
              builder: (context, visualRatio, _) => CustomPaint(
                painter: _ProgressBarPainter(
                  ratio: disable ? clamped : visualRatio,
                  color: color,
                  trackColor: trackColor ?? colors.inset,
                  rtl: direction == TextDirection.rtl,
                  completionSweep: disable ? null : completionSweep,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProgressBarPainter extends CustomPainter {
  _ProgressBarPainter({
    required this.ratio,
    required this.color,
    required this.trackColor,
    required this.rtl,
    this.completionSweep,
  }) : super(repaint: completionSweep);

  final double ratio;
  final Color color;
  final Color trackColor;
  final bool rtl;
  final Animation<double>? completionSweep;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final bounds = Offset.zero & size;
    final radius = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bounds, radius),
      Paint()..color = trackColor,
    );
    final width = ratio.clamp(0.0, 1.0) * size.width;
    if (width <= 0) return;
    final fill = RRect.fromRectAndRadius(
      Rect.fromLTWH(rtl ? size.width - width : 0, 0, width, size.height),
      radius,
    );
    canvas.drawRRect(fill, Paint()..color = color);

    final phase = completionSweep?.value ?? 0.0;
    if (phase <= 0 || phase >= 1) return;
    final bandWidth = size.width * 0.32;
    final start = (size.width + bandWidth) * (rtl ? 1 - phase : phase);
    final band = Rect.fromLTWH(start - bandWidth, 0, bandWidth, size.height);
    canvas.save();
    canvas.clipRRect(fill);
    canvas.drawRect(
      band,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0x00FFE4B2), Color(0xBBFFE4B2), Color(0x00FFE4B2)],
        ).createShader(band),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ProgressBarPainter old) =>
      old.ratio != ratio ||
      old.color != color ||
      old.trackColor != trackColor ||
      old.rtl != rtl ||
      old.completionSweep != completionSweep;
}

/// 年度工时面积折线（带月份标签与基线）。
class TrendChart extends StatefulWidget {
  const TrendChart({
    super.key,
    required this.values,
    required this.labels,
    required this.color,
    this.height = 150,
    this.semanticLabel,
    this.seriesName = '数值',
    this.valueFormatter,
  });

  final List<double> values;
  final List<String> labels;
  final Color color;
  final double height;
  final String? semanticLabel;
  final String seriesName;
  final String Function(double)? valueFormatter;

  @override
  State<TrendChart> createState() => _TrendChartState();
}

class _TrendChartState extends State<TrendChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Timings.slow,
  )..addStatusListener(_onAnimStatus);

  void _onAnimStatus(AnimationStatus status) {
    if ((status == AnimationStatus.completed ||
            status == AnimationStatus.dismissed) &&
        mounted) {
      setState(() {});
    }
  }

  late List<double> _fromValues = List<double>.filled(widget.values.length, 0);
  bool _started = false;
  int? _xCacheKey;
  List<TextPainter> _xLabelPainters = const [];
  int? _yCacheKey;
  List<TextPainter> _yLabelPainters = const [];
  int? _scrubIndex;

  void _updateScrub(double localX, double width, {bool toggleSame = false}) {
    if (widget.values.isEmpty || width <= 0) return;
    final count = widget.values.length;
    final index = count == 1
        ? 0
        : ((localX - _trendEdge) /
                  math.max(1, width - 2 * _trendEdge) *
                  (count - 1))
              .round()
              .clamp(0, count - 1);
    if (toggleSame && _scrubIndex == index) {
      HapticFeedback.selectionClick();
      setState(() => _scrubIndex = null);
      return;
    }
    if (_scrubIndex != index) {
      HapticFeedback.selectionClick();
      setState(() => _scrubIndex = index);
    }
  }

  void _syncLabelCaches({
    required double targetMax,
    required Color labelColor,
    required String? fontFamily,
  }) {
    final xKey = Object.hash(
      Object.hashAll(widget.labels),
      labelColor.toARGB32(),
      fontFamily,
    );
    if (_xCacheKey != xKey) {
      _disposeTextPainters(_xLabelPainters);
      _xCacheKey = xKey;
      final xStyle = TextStyle(
        fontSize: TypeScale.micro,
        color: labelColor,
        fontFamily: fontFamily,
      );
      _xLabelPainters = [
        for (final label in widget.labels) _layoutTextPainter(label, xStyle),
      ];
    }

    final yKey = Object.hash(targetMax, labelColor.toARGB32(), fontFamily);
    if (_yCacheKey != yKey) {
      _disposeTextPainters(_yLabelPainters);
      _yCacheKey = yKey;
      if (targetMax <= 0) {
        _yLabelPainters = const [];
      } else {
        final yStyle = TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w500,
          color: labelColor.withValues(alpha: 0.85),
          fontFamily: fontFamily,
          fontFeatures: tabularFigures,
        );
        _yLabelPainters = [
          _layoutTextPainter(_axisNumber(targetMax), yStyle),
          _layoutTextPainter(_axisNumber(targetMax / 2), yStyle),
          _layoutTextPainter('0', yStyle),
        ];
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!_started) {
      _started = true;
      if (disable) {
        _fromValues = List<double>.of(widget.values);
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    } else if (disable) {
      _controller.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant TrendChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.values, widget.values)) {
      _scrubIndex = null;
      final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (disable) {
        _fromValues = List<double>.of(widget.values);
        _controller.value = 1;
      } else {
        final t = LiquidSprings.smoothCurve.transform(_controller.value);
        _fromValues = _lerpSeries(_fromValues, oldWidget.values, t);
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _disposeTextPainters(_xLabelPainters);
    _disposeTextPainters(_yLabelPainters);
    _controller.dispose();
    super.dispose();
  }

  String get _semanticText {
    final prefix = widget.semanticLabel ?? '趋势图';
    if (widget.values.isEmpty) return '$prefix，暂无数据';
    final parts = <String>[];
    for (var i = 0; i < widget.values.length; i++) {
      final label = i < widget.labels.length ? widget.labels[i] : '${i + 1}';
      parts.add('$label ${_formatValue(widget.values[i])}');
    }
    return '$prefix。${widget.seriesName}：${parts.join('，')}';
  }

  String _formatValue(double value) =>
      widget.valueFormatter?.call(value) ?? formatHoursValue(value);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fontFamily = DefaultTextStyle.of(context).style.fontFamily;
    var peakIndex = 0;
    for (var index = 1; index < widget.values.length; index++) {
      if (widget.values[index] > widget.values[peakIndex]) peakIndex = index;
    }
    final targetMax = widget.values.isEmpty ? 0.0 : widget.values[peakIndex];
    final focusIndex = _scrubIndex ?? (targetMax > 0 ? peakIndex : null);
    final focusLabel = focusIndex == null
        ? null
        : (focusIndex < widget.labels.length
              ? widget.labels[focusIndex]
              : '${focusIndex + 1}');
    final period = focusLabel != null && int.tryParse(focusLabel) != null
        ? '$focusLabel月'
        : focusLabel;
    final axisMax = _niceAxisMax(targetMax, intervals: 2);
    _syncLabelCaches(
      targetMax: axisMax,
      labelColor: colors.text3,
      fontFamily: fontFamily,
    );
    final plot = Semantics(
      container: true,
      excludeSemantics: true,
      label: _semanticText,
      hint: widget.values.isEmpty ? null : '轻点或横向滑动查看数值',
      child: SizedBox(
        height: widget.height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final plotWidth = _plotWidth(constraints.maxWidth, _yLabelPainters);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              // 改用 onTapUp 而非 onTapDown：竖向滑动统计页时不会误触锁死在某个月份，
              // 且再次轻点同一月份即可取消气泡、恢复峰值展示。
              onTapUp: widget.values.isEmpty
                  ? null
                  : (details) => _updateScrub(
                      details.localPosition.dx,
                      plotWidth,
                      toggleSame: true,
                    ),
              onHorizontalDragStart: widget.values.isEmpty
                  ? null
                  : (details) =>
                        _updateScrub(details.localPosition.dx, plotWidth),
              onHorizontalDragUpdate: widget.values.isEmpty
                  ? null
                  : (details) =>
                        _updateScrub(details.localPosition.dx, plotWidth),
              child: RepaintBoundary(
                child: CustomPaint(
                  isComplex: true,
                  willChange: _controller.isAnimating || _scrubIndex != null,
                  painter: _TrendPainter(
                    animation: _controller,
                    fromValues: _fromValues,
                    toValues: widget.values,
                    axisMax: axisMax,
                    color: widget.color,
                    surfaceColor: colors.card,
                    gridColor: colors.divider,
                    xLabelPainters: _xLabelPainters,
                    yLabelPainters: _yLabelPainters,
                    xCacheKey: _xCacheKey ?? 0,
                    yCacheKey: _yCacheKey ?? 0,
                    focusIndex: focusIndex,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            );
          },
        ),
      ),
    );
    if (focusIndex == null) return plot;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: _scrubIndex != null,
          child: Padding(
            padding: const EdgeInsets.only(bottom: Gaps.md),
            child: Wrap(
              spacing: Gaps.sm,
              runSpacing: Gaps.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  _scrubIndex == null ? '峰值 · $period' : period!,
                  style: TextStyle(
                    color: colors.text2,
                    fontSize: TypeScale.caption,
                  ),
                ),
                Text(
                  _formatValue(widget.values[focusIndex]),
                  style: TextStyle(
                    color: colors.text,
                    fontSize: TypeScale.section,
                    fontWeight: FontWeight.w700,
                    fontFeatures: tabularFigures,
                  ),
                ),
              ],
            ),
          ),
        ),
        plot,
      ],
    );
  }
}

const double _trendEdge = 8;

class _TrendPainter extends CustomPainter {
  _TrendPainter({
    required this.animation,
    required this.fromValues,
    required this.toValues,
    required this.axisMax,
    required this.color,
    required this.surfaceColor,
    required this.gridColor,
    required this.xLabelPainters,
    required this.yLabelPainters,
    required this.xCacheKey,
    required this.yCacheKey,
    this.focusIndex,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final List<double> fromValues;
  final List<double> toValues;
  final double axisMax;
  final Color color;
  final Color surfaceColor;
  final Color gridColor;
  final List<TextPainter> xLabelPainters;
  final List<TextPainter> yLabelPainters;
  final int xCacheKey;
  final int yCacheKey;
  final int? focusIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final count = toValues.length;
    if (count == 0) return;
    final t = LiquidSprings.smoothCurve.transform(animation.value);
    final values = List<double>.generate(count, (i) {
      final start = i < fromValues.length ? fromValues[i] : 0.0;
      final value = start + (toValues[i] - start) * t;
      return axisMax <= 0 ? 0.0 : value.clamp(0.0, axisMax);
    });
    const bottomInset = 18.0;
    const topInset = 8.0;
    final chartHeight = math.max(topInset, size.height - bottomInset);
    final plotHeight = chartHeight - topInset;
    final plotWidth = _plotWidth(size.width, yLabelPainters);
    final edge = math.min(_trendEdge, plotWidth / 2);
    final top = axisMax <= 0 ? 1.0 : axisMax;
    final step = count <= 1 ? 0.0 : (plotWidth - 2 * edge) / (count - 1);

    final points = <Offset>[
      for (var i = 0; i < values.length; i++)
        Offset(
          count == 1 ? plotWidth / 2 : edge + step * i,
          chartHeight - (values[i] / top) * plotHeight,
        ),
    ];

    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }

    final area = Path.from(path)
      ..lineTo(points.last.dx, chartHeight)
      ..lineTo(points.first.dx, chartHeight)
      ..close();

    final gridPaint = Paint()
      ..color = gridColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    final dashPath = Path();
    for (var i = 0; i <= 2; i++) {
      final y = chartHeight - plotHeight * i / 2;
      if (i == 0) {
        canvas.drawLine(Offset(0, y), Offset(plotWidth, y), gridPaint);
      } else {
        _addDashedLine(dashPath, Offset(0, y), Offset(plotWidth, y));
      }
    }
    canvas.drawPath(dashPath, gridPaint);

    if (yLabelPainters.length == 3) {
      for (var index = 0; index < 3; index++) {
        final label = yLabelPainters[index];
        final y = topInset + plotHeight * index / 2;
        label.paint(
          canvas,
          Offset(
            math.max(0, size.width - label.width),
            math.max(0, y - label.height / 2),
          ),
        );
      }
    }

    final areaPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: 0.16),
          color.withValues(alpha: 0.055),
          color.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.65, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, size.width, chartHeight));

    canvas
      ..save()
      ..clipRect(Offset.zero & Size(plotWidth, chartHeight))
      ..drawPath(area, areaPaint)
      ..drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      )
      ..restore();

    final nodePaint = Paint()..color = gridColor.withValues(alpha: 0.72);
    final dotFillPaint = Paint()..color = color;
    final dotCorePaint = Paint()..color = surfaceColor;
    for (var i = 0; i < points.length; i++) {
      if (values[i] <= 0) {
        canvas.drawCircle(Offset(points[i].dx, chartHeight), 1.6, nodePaint);
      } else {
        canvas.drawCircle(points[i], 3.2, dotFillPaint);
        canvas.drawCircle(points[i], 1.5, dotCorePaint);
      }
    }

    final selected = focusIndex;
    if (selected != null && selected < points.length) {
      final point = points[selected];
      canvas.drawLine(
        Offset(point.dx, topInset),
        Offset(point.dx, chartHeight),
        Paint()
          ..color = color.withValues(alpha: 0.35)
          ..strokeWidth = 1,
      );
      canvas.drawCircle(point, 6, Paint()..color = surfaceColor);
      canvas.drawCircle(point, 4, Paint()..color = color);
    }

    final labelCount = math.min(xLabelPainters.length, points.length);
    if (labelCount == 0) return;
    final lastStart = plotWidth - xLabelPainters[labelCount - 1].width;
    var nextLeft = 0.0;
    for (var index = 0; index < labelCount; index++) {
      final label = xLabelPainters[index];
      final left = (points[index].dx - label.width / 2).clamp(
        0.0,
        math.max(0.0, plotWidth - label.width),
      );
      if (index != labelCount - 1 &&
          (left < nextLeft || left + label.width + 3 > lastStart)) {
        continue;
      }
      label.paint(canvas, Offset(left.toDouble(), chartHeight + 5));
      nextLeft = left + label.width + 3;
    }
  }

  @override
  bool shouldRepaint(_TrendPainter old) =>
      !listEquals(old.fromValues, fromValues) ||
      !listEquals(old.toValues, toValues) ||
      old.axisMax != axisMax ||
      old.color != color ||
      old.surfaceColor != surfaceColor ||
      old.gridColor != gridColor ||
      old.xCacheKey != xCacheKey ||
      old.yCacheKey != yCacheKey ||
      old.focusIndex != focusIndex;
}

void _addDashedLine(
  Path path,
  Offset start,
  Offset end, {
  double dash = 3.5,
  double gap = 3.5,
}) {
  final dx = end.dx - start.dx;
  final dy = end.dy - start.dy;
  final total = math.sqrt(dx * dx + dy * dy);
  if (total <= 0) return;
  final ux = dx / total;
  final uy = dy / total;
  var distance = 0.0;
  while (distance < total) {
    final next = math.min(distance + dash, total);
    path
      ..moveTo(start.dx + ux * distance, start.dy + uy * distance)
      ..lineTo(start.dx + ux * next, start.dy + uy * next);
    distance += dash + gap;
  }
}
