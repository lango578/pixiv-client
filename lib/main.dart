import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/client.dart';
import 'core/clash_manager.dart';
import 'core/constants.dart';
import 'core/download_manager.dart';
import 'core/filter_config.dart';
import 'core/history_store.dart';
import 'core/log_center.dart';
import 'core/speed_monitor.dart';
import 'core/speed_notify.dart';
import 'state/app_state.dart';
import 'ui/app.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LogCenter.instance.init();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
  ));

  final prefs = await SharedPreferences.getInstance();

  // 加载本机浏览记录缓存（只含元数据）。
  await HistoryStore.instance.init(prefs: prefs);

  // 加载内容过滤配置（供数据层 listFromJson 使用）。
  await FilterConfig.instance.init(prefs: prefs);

  // 加速开关默认打开；是否真正走代理取决于内置内核能否启动。
  if (prefs.getBool(PrefKeys.accelerateEnabled) == null) {
    await prefs.setBool(PrefKeys.accelerateEnabled, true);
  }

  final client = PixivClient(prefs: prefs);
  await client.init();
  final downloads = DownloadManager(client);
  final clash = ClashManager(prefs);

  // 网络连续失败时自动切到最快节点（client 内部 60 秒节流）。
  // clash 实例已经构造好，设置回调本身很轻，留在首帧前。
  client.onSlowNetwork = () async {
    final ok = await clash.autoSwitchOnSlow();
    final message = ok ? '网络变慢，已自动切换节点' : '网络变慢，自动切换节点失败';
    debugPrint(message);
    LogCenter.instance.add('APP', message);
  };

  runApp(
    MultiProvider(
      providers: [
        Provider<PixivClient>.value(value: client),
        ChangeNotifierProvider<DownloadManager>.value(value: downloads),
        ChangeNotifierProvider<ClashManager>.value(value: clash),
        ChangeNotifierProvider<AppState>(
          create: (_) => AppState.create(
            client: client,
            downloads: downloads,
            prefs: prefs,
          ),
        ),
      ],
      child: const PixivApp(),
    ),
  );

  // 首帧之后再拉起前台服务与内置内核，避免订阅拉取 / 内核解压阻塞首帧。
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (prefs.getBool(PrefKeys.notifySpeed) ?? false) {
      unawaited(_restoreSpeedNotify());
    }
    unawaited(_bootstrapClash(client, clash, prefs));
  });
}

Future<void> _restoreSpeedNotify() async {
  try {
    final started = await SpeedNotify.instance.start();
    if (!started) {
      debugPrint('通知栏网速前台服务恢复失败');
      LogCenter.instance.add('APP', '通知栏网速前台服务恢复失败');
      return;
    }
    await SpeedMonitor.instance.start();
  } catch (e) {
    debugPrint('通知栏网速前台服务恢复异常：$e');
    LogCenter.instance.add('ERROR', e);
  }
}

/// 首帧后异步启动内置内核：拉订阅 + 解压 60MB 内核 + 设置代理。
/// 失败时静默降级为直连，保证 App 始终可用。
Future<void> _bootstrapClash(
  PixivClient client,
  ClashManager clash,
  SharedPreferences prefs,
) async {
  try {
    await clash.init();
    if (clash.hasUsableProfile) {
      final started = await clash.startCore();
      if (started) {
        // 内核 mixed-port 默认即 127.0.0.1:7890，这里跟随订阅解析出的实际端口。
        await client.useClashMixedPort(
          host: '127.0.0.1',
          port: clash.proxyPort,
        );
        await prefs.setBool(PrefKeys.accelerateEnabled, true);
        await prefs.setString(PrefKeys.accelerateMode, 'proxy');
      } else {
        await _useDirectSilently(client, prefs,
            '内置内核启动失败，本次启动直连：${clash.error ?? "未知原因"}');
      }
    } else {
      await _useDirectSilently(
        client,
        prefs,
        '没有可用订阅，本次启动直连：${clash.error ?? "未知原因"}',
      );
    }
  } catch (e) {
    await _useDirectSilently(client, prefs, '启动内置内核异常，本次启动直连：$e');
  }
}

/// 内核不可用时静默降级为直连：运行时关掉代理、模式记为 off，
/// 但保留默认开启的加速开关，下一次启动若内核可用仍会自动接管。
Future<void> _useDirectSilently(
  PixivClient client,
  SharedPreferences prefs,
  String reason,
) async {
  await client.setAcceleration(enabled: false);
  await prefs.setBool(PrefKeys.accelerateEnabled, true);
  await prefs.setString(PrefKeys.accelerateMode, 'off');
  debugPrint(reason);
  LogCenter.instance.add('APP', reason);
}
