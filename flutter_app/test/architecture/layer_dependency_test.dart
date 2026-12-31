import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 分层架构守护测试。
///
/// 规则与说明见 `docs/architecture-layers.md`。任何破坏依赖方向的 import
/// 都会在这里失败，并列出具体的文件与目标。
///
/// 目标依赖方向（下层不依赖上层）：
///
///   core（基础） ← data（领域） ← state（应用状态）
///                       ↑
///   core ← ui（设计系统）  platform（平台适配，业务无关）
///                       ↑
///   features/shared（跨功能业务面板）
///                       ↑
///   features/{work,ledger,mine,onboarding}（功能模块，互不依赖）
///                       ↑
///   app.dart / main.dart（组合根）
void main() {
  final libRoot = Directory('lib');
  final files = <String, List<String>>{};

  void collect(Directory dir) {
    for (final entity in dir.listSync(followLinks: false)) {
      if (entity is Directory) {
        collect(entity);
      } else if (entity is File && entity.path.endsWith('.dart')) {
        final rel = entity.path
            .substring(libRoot.path.length + 1)
            .replaceAll(r'\', '/');
        files[rel] = _importsOf(entity.readAsStringSync());
      }
    }
  }

  setUpAll(() {
    expect(
      libRoot.existsSync(),
      isTrue,
      reason: '请在 flutter_app 目录下运行测试（需要 lib/）',
    );
    collect(libRoot);
    expect(files, isNotEmpty);
  });

  test('所有内部 import 都能解析到存在的文件', () {
    final broken = <String>[];
    for (final entry in files.entries) {
      for (final uri in entry.value) {
        final target = _resolve(entry.key, uri);
        if (target != null && !files.containsKey(target)) {
          broken.add('${entry.key} -> $uri（解析为 $target，文件不存在）');
        }
      }
    }
    expect(broken, isEmpty, reason: broken.join('\n'));
  });

  test('core 基础层只依赖 core 自身', () {
    final violations = _collectViolations(files, (
      source,
      target,
      uri,
    ) {
      if (_layerOf(source) != 'core') return null;
      return _layerOf(target) == 'core' ? null : '$source -> $target';
    });
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('data 领域层是纯 Dart：只依赖 data 与 core/calendar.dart', () {
    final violations = <String>[];
    for (final entry in files.entries) {
      if (_layerOf(entry.key) != 'data') continue;
      for (final uri in entry.value) {
        if (!uri.startsWith('dart:')) {
          final target = _resolve(entry.key, uri);
          if (target == null) {
            violations.add('${entry.key} -> $uri（data 层不得依赖 Flutter/第三方包）');
            continue;
          }
          final allowed = _layerOf(target) == 'data' ||
              target == 'core/calendar.dart';
          if (!allowed) violations.add('${entry.key} -> $target');
        }
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('state 状态层只依赖 core / data / state', () {
    final violations = _collectViolations(files, (source, target, uri) {
      if (_layerOf(source) != 'state') return null;
      const allowed = {'state', 'data', 'core'};
      return allowed.contains(_layerOf(target)) ? null : '$source -> $target';
    });
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('ui 设计系统层只依赖 core / ui，不感知 data、state、platform 与功能', () {
    final violations = _collectViolations(files, (source, target, uri) {
      if (_layerOf(source) != 'ui') return null;
      const allowed = {'ui', 'core'};
      return allowed.contains(_layerOf(target)) ? null : '$source -> $target';
    });
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('platform 平台层业务无关：不依赖任何内部层', () {
    final violations = _collectViolations(files, (source, target, uri) {
      if (_layerOf(source) != 'platform') return null;
      return _layerOf(target) == 'platform' ? null : '$source -> $target';
    });
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('features 只能依赖下层与 features/shared，功能模块之间互不依赖', () {
    final concreteFeatures = _concreteFeatures(files);
    final violations = _collectViolations(files, (source, target, uri) {
      final sourceLayer = _layerOf(source);
      final targetLayer = _layerOf(target);
      if (!sourceLayer.startsWith('features/')) return null;
      const lower = {'core', 'data', 'state', 'ui', 'platform'};
      if (lower.contains(targetLayer)) return null;
      if (sourceLayer == 'features/shared') {
        // 共享面板只能依赖共享面板自身，不得反向依赖任何具体功能。
        if (targetLayer == 'features/shared') return null;
        if (concreteFeatures.contains(targetLayer)) {
          return '$source -> $target（features/shared 不得依赖具体功能）';
        }
        return '$source -> $target';
      }
      if (targetLayer == 'features/shared') return null;
      if (sourceLayer == targetLayer) return null;
      if (concreteFeatures.contains(targetLayer)) {
        return '$source -> $target（功能模块之间禁止互相依赖，共享内容请下沉到 features/shared）';
      }
      return '$source -> $target';
    });
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('只有组合根 app.dart / main.dart 可以跨层引用 features', () {
    final violations = _collectViolations(files, (source, target, uri) {
      if (source == 'app.dart' || source == 'main.dart') return null;
      final targetLayer = _layerOf(target);
      if (targetLayer.startsWith('features/') &&
          !_layerOf(source).startsWith('features/')) {
        return '$source -> $target';
      }
      if (target == 'app.dart' || target == 'main.dart') {
        final isRootPeer =
            (source == 'app.dart' && target == 'main.dart') ||
            (source == 'main.dart' && target == 'app.dart');
        return isRootPeer ? null : '$source -> $target';
      }
      return null;
    });
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('依赖快照：各层实际存在的跨层目标层固定在白名单内', () {
    final observed = <String, Set<String>>{};
    for (final entry in files.entries) {
      final sourceLayer = _layerOf(entry.key);
      for (final uri in entry.value) {
        final target = _resolve(entry.key, uri);
        if (target == null) continue;
        observed.putIfAbsent(sourceLayer, () => <String>{}).add(_layerOf(target));
      }
    }
    List<String> sorted(Set<String>? values) =>
        (values ?? const <String>{}).toList()..sort();
    expect(sorted(observed['core']), ['core']);
    expect(sorted(observed['data']), ['core', 'data']);
    expect(sorted(observed['state']), ['core', 'data']);
    expect(sorted(observed['ui']), ['core', 'ui']);
    expect(sorted(observed['platform']), isEmpty);
    expect(sorted(observed['features/shared']), [
      'core',
      'data',
      'features/shared',
      'platform',
      'state',
      'ui',
    ]);
    expect(sorted(observed['features/work']), [
      'core',
      'data',
      'features/shared',
      'features/work',
      'state',
      'ui',
    ]);
    expect(sorted(observed['features/ledger']), [
      'core',
      'data',
      'features/shared',
      'platform',
      'state',
      'ui',
    ]);
    expect(sorted(observed['features/mine']), [
      'core',
      'data',
      'features/mine',
      'features/shared',
      'platform',
      'state',
      'ui',
    ]);
    expect(sorted(observed['features/onboarding']), [
      'core',
      'data',
      'ui',
    ]);
  });
}

/// 收集满足 [report] 的违规项；[report] 返回非空字符串即视为违规。
List<String> _collectViolations(
  Map<String, List<String>> files,
  String? Function(String source, String target, String uri) report,
) {
  final violations = <String>[];
  for (final entry in files.entries) {
    for (final uri in entry.value) {
      final target = _resolve(entry.key, uri);
      if (target == null) continue; // 外部包或 dart: 由各自规则处理
      final message = report(entry.key, target, uri);
      if (message != null) violations.add(message);
    }
  }
  return violations;
}

/// 具体功能模块（features 下的直接子目录，排除共享面板层 shared）。
Set<String> _concreteFeatures(Map<String, List<String>> files) {
  final result = <String>{};
  for (final path in files.keys) {
    final parts = path.split('/');
    if (parts.length > 2 && parts[0] == 'features' && parts[1] != 'shared') {
      result.add('features/${parts[1]}');
    }
  }
  return result;
}

String _layerOf(String relPath) {
  final parts = relPath.split('/');
  return parts.length > 2 ? '${parts[0]}/${parts[1]}' : parts[0];
}

/// 解析 import 目标为 lib 内的相对路径；外部包（dart: / package: 非本包）返回 null。
/// 本包内不存在的 package:my_hours 目标原样返回，交给「import 可解析」用例报告。
String? _resolve(String source, String uri) {
  if (uri.startsWith('dart:')) return null;
  String candidate;
  if (uri.startsWith('package:my_hours/')) {
    candidate = uri.substring('package:my_hours/'.length);
  } else if (uri.startsWith('package:')) {
    return null;
  } else if (uri.startsWith('/')) {
    candidate = uri.substring(1);
  } else {
    final slash = source.lastIndexOf('/');
    final dir = slash < 0 ? '' : source.substring(0, slash + 1);
    candidate = dir + uri;
  }
  return _normalize(candidate);
}

String _normalize(String path) {
  final out = <String>[];
  for (final segment in path.split('/')) {
    if (segment.isEmpty || segment == '.') continue;
    if (segment == '..') {
      if (out.isNotEmpty) out.removeLast();
      continue;
    }
    out.add(segment);
  }
  return out.join('/');
}

final RegExp _directive = RegExp(
  r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

List<String> _importsOf(String source) => [
  for (final match in _directive.allMatches(source)) match.group(1)!,
];
