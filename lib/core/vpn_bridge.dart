import 'dart:async';

import 'package:flutter/services.dart';

/// 与 Android 原生 VpnService 通信的桥。
/// 原生层在 android/app/src/main/kotlin/.../PixivVpnService.kt 实现：
///   - 建立 TUN 接口，捕获 App 流量
///   - 将 Pixiv 域名流量转发到本地/远程 SOCKS5 代理
///   - 非 Pixiv 流量直连（旁路分流）
class VpnBridge {
  static const MethodChannel _channel =
      MethodChannel('com.example.pixiv_client/vpn');
  static const EventChannel _events =
      EventChannel('com.example.pixiv_client/vpn/status');

  static final VpnBridge instance = VpnBridge._();
  VpnBridge._();

  Stream<String> get status =>
      _events.receiveBroadcastStream().map((e) => e.toString());

  Future<bool> get isActive async {
    try {
      return await _channel.invokeMethod<bool>('isActive') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// 启动 VPN 隧道。返回 false 表示用户拒绝了系统 VPN 授权弹窗。
  Future<bool> start({
    required String host,
    required int port,
    bool socks = true,
  }) async {
    try {
      return await _channel.invokeMethod<bool>('start', {
            'host': host,
            'port': port,
            'socks': socks,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> stop() async {
    try {
      await _channel.invokeMethod('stop');
    } on MissingPluginException {
      // 非 Android / 未接入原生层时静默跳过
    }
  }
}
