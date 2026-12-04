import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import 'widgets/illust_card.dart';
import 'illust_detail_screen.dart';
import 'login_screen.dart';
import 'theme.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 400) {
        context.read<AppState>().loadMoreFeed();
      }
    });
  }

  @override
  void dispose() {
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
              onPressed: () => state.loadBookmarks(),
              tooltip: '我的收藏',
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
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 48, color: AppTheme.subtext),
              const SizedBox(height: 12),
              Text('加载失败：${state.error}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: AppTheme.subtext)),
              const SizedBox(height: 12),
              ElevatedButton(
                  onPressed: () => state.loadFeed(refresh: true),
                  child: const Text('重试 / 请先登录')),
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
