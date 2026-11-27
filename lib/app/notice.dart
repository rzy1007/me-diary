import 'package:flutter/material.dart';

/// 全局提示条。
///
/// 坑：Flutter 3.50 起 [SnackBar.persist] 的默认值是「`action != null`」——
/// 也就是**带按钮的 SnackBar 永不超时**，只有点按钮或关闭才消失。
/// 之前删除记录那条「撤销」就是这样一直挂在所有页面最上层，直到杀进程重启。
/// 这里统一走 MaterialApp 级的 messenger：一律 `persist: false` + 明确时长，
/// 换页时立刻收掉，绝不跨页面残留。
class Notice {
  Notice._();

  static final GlobalKey<ScaffoldMessengerState> key =
      GlobalKey<ScaffoldMessengerState>();

  static void show(
    String text, {
    String? actionLabel,
    VoidCallback? onAction,
    int seconds = 4,
  }) {
    final m = key.currentState;
    if (m == null) return;
    m.removeCurrentSnackBar();
    m.showSnackBar(SnackBar(
      content: Text(text),
      duration: Duration(seconds: seconds),
      persist: false,
      action: actionLabel == null
          ? null
          : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
    ));
  }

  /// 带动作的提示留久一点，方便点「撤销」。
  static void undo(String text, {required VoidCallback onUndo, int seconds = 6}) =>
      show(text, actionLabel: '撤销', onAction: onUndo, seconds: seconds);

  static void dismiss() => key.currentState?.removeCurrentSnackBar();
}

/// 换页就收掉提示条，别让它压在下一个页面上。
class NoticeObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => Notice.dismiss();

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      Notice.dismiss();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      Notice.dismiss();
}
