import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/client.dart';
import '../core/error_text.dart';
import '../core/log_center.dart';
import '../models/novel.dart';
import 'novel_detail_screen.dart';

/// 小说页：推荐 / 搜索 两个 tab。作为「搜索」页里的插画/小说切换目标，
/// 不改变底部导航结构；搜索关键词通过构造参数传入，独立管理加载状态。
class NovelScreen extends StatefulWidget {
  final String initialKeyword;
  final VoidCallback? onBackToIllust;

  const NovelScreen({super.key, this.initialKeyword = '', this.onBackToIllust});

  @override
  State<NovelScreen> createState() => _NovelScreenState();
}

class _NovelScreenState extends State<NovelScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;
  late final TextEditingController _controller;

  List<Novel> _feed = [];
  List<Novel> _results = [];
  bool _loadingFeed = false;
  bool _loadingSearch = false;
  String? _feedError;
  String? _searchError;
  String _keyword = '';

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 2, vsync: this);
    _controller = TextEditingController(text: widget.initialKeyword);
    _keyword = widget.initialKeyword.trim();
    _loadFeed();
    if (_keyword.isNotEmpty) _search(_keyword);
  }

  @override
  void dispose() {
    _controller.dispose();
    _tab.dispose();
    super.dispose();
  }

  Future<void> _loadFeed() async {
    if (_loadingFeed) return;
    setState(() {
      _loadingFeed = true;
      _feedError = null;
    });
    try {
      final list = await context.read<PixivClient>().novelFeed();
      if (mounted) setState(() => _feed = list);
    } catch (e) {
      debugPrint('原始错误: $e');
      LogCenter.instance.add('ERROR', e);
      if (mounted) setState(() => _feedError = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loadingFeed = false);
    }
  }

  Future<void> _search(String keyword) async {
    final kw = keyword.trim();
    if (kw.isEmpty) return;
    setState(() {
      _keyword = kw;
      _loadingSearch = true;
      _searchError = null;
    });
    try {
      final list = await context.read<PixivClient>().searchNovels(kw);
      if (mounted) setState(() => _results = list);
    } catch (e) {
      debugPrint('原始错误: $e');
      LogCenter.instance.add('ERROR', e);
      if (mounted) setState(() => _searchError = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loadingSearch = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final client = context.read<PixivClient>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('小说'),
        leading: widget.onBackToIllust != null
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: '返回插画搜索',
                onPressed: widget.onBackToIllust,
              )
            : null,
        bottom: TabBar(
          controller: _tab,
          tabs: const [
            Tab(text: '推荐'),
            Tab(text: '搜索'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tab,
        children: [
          _buildFeed(client),
          _buildSearch(client),
        ],
      ),
    );
  }

  Widget _buildFeed(PixivClient client) {
    if (_loadingFeed && _feed.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_feedError != null && _feed.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off_outlined, size: 48, color: Colors.grey),
          const SizedBox(height: 12),
          Text('加载失败：$_feedError', textAlign: TextAlign.center),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: _loadFeed,
            icon: const Icon(Icons.refresh),
            label: const Text('重试'),
          ),
        ]),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadFeed,
      child: GridView.builder(
        padding: const EdgeInsets.all(8),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 0.72,
        ),
        itemCount: _feed.length,
        itemBuilder: (context, i) => _novelCard(client, _feed[i]),
      ),
    );
  }

  Widget _buildSearch(PixivClient client) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: TextField(
            controller: _controller,
            textInputAction: TextInputAction.search,
            onSubmitted: _search,
            decoration: InputDecoration(
              hintText: '搜索小说 / 标签',
              prefixIcon: const Icon(Icons.search, size: 20),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              suffixIcon: IconButton(
                icon: const Icon(Icons.search),
                onPressed: () => _search(_controller.text),
              ),
            ),
          ),
        ),
        Expanded(
          child: _keyword.isEmpty
              ? const Center(child: Text('输入关键词搜索小说'))
              : _loadingSearch && _results.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : _searchError != null && _results.isEmpty
                      ? Center(child: Text('搜索失败：$_searchError'))
                      : GridView.builder(
                          padding: const EdgeInsets.all(8),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 8,
                            crossAxisSpacing: 8,
                            childAspectRatio: 0.72,
                          ),
                          itemCount: _results.length,
                          itemBuilder: (context, i) =>
                              _novelCard(client, _results[i]),
                        ),
        ),
      ],
    );
  }

  Widget _novelCard(PixivClient client, Novel novel) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => NovelDetailScreen(novel: novel),
        )),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: novel.thumbUrl.isEmpty
                  ? Container(
                      color: Colors.pink.shade50,
                      child: const Icon(Icons.article_outlined,
                          color: Colors.pinkAccent),
                    )
                  : CachedNetworkImage(
                      imageUrl: novel.thumbUrl,
                      httpHeaders: client.imageHeaders(),
                      // 小说列表 2 列缩略图限制解码尺寸。
                      memCacheWidth: 300,
                      memCacheHeight: 300,
                      fit: BoxFit.cover,
                      placeholder: (_, __) =>
                          const Center(child: CircularProgressIndicator()),
                      errorWidget: (_, __, ___) => const Icon(Icons.broken_image),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    novel.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    novel.userName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                  if (novel.textLength > 0)
                    Text(
                      '${novel.textLength} 字',
                      style: const TextStyle(fontSize: 10, color: Colors.grey),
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
