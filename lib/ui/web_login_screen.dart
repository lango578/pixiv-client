import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';

import '../core/client.dart';
import '../core/constants.dart';
import 'theme.dart';

/// App 内 OAuth PKCE 登录页。
/// 用内置 WebView 打开 Pixiv 登录页，拦截带回 code 的跳转后换取 token。
class WebLoginScreen extends StatefulWidget {
  const WebLoginScreen({super.key});

  @override
  State<WebLoginScreen> createState() => _WebLoginScreenState();
}

class _WebLoginScreenState extends State<WebLoginScreen> {
  late final String _verifier;
  late final String _challenge;
  late final String _loginUrl;

  int _progress = 0;
  bool _busy = false;
  bool _handlingCode = false;
  String? _error;
  InAppWebViewController? _webController;

  // Pixiv 回调可能落在 accounts.pixiv.net/post-redirect?code=...，
  // 也可能落在 pixiv://account/login?code=... 或 URL fragment。
  static final RegExp _codePattern = RegExp(r'(?:[?&#]|^)code=([^&#\s]+)');

  @override
  void initState() {
    super.initState();
    final pkce = PixivClient.createPkce();
    _verifier = pkce.$1;
    _challenge = pkce.$2;
    _loginUrl = Uri.parse(ApiConstants.webViewLoginUrl).replace(
      queryParameters: <String, String>{
        'code_challenge': _challenge,
        'code_challenge_method': 'S256',
        'client': 'pixiv-android',
      },
    ).toString();
  }

  /// 只接受 Pixiv 登录回调来源，避免把任意页面上的 code= 当授权码。
  static bool _isPixivCallback(Uri uri) {
    final host = uri.host.toLowerCase();
    return uri.scheme.toLowerCase() == 'pixiv' ||
        host == 'accounts.pixiv.net' ||
        (host == 'app-api.pixiv.net' && uri.path.contains('/callback'));
  }

  static String? _extractCode(String? rawUrl) {
    if (rawUrl == null || rawUrl.isEmpty) return null;
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || !_isPixivCallback(uri)) return null;

    final fromQuery = uri.queryParameters['code'];
    if (fromQuery != null && fromQuery.isNotEmpty) {
      return Uri.decodeComponent(fromQuery);
    }

    final fragmentParams = Uri.splitQueryString(uri.fragment);
    final fromFragment = fragmentParams['code'];
    if (fromFragment != null && fromFragment.isNotEmpty) {
      return Uri.decodeComponent(fromFragment);
    }

    final match = _codePattern.firstMatch(rawUrl);
    final fallback = match?.group(1);
    if (fallback != null && fallback.isNotEmpty) {
      return Uri.decodeComponent(fallback);
    }
    return null;
  }

  Future<void> _handleCode(String code) async {
    if (_handlingCode) return;
    _handlingCode = true;
    // 先取 client，避免 await 之后再访问 BuildContext。
    final client = context.read<PixivClient>();
    if (mounted) setState(() => _busy = true);
    try {
      await client.loginWithCode(code, _verifier);
      // 成功路径保持 _handlingCode=true：页面即将 pop，避免 onLoadStart 二次触发。
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      _handlingCode = false; // 允许失败后重新登录。
      if (mounted) setState(() => _error = '登录失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    try {
      ProxyController.instance().clearProxyOverride().catchError((_) {
        // 平台/低版本不支持时静默跳过。
      });
    } catch (_) {
      // 平台实现不可用等同步异常同样静默跳过。
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final handler = _handleCode;
    return Scaffold(
      appBar: AppBar(
        title: const Text('登录 Pixiv'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: '关闭',
          onPressed: () => Navigator.of(context).pop(false),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: _progress < 100 && !_busy
              ? LinearProgressIndicator(value: _progress / 100)
              : const SizedBox(height: 3),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Text(
                '在网页中登录你的 Pixiv 账号，登录完成后会自动返回 App。',
                style: TextStyle(fontSize: 13, color: AppTheme.subtext),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(_error!,
                          style: const TextStyle(fontSize: 12, color: Colors.red)),
                    ),
                    TextButton(
                      onPressed: () {
                        setState(() => _error = null);
                        _webController?.reload();
                      },
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: Stack(
                children: [
                  InAppWebView(
                    initialSettings: InAppWebViewSettings(
                      userAgent: 'PixivAndroidApp/6.0.0',
                      javaScriptEnabled: true,
                    ),
                    onWebViewCreated: (controller) async {
                      _webController = controller;
                      // 关键：先设代理，再加载登录页。否则首屏走直连（国内打不开）→ 灰屏。
                      try {
                        await ProxyController.instance().setProxyOverride(
                          settings: ProxySettings(
                            proxyRules: <ProxyRule>[
                              ProxyRule(url: ClashConfig.defaultMixedPort),
                            ],
                          ),
                        );
                      } catch (_) {
                        // Android 之外的平台或低版本 WebView 不支持时静默跳过。
                      }
                      // 代理设置完成后才加载，确保登录页走内核。
                      controller.loadUrl(urlRequest: URLRequest(url: WebUri(_loginUrl)));
                    },
                    onLoadError: (controller, url, code, message) {
                      if (mounted) {
                        setState(() => _error = '页面加载失败（$code）：$message。请确认内置加速已开启后重试。');
                      }
                    },
                    onLoadHttpError: (controller, url, statusCode, description) {
                      if (mounted && statusCode >= 400) {
                        setState(() => _error = '登录页返回 $statusCode，请稍后重试。');
                      }
                    },
                    shouldOverrideUrlLoading: (controller, navigationAction) async {
                      final code = _extractCode(
                        navigationAction.request.url?.toString(),
                      );
                      if (code != null) {
                        await handler(code);
                        return NavigationActionPolicy.CANCEL;
                      }
                      return NavigationActionPolicy.ALLOW;
                    },
                    onLoadStart: (controller, url) {
                      final code = _extractCode(url?.toString());
                      if (code != null) handler(code);
                    },
                    onProgressChanged: (controller, progress) {
                      if (!_busy && mounted) {
                        setState(() => _progress = progress);
                      }
                    },
                  ),
                  if (_busy)
                    const ColoredBox(
                      color: Color(0x55FFFFFF),
                      child: Center(
                        child: CircularProgressIndicator(),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
