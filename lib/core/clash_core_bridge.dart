import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// 内置 mihomo (Clash Meta) 内核桥。
///
/// 架构：
///   1. 订阅 YAML 由 [ClashManager] 拉取并持久化
///   2. 本桥把 YAML 交给原生层，原生把 mihomo 二进制解压到 app 私有目录并启动
///   3. 内核监听 127.0.0.1:7890（mixed-port，HTTP + SOCKS5）
///   4. App 的 Pixiv 请求全部指向该端口，由内核按订阅规则选节点
///
/// 这样 vless / trojan / ss 等协议都由内核处理，Flutter 侧无需实现协议。
class ClashCoreBridge {
  static const MethodChannel _ch = MethodChannel('com.example.pixiv_client/clash');
  static const EventChannel _events =
      EventChannel('com.example.pixiv_client/clash/log');

  static final ClashCoreBridge instance = ClashCoreBridge._();
  ClashCoreBridge._();

  Stream<String> get logs =>
      _events.receiveBroadcastStream().map((e) => e.toString());

  Future<bool> get isRunning async {
    try {
      return await _ch.invokeMethod<bool>('isRunning') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// 启动内核。configYaml 为完整 Clash 配置（含 proxies / rules）。
  Future<bool> start({required String configYaml, int mixedPort = 7890}) async {
    try {
      return await _ch.invokeMethod<bool>('start', {
            'config': configYaml,
            'mixedPort': mixedPort,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> stop() async {
    try {
      await _ch.invokeMethod('stop');
    } on MissingPluginException {
      // 非 Android 或未集成原生层
    }
  }

  /// 探测 7890 端口是否已被内核监听（用于确认内核真的起来了）
  Future<bool> probePort({int port = 7890, Duration timeout = const Duration(seconds: 2)}) async {
    try {
      final s = await Socket.connect('127.0.0.1', port, timeout: timeout);
      s.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }
}
