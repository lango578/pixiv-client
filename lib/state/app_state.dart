import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/client.dart';
import '../core/constants.dart';
import '../core/download_manager.dart';
import '../core/vpn_bridge.dart';
import '../models/illust.dart';

String _loopbackOrLocal(String host) {
  final h = host.toLowerCase().trim();
  return (h == 'localhost' || h == '127.0.0.1' || h.startsWith('127.') ||
          h == '::1' || h == '[::1]')
      ? host
      : '127.0.0.1';
}

class AppState extends ChangeNotifier {
  AppState(this.client, this.downloads, this.prefs) {
    client.onAuthChanged = notifyListeners;
  }

  final PixivClient client;
  final DownloadManager downloads;
  final SharedPreferences prefs;

  List<Illust> feed = [];
  int _feedRawOffset = 0;
  bool hasMore = true;
  List<Illust> ranking = [];
  List<Illust> searchResults = [];
  List<Illust> bookmarks = [];
  final Set<int> bookmarkedIds = {};
  bool loading = false;
  bool loadingMore = false;
  String? error;
  String searchKeyword = '';
  String rankMode = 'day';

  StreamSubscription<String>? _vpnSub;

  late AccelerateMode accelerateMode;
  bool vpnActive = false;
  late String proxyHost;
  late int proxyPort;

  bool get loggedIn => client.isLoggedIn;

  /// 登录态或外部驱动的数据变化时显式刷新所有 watch<AppState> 的页面。
  void refresh() => notifyListeners();

  factory AppState.create({
    required PixivClient client,
    required DownloadManager downloads,
    required SharedPreferences prefs,
  }) {
    final s = AppState(client, downloads, prefs)
      ..accelerateMode = AccelerateModeX.from(prefs.getString(PrefKeys.accelerateMode))
      ..proxyHost = _loopbackOrLocal(prefs.getString(PrefKeys.proxyHost) ?? '')
      ..proxyPort = prefs.getInt(PrefKeys.proxyPort) ?? 10809;
    s._listenVpn();
    return s;
  }

  void _listenVpn() {
    _vpnSub = VpnBridge.instance.status.listen((s) {
      vpnActive = s.toLowerCase().contains('connected') ||
          s.toLowerCase().contains('已连接');
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _vpnSub?.cancel();
    _vpnSub = null;
    super.dispose();
  }

  Future<void> setAccelerateMode(AccelerateMode mode) async {
    accelerateMode = mode;
    await prefs.setString(PrefKeys.accelerateMode, mode.name);
    await client.setAcceleration(
      enabled: mode != AccelerateMode.off,
      proxyHost: proxyHost,
      proxyPort: proxyPort,
    );
    if (mode == AccelerateMode.vpn) await startVpn();
    if (mode == AccelerateMode.off) await stopVpn();
    notifyListeners();
  }

  Future<void> setProxy({required String host, required int port}) async {
    // 内核与 VPN 都跑在本机，强制回环，禁止把流量导向远程代理
    final safe = _loopbackOrLocal(host);
    proxyHost = safe;
    proxyPort = port;
    await prefs.setString(PrefKeys.proxyHost, safe);
    await prefs.setInt(PrefKeys.proxyPort, port);
    await client.setAcceleration(enabled: accelerateMode != AccelerateMode.off,
        proxyHost: safe, proxyPort: port);
    notifyListeners();
  }

  Future<bool> startVpn() =>
      VpnBridge.instance.start(host: proxyHost, port: proxyPort);
  Future<void> stopVpn() => VpnBridge.instance.stop();

  Future<void> loadFeed({bool refresh = false}) async {
    if (loading) return;
    loading = true;
    error = null;
    if (refresh) feed = [];
    notifyListeners();
    try {
      const limit = 20;
      feed = await client.illustFeed(limit: limit);
      if (refresh) _feedRawOffset = limit;
    } catch (e) {
      error = e.toString();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> loadMoreFeed() async {
    if (loadingMore || loading) return;
    loadingMore = true;
    notifyListeners();
    try {
      const limit = 20;
      final more = await client.illustFeed(offset: _feedRawOffset, limit: limit);
      feed = [...feed, ...more];
      _feedRawOffset += limit;
      hasMore = more.isNotEmpty;
    } catch (_) {
    } finally {
      loadingMore = false;
      notifyListeners();
    }
  }

  Future<void> loadRanking({String? mode, bool refresh = false}) async {
    if (mode != null) rankMode = mode;
    loading = true;
    error = null;
    if (refresh) ranking = [];
    notifyListeners();
    try {
      ranking = await client.ranking(mode: rankMode);
    } catch (e) {
      error = e.toString();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> search(String keyword) async {
    if (keyword.trim().isEmpty) return;
    searchKeyword = keyword.trim();
    loading = true;
    error = null;
    notifyListeners();
    try {
      searchResults = await client.search(searchKeyword);
    } catch (e) {
      error = e.toString();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> loadBookmarks() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      bookmarks = await client.bookmarks();
    } catch (e) {
      error = e.toString();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  bool isBookmarked(Illust illust) =>
      bookmarkedIds.contains(illust.id) || illust.isBookmarked;

  Future<void> toggleBookmark(Illust illust) async {
    final add = !isBookmarked(illust);
    try {
      await client.bookmark(illust.id, add: add);
      if (add) {
        bookmarkedIds.add(illust.id);
        if (!bookmarks.any((b) => b.id == illust.id)) {
          bookmarks = [illust, ...bookmarks];
        }
      } else {
        bookmarkedIds.remove(illust.id);
        bookmarks = bookmarks.where((b) => b.id != illust.id).toList();
      }
      notifyListeners();
    } catch (e) {
      error = e.toString();
      notifyListeners();
    }
  }
}
