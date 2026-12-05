import 'dart:async';

import 'package:flutter/material.dart';

import '../core/traffic_bridge.dart';
import 'theme.dart';

/// 弹出独立的实时网速监控窗口。
void showTrafficDialog(BuildContext context) {
  showDialog<void>(
    context: context,
    builder: (_) => const TrafficDialog(),
  );
}

/// 实时网速弹窗：每秒采样一次 UID 级累计流量，求差得到每秒速度。
class TrafficDialog extends StatefulWidget {
  const TrafficDialog({super.key});

  @override
  State<TrafficDialog> createState() => _TrafficDialogState();
}

class _TrafficDialogState extends State<TrafficDialog> {
  static const int _historySize = 30;

  Timer? _timer;
  bool _sampling = false;
  bool _hasBase = false;
  int _prevRx = 0;
  int _prevTx = 0;

  int _rxSpeed = 0;
  int _txSpeed = 0;
  int _peakRx = 0;
  int _peakTx = 0;
  int _totalRx = 0;
  int _totalTx = 0;

  final List<int> _rxHistory = <int>[];
  final List<int> _txHistory = <int>[];

  @override
  void initState() {
    super.initState();
    _sample();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _sample());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  Future<void> _sample() async {
    if (_sampling) return;
    _sampling = true;
    try {
      final data = await TrafficBridge.instance.getAppTraffic();
      if (!mounted) return;
      final rx = data['rx'] ?? 0;
      final tx = data['tx'] ?? 0;

      if (!_hasBase) {
        // 第一次采样只记基准，不显示速度。
        _hasBase = true;
        _prevRx = rx;
        _prevTx = tx;
        setState(() {});
        return;
      }

      // TrafficStats 是累计值；回绕 / 重置时差值为负，按 0 处理。
      final rxDelta = rx - _prevRx;
      final txDelta = tx - _prevTx;
      _prevRx = rx;
      _prevTx = tx;

      final rxSpeed = rxDelta > 0 ? rxDelta : 0;
      final txSpeed = txDelta > 0 ? txDelta : 0;

      setState(() {
        _rxSpeed = rxSpeed;
        _txSpeed = txSpeed;
        _totalRx += rxSpeed;
        _totalTx += txSpeed;
        if (rxSpeed > _peakRx) _peakRx = rxSpeed;
        if (txSpeed > _peakTx) _peakTx = txSpeed;
        _rxHistory.add(rxSpeed);
        _txHistory.add(txSpeed);
        if (_rxHistory.length > _historySize) _rxHistory.removeAt(0);
        if (_txHistory.length > _historySize) _txHistory.removeAt(0);
      });
    } finally {
      _sampling = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = (MediaQuery.of(context).size.width - 48).clamp(260.0, 420.0);
    return Dialog(
      child: SizedBox(
        width: width.toDouble(),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.show_chart, color: AppTheme.primary, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('实时网速',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _SpeedRow(
                label: '下行速度',
                speed: _formatSpeed(_rxSpeed),
                color: AppTheme.primary,
              ),
              const SizedBox(height: 8),
              _SpeedRow(
                label: '上行速度',
                speed: _formatSpeed(_txSpeed),
                color: const Color(0xFFFF9800),
              ),
              const SizedBox(height: 18),
              const Text('最近 30 秒速度',
                  style: TextStyle(fontSize: 12, color: AppTheme.subtext)),
              const SizedBox(height: 8),
              _HistoryBars(
                values: _rxHistory,
                peak: _peakRx,
                color: AppTheme.primary,
              ),
              const SizedBox(height: 6),
              _HistoryBars(
                values: _txHistory,
                peak: _peakTx,
                color: const Color(0xFFFF9800),
              ),
              const SizedBox(height: 18),
              _InfoLine(label: '峰值下行', value: _formatSpeed(_peakRx)),
              const SizedBox(height: 4),
              _InfoLine(label: '峰值上行', value: _formatSpeed(_peakTx)),
              const SizedBox(height: 4),
              _InfoLine(label: '本次下行总量', value: _formatBytes(_totalRx)),
              const SizedBox(height: 4),
              _InfoLine(label: '本次上行总量', value: _formatBytes(_totalTx)),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('关闭'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpeedRow extends StatelessWidget {
  final String label;
  final String speed;
  final Color color;

  const _SpeedRow({
    required this.label,
    required this.speed,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Text(label, style: const TextStyle(fontSize: 13, color: AppTheme.subtext)),
          ),
          Text(
            speed,
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: color),
          ),
        ],
      );
}

class _InfoLine extends StatelessWidget {
  final String label;
  final String value;

  const _InfoLine({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: Text(label,
                style: const TextStyle(fontSize: 12, color: AppTheme.subtext)),
          ),
          Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      );
}

/// 最近 30 次采样的柱状示意：高度按历史峰值归一化。
class _HistoryBars extends StatelessWidget {
  final List<int> values;
  final int peak;
  final Color color;

  const _HistoryBars({
    required this.values,
    required this.peak,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    const double maxHeight = 44;
    return SizedBox(
      height: maxHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List<Widget>.generate(30, (index) {
          final int position = index - (30 - values.length);
          final int value = position >= 0 ? values[position] : 0;
          final double ratio = peak > 0 ? (value / peak).clamp(0.0, 1.0) : 0.0;
          final double height = value > 0 ? (ratio * maxHeight).clamp(3.0, maxHeight) : 2.0;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: Container(
                height: height,
                decoration: BoxDecoration(
                  color: value > 0 ? color : AppTheme.divider,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(2)),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

String _formatSpeed(int bytesPerSecond) {
  if (bytesPerSecond < 1024) return '$bytesPerSecond B/s';
  if (bytesPerSecond < 1024 * 1024) {
    return '${(bytesPerSecond / 1024).toStringAsFixed(1)} KB/s';
  }
  return '${(bytesPerSecond / (1024 * 1024)).toStringAsFixed(1)} MB/s';
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}
