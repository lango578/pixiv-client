import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/clash_manager.dart';
import '../core/constants.dart';
import '../core/error_text.dart';
import '../core/download_manager.dart';
import '../core/filter_config.dart';
import '../core/speed_monitor.dart';
import '../core/speed_notify.dart';
import '../core/traffic_bridge.dart';
import '../state/app_state.dart';
import 'dev_log_screen.dart';
import 'history_screen.dart';
import 'login_screen.dart';
import 'theme.dart';
import 'traffic_dialog.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int _downloadConcurrency = 2;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted) return;
      final saved = prefs.getInt(PrefKeys.downloadConcurrency);
      if (saved == null) return;
      final value = saved.clamp(1, 6);
      context.read<DownloadManager>().concurrency = value;
      setState(() => _downloadConcurrency = value);
    });
  }

  Future<void> _setDownloadConcurrency(int value) async {
    final clamped = value.clamp(1, 6);
    setState(() => _downloadConcurrency = clamped);
    context.read<DownloadManager>().concurrency = clamped;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(PrefKeys.downloadConcurrency, clamped);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        children: [
          _entry(
            context: context,
            icon: Icons.account_circle,
            title: '账号',
            subtitle: '登录状态 · 浏览记录',
            pageBuilder: (ctx) {
              final state = ctx.watch<AppState>();
              return _AccountSection(state: state);
            },
          ),
          _entry(
            context: context,
            icon: Icons.cloud,
            title: 'Clash 订阅与加速',
            subtitle: '订阅 · 节点 · 测速 · 本机流量 · 智能加速',
            pageBuilder: (ctx) {
              final state = ctx.watch<AppState>();
              final clash = ctx.watch<ClashManager>();
              return _ClashSection(state: state, clash: clash);
            },
          ),
          _entry(
            context: context,
            icon: Icons.download,
            title: '下载',
            subtitle: '保存位置 · 并发下载数',
            pageBuilder: (ctx) {
              final state = ctx.watch<AppState>();
              return _DownloadSection(
                state: state,
                concurrency: _downloadConcurrency,
                onConcurrencyChanged: _setDownloadConcurrency,
              );
            },
          ),
          _entry(
            context: context,
            icon: Icons.filter_alt,
            title: '内容过滤',
            subtitle: '广告 · 官方账号 · 低质暴露向 · 伪装漫画',
            pageBuilder: (ctx) {
              final state = ctx.watch<AppState>();
              return _FilterSection(state: state);
            },
          ),
          _entry(
            context: context,
            icon: Icons.notifications,
            title: '通知',
            subtitle: '通知栏实时网速',
            pageBuilder: (_) => const _NotificationSection(),
          ),
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: ListTile(
              leading: const Icon(Icons.bug_report, color: AppTheme.primary),
              title: const Text('开发者日志'),
              subtitle: const Text('App 日志 · 内核日志 · 一键复制'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const DevLogScreen(),
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Center(
            child: Text('Pixiv Client 1.0.0 · 第三方非官方客户端',
                style: const TextStyle(fontSize: 11, color: AppTheme.subtext)),
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _entry({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget Function(BuildContext context) pageBuilder,
  }) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: ListTile(
        leading: Icon(icon, color: AppTheme.primary),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => _SettingsDetailPage(
              title: title,
              builder: pageBuilder,
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingsDetailPage extends StatelessWidget {
  const _SettingsDetailPage({
    required this.title,
    required this.builder,
  });

  final String title;
  final Widget Function(BuildContext context) builder;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(children: [builder(context)]),
    );
  }
}

class _AccountSection extends StatelessWidget {
  const _AccountSection({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ---- 账号 ----
        _Section(title: '账号'),
        ListTile(
          leading: const Icon(Icons.account_circle_outlined,
              color: AppTheme.primary),
          title: Text(state.loggedIn ? '已登录' : '尚未登录'),
          subtitle: Text(state.loggedIn ? '令牌已保存，自动续期' : '登录后可用推荐 / 收藏 / 关注'),
          trailing: state.loggedIn
              ? TextButton(
                  onPressed: () async {
                    await state.client.logout();
                    // 双保险：client.onAuthChanged 已通知，这里再显式刷一次保证 UI 立即重建。
                    state.refresh();
                  },
                  child: const Text('退出'),
                )
              : const Icon(Icons.chevron_right),
          onTap: state.loggedIn
              ? null
              : () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const LoginScreen())),
        ),

        // ---- 浏览记录 ----
        ListTile(
          leading: const Icon(Icons.history, color: AppTheme.primary),
          title: const Text('浏览记录'),
          subtitle: const Text('本机保存的漫画 / 插画浏览元数据，不含图片文件'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const HistoryScreen())),
        ),
      ],
    );
  }
}

class _ClashSection extends StatelessWidget {
  const _ClashSection({required this.state, required this.clash});

  final AppState state;
  final ClashManager clash;

  Future<void> _switchNode(BuildContext context, String name) async {
    final previous = clash.selectedNodeName;
    final wasRunning = clash.coreRunning;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('正在切换节点…')),
    );
    bool ok = false;
    try {
      ok = await clash.switchToNode(name);
    } catch (_) {
      ok = false;
    }
    if (!ok && previous != null) {
      await clash.switchToNode(previous);
      if (!wasRunning && clash.coreRunning) await clash.stopCore();
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok
            ? '已切换到 $name'
            : '切换节点失败：${clash.error ?? "未知原因"}，已回滚'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ---- Clash 订阅 ----
        _Section(title: 'Clash 订阅'),
        ListTile(
          leading: const Icon(Icons.cloud_download_outlined,
              color: AppTheme.primary),
          title: const Text('订阅地址'),
          subtitle: Text(
            clash.subscriptionUrl.isEmpty
                ? '未配置（可在代码中内置 https 链接）'
                : _maskSubscriptionUrl(clash.subscriptionUrl),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: clash.loading
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : TextButton(
                  onPressed: () => clash.refresh(), child: const Text('刷新')),
          onTap: () => _showClashUrlDialog(context, clash),
        ),
        if (clash.error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(friendlyError(clash.error!),
                style: const TextStyle(fontSize: 11, color: Colors.red)),
          ),
        _TrafficInfoTile(clash: clash),
        Column(
          children: [
            if (clash.nodes.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Row(
                  children: [
                    Text('已解析 ${clash.nodes.length} 个节点 · 当前使用',
                        style: const TextStyle(
                            fontSize: 12, color: AppTheme.subtext)),
                    const Spacer(),
                    clash.measuring
                        ? SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              value: clash.nodes.isEmpty
                                  ? null
                                  : clash.measuredCount / clash.nodes.length,
                            ),
                          )
                        : TextButton(
                            onPressed: () async {
                              await clash.measureLatency();
                              final best = await clash.selectBestNode();
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(best == null
                                      ? '测速完成，暂无可用节点'
                                      : '测速完成，已选择 $best'),
                                ),
                              );
                            },
                            child: const Text('测速并选最优'),
                          ),
                  ],
                ),
              ),
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  border: Border.all(color: AppTheme.divider),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: clash.selectedNodeName,
                  underline: const SizedBox(),
                  items: clash.nodes.map((n) {
                    final latency = clash.latencies[n.name];
                    final label = latency == null
                        ? n.name
                        : '${n.name} (${latency >= 9999 ? "超时" : "${latency}ms"})';
                    return DropdownMenuItem(
                      value: n.name,
                      child: Text(label, overflow: TextOverflow.ellipsis),
                    );
                  }).toList(),
                  onChanged: clash.measuring
                      ? null
                      : (name) {
                          if (name != null) _switchNode(context, name);
                        },
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Text(
                  'App 启动自动连接最优节点；加载变慢时会自动切换到最快线路。',
                  style: TextStyle(fontSize: 11, color: AppTheme.subtext),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.flash_on, color: AppTheme.primary),
                title: const Text('应用 Clash 到 Pixiv 加速'),
                subtitle: Text('本机 mixed-port ${clash.mixedPort}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await state.client.useClashMixedPort(
                    host: clash.proxyHost,
                    port: clash.proxyPort,
                  );
                  await state.setAccelerateMode(AccelerateMode.auto);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已切换到 Clash 分流')),
                    );
                  }
                },
              ),
            ],
            ListTile(
              leading: Icon(
                clash.coreRunning
                    ? Icons.power_settings_new
                    : Icons.play_circle_outline,
                color: clash.coreRunning ? Colors.green : AppTheme.primary,
              ),
              title: Text(clash.coreRunning ? '内置内核运行中' : '启动内置内核'),
              subtitle: Text(
                clash.coreRunning
                    ? 'mihomo 已监听 ${clash.mixedPort}'
                    : '用内置 mihomo 直接跑 vless/trojan 节点，无需外部 Clash',
              ),
              trailing: TextButton(
                onPressed: () async {
                  if (clash.coreRunning) {
                    await clash.stopCore();
                  } else {
                    final ok = await clash.startCore();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(
                            ok ? '内核已启动' : '内核启动失败：${clash.error ?? "未知"}'),
                      ));
                    }
                  }
                },
                child: Text(clash.coreRunning ? '停止' : '启动'),
              ),
            ),
          ],
        ),

        // ---- 加速 ----
        _Section(title: '网络加速（内置）'),
        const _TrafficCard(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            '智能分流：仅 Pixiv 域名走加速通道，其它网站直连，不影响日常使用。',
            style: const TextStyle(fontSize: 12, color: AppTheme.subtext),
          ),
        ),
        for (final mode in AccelerateMode.values)
          RadioListTile<AccelerateMode>(
            value: mode,
            groupValue: state.accelerateMode,
            onChanged: (m) => state.setAccelerateMode(m!),
            title: Text(mode.label),
            subtitle: Text(
              switch (mode) {
                AccelerateMode.auto => 'HTTP/SOCKS 代理 + 域名分流（推荐）',
                AccelerateMode.vpn => '系统级 VPN 隧道（实验性，建议优先用上面的智能加速）',
                AccelerateMode.proxy => '手动指定代理，所有 Pixiv 请求经它',
                AccelerateMode.off => '不使用任何加速',
              },
            ),
            secondary: Icon(
              switch (mode) {
                AccelerateMode.vpn => Icons.vpn_key_outlined,
                AccelerateMode.auto => Icons.bolt,
                AccelerateMode.proxy => Icons.settings_remote_outlined,
                AccelerateMode.off => Icons.block,
              },
              color: AppTheme.primary,
            ),
          ),
        if (state.accelerateMode == AccelerateMode.vpn)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Icon(Icons.circle,
                    size: 10,
                    color: state.vpnActive ? Colors.green : Colors.orange),
                const SizedBox(width: 6),
                Text(state.vpnActive ? 'VPN 隧道已连接' : 'VPN 隧道未连接',
                    style: const TextStyle(fontSize: 12)),
                const Spacer(),
                TextButton(
                  onPressed: () =>
                      state.vpnActive ? state.stopVpn() : state.startVpn(),
                  child: Text(state.vpnActive ? '断开' : '连接'),
                ),
              ],
            ),
          ),
        ListTile(
          leading: const Icon(Icons.dns_outlined, color: AppTheme.primary),
          title: const Text('代理地址'),
          subtitle: Text('${state.proxyHost}:${state.proxyPort}'),
          onTap: () => _showProxyDialog(context, state),
        ),
      ],
    );
  }
}

