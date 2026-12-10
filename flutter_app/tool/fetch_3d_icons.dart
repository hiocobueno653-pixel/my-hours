// 拉取 3D 微拟物图标素材（Microsoft Fluent Emoji 3D，MIT 许可）。
//
// 用法（在 flutter_app 目录下）：
//   dart run tool/fetch_3d_icons.dart
//
// 依赖：GitHub API。只用 dart:io / dart:convert，不引入任何第三方 Dart 依赖。
// 令牌：优先读环境变量 GITHUB_TOKEN；没有则回退到 `gh auth token`。
// 产物：build/icons_src/<iconKey>.png（build/ 已被 .gitignore 忽略）。
// 随后运行 `python tool/compress_icons.py` 压缩为 assets/icons/3d/<iconKey>.webp。
//
// 素材来源：https://github.com/microsoft/fluentui-emoji （MIT）
import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';

/// iconKey -> Fluent Emoji 资产目录名。
const Map<String, String> manifest = <String, String>{
  // 生活 / 支出
  'food': 'Steaming bowl',
  'coffee': 'Hot beverage',
  'milk_tea': 'Bubble tea',
  'fruit': 'Red apple',
  'snack': 'Cookie',
  'drink': 'Tropical drink',
  'dessert': 'Candy',
  'transport': 'Bus',
  'taxi': 'Taxi',
  'fuel': 'Fuel pump',
  'car': 'Automobile',
  'shopping': 'Shopping bags',
  'clothes': 'T-shirt',
  'digital': 'Laptop',
  'phone': 'Mobile phone',
  'home': 'House',
  'rent': 'House with garden',
  'utilities': 'High voltage',
  'water': 'Droplet',
  'medical': 'Pill',
  'medicine': 'Adhesive bandage',
  'study': 'Books',
  'education': 'Graduation cap',
  'entertainment': 'Video game',
  'music': 'Musical note',
  'travel': 'Airplane',
  'hotel': 'Bed',
  'sport': 'Soccer ball',
  'beauty': 'Lipstick',
  'pet': 'Dog face',
  'gift': 'Wrapped gift',
  'red_packet': 'Red envelope',
  'express': 'Package',
  'repair': 'Hammer and wrench',
  'print': 'Printer',
  'office': 'Clipboard',
  'meeting': 'Calendar',
  'overtime': 'Alarm clock',
  'loan': 'Bank',
  'savings': 'Coin',
  'invest': 'Chart increasing',
  'refund': 'Money with wings',
  'reimburse': 'Memo',
  'other': 'Receipt',
  // 收入
  'salary': 'Money bag',
  'bonus': 'Trophy',
  'parttime': 'Briefcase',
  'transfer': 'Handshake',
  'income_other': 'Dollar banknote',
  // 工作身份
  'work_site': 'Construction worker',
  'tutor': 'Backpack',
  'office_job': 'Office worker',
  'tech_job': 'Man technologist',
  'service_job': 'Cook',
  'factory_job': 'Factory worker',
};

const String _api = 'https://api.github.com/repos/microsoft/fluentui-emoji';

Future<void> main() async {
  final token = _resolveToken();
  if (token == null || token.isEmpty) {
    stderr.writeln('缺少 GitHub 令牌：请设置 GITHUB_TOKEN 或先执行 gh auth login');
    exitCode = 1;
    return;
  }

  final outDir = Directory('build/icons_src');
  if (!outDir.existsSync()) outDir.createSync(recursive: true);

  final client = HttpClient();
  var ok = 0;
  var failed = 0;
  for (final entry in manifest.entries) {
    final path = await _resolvePath(client, token, entry.value);
    if (path == null) {
      stderr.writeln('MISS ${entry.key} <- ${entry.value}');
      failed++;
      continue;
    }
    final bytes = await _download(client, token, path);
    if (bytes == null) {
      stderr.writeln('FAIL ${entry.key} <- $path');
      failed++;
      continue;
    }
    File('${outDir.path}/${entry.key}.png').writeAsBytesSync(bytes);
    ok++;
    stdout.writeln('OK   ${entry.key} <- $path (${bytes.length} B)');
  }
  client.close();
  stdout.writeln('完成：成功 $ok，失败 $failed，输出目录 ${outDir.path}');
}

String? _resolveToken() {
  final env = Platform.environment['GITHUB_TOKEN'];
  if (env != null && env.isNotEmpty) return env;
  try {
    final result = Process.runSync('gh', <String>['auth', 'token']);
    if (result.exitCode == 0) return (result.stdout as String).trim();
  } on Object {
    // 没有 gh 也没有令牌：交给上层报错。
  }
  return null;
}

/// 资产目录有两种 3D 布局：普通素材在 `3D/`，带肤色的人物素材在 `Default/3D/`。
Future<String?> _resolvePath(
  HttpClient client,
  String token,
  String folder,
) async {
  for (final variant in const <String>['3D', 'Default/3D']) {
    final encoded = Uri.encodeComponent(folder);
    final uri = Uri.parse('$_api/contents/assets/$encoded/$variant');
    final listing = await _getJson(client, token, uri);
    if (listing is! List) continue;
    for (final item in listing) {
      if (item is Map && item['name'] is String) {
        final name = item['name'] as String;
        if (name.endsWith('_3d.png') || name.endsWith('_3d_default.png')) {
          return 'assets/$folder/$variant/$name';
        }
      }
    }
  }
  return null;
}

Future<Object?> _getJson(HttpClient client, String token, Uri uri) async {
  final request = await client.getUrl(uri);
  request.headers
    ..set(HttpHeaders.authorizationHeader, 'Bearer $token')
    ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
    ..set(HttpHeaders.userAgentHeader, 'timepage-icon-fetch');
  final response = await request.close();
  if (response.statusCode != 200) {
    await response.drain<void>();
    return null;
  }
  final body = await response.transform(utf8.decoder).join();
  try {
    return jsonDecode(body);
  } on Object {
    return null;
  }
}

Future<List<int>?> _download(
  HttpClient client,
  String token,
  String path,
) async {
  final encoded = path.split('/').map(Uri.encodeComponent).join('/');
  final uri = Uri.parse('$_api/contents/$encoded');
  final request = await client.getUrl(uri);
  request.headers
    ..set(HttpHeaders.authorizationHeader, 'Bearer $token')
    ..set(HttpHeaders.acceptHeader, 'application/vnd.github.raw')
    ..set(HttpHeaders.userAgentHeader, 'timepage-icon-fetch');
  final response = await request.close();
  if (response.statusCode != 200) {
    await response.drain<void>();
    return null;
  }
  final builder = BytesBuilder(copy: false);
  await for (final chunk in response) {
    builder.add(chunk);
  }
  return builder.takeBytes();
}
