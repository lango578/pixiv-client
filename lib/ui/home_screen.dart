import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import '../core/error_text.dart';
import '../core/filter_config.dart';
import '../state/app_state.dart';
import 'widgets/illust_card.dart';
import 'illust_detail_screen.dart';
import 'login_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _scroll = ScrollController();
  final ValueNotifier<int> _filterRevision =
      FilterConfig.instance.revision;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 400) {
        context.read<AppState>().loadMoreFeed();
      }
    });
    // 设置页改过滤条件后自动重载推荐流，无需重启 App。
    _filterRevision.addListener(_onFilterChanged);
  }

  void _onFilterChanged() {
    context.read<AppState>().loadFeed(refresh: true);
  }

  @override
  void dispose() {
    _filterRevision.removeListener(_onFilterChanged);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pixiv'),
        actions: [
          if (!state.loggedIn)
            TextButton(
              onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const LoginScreen())),
              child: const Text('登录'),
            )
          else
            IconButton(
              icon: const Icon(Icons.bookmark_border),
              onPressed: () => tabSwitchNotifier.value = 4,
              tooltip: '我的收藏',
            ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
            tooltip: '设置',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => state.loadFeed(refresh: true),
        child: state.feed.isEmpty
            ? _placeholder(state)
            : MasonryGridView.count(
                controller: _scroll,
                crossAxisCount: 2,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
                padding: const EdgeInsets.all(4),
                itemCount: state.feed.length + (state.loadingMore ? 2 : 0),
                itemBuilder: (context, i) {
                  if (i >= state.feed.length) {
                    return const SizedBox(
                        height: 120,
                        child: Center(child: CircularProgressIndicator()));
                  }
                  final illust = state.feed[i];
                  return IllustCard(
                    illust: illust,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => IllustDetailScreen(illust: illust))),
                  );
                },
              ),
      ),
    );
  }

  Widget _placeholder(AppState state) {
    if (state.loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.error != null) {
      // Pixiv 官方 API(app-api.pixiv.net) 现在强制要求登录 token，
      // 未登录时所有列表接口都返回 400。给明确引导，而不是甩一大段 DioException。
      final needLogin = !state.loggedIn;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(needLogin ? Icons.login : Icons.cloud_off,
                  size: 48, color: AppTheme.subtext),
              const SizedBox(height: 12),
              Text(
                needLogin
                    ? '请先登录 Pixiv 账号'
                    : friendlyError(state.error),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: AppTheme.subtext),
              ),
              const SizedBox(height: 12),
              if (needLogin)
                ElevatedButton.icon(
                  icon: const Icon(Icons.login),
                  label: const Text('去登录'),
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const LoginScreen())),
                )
              else
                ElevatedButton(
                    onPressed: () => state.loadFeed(refresh: true),
                    child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    // 已登录但没有可显示内容：通常是推荐流被广告过滤清空，给个友好提示。
    if (state.loggedIn) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.filter_alt_off_outlined,
                size: 56, color: AppTheme.primary),
            const SizedBox(height: 12),
            const Text('暂无可显示的推荐作品',
                style: TextStyle(color: AppTheme.subtext)),
            const SizedBox(height: 8),
            const Text('已为你过滤广告 / 推广内容，稍后再来看看',
                style: TextStyle(fontSize: 12, color: AppTheme.subtext)),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: () => state.loadFeed(refresh: true),
              child: const Text('重新加载'),
            ),
          ],
        ),
      );
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.explore_outlined, size: 56, color: AppTheme.primary),
          const SizedBox(height: 12),
          const Text('登录后可浏览推荐作品',
              style: TextStyle(color: AppTheme.subtext)),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const LoginScreen())),
            child: const Text('前往登录'),
          ),
        ],
      ),
    );
  }
}
