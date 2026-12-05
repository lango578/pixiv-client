import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/illust.dart';
import '../models/novel.dart';
import '../models/user.dart';
import 'constants.dart';
import 'log_center.dart';

class AuthTokens {
  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;
  final int? userId;

  const AuthTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    this.userId,
  });

  bool get isExpired =>
      DateTime.now().isAfter(expiresAt.subtract(const Duration(minutes: 2)));
}

/// Pixiv OAuth2 客户端（PKCE + Refresh Token 自动续期）
class PixivClient {
  PixivClient({Dio? dio, Dio? imageDio, SharedPreferences? prefs})
      : _prefs = prefs,
        _dio = dio ?? Dio(),
        _imageDio = imageDio ?? Dio(),
        _auth = Dio() {
    _configure(_dio, withAuth: true);
    _configure(_imageDio, withAuth: false);
    _configureAuth();
  }

  final Dio _dio;
  final Dio _imageDio;
  /// OAuth（code→token / refresh 续期）专用 Dio，与业务 Dio 一样受 applyProxy 管理。
  final Dio _auth;
  SharedPreferences? _prefs;
  AuthTokens? _tokens;
  Future<AuthTokens?>? _refreshing;
  String? _proxyHost;
  int _proxyPort = 10809;
  bool _accelerate = false;

  /// 登录态变化（登录成功写盘 / 退出清盘）后回调，上层据此刷新 UI。
  VoidCallback? onAuthChanged;

  /// 连续请求失败时回调，上层可自动切换节点。60 秒节流在拦截器内处理。
  VoidCallback? onSlowNetwork;
  /// token 续期最终失败时回调（无 refresh token / 网络或服务端错误），
  /// 上层可据此提示用户重新登录，避免 refresh() 静默返回 null 导致掉登录无感知。
  void Function(String reason)? onRefreshFailed;
  String? _lastRefreshError;
  int _consecutiveFailures = 0;
  DateTime _lastSlowNotify = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> init() async {
    _prefs ??= await SharedPreferences.getInstance();
    final p = _prefs!;
    final access = p.getString(PrefKeys.accessToken);
    final refresh = p.getString(PrefKeys.refreshToken);
    if (access != null && refresh != null) {
      _tokens = AuthTokens(
        accessToken: access,
        refreshToken: refresh,
        expiresAt: DateTime.fromMillisecondsSinceEpoch(
            p.getInt(PrefKeys.expiresAt) ?? 0),
        userId: p.getInt(PrefKeys.userId),
      );
    }
    // 默认直连：内核未启动时若默认开代理，会导致所有请求 Connection refused。
    _accelerate = p.getBool(PrefKeys.accelerateEnabled) ?? false;
    _proxyHost = p.getString(PrefKeys.proxyHost);
    _proxyPort = p.getInt(PrefKeys.proxyPort) ?? 10809;
    await applyProxy();
  }

  bool get isLoggedIn => _tokens != null;
  AuthTokens? get tokens => _tokens;

