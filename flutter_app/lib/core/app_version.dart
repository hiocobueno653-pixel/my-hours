/// 应用版本号单一来源。
///
/// 必须与 `pubspec.yaml` 的 `version` 字段保持一致，
/// 由 `test/core/app_version_test.dart` 读取 pubspec 断言，防止页面文案漂移。
library;

const String kAppVersion = '1.8.10';
