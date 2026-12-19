import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

/// prism_ui 组件自带的少量文案的简体中文实现。
///
/// prism_ui 的组件（AppBar 返回、搜索清空、编辑菜单等）通过
/// `UiLocalizations.of(context)` 取这些文案，必须由宿主应用提供 delegate。
class ZhUiLocalizations implements pu.UiLocalizations {
  const ZhUiLocalizations();

  static const LocalizationsDelegate<pu.UiLocalizations> delegate =
      _ZhUiLocalizationsDelegate();

  @override
  String get back => '返回';

  @override
  String get cancel => '取消';

  @override
  String get clearSearch => '清除搜索';

  @override
  String get close => '关闭';

  @override
  String get copy => '拷贝';

  @override
  String get cut => '剪切';

  @override
  String get dialog => '对话框';

  @override
  String get hidePassword => '隐藏密码';

  @override
  String get more => '更多';

  @override
  String get noSearchResults => '没有搜索结果';

  @override
  String get paste => '粘贴';

  @override
  String get reset => '重置';

  @override
  String get select => '选择';

  @override
  String get search => '搜索';

  @override
  String get selectAll => '全选';

  @override
  String get showLess => '收起';

  @override
  String get showMore => '展开';

  @override
  String get showPassword => '显示密码';

  @override
  String get sort => '排序';

  @override
  String get submit => '提交';
}

class _ZhUiLocalizationsDelegate
    extends LocalizationsDelegate<pu.UiLocalizations> {
  const _ZhUiLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<pu.UiLocalizations> load(Locale locale) =>
      SynchronousFuture<pu.UiLocalizations>(const ZhUiLocalizations());

  @override
  bool shouldReload(_ZhUiLocalizationsDelegate old) => false;
}
