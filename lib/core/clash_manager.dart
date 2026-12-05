import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yaml/yaml.dart';

import 'clash_core_bridge.dart';
import 'constants.dart';

/// 一个 Clash 节点（从订阅 YAML 的 proxies[] 解析）
class ClashNode {
  final String name;
  final String type;
  final String server;
  final int port;
  final String? cipher;
  final String? password;
  final String? uuid;
  final String? network;
  final Map<String, dynamic> raw;

  const ClashNode({
    required this.name,
    required this.type,
    required this.server,
    required this.port,
    this.cipher,
    this.password,
    this.uuid,
    this.network,
    required this.raw,
  });

  String get display =>
      '$name  ·  ${type.toUpperCase()}  $server:$port';

  factory ClashNode.fromJson(Map<String, dynamic> j) => ClashNode(
        name: (j['name'] ?? '未命名节点').toString(),
        type: (j['type'] ?? 'ss').toString().toLowerCase(),
        server: (j['server'] ?? '').toString(),
        port: (j['port'] as num?)?.toInt() ?? 7890,
        cipher: j['cipher']?.toString(),
        password: j['password']?.toString(),
        uuid: j['uuid']?.toString(),
        network: j['network']?.toString(),
        raw: j,
      );

  Map<String, dynamic> toJson() => raw;
}

