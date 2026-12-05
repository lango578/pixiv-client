import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/client.dart';
import '../core/error_text.dart';
import '../core/history_store.dart';
import '../core/log_center.dart';
import 'illust_detail_screen.dart';
import 'theme.dart';

/// 本机浏览记录：只展示元数据，进入详情时按 id 重新向 API 取完整作品信息。
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<Map<String, dynamic>> _items = <Map<String, dynamic>>[];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() => _items = HistoryStore.instance.getAll());
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空浏览记录'),
        content: const Text('将删除本机保存的全部浏览记录，不影响下载的作品文件。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('清空')),
        ],
      ),
    );
    if (confirmed != true) return;
    await HistoryStore.instance.clear();
    if (mounted) _reload();
  }

  Future<void> _openDetail(int id) async {
    final client = context.read<PixivClient>();
    setState(() => _busy = true);
    try {
      // 历史只存元数据，详情必须按 id 重新取完整 Illust。
      final illust = await client.detail(id);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => IllustDetailScreen(illust: illust)));
    } catch (e) {
      debugPrint('原始错误: $e');
      LogCenter.instance.add('ERROR', e);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('打开详情失败：${friendlyError(e)}')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static int _idOf(Map<String, dynamic> item) =>
      item['id'] is int ? item['id'] as int : int.tryParse('${item['id']}') ?? 0;

  static String _text(Map<String, dynamic> item, String key) =>
      item[key]?.toString() ?? '';

  static String _viewedAt(Map<String, dynamic> item) {
    final dt = DateTime.tryParse(_text(item, 'viewedAt'));
    if (dt == null) return '';
    final local = dt.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final client = context.read<PixivClient>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('浏览记录'),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: _items.isEmpty ? null : _clear,
            tooltip: '清空记录',
          ),
        ],
      ),
      body: Stack(
        children: [
          if (_items.isEmpty)
            const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.history, size: 56, color: AppTheme.subtext),
                  SizedBox(height: 12),
                  Text('还没有浏览记录', style: TextStyle(color: AppTheme.subtext)),
                ],
              ),
            )
          else
            GridView.builder(
              padding: const EdgeInsets.all(4),
              itemCount: _items.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 4,
                mainAxisSpacing: 4,
                childAspectRatio: 0.72,
              ),
              itemBuilder: (context, i) {
                final item = _items[i];
                final id = _idOf(item);
                final thumb = _text(item, 'thumbUrl');
                final pageCount = item['pageCount']?.toString() ?? '1';
                return Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: id > 0 ? () => _openDetail(id) : null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              thumb.isEmpty
                                  ? Container(
                                      color: AppTheme.divider,
                                      child: const Icon(Icons.broken_image,
                                          color: AppTheme.subtext),
                                    )
                                  : CachedNetworkImage(
                                      imageUrl: thumb,
                                      httpHeaders: client.imageHeaders(),
                                      fit: BoxFit.cover,
                                      placeholder: (_, __) =>
                                          Container(color: AppTheme.divider),
                                      errorWidget: (_, __, ___) => Container(
                                        color: AppTheme.divider,
                                        child: const Icon(Icons.broken_image,
                                            color: AppTheme.subtext),
                                      ),
                                    ),
                              if (pageCount != '1')
                                Positioned(
                                  top: 6,
                                  right: 6,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.black54,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(pageCount,
                                        style: const TextStyle(
                                            color: Colors.white, fontSize: 11)),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_text(item, 'title'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.text)),
                              const SizedBox(height: 3),
                              Text(_text(item, 'userName'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 10, color: AppTheme.subtext)),
                              const SizedBox(height: 3),
                              Text(_viewedAt(item),
                                  style: const TextStyle(
                                      fontSize: 10, color: AppTheme.subtext)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          if (_busy)
            const Center(child: CircularProgressIndicator()),
        ],
      ),
    );
  }
}
