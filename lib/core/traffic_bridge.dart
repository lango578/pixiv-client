import 'package:flutter/services.dart';

/// 读取本机 App 网络收发字节的桥。
/// 原生层 TrafficPlugin.kt 用 TrafficStats.getUidRxBytes/getUidTxBytes，
/// 返回当前 UID 的累计值（含内置代理流量，作为本机用量近似）。
class TrafficBridge {
  static const MethodChannel _channel =
      MethodChannel('com.example.pixiv_client/traffic');

  static final TrafficBridge instance = TrafficBridge._();
  TrafficBridge._();

  /// 返回当前累计的下行/上行字节数；非 Android 或未接入原生层时返回 {rx:0,tx:0}。
  Future<Map<String, int>> getAppTraffic() async {
    try {
      final value = await _channel.invokeMapMethod<String, int>('getAppTraffic');
      if (value == null) return {'rx': 0, 'tx': 0};
      return {
        'rx': value['rx'] ?? 0,
        'tx': value['tx'] ?? 0,
      };
    } on MissingPluginException {
      return {'rx': 0, 'tx': 0};
    }
  }
}
