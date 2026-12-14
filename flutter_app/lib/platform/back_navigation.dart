/// 当前标签页内部的返回动作。每个 AppShell 独立持有，隐藏页签不参与派发。
/// 弹层和对话框由各自的 Navigator 路由消费返回，不在这里注册。
library;

typedef BackHandler = bool Function();

class BackNavigation {
  final Map<Object, BackHandler> _handlers = <Object, BackHandler>{};

  /// 注册一个可消费返回键的层级（越晚注册越先消费）。
  void register(Object token, BackHandler handler) {
    _handlers
      ..remove(token)
      ..[token] = handler;
  }

  void unregister(Object token) {
    _handlers.remove(token);
  }

  /// 派发给最上层；返回 true 表示已被消费。
  bool dispatch() => _handlers.isNotEmpty && _handlers.values.last();
}
