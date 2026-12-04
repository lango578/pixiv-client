import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:provider/provider.dart';

import '../models/illust.dart';
import '../state/app_state.dart';
import 'illust_detail_screen.dart';
import 'theme.dart';
import 'widgets/illust_card.dart';

class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  final TextEditingController _controller = TextEditingController();
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    await context.read<AppState>().loadBookmarks();
    if (mounted) setState(() => _loading = false);
  }

  /// 只在已加载的收藏列表里做本地过滤，不触发任何网络请求。
  List<Illust> _filtered(List<Illust> items) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return items;
    return items.where((illust) {
      final title = illust.title.toLowerCase();
      final user = (illust.user?.name ?? '').toLowerCase();
      final tags = illust.tags.any((t) => t.toLowerCase().contains(q));
      return title.contains(q) || user.contains(q) || tags;
    }).toList();
  }

  Widget _message(
    String text, {
    IconData icon = Icons.inbox_outlined,
    VoidCallback? onRetry,
  }) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const SizedBox(height: 160),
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
    final state = context.watch<AppState>();
    final filtered = _filtered(state.bookmarks);

    return Scaffold(
      appBar: AppBar(
        title: const Text('收藏'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: TextField(
              controller: _controller,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: '搜索标题 / 画师 / 标签',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _controller.clear();
                          setState(() => _query = '');
                        },
                      ),
                filled: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading && state.bookmarks.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : state.error != null && state.bookmarks.isEmpty
                ? _message('加载收藏失败：${state.error}',
                    icon: Icons.error_outline, onRetry: _load)
                : filtered.isEmpty
                    ? _message(_query.trim().isEmpty
                        ? '还没有收藏作品，去首页点爱心收藏吧'
                        : '没有匹配的收藏作品')
                    : MasonryGridView.count(
                        crossAxisCount: 2,
                        mainAxisSpacing: 4,
                        crossAxisSpacing: 4,
                        padding: const EdgeInsets.all(4),
                        itemCount: filtered.length,
                        itemBuilder: (context, i) {
                          final illust = filtered[i];
                          return IllustCard(
                            illust: illust,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => IllustDetailScreen(illust: illust),
                              ),
                            ),
                          );
                        },
                      ),
      ),
    );
  }
}
