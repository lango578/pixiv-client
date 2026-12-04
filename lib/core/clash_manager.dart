import 'dart:convert';

import 'package:dio/dio.dart';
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
        ));

  final SharedPreferences prefs;
  final Dio _dio;

  List<ClashNode> nodes = [];
  String subscriptionUrl = '';
  String? selectedNodeName;
  String? error;
  bool loading = false;
  bool coreRunning = false;
  String mixedPort = ClashConfig.defaultMixedPort;
  String? _rawProfile;

  bool get hasProfile => nodes.isNotEmpty;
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
    subscriptionUrl =
        prefs.getString(PrefKeys.clashSubscriptionUrl) ??
            ClashConfig.builtInSubscriptionUrl;
    selectedNodeName = prefs.getString(PrefKeys.clashSelectedNode);
    final raw = prefs.getString(PrefKeys.clashProfile);
    if (raw != null && raw.isNotEmpty) {
      _rawProfile = raw;
      _applyRaw(raw, notify: false);
    }
    // 内置链接存在时，启动时自动刷新一次
    if (subscriptionUrl.isNotEmpty &&
        (raw == null || raw.isEmpty)) {
      await refresh();
    }
    notifyListeners();
  }

  Future<void> setSubscriptionUrl(String url) async {
    subscriptionUrl = url.trim();
    await prefs.setString(PrefKeys.clashSubscriptionUrl, subscriptionUrl);
    notifyListeners();
  }

  Future<bool> refresh() async {
    if (subscriptionUrl.isEmpty) {
      error = '未配置订阅链接';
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
            final m = Map<String, dynamic>.from(e as Map);
            final node = ClashNode.fromJson(m);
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
}