/// Clash 订阅管理器：
///  1. 拉取 https 订阅（base64 / 纯 YAML 两种格式）
///  2. 解析出节点列表并持久化
///  3. 选择节点后，若设备上运行 Clash 内核（mixed-port），
///     直接把 Pixiv 流量指向 127.0.0.1:<mixed-port>，由 Clash 按规则分流。
class ClashManager extends ChangeNotifier {
  ClashManager(this.prefs, {Dio? dio})
      : _dio = dio ?? Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 45),
          headers: {'User-Agent': 'Clash-for-Windows/0.20.0'},
          validateStatus: (s) => s != null && s < 400,
        )) {
    if (dio == null) {
      // 订阅拉取发生在内核启动前：跟随系统代理环境变量，没配置则直连。
      _dio.httpClientAdapter = IOHttpClientAdapter(createHttpClient: () {
        final client = HttpClient();
        client.findProxy = HttpClient.findProxyFromEnvironment;
        return client;
      });
    }
  }

  final SharedPreferences prefs;
  final Dio _dio;

  static const int _failedLatencyMs = 9999;
  static const int _maxConcurrentProbes = 6;
  static const Duration _probeTimeout = Duration(seconds: 3);

  List<ClashNode> nodes = [];
  String subscriptionUrl = '';
  String? selectedNodeName;
  String? error;
  bool loading = false;
  bool measuring = false;
  int measuredCount = 0;
  Map<String, int> latencies = {};
  bool coreRunning = false;
  String mixedPort = ClashConfig.defaultMixedPort;
  String? _rawProfile;

  /// 切节点会 stop/start 内核，必须串行；这是队列尾部，异常被吞掉以保证后续操作仍可入队。
  Future<void> _coreOperationTail = Future<void>.value();

  /// 订阅响应头 Subscription-Userinfo 解析出的流量信息（字节 + 到期 unix 秒）。
  /// 离线时从 SharedPreferences 恢复上次成功拉取的结果。
  int? subscriptionTotal;
  int? subscriptionUpload;
  int? subscriptionDownload;
  int? subscriptionExpire;

  bool get hasProfile => nodes.isNotEmpty;

  /// 订阅地址安全校验：仅允许公网 https 域名，拒绝内网/回环/链路本地/
  /// IP 字面量/带 userinfo 的 URL，避免 SSRF 打到云元数据或本机服务。
  static bool _isSafeSubscriptionUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return false;
    final lower = trimmed.toLowerCase();
    if (!lower.startsWith('https://')) return false;

    // Dart 的 Uri.parse 对纯数字 host（如 2130706433）会解析出空 host，
    // 这里在解析前先从 authority 里取出 host 别名单独拦一道。
    final authority = trimmed.substring(8).split(RegExp(r'[/?#]')).first;
    if (authority.isEmpty) return false;
    final authorityHost =
        authority.contains('@') ? authority.split('@').last : authority;
    final bareHost = authorityHost.startsWith('[') &&
            authorityHost.endsWith(']')
        ? authorityHost.substring(1, authorityHost.length - 1)
        : authorityHost;
    if (bareHost.isEmpty) return false;
    if (_normalizeIpv4Host(bareHost.toLowerCase()) != null) return false;

    Uri uri;
    try {
      uri = Uri.parse(trimmed);
    } catch (_) {
      return false;
    }
    if (!uri.hasScheme || uri.scheme.toLowerCase() != 'https') return false;
    if (uri.userInfo.isNotEmpty) return false;

    var host = uri.host.toLowerCase();
    if (host.startsWith('[') && host.endsWith(']')) {
      host = host.substring(1, host.length - 1);
    }
    if (host.isEmpty) return false;
    if (host == 'localhost' || host.endsWith('.localhost')) return false;
    // 所有 IP 字面量一律拒绝：含 127.*/10.*/192.168.*/172.16-31.*/
    // 169.254.*（云元数据）/::1/fc00::/7/fe80::/10 等内网段。
    if (InternetAddress.tryParse(host) != null) return false;
    // 拦截 2130706433、0x7f000001、0177.0.0.1 等 IPv4 别名写法。
    if (_normalizeIpv4Host(host) != null) return false;

    return true;
  }

  /// IPv4 字面量检测：覆盖点分十进制、整数、0x 十六进制、八进制短写等别名；
  /// 不是 IP 字面量时返回 null。
  static String? _normalizeIpv4Host(String host) {
    final parts = host.split('.');
    if (parts.isEmpty || parts.length > 4) return null;
    // 单段 32 位写法（如 2130706433 / 0x7f000001 / 017700000001）。
    if (parts.length == 1) {
      final p = parts.first;
      if (p.isEmpty) return null;
      final v = p.startsWith('0x')
          ? int.tryParse(p.substring(2), radix: 16)
          : (p.length > 1 && p.startsWith('0'))
              ? int.tryParse(p.substring(1), radix: 8)
              : int.tryParse(p, radix: 10);
      if (v == null || v < 0 || v > 0xFFFFFFFF) return null;
      return '${(v >> 24) & 0xFF}.${(v >> 16) & 0xFF}.${(v >> 8) & 0xFF}.${v & 0xFF}';
    }
    final nums = <int>[];
    for (final p in parts) {
      if (p.isEmpty) return null;
      final v = p.startsWith('0x')
          ? int.tryParse(p.substring(2), radix: 16)
          : (p.length > 1 && p.startsWith('0'))
              ? int.tryParse(p.substring(1), radix: 8)
              : int.tryParse(p, radix: 10);
      if (v == null || v < 0 || v > 255) return null;
      nums.add(v);
    }
    return nums.join('.');
  }

  /// 把字节数格式化成人类可读的流量字符串（如 6041836590 → "5.63 GB"）。
  static String formatBytes(int b) {
    if (b < 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];
    var value = b.toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    if (unit == 0) return '$b B';
    return '${value.toStringAsFixed(2)} ${units[unit]}';
  }

  /// 供 UI 直接消费的流量快照：已用 / 剩余 / 总量 / 到期日期。
  /// 无任何缓存数据时返回 null 值的 Map，UI 据此显示占位文案。
  Map<String, dynamic> get trafficInfo {
    final total = subscriptionTotal;
    final upload = subscriptionUpload ?? 0;
    final download = subscriptionDownload ?? 0;
    final expire = subscriptionExpire;
    final used = upload + download;
    final unlimited = total == null || total <= 0;
    final remaining = unlimited ? null : (total - used).clamp(0, total);
    DateTime? expireDate;
    if (expire != null && expire > 0) {
      expireDate = DateTime.fromMillisecondsSinceEpoch(expire * 1000);
    }
    return {
      'hasData': total != null || upload != 0 || download != 0 || expire != null,
      'total': total,
      'upload': upload,
      'download': download,
      'expire': expire,
      'used': used,
      'remaining': remaining,
      'unlimited': unlimited,
      'expireDate': expireDate,
    };
  }

  /// 是否能把当前订阅交给内核启动；解析失败但缓存有原始 YAML 时也可启动。
  bool get hasUsableProfile =>
      _rawProfile != null && _rawProfile!.trim().isNotEmpty;

  String get proxyHost => mixedPort.split(':').first;
  int get proxyPort => int.tryParse(mixedPort.split(':').last) ?? 7890;

  /// 启动内置 mihomo 内核（把订阅 YAML 交给原生层）
  Future<bool> startCore() async {
    if (_rawProfile == null || _rawProfile!.isEmpty) {
      error = '未找到缓存订阅，先拉取订阅或检查网络';
      notifyListeners();
      return false;
    }
    final ok = await ClashCoreBridge.instance.start(
      configYaml: _rawProfile!,
      mixedPort: proxyPort,
    );
    coreRunning = ok || await ClashCoreBridge.instance.isRunning;
    if (!coreRunning) error = '内核启动失败，请查看日志';
    notifyListeners();
    return coreRunning;
  }

  Future<void> stopCore() async {
    await ClashCoreBridge.instance.stop();
    coreRunning = false;
    notifyListeners();
  }

  Future<void> init() async {
    final storedUrl = prefs.getString(PrefKeys.clashSubscriptionUrl);
    if (storedUrl != null &&
        storedUrl.isNotEmpty &&
        !_isSafeSubscriptionUrl(storedUrl)) {
      // 历史遗留的坏数据不再发请求，回退到内置安全地址。
      error = '订阅地址必须是公网 https 链接，已回退到内置订阅';
      await prefs.remove(PrefKeys.clashSubscriptionUrl);
      subscriptionUrl = ClashConfig.builtInSubscriptionUrl;
    } else {
      subscriptionUrl = storedUrl?.isNotEmpty == true
          ? storedUrl!
          : ClashConfig.builtInSubscriptionUrl;
    }
    selectedNodeName = prefs.getString(PrefKeys.clashSelectedNode);
    // 恢复上次拉取的订阅流量信息，离线也能显示。
    subscriptionUpload = prefs.getInt('clash.sub_upload');
    subscriptionDownload = prefs.getInt('clash.sub_download');
    subscriptionTotal = prefs.getInt('clash.sub_total');
    subscriptionExpire = prefs.getInt('clash.sub_expire');
    final raw = prefs.getString(PrefKeys.clashProfile);
    if (raw != null && raw.isNotEmpty) {
      _rawProfile = raw;
      _applyRaw(raw, notify: false);
    }
    // 有缓存订阅时先启动内核，避免网络更新拖慢开机；无缓存才等待订阅拉取。
    // refresh() 自身会 await 完整拉取，并在失败时保留缓存订阅。
    if (subscriptionUrl.isNotEmpty && !hasProfile) {
      await refresh();
    }
    notifyListeners();
  }

  /// 返回是否保存成功；不安全地址只提示、不落盘。
  Future<bool> setSubscriptionUrl(String url) async {
    final trimmed = url.trim();
    if (!_isSafeSubscriptionUrl(trimmed)) {
      error = '订阅地址必须是公网 https 链接';
      notifyListeners();
      return false;
    }
    subscriptionUrl = trimmed;
    error = null;
    await prefs.setString(PrefKeys.clashSubscriptionUrl, subscriptionUrl);
    notifyListeners();
    return true;
  }

  Future<bool> refresh() async {
    if (subscriptionUrl.isEmpty) {
      error = '未配置订阅链接';
      notifyListeners();
      return false;
    }
    // 二次校验：防止 init 之前/历史遗留的坏 url 被直接请求（SSRF）。
    if (!_isSafeSubscriptionUrl(subscriptionUrl)) {
      error = '订阅地址必须是公网 https 链接';
      notifyListeners();
      return false;
    }
    loading = true;
    error = null;
    notifyListeners();
    try {
      final r = await _dio.get<String>(subscriptionUrl);
      final text = r.data ?? '';
      await prefs.setString(PrefKeys.clashProfile, text);
      _parseSubscriptionUserinfo(r.headers.value('Subscription-Userinfo'));
      _rawProfile = text;
      _applyRaw(text);
      return true;
    } catch (e) {
      error = '订阅拉取失败，可检查网络；已缓存的订阅仍可用于启动内核（$e）';
      notifyListeners();
      return false;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  /// 解析订阅响应头里的流量信息，例如：
  /// upload=287672766; download=6041836590; total=536870912000; expire=1812600346
  /// 只覆盖本次响应里实际出现的字段，未返回的字段保留上次缓存，便于离线展示。
  Future<void> _parseSubscriptionUserinfo(String? header) async {
    if (header == null || header.trim().isEmpty) return;
    final matches = RegExp(r'(\w+)\s*=\s*(\d+)').allMatches(header);
    var found = false;
    for (final m in matches) {
      final key = m.group(1)?.toLowerCase();
      final value = int.tryParse(m.group(2) ?? '');
      if (value == null) continue;
      switch (key) {
        case 'upload':
          subscriptionUpload = value;
          await prefs.setInt('clash.sub_upload', value);
          found = true;
        case 'download':
          subscriptionDownload = value;
          await prefs.setInt('clash.sub_download', value);
          found = true;
        case 'total':
          subscriptionTotal = value;
          await prefs.setInt('clash.sub_total', value);
          found = true;
        case 'expire':
          subscriptionExpire = value;
          await prefs.setInt('clash.sub_expire', value);
          found = true;
      }
    }
    if (found) notifyListeners();
  }

  void _applyRaw(String raw, {bool notify = true}) {
    try {
      String yamlText = raw.trim();
      // Clash 订阅常返回 base64 编码的整份 YAML
      if (!yamlText.startsWith('port:') &&
          !yamlText.startsWith('proxies:') &&
          !yamlText.contains('proxies:')) {
        try {
          yamlText = utf8.decode(base64.decode(_normalizeBase64(yamlText)));
        } catch (_) {
          // 已经是纯 YAML，保持原样
        }
      }
      final doc = loadYaml(yamlText);
      if (doc is! Map) throw const FormatException('订阅不是 YAML map');
      final proxies = doc['proxies'];
      final list = <ClashNode>[];
      if (proxies is List) {
        for (final e in proxies) {
          if (e is Map) {
            final node = ClashNode.fromJson(Map<String, dynamic>.from(e));
            // 过滤占位/无效节点（订阅里常放 0.0.0.0 的广告条目）
            if (node.server.isEmpty ||
                node.server == '0.0.0.0' ||
                node.type == 'select' ||
                node.type == 'url-test' ||
                node.type == 'fallback' ||
                node.type == 'load-balance') {
              continue;
            }
            list.add(node);
          }
        }
      }
      nodes = list;
      final mixed = doc['mixed-port'] ?? doc['port'];
      if (mixed != null) {
        mixedPort = '127.0.0.1:$mixed';
      }
      // 保留用户选中的节点，否则选第一个
      if (selectedNodeName == null ||
          !nodes.any((n) => n.name == selectedNodeName)) {
        selectedNodeName = nodes.isNotEmpty ? nodes.first.name : null;
      }
      error = nodes.isEmpty ? '订阅里没有 proxies 节点' : null;
    } catch (e) {
      error = '解析订阅失败: $e';
      nodes = [];
    }
    if (notify) notifyListeners();
  }

  String _normalizeBase64(String s) {
    var t = s.replaceAll(RegExp(r'\s'), '');
    while (t.length % 4 != 0) {
      t += '=';
    }
    return t;
  }

  Future<void> selectNode(String name) async {
    selectedNodeName = name;
    await prefs.setString(PrefKeys.clashSelectedNode, name);
    notifyListeners();
  }

  /// 对每个节点做 TCP 握手 RTT 测速。443 端口只代表连通性近似，不代表代理协议可用。
  Future<Map<String, int>> measureLatency({
    void Function(int done, int total)? onProgress,
  }) async {
    if (measuring) return Map<String, int>.from(latencies);
    final targets = List<ClashNode>.from(nodes);
    if (targets.isEmpty) {
      latencies = {};
      measuredCount = 0;
      notifyListeners();
      return <String, int>{};
    }

    measuring = true;
    measuredCount = 0;
    error = null;
    notifyListeners();

    final results = <String, int>{
      for (final node in targets) node.name: _failedLatencyMs,
    };
    var cursor = 0;
    Future<void> worker() async {
      while (true) {
        final index = cursor++;
        if (index >= targets.length) return;
        final node = targets[index];
        results[node.name] = await _probeLatency(node);
        measuredCount++;
        onProgress?.call(measuredCount, targets.length);
        notifyListeners();
      }
    }

    try {
      final workers = <Future<void>>[
        for (var i = 0;
            i < (_maxConcurrentProbes < targets.length
                ? _maxConcurrentProbes
                : targets.length);
            i++)
          worker(),
      ];
      await Future.wait(workers);
      latencies = results;
      return Map<String, int>.from(latencies);
    } catch (e) {
      error = '测速失败: $e';
      notifyListeners();
      return Map<String, int>.from(results);
    } finally {
      measuring = false;
      notifyListeners();
    }
  }

  Future<int> _probeLatency(ClashNode node) async {
    if (node.server.isEmpty || node.port <= 0 || node.port > 65535) {
      return _failedLatencyMs;
    }
    var total = 0;
    var samples = 0;
    for (var attempt = 0; attempt < 2; attempt++) {
      final stopwatch = Stopwatch()..start();
      Socket? socket;
      try {
        socket = await Socket.connect(
          node.server,
          node.port,
          timeout: _probeTimeout,
        );
        total += stopwatch.elapsedMilliseconds;
        samples++;
      } catch (_) {
        return _failedLatencyMs;
      } finally {
        stopwatch.stop();
        socket?.destroy();
      }
    }
    return samples == 0 ? _failedLatencyMs : (total / samples).round();
  }

  /// 串行队列：切节点会 stop/start 内核，若并发执行会把内核停在最后一次 stop 后。
  Future<T> _enqueueCoreOperation<T>(Future<T> Function() operation) {
    final result = _coreOperationTail.then((_) => operation());
    _coreOperationTail = result.then(
      (_) => null,
      onError: (Object _) => null,
    );
    return result;
  }

  /// 切到指定节点：重启内核使新节点生效。
  /// 用队列串行化，避免多处回调并发切换时 stop/start 交错把内核停掉。
  Future<bool> switchToNode(String nodeName) =>
      _enqueueCoreOperation(() async {
        if (nodeName == selectedNodeName && coreRunning) return true;
        await stopCore();
        await selectNode(nodeName);
        return startCore();
      });

  Future<bool> autoSwitchOnSlow() async {
    if (nodes.isEmpty) return false;
    if (latencies.isEmpty) await measureLatency();
    final candidates = List<ClashNode>.from(nodes)
      ..sort((a, b) => (latencies[a.name] ?? 9999)
          .compareTo(latencies[b.name] ?? 9999));
    for (final node in candidates.take(3)) {
      if ((latencies[node.name] ?? 9999) >= 9999) continue;
      if (await switchToNode(node.name)) return true;
    }
    return false;
  }

  /// 选延迟最低的节点；未测速时先测速。全部失败时保留原有选择。
  Future<String?> selectBestNode() async {
    if (latencies.isEmpty) await measureLatency();
    if (latencies.isEmpty || nodes.isEmpty) return selectedNodeName;

    var best = nodes.first.name;
    var bestLatency = latencies[best] ?? _failedLatencyMs;
    for (final node in nodes.skip(1)) {
      final latency = latencies[node.name] ?? _failedLatencyMs;
      if (latency < bestLatency) {
        best = node.name;
        bestLatency = latency;
      }
    }
    if (bestLatency >= _failedLatencyMs) return selectedNodeName;

    await selectNode(best);
    return best;
  }
}
