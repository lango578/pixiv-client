import 'dart:async';

import 'traffic_bridge.dart';
import 'speed_notify.dart';

/// 每秒采样 TrafficBridge 累计值，换算成实时上下行速度并更新通知栏。
///
/// 首次采样只记基准，不更新通知；累计值回退（换 UID/重启统计）时按 0 处理。
class SpeedMonitor {
  static final SpeedMonitor instance = SpeedMonitor._();
  SpeedMonitor._();

  Timer? _timer;
  bool _running = false;
  bool _sampling = false;
  int? _baseRx;
  int? _baseTx;

  bool get isRunning => _running;

  /// 启动采样。重复调用是幂等的。
  Future<void> start() async {
    if (_running) return;
    _running = true;
    _baseRx = null;
    _baseTx = null;
    await _sample();
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => _sample());
  }

  /// 停止采样并重置基准。
  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    _running = false;
    _baseRx = null;
    _baseTx = null;
  }

  Future<void> _sample() async {
    if (!_running || _sampling) return;
    _sampling = true;
    try {
      final data = await TrafficBridge.instance.getAppTraffic();
      if (!_running) return;
      final rx = data['rx'] ?? 0;
      final tx = data['tx'] ?? 0;
      final prevRx = _baseRx;
      final prevTx = _baseTx;
      _baseRx = rx;
      _baseTx = tx;
      if (prevRx == null || prevTx == null) return;
      final rxSpeed = (rx - prevRx).toDouble();
      final txSpeed = (tx - prevTx).toDouble();
      await SpeedNotify.instance.updateSpeed(
        rxSpeed < 0 ? 0 : rxSpeed,
        txSpeed < 0 ? 0 : txSpeed,
      );
    } finally {
      _sampling = false;
    }
  }
}
