class ApiConstants {
  static const String baseUrl = 'https://api.pixiv.net';
  static const String authUrl = 'https://oauth.secure.pixiv.net/auth/token';
  static const String webViewLoginUrl =
      'https://accounts.pixiv.net/login?return_to=https%3A%2F%2Fwww.pixiv.net%2F&lang=zh&view_mode=pc';

  /// Pixiv 公开 Web/App 客户端标识（PKCE 用）
  static const String clientId = 'MOBrBDS8blbauoSck0ZfDbtuzpyT';
  static const String clientSecret = 'lsACyCD94FhDUtGTXi3QxcQEHvvaNwBu\'DSaWxoUQy4=';
  static const String redirectUri = 'https://secure.pixiv.net/login.php';
  static const String userAgent =
      'PixivAndroidApp/5.0.234 (Android 11; Pixel 5)';

  static const List<String> scopes = [
    'read_illusts',
    'write_illusts',
    'read_profile',
    'write_profile',
  ];
}

/// 内置 Clash 订阅地址。
/// 用户给出 https 链接后，只替换这一处常量即可随 App 内置生效。
/// 留空时可在设置页手动填写。
class ClashConfig {
  /// 已内置的 Clash 订阅（纯 YAML，mixed-port 7890，含 vless/trojan 节点）。
  static const String builtInSubscriptionUrl =
      'https://sub1.smallstrawberry.com/api/v1/client/subscribe'
      '?token=d449475748151c4c4fb30a51585aaa8e';

  /// 内置 Clash 内核的本地混合端口（HTTP + SOCKS5 同端口）。
  static const String defaultMixedPort = '127.0.0.1:7890';
}

class PrefKeys {
  static const clashSubscriptionUrl = 'clash.subscription_url';
  static const clashSelectedNode = 'clash.selected_node';
  static const clashProfile = 'clash.profile_yaml';
  static const accessToken = 'auth.access_token';
  static const refreshToken = 'auth.refresh_token';
  static const expiresAt = 'auth.expires_at';
  static const userId = 'auth.user_id';
  static const accelerateEnabled = 'vpn.enabled';
  static const accelerateMode = 'vpn.mode';
  static const proxyHost = 'vpn.proxy_host';
  static const proxyPort = 'vpn.proxy_port';
  static const downloadDir = 'download.dir';
}

enum AccelerateMode { off, auto, proxy, vpn }

extension AccelerateModeX on AccelerateMode {
  String get label => switch (this) {
        AccelerateMode.off => '直连',
        AccelerateMode.auto => '智能加速',
        AccelerateMode.proxy => 'HTTP/SOCKS 代理',
        AccelerateMode.vpn => '内置 VPN 隧道',
      };

  static AccelerateMode from(String? v) => switch (v) {
        'proxy' => AccelerateMode.proxy,
        'vpn' => AccelerateMode.vpn,
        'off' => AccelerateMode.off,
        _ => AccelerateMode.auto,
      };
}
