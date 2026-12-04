import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/client.dart';
import 'core/clash_manager.dart';
import 'core/constants.dart';
import 'core/download_manager.dart';
import 'core/vpn_bridge.dart';
import 'state/app_state.dart';
import 'ui/app.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
  ));

  final prefs = await SharedPreferences.getInstance();
  final client = PixivClient(prefs: prefs)..init();
  final downloads = DownloadManager(client);
  final clash = ClashManager(prefs)..init();

  // 恢复加速配置：Clash mixed-port 优先（订阅已内置时）
  final host = prefs.getString(PrefKeys.proxyHost) ?? '';
  final port = prefs.getInt(PrefKeys.proxyPort) ?? 10809;
  // 默认直连，只有用户显式开启过加速才恢复代理配置
  if (prefs.getBool(PrefKeys.accelerateEnabled) ?? false) {
    client.setAcceleration(enabled: true, proxyHost: host, proxyPort: port);
    if (AccelerateModeX.from(prefs.getString(PrefKeys.accelerateMode)) ==
        AccelerateMode.vpn) {
      VpnBridge.instance.start(host: host, port: port);
    }
  }

  runApp(
    MultiProvider(
      providers: [
        Provider<PixivClient>.value(value: client),
        ChangeNotifierProvider<DownloadManager>.value(value: downloads),
        ChangeNotifierProvider<ClashManager>.value(value: clash),
        ChangeNotifierProvider<AppState>(
          create: (_) => AppState.create(
              client: client, downloads: downloads, prefs: prefs),
        ),
      ],
      child: const PixivApp(),
    ),
  );
}
