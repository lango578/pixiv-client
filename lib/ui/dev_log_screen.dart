import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/clash_manager.dart';
import '../core/log_center.dart';
import 'theme.dart';

/// 真机排查用的应用内日志页：显示启动/网络/登录错误和内核/VPN 日志流。
class DevLogScreen extends StatefulWidget {
  const DevLogScreen({super.key});

  @override
  State<DevLogScreen> createState() => _DevLogScreenState();
}

class _DevLogScreenState extends State<DevLogScreen> {
  final ScrollController _scroll = ScrollController();
  bool _autoScroll = true;

  @override
  void initState() {
    super.initState();
    LogCenter.instance.revision.addListener(_onLogChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  @override
  void dispose() {
    LogCenter.instance.revision.removeListener(_onLogChanged);
    _scroll.dispose();
    super.dispose();
  }

  void _onLogChanged() {
    if (!mounted || !_autoScroll) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  void _scrollToBottom() {
    if (_scroll.hasClients) {
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      );
    }
  }

  static const String _version = 'Pixiv Client 1.0.0 (1)';

  @override
  Widget build(BuildContext context) {
    final clash = context.watch<ClashManager>();

    return ValueListenableBuilder<int>(
      valueListenable: LogCenter.instance.revision,
      builder: (context, revision, _) => _buildContent(context, clash),
    );
  }

  Widget _buildContent(BuildContext context, ClashManager clash) {
    final logs = LogCenter.instance.snapshot;

    return Scaffold(
      appBar: AppBar(
        title: const Text('开发者日志'),
        actions: [
          IconButton(
            tooltip: '清空',
            icon: const Icon(Icons.delete_outline),
            onPressed: () {
              LogCenter.instance.clear();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('日志已清空')),
              );
            },
          ),
          IconButton(
            tooltip: '复制全部',
            icon: const Icon(Icons.copy_all_outlined),
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(text: LogCenter.instance.allText),
              );
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('已复制 ${logs.length} 条日志'),
                ),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Card(
            margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(_version,
                      style: TextStyle(
                          fontSize: 12, color: AppTheme.subtext)),
                  const SizedBox(height: 6),
                  _infoRow('内核状态', clash.coreRunning ? '运行中' : '未运行'),
                  _infoRow('代理地址', clash.mixedPort),
                  _infoRow('当前节点', clash.selectedNodeName ?? '未选择'),
                  _infoRow('订阅节点数', '${clash.nodes.length}'),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                Text('共 ${logs.length} 条日志',
                    style: const TextStyle(
                        fontSize: 11, color: AppTheme.subtext)),
                const Spacer(),
                const Text('自动滚动',
                    style: TextStyle(fontSize: 12, color: AppTheme.subtext)),
                Switch(
                  value: _autoScroll,
                  onChanged: (v) {
                    setState(() => _autoScroll = v);
                    if (v) _scrollToBottom();
                  },
                ),
              ],
            ),
          ),
          Expanded(
            child: logs.isEmpty
                ? const Center(
                    child: Text('暂无日志',
                        style:
                            TextStyle(fontSize: 13, color: AppTheme.subtext)),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                    itemCount: logs.length,
                    itemBuilder: (context, index) {
                      final line = logs[index];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 1),
                        child: Text(
                          line,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            height: 1.35,
                            color: _colorFor(line),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(label,
                style: const TextStyle(
                    fontSize: 12, color: AppTheme.subtext)),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(fontSize: 12, color: AppTheme.text)),
          ),
        ],
      ),
    );
  }

  /// 从日志行中取 TAG 决定颜色；未知 TAG 使用默认灰色。
  static Color _colorFor(String line) {
    final match = RegExp(r'^\[[^\]]+\]\s+([A-Z]+)\b').firstMatch(line);
    final tag = match?.group(1) ?? '';
    return switch (tag) {
      'KERNEL' => Colors.blue.shade700,
      'ERROR' => Colors.red.shade700,
      'VPN' => Colors.purple.shade700,
      'APP' => Colors.grey.shade700,
      _ => AppTheme.text,
    };
  }
}
