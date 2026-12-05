import 'package:flutter/services.dart';

/// 通知栏实时网速的原生桥。
///
/// 对应 Android `SpeedNotificationService.kt`，MethodChannel：
/// `com.example.pixiv_client/speed_notify`。
class SpeedNotify {
  static const MethodChannel _channel =
      MethodChannel('com.example.pixiv_client/speed_notify');

  static final SpeedNotify instance = SpeedNotify._();
  SpeedNotify._();

  /// 启动常驻通知；Android 13+ 首次会弹出 POST_NOTIFICATIONS 权限请求。
  /// 返回 false 表示用户拒绝或原生层不可用。
  Future<bool> start() async {
    try {
      final value = await _channel.invokeMethod<bool>('start');
      return value ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// 停止常驻通知并结束前台服务。
  Future<bool> stop() async {
    try {
      final value = await _channel.invokeMethod<bool>('stop');
      return value ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// 更新通知内容；rx/tx 单位：字节/秒。
  Future<bool> updateSpeed(num rx, num tx) async {
    try {
      final value = await _channel.invokeMethod<bool>('updateSpeed', <String, num>{
        'rxSpeed': rx,
        'txSpeed': tx,
      });
      return value ?? false;
    } on MissingPluginException {
      return false;
    }
  }
}