class _DownloadSection extends StatelessWidget {
  const _DownloadSection({
    required this.state,
    required this.concurrency,
    required this.onConcurrencyChanged,
  });

  final AppState state;
  final int concurrency;
  final ValueChanged<int> onConcurrencyChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ---- 下载 ----
        _Section(title: '下载'),
        ListTile(
          leading: const Icon(Icons.folder_outlined, color: AppTheme.primary),
          title: const Text('保存位置'),
          subtitle: FutureBuilder<String>(
            future: state.downloads.saveDir,
            builder: (_, snap) => Text(snap.data ?? '应用私有目录/PixivClient/PDF'),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.speed, color: AppTheme.primary),
          title: const Text('并发下载数'),
          subtitle: const Text('默认 2，最高 6'),
          trailing: DropdownButton<int>(
            value: concurrency,
            items: [1, 2, 3, 4, 6]
                .map((n) => DropdownMenuItem(value: n, child: Text('$n')))
                .toList(),
            onChanged: (v) {
              if (v != null) onConcurrencyChanged(v);
            },
          ),
        ),
      ],
    );
  }
}

class _FilterSection extends StatelessWidget {
  const _FilterSection({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ---- 内容过滤 ----
        _Section(title: '内容过滤'),
        ValueListenableBuilder<int>(
          valueListenable: FilterConfig.instance.revision,
          builder: (context, _, __) {
            final filter = FilterConfig.instance;
            Future<void> changed(
                Future<void> Function(bool) setter, bool v) async {
              // setter 内部会 bump revision：首页监听到后自动 reload（无需重启）。
              await setter(v);
              // 其余列表不在首页监听范围内，这里一并刷新。
              if (state.ranking.isNotEmpty) {
                await state.loadRanking(refresh: true);
              }
              if (state.bookmarks.isNotEmpty) {
                await state.loadBookmarks();
              }
              if (state.searchKeyword.isNotEmpty) {
                await state.search(state.searchKeyword);
              }
            }

            return Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.filter_alt_outlined,
                      color: AppTheme.primary),
                  title: const Text('启用内容过滤'),
                  subtitle: const Text('总开关；关闭后所有列表都不做屏蔽'),
                  value: filter.enabled,
                  onChanged: (v) => changed(filter.setEnabled, v),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.label_off_outlined,
                      color: AppTheme.primary),
                  title: const Text('屏蔽广告标签'),
                  subtitle: const Text('标签含「广告 / PR / 推广 / 赞助」等词的作品'),
                  value: filter.tags,
                  onChanged:
                      filter.enabled ? (v) => changed(filter.setTags, v) : null,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.text_fields_outlined,
                      color: AppTheme.primary),
                  title: const Text('屏蔽广告标题'),
                  subtitle: const Text('标题以「广告 / 広告 / PR / タイアップ」等开头或含推广词'),
                  value: filter.title,
                  onChanged: filter.enabled
                      ? (v) => changed(filter.setTitle, v)
                      : null,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.verified_user_outlined,
                      color: AppTheme.primary),
                  title: const Text('屏蔽官方推广账号'),
                  subtitle: const Text('Pixiv 官方账号（pixiv_official）发布的推广内容'),
                  value: filter.official,
                  onChanged: filter.enabled
                      ? (v) => changed(filter.setOfficial, v)
                      : null,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.no_adult_content_outlined,
                      color: AppTheme.primary),
                  title: const Text('屏蔽低质暴露向'),
                  subtitle:
                      const Text('总收藏低于 50 且标签含 R18 / NSFW / 露出 / 水着等暴露词'),
                  value: filter.lowQuality,
                  onChanged: filter.enabled
                      ? (v) => changed(filter.setLowQuality, v)
                      : null,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.auto_stories_outlined,
                      color: AppTheme.primary),
                  title: const Text('屏蔽伪装成漫画的广告'),
                  subtitle: const Text('超过 3 页且简介含二维码 / 加群 / 下载链接，或标签/标题带推广词'),
                  value: filter.fakeComic,
                  onChanged: filter.enabled
                      ? (v) => changed(filter.setFakeComic, v)
                      : null,
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Text(
                    '改动立即生效（自动重新加载列表），并保存到本机。',
                    style: TextStyle(fontSize: 11, color: AppTheme.subtext),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _NotificationSection extends StatefulWidget {
  const _NotificationSection();

  @override
  State<_NotificationSection> createState() => _NotificationSectionState();
}

class _NotificationSectionState extends State<_NotificationSection> {
  bool _notifySpeed = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted) return;
      setState(() {
        _notifySpeed = prefs.getBool(PrefKeys.notifySpeed) ?? false;
      });
    });
  }

  Future<void> _onNotifySpeedChanged(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    if (value) {
      final ok = await SpeedNotify.instance.start();
      if (!ok) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('开启失败：请确认已授予「通知」权限，且系统允许后台前台服务'),
            ),
          );
        }
        return;
      }
      await SpeedMonitor.instance.start();
    } else {
      await SpeedMonitor.instance.stop();
      await SpeedNotify.instance.stop();
    }
    await prefs.setBool(PrefKeys.notifySpeed, value);
    if (!mounted) return;
    setState(() {
      _notifySpeed = value;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ---- 通知 ----
        _Section(title: '通知'),
        SwitchListTile(
          secondary: const Icon(Icons.network_check, color: AppTheme.primary),
          title: const Text('通知栏实时网速'),
          subtitle: const Text('常驻显示当前下行 / 上行速度（每秒刷新）'),
          value: _notifySpeed,
          onChanged: _onNotifySpeedChanged,
        ),
      ],
    );
  }
}

