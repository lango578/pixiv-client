import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';

import '../core/clash_manager.dart';
import '../core/client.dart';
import '../core/error_text.dart';
import '../core/constants.dart';
import '../core/log_center.dart';
import '../state/app_state.dart';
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

  // 网络类加载失败时轮换节点重试的状态（最多 4 次）。
  int _networkRetryCount = 0;
  bool _switchingNode = false;
  bool _handlingLoadError = false;
  String? _notice;
  ClashManager? _clashManager;

  // 轮换节点：按延迟从低到高排序、排除测速失败(9999)的节点；
  // 每次网络错误重试切到列表里的下一个，避免反复选同一个
  // 「TCP 快但 TLS 被 Pixiv 掐断」的节点。只在首次错误时测速+排序一次。
  int _nodeRotateIndex = 0;
  List<String>? _sortedNodeNames;
  static const int _failedLatencyMs = 9999;

  // 登录页必须先确认内置内核已监听 mixed-port，否则 WebView 指向空端口会灰屏。
  bool _coreReady = false;
  bool _coreChecking = true;
  Timer? _probeTimer;
  Socket? _probeSocket;
  int _probeAttempt = 0;
  bool _usingFallbackPort = false;

  // 页面正在退出时，所有仍在 await 的异步链都要在这里终止。
  bool _disposed = false;

  static const int _maxCoreProbeAttempts = 12;
  static const Duration _probeInterval = Duration(seconds: 1);
  static const Duration _probeConnectTimeout = Duration(seconds: 2);
  static const String _coreNotReadyError =
      '内置加速内核未就绪，登录页无法加载。请回到首页等加速启动完成（设置页可看内核状态），或检查网络后重试';

  // Pixiv 回调可能落在 accounts.pixiv.net/post-redirect?code=...，
  // 也可能落在 pixiv://account/login?code=... 或 URL fragment。
  static final RegExp _codePattern = RegExp(r'(?:[?&#]|^)code=([^&#\\s]+)');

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
    _ensureCoreReady();
  }

  /// 轮询探测 ClashManager 当前 mixed-port，确认内核已真正监听后再允许加载 WebView。
  /// 每秒一次、单次连接 2 秒超时，最多等 12 秒；超时只显示错误，不加载页面。
  Future<void> _ensureCoreReady() async {
    if (!_isActive) return;
    _cacheClashManager();
    _probeTimer?.cancel();
    _probeAttempt = 0;
    setState(() {
      _usingFallbackPort = _clashManager == null;
      _coreChecking = true;
      _coreReady = false;
      _error = null;
      if (_usingFallbackPort) {
        _notice = '未读到 Clash 内核配置，暂用默认端口 127.0.0.1:7890 探测；'
            '若内核端口不同，请回首页等加速启动后重试';
      }
    });
    await _probeCoreOnce();
  }

  Future<void> _probeCoreOnce() async {
    if (!_isActive) return;
    if (_coreReady) return;
    if (_probeAttempt >= _maxCoreProbeAttempts) {
      _probeTimer?.cancel();
      if (_isActive) {
        setState(() {
          _coreChecking = false;
          _coreReady = false;
        });
      }
      return;
    }

    _probeAttempt++;
    Socket? socket;
    try {
      final proxy = _resolveProxy();
      socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        proxy.port,
        timeout: _probeConnectTimeout,
      );
      if (!_isActive) {
        socket.destroy();
        return;
      }
      _probeTimer?.cancel();
      setState(() {
        _coreReady = true;
        _coreChecking = false;
        _error = null;
      });
      return;
    } catch (_) {
      // 端口尚未监听或连接失败，继续下一轮探测。
    } finally {
      // 异步探测期间页面可能被 pop：先销毁 socket，避免资源泄漏。
      if (socket != null && (!_isActive || _coreReady)) {
        socket.destroy();
      }
      _probeSocket = null;
    }

    if (!_isActive) return;
    _probeTimer?.cancel();
    _probeTimer = Timer(_probeInterval, _probeCoreOnce);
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

  /// 保存 Provider 里的 ClashManager 引用，避免在 WebView 异步回调里访问 BuildContext。
  void _cacheClashManager() {
    if (_clashManager != null || !_isActive) return;
    try {
      _clashManager = context.read<ClashManager>();
    } catch (_) {
      // Provider 不可用时只保留原有错误展示，不影响登录主流程。
    }
  }

  /// 探测/代理都跟随 ClashManager 解析出的实际 mixed-port；
  /// 内核未就绪（无订阅/解析失败）时回退内置默认端口并提示。
  ({String host, int port, String proxyRule}) _resolveProxy() {
    final manager = _clashManager;
    final hasUsableConfig = manager != null &&
        manager.proxyHost.isNotEmpty &&
        manager.proxyPort > 0;
    final host = hasUsableConfig ? manager.proxyHost : '127.0.0.1';
    final port = hasUsableConfig ? manager.proxyPort : 7890;
    return (host: host, port: port, proxyRule: '$host:$port');
  }

  bool get _isActive => mounted && !_disposed;

  /// 判断是否为网络类加载错误：命中原生 error code 或 message 关键字。
  static bool _isNetworkLoadError(int code, String message) {
    // Android WebView 的 onLoadError 给的是 ERROR_* 常量（小负值）；
    // 同时兼容 Chromium net::ERR_* 的数字码（部分平台会透传）。
    const networkCodes = <int>{
      -2, // Android ERROR_HOST_LOOKUP / net::ERR_NAME_NOT_RESOLVED
      -5, // ERROR_PROXY_AUTHENTICATION
      -6, // ERROR_CONNECT
      -7, // ERROR_IO（ERR_CONNECTION_CLOSED / ERR_CONNECTION_RESET 落这里）
      -8, // ERROR_TIMEOUT
      -100, // net::ERR_CONNECTION_RESET
      -101, // net::ERR_CONNECTION_ABORTED
      -102, // net::ERR_CONNECTION_REFUSED
      -105, // net::ERR_NAME_NOT_RESOLVED
      -106, // net::ERR_INTERNET_DISCONNECTED
      -323, // net::ERR_PROXY_CONNECTION_FAILED
    };
    if (networkCodes.contains(code)) return true;
    final upper = message.toUpperCase();
    return upper.contains('CONNECTION') ||
        upper.contains('TIMEOUT') ||
        upper.contains('TIMED_OUT') ||
        upper.contains('RESET') ||
        upper.contains('PROXY');
  }

  /// 内核切节点会重启 mixed-port，等待端口恢复后再 reload。
  Future<void> _waitForCorePort() async {
    final proxy = _resolveProxy();
    for (var i = 0; i < 20 && _isActive; i++) {
      Socket? socket;
      try {
        socket = await Socket.connect(
          InternetAddress.loopbackIPv4,
          proxy.port,
          timeout: const Duration(milliseconds: 500),
        );
        return;
      } catch (_) {
        if (!_isActive) return;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      } finally {
        socket?.destroy();
      }
    }
  }

  /// 首次网络错误时按延迟构建轮换节点列表（排除测速失败 9999 的节点）。
  Future<List<String>> _ensureSortedNodeNames(ClashManager manager) async {
    final cached = _sortedNodeNames;
    if (cached != null && cached.isNotEmpty) return cached;
    if (manager.nodes.isEmpty) return <String>[];

    await manager.measureLatency();
    if (!_isActive) return <String>[];
    final names = manager.nodes
        .map((node) => node.name)
        .where((name) =>
            (manager.latencies[name] ?? _failedLatencyMs) < _failedLatencyMs)
        .toList()
      ..sort((a, b) => (manager.latencies[a] ?? _failedLatencyMs)
          .compareTo(manager.latencies[b] ?? _failedLatencyMs));
    _sortedNodeNames = names;
    return names;
  }

  /// 从轮换列表的当前索引开始，跳过正在使用的节点，切到下一个可用节点。
  /// switchToNode 失败就继续试下一个索引；全部失败时返回 null，由调用方 reload。
  Future<String?> _switchToNextRotatingNode(ClashManager manager) async {
    final candidates = await _ensureSortedNodeNames(manager);
    if (!_isActive || candidates.isEmpty) return null;

    for (var offset = 0; offset < candidates.length && _isActive; offset++) {
      final index = (_nodeRotateIndex + offset) % candidates.length;
      final name = candidates[index];
      // 当前节点就是它本身（或已切换到它），直接跳到下一个候选。
      if (name == manager.selectedNodeName) continue;
      try {
        if (await manager.switchToNode(name)) {
          if (!_isActive) return null;
          _nodeRotateIndex = index + 1;
          return name;
        }
      } catch (_) {
        // 该节点切换失败，继续尝试后续索引。
      }
    }
    return null;
  }

  /// 网络错误时轮换到下一个节点并重试当前页（不再固定选最快节点）。
  Future<void> _retryWithRotatingNode() async {
    if (!_isActive || _handlingLoadError || _switchingNode) return;
    _handlingLoadError = true;
    _switchingNode = true;
    setState(() {
      _error = null;
      _notice = '网络不稳定，正在自动切换节点重试（${_networkRetryCount + 1}/4）…';
    });
    try {
      _cacheClashManager();
      final manager = _clashManager;
      if (manager != null) {
        try {
          await _switchToNextRotatingNode(manager);
        } catch (_) {
          // 测速/切节点失败仍尝试 reload：可能节点已经恢复正常。
        }
      }
      if (!_isActive) return;
      await _waitForCorePort();
      if (!_isActive) return;
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!_isActive) return;
      setState(() {
        _networkRetryCount++;
        _notice = '网络不稳定，已自动切换节点重试（$_networkRetryCount/4）';
      });
      final controller = _webController;
      if (controller != null) {
        unawaited(controller.reload());
      }
    } finally {
      _switchingNode = false;
      _handlingLoadError = false;
    }
  }

  Future<void> _handleCode(String code) async {
    if (!_isActive || _handlingCode) return;
    _handlingCode = true;
    // 先取依赖，避免 await 之后再访问 BuildContext。
    final client = context.read<PixivClient>();
    final appState = context.read<AppState>();
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    try {
      await client.loginWithCode(code, _verifier);
      if (!_isActive) return;
      // 双保险：client.onAuthChanged 已通知，这里再显式刷一次确保首页重建。
      appState.refresh();
      // 成功路径保持 _handlingCode=true：页面即将 pop，避免 onLoadStart 二次触发。
      if (_isActive && navigator.canPop()) {
        navigator.pop(true);
      }
    } catch (e) {
      debugPrint('原始错误: $e');
      LogCenter.instance.add('ERROR', e);
      _handlingCode = false; // 允许失败后重新登录。
      if (_isActive) {
        setState(() => _error = '登录失败：${friendlyError(e)}');
      }
    } finally {
      if (_isActive) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _cacheClashManager();
  }

  @override
  void dispose() {
    _disposed = true;
    _probeTimer?.cancel();
    _probeTimer = null;
    _probeSocket?.destroy();
    _probeSocket = null;
    _webController = null;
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
            if (_notice != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(_notice!,
                    style: const TextStyle(fontSize: 12, color: Colors.orange)),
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
                      onPressed: _switchingNode
                          ? null
                          : () {
                              if (!_isActive) return;
                              setState(() {
                                _error = null;
                                _notice = null;
                                _networkRetryCount = 0;
                              });
                              _retryWithRotatingNode();
                            },
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: _coreChecking
                  ? const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 16),
                          Text(
                            '正在启动加速内核…',
                            style: TextStyle(fontSize: 14, color: AppTheme.subtext),
                          ),
                        ],
                      ),
                    )
                  : !_coreReady
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.cloud_off, size: 48, color: Colors.orange),
                                const SizedBox(height: 12),
                                Text(
                                  _coreNotReadyError,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 13, color: AppTheme.subtext),
                                ),
                                const SizedBox(height: 16),
                                ElevatedButton.icon(
                                  onPressed: _ensureCoreReady,
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('重试'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : Stack(
                          children: [
                            InAppWebView(
                              initialSettings: InAppWebViewSettings(
                                userAgent: 'PixivAndroidApp/6.0.0',
                                javaScriptEnabled: true,
                              ),
                              onWebViewCreated: (controller) async {
                                if (!_isActive) return;
                                _webController = controller;
                                // 关键：先设代理，再加载登录页。否则首屏走直连（国内打不开）→ 灰屏。
                                final proxy = _resolveProxy();
                                try {
                                  await ProxyController.instance().setProxyOverride(
                                    settings: ProxySettings(
                                      proxyRules: <ProxyRule>[
                                        ProxyRule(url: proxy.proxyRule),
                                      ],
                                    ),
                                  );
                                } catch (_) {
                                  // Android 之外的平台或低版本 WebView 不支持时静默跳过。
                                }
                                if (!_isActive ||
                                    !identical(_webController, controller)) {
                                  return;
                                }
                                // 代理设置完成后才加载，确保登录页走内核。
                                unawaited(controller.loadUrl(
                                  urlRequest: URLRequest(url: WebUri(_loginUrl)),
                                ));
                              },
                              onLoadError: (controller, url, code, message) {
                                if (!_isActive || _handlingLoadError) return;
                                if (_isNetworkLoadError(code, message) &&
                                    _networkRetryCount < 4) {
                                  unawaited(_retryWithRotatingNode());
                                  return;
                                }
                                setState(() {
                                  _notice = null;
                                  _error = '页面加载失败（$code）：$message。请确认内置加速已开启后重试。';
                                });
                              },
                              onLoadHttpError: (controller, url, statusCode, description) {
                                if (_isActive && statusCode >= 400) {
                                  setState(() => _error = '登录页返回 $statusCode，请稍后重试。');
                                }
                              },
                              shouldOverrideUrlLoading: (controller, navigationAction) async {
                                if (!_isActive) {
                                  return NavigationActionPolicy.CANCEL;
                                }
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
                                if (!_isActive) return;
                                final code = _extractCode(url?.toString());
                                if (code != null) {
                                  unawaited(handler(code));
                                }
                              },
                              onProgressChanged: (controller, progress) {
                                if (!_busy && _isActive) {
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
