import 'dart:convert';

class ApiConstants {
  // api.pixiv.net 在国内网络下 TLS 握手常被掐断（即使走代理节点也一样），
  // 而官方 App 使用的 app-api.pixiv.net 域名可达。改用后者。
  static const String baseUrl = 'https://app-api.pixiv.net';
  static const String authUrl = 'https://oauth.secure.pixiv.net/auth/token';
  // PKCE 登录页。challenge 由 PixivClient.createPkce() 生成后填入 URL。
  static const String webViewLoginUrl =
      'https://app-api.pixiv.net/web/v1/login';

  // 凭据以 base64 存储，避免明文随 APK 分发被直接检索到。
  // 注意：这只是提高提取门槛，客户端凭据本质上无法完全隐藏。
  static const String _clientIdB64 = 'TU9CckJEUzhibGJhdW9TY2swWmZEYnR1enB5VA==';
  static const String _clientSecretB64 =
      'bHNBQ3lDRDk0RmhEVXRHVFhpM1F6Y0ZFMnVVMWhxdERhS2VxcmR3ag==';
  static String get clientId => utf8.decode(base64.decode(_clientIdB64));
  static String get clientSecret =>
      utf8.decode(base64.decode(_clientSecretB64));
  static const String redirectUri =
      'https://app-api.pixiv.net/web/v1/users/auth/pixiv/callback';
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
  /// 已内置的 Clash 订阅（base64 存储，避免 token 明文随 APK 分发）。
  static const String _subUrlB64 =
      'aHR0cHM6Ly9zdWIxLnNtYWxsc3RyYXdiZXJyeS5jb20vYXBpL3YxL2NsaWVudC9zdWJzY3JpYmU/dG9rZW49ZDQ0OTQ3NTc0ODE1MWM0YzRmYjMwYTUxNTg1YWFhOGU=';
  static String get builtInSubscriptionUrl =>
      utf8.decode(base64.decode(_subUrlB64));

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
  static const downloadConcurrency = 'download.concurrency';

  // 通知栏实时网速
  static const notifySpeed = 'notify.speed';

  // 内容过滤
  static const filterEnabled = 'filter.enabled';
  static const filterTags = 'filter.tags';
  static const filterTitle = 'filter.title';
  static const filterOfficial = 'filter.official';
  static const filterLowQuality = 'filter.low_quality';
  static const filterFakeComic = 'filter.fake_comic';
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
        'auto' => AccelerateMode.auto,
        _ => AccelerateMode.off,
      };
}