String _maskSubscriptionUrl(String url) {
  return url.replaceAllMapped(
    RegExp(r'(token=)[^&#\s]+', caseSensitive: false),
    (m) => '${m.group(1)}****',
  );
}

void _showClashUrlDialog(BuildContext context, ClashManager clash) {
  final c = TextEditingController(text: clash.subscriptionUrl);
  void close() => Navigator.pop(context);

  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Clash 订阅地址'),
      content: TextField(
        controller: c,
        decoration: const InputDecoration(
          labelText: 'https://...',
          hintText: '粘贴 Clash 订阅链接',
        ),
      ),
      actions: [
        TextButton(onPressed: close, child: const Text('取消')),
        TextButton(
          onPressed: () async {
            await clash.setSubscriptionUrl(c.text);
            await clash.refresh();
            close();
          },
          child: const Text('保存并拉取'),
        ),
      ],
    ),
  ).whenComplete(c.dispose);
}

void _showProxyDialog(BuildContext context, AppState state) {
  final host = TextEditingController(text: state.proxyHost);
  final port = TextEditingController(text: '${state.proxyPort}');
  void close() => Navigator.pop(context);

  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('代理设置'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: host,
            decoration: const InputDecoration(labelText: '主机 / 域名'),
          ),
          TextField(
            controller: port,
            decoration: const InputDecoration(labelText: '端口'),
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 8),
          const Text('本机 SOCKS5 示例：127.0.0.1:10809',
              style: TextStyle(fontSize: 11, color: AppTheme.subtext)),
        ],
      ),
      actions: [
        TextButton(onPressed: close, child: const Text('取消')),
        TextButton(
          onPressed: () {
            state.setProxy(
              host: host.text.trim(),
              port: int.tryParse(port.text) ?? 10809,
            );
            close();
          },
          child: const Text('保存'),
        ),
      ],
    ),
  ).whenComplete(() {
    host.dispose();
    port.dispose();
  });
}

