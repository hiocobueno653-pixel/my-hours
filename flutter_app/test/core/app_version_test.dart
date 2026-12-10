import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/core/app_version.dart';

void main() {
  test('页面展示版本号与 pubspec.yaml 保持一致', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(match, isNotNull, reason: 'pubspec.yaml 缺少 version 字段');
    expect(kAppVersion, match!.group(1));
  });
}
