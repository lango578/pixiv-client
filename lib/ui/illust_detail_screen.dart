import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';
import 'package:provider/provider.dart';

import '../core/client.dart';
import '../core/download_manager.dart';
import '../core/error_text.dart';
import '../core/history_store.dart';
import '../core/log_center.dart';
import '../models/illust.dart';
import '../models/user.dart';
import '../state/app_state.dart';
import 'search_screen.dart';
import 'theme.dart';

class IllustDetailScreen extends StatefulWidget {
  final Illust illust;

  const IllustDetailScreen({super.key, required this.illust});

  @override
  State<IllustDetailScreen> createState() => _IllustDetailScreenState();
}

class _IllustDetailScreenState extends State<IllustDetailScreen> {
  int _currentPage = 0;
  late PixivUser _user;

  @override
  void initState() {
    super.initState();
    _user = widget.illust.user ?? const PixivUser(id: 0, name: '');
    // 只记录元数据，不缓存作品文件；异步写入失败不影响浏览。
    HistoryStore.instance.record(widget.illust).catchError((Object _) {});
  }

  Future<void> _toggleFollow() async {
    final add = !_user.isFollowed;
    setState(() => _user = _user.copyWith(isFollowed: add));
    try {
      await context.read<PixivClient>().follow(_user.id, add: add);
    } catch (e) {
      debugPrint('原始错误: $e');
      LogCenter.instance.add('ERROR', e);
      if (!mounted) return;
      setState(() => _user = _user.copyWith(isFollowed: !add));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('关注操作失败：${friendlyError(e)}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final client = context.read<PixivClient>();
    final downloads = context.read<DownloadManager>();
    final illust = widget.illust;
    final pages = illust.pages;
    final saved = state.isBookmarked(illust);

    return Scaffold(
      backgroundColor: Colors.white,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 320,
            backgroundColor: Colors.white,
            foregroundColor: AppTheme.text,
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  PhotoViewGallery.builder(
                    scrollPhysics: const BouncingScrollPhysics(),
                    builder: (ctx, i) => PhotoViewGalleryPageOptions(
                      imageProvider: CachedNetworkImageProvider(
                        pages[i].bestPreview,
                        headers: client.imageHeaders(),
                      ),
                      minScale: PhotoViewComputedScale.contained,
                      maxScale: PhotoViewComputedScale.covered * 3,
                      heroAttributes: PhotoViewHeroAttributes(
                          tag: 'illust-${illust.id}-$i'),
                    ),
                    itemCount: pages.length,
                    onPageChanged: (i) {
                      if (!mounted) return;
                      setState(() => _currentPage = i);
                    },
                    loadingBuilder: (_, __) => const Center(
                        child:
                            CircularProgressIndicator(color: AppTheme.primary)),
                  ),
                  Positioned(
                    top: 40,
                    right: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text('${_currentPage + 1}/${pages.length}',
                          style: const TextStyle(
                              color: Colors.white, fontSize: 11)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 画师信息
                  if (illust.user != null)
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 22,
                          backgroundImage: _user.profileImage != null
                              ? CachedNetworkImageProvider(_user.profileImage!,
                                  headers: client.imageHeaders())
                              : null,
                          backgroundColor: AppTheme.divider,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(_user.name,
                              style: const TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.bold)),
                        ),
                        OutlinedButton(
                          onPressed: _toggleFollow,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.primary,
                            side: const BorderSide(color: AppTheme.primary),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18)),
                            minimumSize: const Size(64, 32),
                          ),
                          child: Text(_user.isFollowed ? '已关注' : '关注'),
                        ),
                      ],
                    ),
                  const SizedBox(height: 16),
                  Text(illust.title,
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold)),
                  if (illust.caption != null && illust.caption!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(illust.caption!,
                        style: const TextStyle(
                            fontSize: 13,
                            color: AppTheme.subtext,
                            height: 1.5)),
                  ],
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: illust.tags
                        .map((t) => ActionChip(
                              label: Text('#$t',
                                  style: const TextStyle(fontSize: 11)),
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      SearchScreen(initialKeyword: t),
                                ),
                              ),
                              visualDensity: VisualDensity.compact,
                            ))
                        .toList(),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Icon(Icons.visibility_outlined,
                          size: 16, color: AppTheme.subtext),
                      const SizedBox(width: 4),
                      Text('${illust.totalView}',
                          style: const TextStyle(
                              fontSize: 12, color: AppTheme.subtext)),
                      const SizedBox(width: 16),
                      Icon(Icons.favorite_border,
                          size: 16, color: AppTheme.subtext),
                      const SizedBox(width: 4),
                      Text('${illust.totalBookmarks}',
                          style: const TextStyle(
                              fontSize: 12, color: AppTheme.subtext)),
                    ],
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              IconButton(
                icon: Icon(saved ? Icons.favorite : Icons.favorite_border,
                    color: saved ? Colors.pink : AppTheme.text),
                onPressed: () => state.toggleBookmark(illust),
                tooltip: '收藏',
              ),
              const SizedBox(width: 8),
              // 核心：下载按钮
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () async {
                    await downloads.enqueueIllust(illust);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('已开始下载，完成后导出为 PDF'),
                          action: SnackBarAction(
                            label: '查看',
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.download, size: 18),
                  label: Text('下载为 PDF (${pages.length} 页)'),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