  void _configure(Dio dio, {required bool withAuth}) {
    dio.options = BaseOptions(
      baseUrl: ApiConstants.baseUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      headers: {
        'User-Agent': ApiConstants.userAgent,
        'App-Version': '5.0.234',
        'Accept-Language': 'zh-CN',
      },
      validateStatus: (s) => s != null && s >= 200 && s < 400,
    );
    if (withAuth) {
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) async {
          final t = await ensureToken();
          if (t != null) {
            options.headers['Authorization'] = 'Bearer ${t.accessToken}';
          }
          handler.next(options);
        },
        onError: (e, handler) async {
          // 连续请求失败时通知上层自动换节点（60 秒节流）
          _consecutiveFailures++;
          final now = DateTime.now();
          if (_consecutiveFailures >= 2 &&
              onSlowNetwork != null &&
              now.difference(_lastSlowNotify) > const Duration(seconds: 60)) {
            _lastSlowNotify = now;
            _consecutiveFailures = 0;
            try { onSlowNetwork?.call(); } catch (_) {}
          }
          if (e.response?.statusCode == 401 && _tokens != null) {
            _tokens = null;
            final t = await refresh();
            if (t != null) {
              final opts = e.requestOptions..headers['Authorization'] = 'Bearer ${t.accessToken}';
              try {
                handler.resolve(await _dio.fetch(opts));
                return;
              } catch (_) {}
            }
          }
          handler.next(e);
        },
      ));
    }
  }

  /// 从 OAuth 回调透出的 authorization code 换取 token（PKCE）
  Future<AuthTokens> loginWithCode(String code, String codeVerifier) async {
    final body = <String, String>{
      'client_id': ApiConstants.clientId,
      'client_secret': ApiConstants.clientSecret,
      'code': code,
      'code_verifier': codeVerifier,
      'grant_type': 'authorization_code',
      'redirect_uri': ApiConstants.redirectUri,
      'include_policy': 'true',
    };
    final r = await _auth.post('/auth/token', data: body);
    return _saveTokens(r.data as Map<String, dynamic>);
  }

  /// Devicecode 简化登录：用户粘贴 browser 给出的 code（第三方客户端常见做法）
  Future<AuthTokens> loginWithRefreshToken(String refreshToken) async {
    final body = <String, String>{
      'client_id': ApiConstants.clientId,
      'client_secret': ApiConstants.clientSecret,
      'refresh_token': refreshToken,
      'grant_type': 'refresh_token',
      'include_policy': 'true',
    };
    final r = await _auth.post('/auth/token', data: body);
    // 校验通过（拿到有效令牌）后才由 _saveTokens 写盘；
    // 响应缺 refresh_token 时沿用本次传入的 token。
    final data = Map<String, dynamic>.from(r.data as Map);
    data.putIfAbsent('refresh_token', () => refreshToken);
    return _saveTokens(data);
  }

  void _configureAuth() {
    _auth.options = BaseOptions(
      baseUrl: ApiConstants.authUrl.replaceFirst('/auth/token', ''),
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      headers: {'User-Agent': ApiConstants.userAgent},
      validateStatus: (s) => s != null && s < 500,
    );
  }

  Future<AuthTokens?> ensureToken() async {
    final t = _tokens;
    if (t == null) return null;
    if (!t.isExpired) return t;
    return refresh();
  }

  /// 最近一次续期失败的原因（成功续期或退出登录后清空）。
  String? get lastRefreshError => _lastRefreshError;

  Future<AuthTokens?> refresh() async {
    if (_refreshing != null) return _refreshing!;
    _lastRefreshError = null;
    _refreshing = _doRefresh();
    try {
      final t = await _refreshing!;
      final reason = _lastRefreshError;
      if (t == null && reason != null) {
        // 明确提示上层：续期失败，需要重新登录（不再静默掉登录）。
        debugPrint('token 续期失败：$reason，请重新登录');
        LogCenter.instance.add('ERROR', 'token 续期失败：$reason');
        try { onRefreshFailed?.call(reason); } catch (_) {}
      }
      return t;
    } finally {
      _refreshing = null;
    }
  }

  void _recordRefreshFailure(String reason) {
    _lastRefreshError = reason;
    debugPrint('refresh token 失败: $reason');
    LogCenter.instance.add('ERROR', 'refresh token 失败: $reason');
  }

  Future<AuthTokens?> _doRefresh() async {
    final old = _tokens?.refreshToken;
    if (old == null) {
      _recordRefreshFailure('没有可用的 refresh token，请重新登录');
      return null;
    }
    try {
      final t = await loginWithRefreshToken(old);
      _lastRefreshError = null;
      return t;
    } catch (e) {
      _recordRefreshFailure(e.toString());
      return null;
    }
  }

  Future<AuthTokens> _saveTokens(Map<String, dynamic> j) async {
    // 登录失败时服务端返回错误体（含 error/message，没有 access_token）。
    // 直接 `as String` 会把 null 强转崩溃（type 'Null' is not a subtype of type 'String'）。
    // 这里先校验，抛带服务端信息的明确异常，由上层显示友好错误而不是崩溃。
    final rawAccess = j['access_token'];
    if (rawAccess is! String || rawAccess.isEmpty) {
      final err = j['error'] ?? j['message'] ?? j['error_description'];
      final detail = (err is String && err.isNotEmpty) ? err : '未知错误';
      throw FormatException('登录失败：$detail');
    }
    final rawRefresh = j['refresh_token'];
    final expires = DateTime.now().add(
        Duration(seconds: (j['expires_in'] as num?)?.toInt() ?? 3600));
    final t = AuthTokens(
      accessToken: rawAccess,
      refreshToken: (rawRefresh is String && rawRefresh.isNotEmpty)
          ? rawRefresh
          : (_tokens?.refreshToken ?? ''),
      expiresAt: expires,
      userId: (j['user']?['id'] is int) ? j['user']['id'] as int : null,
    );
    _tokens = t;
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(PrefKeys.accessToken, t.accessToken);
    await _prefs!.setString(PrefKeys.refreshToken, t.refreshToken);
    await _prefs!.setInt(PrefKeys.expiresAt, expires.millisecondsSinceEpoch);
    if (t.userId != null) await _prefs!.setInt(PrefKeys.userId, t.userId!);
    onAuthChanged?.call();
    return t;
  }

  Future<void> logout() async {
    _tokens = null;
    _lastRefreshError = null;
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.remove(PrefKeys.accessToken);
    await _prefs!.remove(PrefKeys.refreshToken);
    await _prefs!.remove(PrefKeys.expiresAt);
    await _prefs!.remove(PrefKeys.userId);
    onAuthChanged?.call();
  }

  // ---------------- API ----------------

  Future<Map<String, dynamic>> _getJson(String path,
      {Map<String, dynamic>? queryParameters}) async {
    final r = await _dio.get(path, queryParameters: queryParameters);
    return Map<String, dynamic>.from(r.data as Map);
  }

  Map<String, dynamic> _requireObject(
      Map<String, dynamic> body, String key, String message) {
    final value = body[key];
    if (value is! Map) throw FormatException(message);
    return Map<String, dynamic>.from(value);
  }

  Future<List<Illust>> illustFeed({
    String restrict = 'all',
    int offset = 0,
    int limit = 20,
  }) async {
    final body = await _getJson('/v1/illust/recommended', queryParameters: {
      'restrict': restrict,
      'offset': offset,
      'limit': limit,
      'include_ranking_label': true,
      'filter': 'for_ios',
    });
    return Illust.listFromJson(body);
  }

  Future<List<Illust>> newIllusts({int offset = 0, int limit = 20}) async {
    final body = await _getJson('/v1/illust/new', queryParameters: {
      'restrict': 'all',
      'offset': offset,
      'limit': limit,
    });
    return Illust.listFromJson(body);
  }

  Future<List<Illust>> followingIllusts({int offset = 0, int limit = 20}) async {
    final body = await _getJson('/v1/illust/follow', queryParameters: {
      'restrict': 'all',
      'offset': offset,
      'limit': limit,
    });
    return Illust.listFromJson(body);
  }

  Future<List<Novel>> novelFeed({int offset = 0, int limit = 20}) async {
    final body = await _getJson('/v1/novel/recommended', queryParameters: {
      'include_privacy_policy': true,
      'filter': 'for_android',
      'include_ranking_novels': true,
      'offset': offset,
      'limit': limit,
    });
    return Novel.listFromJson(body);
  }

  Future<List<Novel>> searchNovels(String word, {int offset = 0}) async {
    final body = await _getJson('/v1/search/novel', queryParameters: {
      'word': word,
      'offset': offset,
      'limit': 20,
      'filter': 'for_android',
    });
    return Novel.listFromJson(body);
  }

  Future<String> novelText(int novelId) async {
    final body =
        await _getJson('/v1/novel/text', queryParameters: {'novel_id': novelId});
    return (body['novel_text'] ?? '') as String;
  }

  Future<List<Illust>> ranking({
    required String mode,
    int offset = 0,
    int limit = 20,
  }) async {
    final body = await _getJson('/v1/ranking/illust', queryParameters: {
      'mode': mode,
      'offset': offset,
      'limit': limit,
      'filter': 'for_ios',
    });
    return Illust.listFromJson(body);
  }

  Future<List<Illust>> search(String keyword,
      {int offset = 0,
      int limit = 20,
      String sort = 'date_desc',
      String? target}) async {
    final body = await _getJson('/v1/search/illust', queryParameters: {
      'word': keyword,
      'offset': offset,
      'limit': limit,
      'sort': sort,
      'search_target': target ?? 'partial_match_for_tags',
      'filter': 'for_ios',
    });
    return Illust.listFromJson(body);
  }

  Future<List<Illust>> userIllusts(int userId,
      {int offset = 0, int limit = 20, String type = 'illust'}) async {
    final body = await _getJson('/v1/user/illusts', queryParameters: {
      'user_id': userId,
      'offset': offset,
      'limit': limit,
      'type': type,
      'filter': 'for_ios',
    });
    return Illust.listFromJson(body);
  }

  /// 用户搜索预览：作者 + 该作者最新作品，直接对应 /v1/search/user 的 user_previews。
  Future<List<UserPreview>> searchUserPreviews(String word,
      {int offset = 0}) async {
    final body = await _getJson('/v1/search/user', queryParameters: {
      'word': word,
      'offset': offset,
      'limit': 20,
      'filter': 'for_ios',
    });
    final list = (body['user_previews'] as List?) ?? const [];
    return list
        .whereType<Map>()
        .map((e) => UserPreview.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// 只取作者的用户搜索，保留给只需要 PixivUser 的调用方。
  Future<List<PixivUser>> searchUsers(String word) async =>
      (await searchUserPreviews(word)).map((e) => e.user).toList();

  Future<List<Novel>> userNovels(int userId,
      {int offset = 0, int limit = 20}) async {
    final body = await _getJson('/v1/user/novels', queryParameters: {
      'user_id': userId,
      'offset': offset,
      'limit': limit,
      'filter': 'for_android',
    });
    return Novel.listFromJson(body);
  }

  Future<List<Illust>> bookmarks({int? userId, int offset = 0}) async {
    final path = userId == null
        ? '/v1/illust/bookmark/list'
        : '/v1/user/bookmarks/illust';
    final q = <String, dynamic>{
      'restrict': 'public',
      'offset': offset,
      'limit': 20,
      'filter': 'for_ios',
    };
    if (userId != null) q['user_id'] = userId;
    return Illust.listFromJson(await _getJson(path, queryParameters: q));
  }

  Future<Illust> detail(int id) async {
    final body = await _getJson('/v1/illust/detail', queryParameters: {
      'illust_id': id,
      'filter': 'for_ios',
    });
    return Illust.fromJson(
        _requireObject(body, 'illust', '作品数据格式异常，请稍后重试'));
  }

  Future<UgoiraMeta> ugoiraMeta(int id) async {
    final body = await _getJson('/v1/ugoira/metadata', queryParameters: {
      'illust_id': id,
    });
    return UgoiraMeta.fromJson(
        _requireObject(body, 'ugoira_meta', '作品数据格式异常，请稍后重试'));
  }

  Future<PixivUser> userDetail(int id) async {
    final body = await _getJson('/v1/user/detail', queryParameters: {
      'user_id': id,
      'filter': 'for_ios',
    });
    return PixivUser.fromJson(
        _requireObject(body, 'user', '用户数据格式异常，请稍后重试'));
  }

  Future<void> bookmark(int illustId, {bool add = true}) async {
    if (add) {
      await _dio.post('/v1/illust/bookmark/add', data: {
        'illust_id': illustId,
        'restrict': 'public',
        'tags': '',
      });
    } else {
      await _dio.post('/v1/illust/bookmark/delete', data: {
        'illust_id': illustId,
      });
    }
  }

  Future<void> follow(int userId, {bool add = true}) async {
    if (add) {
      await _dio.post('/v1/user/follow/add', data: {
        'user_id': userId,
        'restrict': 'public',
      });
    } else {
      await _dio.post('/v1/user/follow/delete', data: {'user_id': userId});
    }
  }

  /// 下载器用：拿到带鉴权的图片字节流（支持后台分片 / 进度回调）
  Stream<List<int>> imageBytes(String url,
      {void Function(int received, int total)? onProgress,
      CancelToken? cancelToken}) async* {
    final r = await _imageDio.get<List<int>>(
      url,
      cancelToken: cancelToken,
      onReceiveProgress: (received, total) => onProgress?.call(received, total),
      options: Options(responseType: ResponseType.bytes, followRedirects: true),
    );
    if (r.data != null) yield r.data!;
  }

  /// 给 cached_network_image 用的带鉴权请求头
  Map<String, String> imageHeaders() =>
      _tokens == null ? const {} : {'Authorization': 'Bearer ${_tokens!.accessToken}'};

  /// 由 ClashManager 驱动：把 Pixiv 流量指向本机 Clash mixed-port。
  /// Clash 内核按订阅规则决定节点，Dart 只负责域名分流。
  /// 只允许本机回环地址作为代理目标，防止把 Pixiv 流量导向远程恶意代理。
  static bool _isLoopback(String h) {
    final lower = h.toLowerCase().trim();
    return lower == 'localhost' ||
        lower == '127.0.0.1' ||
        lower.startsWith('127.') ||
        lower == '::1' ||
        lower == '[::1]';
  }

  Future<void> useClashMixedPort({
    required String host,
    required int port,
    bool enabled = true,
  }) async {
    // 内核就跑在本机，强制回环，忽略任何远程主机配置
    final safeHost = _isLoopback(host) ? host : '127.0.0.1';
    _accelerate = enabled;
    _proxyHost = safeHost;
    _proxyPort = port;
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setBool(PrefKeys.accelerateEnabled, enabled);
    await _prefs!.setString(PrefKeys.proxyHost, host);
    await _prefs!.setInt(PrefKeys.proxyPort, port);
    await applyProxy();
  }

  // ---------------- 加速层 ----------------

  Future<void> setAcceleration({
    required bool enabled,
    String? proxyHost,
    int? proxyPort,
  }) async {
    _accelerate = enabled;
    if (proxyHost != null) {
      _proxyHost = _isLoopback(proxyHost) ? proxyHost : '127.0.0.1';
    }
    if (proxyPort != null) _proxyPort = proxyPort;
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setBool(PrefKeys.accelerateEnabled, enabled);
    if (proxyHost != null) await _prefs!.setString(PrefKeys.proxyHost, proxyHost);
    if (proxyPort != null) await _prefs!.setInt(PrefKeys.proxyPort, proxyPort);
    await applyProxy();
  }

  /// 是否属于必须走代理的 Pixiv 域名。oauth.secure.pixiv.net 虽以 pixiv.net
  /// 结尾，仍显式列出，保证 token 换取 / 续期在受限网络下也可用。
  static bool _needProxyFor(Uri uri) {
    final h = uri.host.toLowerCase();
    return h == 'oauth.secure.pixiv.net' ||
        h.endsWith('pixiv.net') ||
        h.endsWith('pixivusercontent.com') ||
        h.endsWith('pximg.net');
  }

  Future<void> applyProxy() async {
    if (!_accelerate || _proxyHost == null || _proxyHost!.isEmpty) {
      _dio.httpClientAdapter = IOHttpClientAdapter();
      _imageDio.httpClientAdapter = IOHttpClientAdapter();
      _auth.httpClientAdapter = IOHttpClientAdapter();
      return;
    }
    final adapter = IOHttpClientAdapter(createHttpClient: () {
      final client = HttpClient();
      client.findProxy = (uri) {
        // 仅对 Pixiv 域名走代理，其它直连，避免全局拖慢
        return _needProxyFor(uri)
            ? 'PROXY $_proxyHost:$_proxyPort'
            : HttpClient.findProxyFromEnvironment(uri);
      };
      // SOCKS/HTTP 代理只做隧道转发，TLS 仍由两端校验，绝不关闭证书校验。
      return client;
    });
    _dio.httpClientAdapter = adapter;
    _imageDio.httpClientAdapter = IOHttpClientAdapter(createHttpClient: () {
      final c = HttpClient();
      c.findProxy = (uri) => 'PROXY $_proxyHost:$_proxyPort';
      return c;
    });
    // P0-1：auth dio 之前每次 new Dio()，未套 adapter，受限网络下登录/续期直连卡死。
    // OAuth 只走白名单代理，不影响其它请求。
    _auth.httpClientAdapter = adapter;
  }

  /// 生成 PKCE code_verifier / code_challenge 的辅助函数
  static (String verifier, String challenge) createPkce() {
    // RFC 7636: verifier 必须是 43-128 字符的 high-entropy URL-safe 字符串。
    // 32 字节 CSPRNG 经 base64url 编码去填充后正好 43 字符（256 bit 熵）。
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    final verifier = base64Url.encode(bytes).replaceAll('=', '');
    final digest = sha256.convert(ascii.encode(verifier));
    final challenge = base64Url.encode(digest.bytes).replaceAll('=', '');
    return (verifier, challenge);
  }
}