class _TrafficCard extends StatefulWidget {
  const _TrafficCard();

  @override
  State<_TrafficCard> createState() => _TrafficCardState();
}

class _TrafficCardState extends State<_TrafficCard> {
  Timer? _timer;
  int? _baseRx;
  int? _baseTx;
  int _rx = 0;
  int _tx = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final data = await TrafficBridge.instance.getAppTraffic();
    final rx = data['rx'] ?? 0;
    final tx = data['tx'] ?? 0;
    if (!mounted) return;
    setState(() {
      _baseRx ??= rx;
      _baseTx ??= tx;
      _rx = rx - _baseRx!;
      _tx = tx - _baseTx!;
      if (_rx < 0) _rx = 0;
      if (_tx < 0) _tx = 0;
    });
  }

  void _reset() {
    setState(() {
      _baseRx = null;
      _baseTx = null;
      _rx = 0;
      _tx = 0;
    });
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          leading: const Icon(Icons.data_usage, color: AppTheme.primary),
          title: const Text('本机实时流量统计'),
          subtitle: Text(
            '本机已用流量：上行 ${_formatBytes(_tx)} / 下行 ${_formatBytes(_rx)}\n'
            '统计本机 App 网络收发，含内置代理流量',
            style: const TextStyle(fontSize: 11),
          ),
          isThreeLine: true,
          trailing: TextButton(
            onPressed: _reset,
            child: const Text('重置统计'),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            icon: const Icon(Icons.show_chart, size: 16),
            label: const Text('实时速度'),
            onPressed: () => showTrafficDialog(context),
          ),
        ),
      ],
    );
  }
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

