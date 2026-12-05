import 'dart:async';

import 'package:flutter/foundation.dart';

import 'clash_core_bridge.dart';
import 'vpn_bridge.dart';

/// 应用内日志中心：把内核日志、VPN 状态和关键业务错误收集到环形缓冲，
/// 供「开发者日志」页在真机上直接查看和复制。
class LogCenter {
  LogCenter._();

  static final LogCenter instance = LogCenter._();

  static const int _maxLogs = 1000;

  final List<String> _logs = <String>[];
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  bool _inited = false;
  StreamSubscription<String>? _kernelSub;
  StreamSubscription<String>? _vpnSub;

  /// 只读快照：返回新列表，调用方修改不会影响缓冲区。
  List<String> get snapshot => List<String>.unmodifiable(List<String>.from(_logs));

  /// 全部日志拼成一个字符串，便于一键复制。
  String get allText => _logs.join('\n');

  /// 订阅内核/VPN 日志流。重复调用只生效一次。
  void init() {
    if (_inited) return;
    _inited = true;

    _kernelSub = ClashCoreBridge.instance.logs.listen(
      (line) => add('KERNEL', line),
      onError: (Object error) => add('ERROR', 'KERNEL 日志流异常: $error'),
    );
    _vpnSub = VpnBridge.instance.status.listen(
      (line) => add('VPN', line),
      onError: (Object error) => add('ERROR', 'VPN 日志流异常: $error'),
    );

    add('APP', '日志中心已启动');
  }

  /// 追加一条日志，格式为 `[HH:mm:ss.mmm] TAG 内容`。
  void add(String tag, Object? message) {
    final normalizedTag = tag.trim().isEmpty ? 'APP' : tag.trim().toUpperCase();
    final text = (message?.toString() ?? '').replaceAll('\n', ' ⏎ ').trim();
    final now = DateTime.now();
    _logs.add('${_stamp(now)} $normalizedTag $text');
    if (_logs.length > _maxLogs) {
      _logs.removeAt(0);
    }
    revision.value++;
  }

  /// 清空缓冲区。
  void clear() {
    _logs.clear();
    revision.value++;
  }

  /// 应用退出时释放流订阅；单例生命周期内通常无需显式调用。
  void dispose() {
    _kernelSub?.cancel();
    _vpnSub?.cancel();
  }

  static String _stamp(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    String three(int n) => n.toString().padLeft(3, '0');
    return '[${two(t.hour)}:${two(t.minute)}:${two(t.second)}.${three(t.millisecond)}]';
  }
}
