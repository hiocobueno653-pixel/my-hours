/// 页面级状态栏样式：浅色底强制深色图标文字，深色模式反之。
///
/// 二级页（设置、主题、数据与备份等）必须各自包裹一次，
/// 否则会继承根布局按上一个 Tab 决定的样式，出现浅底白字隐身。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class StatusBarScope extends StatelessWidget {
  const StatusBarScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarIconBrightness: isDark
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarContrastEnforced: false,
      ),
      child: child,
    );
  }
}