class _Section extends StatelessWidget {
  final String title;
  const _Section({required this.title});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(title,
            style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: AppTheme.primary)),
      );
}

/// 订阅流量信息条：展示剩余流量、已用流量、到期时间与已用占比进度条。
class _TrafficInfoTile extends StatelessWidget {
  final ClashManager clash;
  const _TrafficInfoTile({required this.clash});

  @override
  Widget build(BuildContext context) {
    final info = clash.trafficInfo;
    if (info['hasData'] != true) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: Text(
          '流量信息：拉取订阅后显示',
          style: TextStyle(fontSize: 12, color: AppTheme.subtext),
        ),
      );
    }

    final total = info['total'] as int?;
    final used = info['used'] as int;
    final upload = info['upload'] as int;
    final download = info['download'] as int;
    final unlimited = info['unlimited'] as bool;
    final expireDate = info['expireDate'] as DateTime?;
    final remaining = info['remaining'] as int?;

    final String title;
    if (unlimited) {
      title = '剩余流量：不限量';
    } else {
      title =
          '剩余流量：${ClashManager.formatBytes(remaining ?? 0)} / 共 ${ClashManager.formatBytes(total ?? 0)}';
    }
    final subtitle = '已用 ${ClashManager.formatBytes(used)}'
        '（上传 ${ClashManager.formatBytes(upload)} / 下载 ${ClashManager.formatBytes(download)}）'
        '${expireDate == null ? '' : ' · 到期 ${_formatDate(expireDate)}'}';

    final double progress;
    if (unlimited) {
      progress = 0;
    } else if ((total ?? 0) <= 0) {
      progress = 0;
    } else {
      progress = (used / total!).clamp(0.0, 1.0).toDouble();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.scaffold,
          border: Border.all(color: AppTheme.divider),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.data_usage, size: 18, color: AppTheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(title,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(subtitle,
                style: const TextStyle(fontSize: 11, color: AppTheme.subtext)),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: AppTheme.divider,
                color: progress >= 0.9 ? Colors.orange : AppTheme.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
