import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:provider/provider.dart';

import '../core/client.dart';
import '../core/error_text.dart';
import '../core/log_center.dart';
import '../state/app_state.dart';
import '../models/illust.dart';
import 'illust_detail_screen.dart';
import 'login_screen.dart';
import 'theme.dart';
import 'widgets/illust_card.dart';

class FollowingScreen extends StatefulWidget {
  const FollowingScreen({super.key});

  @override
  State<FollowingScreen> createState() => _FollowingScreenState();
}

class _FollowingScreenState extends State<FollowingScreen> {
  static const _pageSize = 20;

  List<Illust> _items = const [];
  int _rawOffset = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  bool? _wasLoggedIn;
  final ScrollController _scroll = ScrollController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final loggedIn = context.read<AppState>().loggedIn;
    if (_wasLoggedIn == null) {
      _wasLoggedIn = loggedIn;
    } else if (loggedIn != _wasLoggedIn) {
      _wasLoggedIn = loggedIn;
      if (loggedIn) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < 400) _loadMore();
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    if (!context.read<AppState>().loggedIn) {
      setState(() {
        _items = const [];
        _rawOffset = 0;
        _loading = false;
        _loadingMore = false;
        _hasMore = true;
        _error = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items =
          await context.read<PixivClient>().followingIllusts(limit: _pageSize);
      if (!mounted) return;
      setState(() {
        _items = items;
        // 本地列表经过广告过滤，服务端 offset 必须按原始请求量推进。
        _rawOffset = _pageSize;
        _hasMore = items.length == _pageSize;
      });
    } catch (e) {
      debugPrint('原始错误: $e');
      LogCenter.instance.add('ERROR', e);
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore || !mounted) return;
    if (!context.read<AppState>().loggedIn) return;
    setState(() => _loadingMore = true);
    try {
      final more = await context
          .read<PixivClient>()
          .followingIllusts(offset: _rawOffset, limit: _pageSize);
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...more];
        _rawOffset += _pageSize;
        _hasMore = more.length == _pageSize;
      });
    } catch (_) {
      // 分页失败保留已加载内容，下拉可重试。
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Widget _message(String text,
      {required IconData icon, VoidCallback? onRetry}) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const SizedBox(height: 140),
        Center(child: Icon(icon, size: 48, color: AppTheme.subtext)),
        const SizedBox(height: 12),
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: AppTheme.subtext),
            ),
          ),
        ),
        if (onRetry != null) ...[
          const SizedBox(height: 16),
          Center(
            child: ElevatedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('重试'),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final loggedIn = context.watch<AppState>().loggedIn;
    return Scaffold(
      appBar: AppBar(title: const Text('关注')),
      body: !loggedIn
          ? RefreshIndicator(
              onRefresh: _refresh,
              child: _message('登录后可查看关注用户的新作', icon: Icons.login, onRetry: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const LoginScreen()),
                );
              }),
            )
          : RefreshIndicator(
              onRefresh: _refresh,
              child: _loading && _items.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null && _items.isEmpty
                      ? _message('加载关注新作失败：$_error',
                          icon: Icons.cloud_off_outlined, onRetry: _refresh)
                      : _items.isEmpty
                          ? _message('暂无关注用户的新作，去详情页关注画师吧',
                              icon: Icons.groups_outlined)
                          : MasonryGridView.count(
                              controller: _scroll,
                              crossAxisCount: 2,
                              mainAxisSpacing: 4,
                              crossAxisSpacing: 4,
                              padding: const EdgeInsets.all(4),
                              itemCount: _items.length + (_loadingMore ? 1 : 0),
                              itemBuilder: (context, i) {
                                if (i >= _items.length) {
                                  return const SizedBox(
                                    height: 120,
                                    child: Center(
                                        child: CircularProgressIndicator()),
                                  );
                                }
                                final illust = _items[i];
                                return IllustCard(
                                  illust: illust,
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          IllustDetailScreen(illust: illust),
                                    ),
                                  ),
                                );
                              },
                            ),
            ),
    );
  }
}
