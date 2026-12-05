import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/client.dart';
import '../core/error_text.dart';
import '../core/log_center.dart';
import '../models/illust.dart';
import '../models/novel.dart';
import '../models/user.dart';
import 'illust_detail_screen.dart';
import 'novel_detail_screen.dart';
import 'theme.dart';
import 'widgets/illust_card.dart';

/// 作者主页：资料头部 + 作品 / 小说两个 tab。
class UserDetailScreen extends StatefulWidget {
  final PixivUser user;

  const UserDetailScreen({super.key, required this.user});

  @override
  State<UserDetailScreen> createState() => _UserDetailScreenState();
}

class _UserDetailScreenState extends State<UserDetailScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;
  late PixivUser _user;

  bool _loadingUser = false;
  String? _userError;

  List<Illust> _illusts = [];
  bool _loadingIllusts = false;
  String? _illustError;

  List<Novel> _novels = [];
  bool _loadingNovels = false;
  String? _novelError;

  @override
  void initState() {
    super.initState();
    _user = widget.user;
    _tab = TabController(length: 2, vsync: this);
    _tab.addListener(() {
      if (mounted) setState(() {});
    });
    _loadDetail();
    _loadIllusts();
    _loadNovels();
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  Future<void> _loadDetail() async {
    if (_loadingUser) return;
    setState(() {
      _loadingUser = true;
      _userError = null;
    });
    try {
      final detail = await context.read<PixivClient>().userDetail(_user.id);
      if (mounted) setState(() => _user = detail);
    } catch (e) {
      debugPrint('原始错误: $e');
      LogCenter.instance.add('ERROR', e);
      if (mounted) setState(() => _userError = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loadingUser = false);
    }
  }

  Future<void> _loadIllusts() async {
    if (_loadingIllusts) return;
    setState(() {
      _loadingIllusts = true;
      _illustError = null;
    });
    try {
      final list = await context.read<PixivClient>().userIllusts(_user.id);
      if (mounted) setState(() => _illusts = list);
    } catch (e) {
      debugPrint('原始错误: $e');
      LogCenter.instance.add('ERROR', e);
      if (mounted) setState(() => _illustError = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loadingIllusts = false);
    }
  }

  Future<void> _loadNovels() async {
    if (_loadingNovels) return;
    setState(() {
      _loadingNovels = true;
      _novelError = null;
    });
    try {
      final list = await context.read<PixivClient>().userNovels(_user.id);
      if (mounted) setState(() => _novels = list);
    } catch (e) {
      debugPrint('原始错误: $e');
      LogCenter.instance.add('ERROR', e);
      if (mounted) setState(() => _novelError = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loadingNovels = false);
    }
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
    final client = context.read<PixivClient>();
    return Scaffold(
      appBar: AppBar(
        title: Text(_user.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        bottom: TabBar(
          controller: _tab,
          labelColor: AppTheme.primary,
          unselectedLabelColor: AppTheme.subtext,
          indicatorColor: AppTheme.primary,
          tabs: const [
            Tab(text: '作品'),
            Tab(text: '小说'),
          ],
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _profileHeader(client),
            const SizedBox(height: 8),
            if (_tab.index == 0) _illustSection(client) else _novelSection(client),
          ],
        ),
      ),
    );
  }

  Widget _profileHeader(PixivClient client) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 34,
                backgroundColor: AppTheme.divider,
                backgroundImage: _user.profileImage != null
                    // 头像按 34px 半径显示，用 ResizeImage 限制解码尺寸。
                    ? ResizeImage(
                        CachedNetworkImageProvider(
                          _user.profileImage!,
                          headers: client.imageHeaders(),
                        ),
                        width: 80,
                        height: 80,
                      )
                    : null,
                child: _user.profileImage == null
                    ? const Icon(Icons.person, size: 34, color: AppTheme.subtext)
                    : null,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _user.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _user.account?.isNotEmpty == true
                          ? '@${_user.account}'
                          : '用户 ID: ${_user.id}',
                      style: const TextStyle(
                          fontSize: 12, color: AppTheme.subtext),
                    ),
                  ],
                ),
              ),
              OutlinedButton(
                onPressed: _toggleFollow,
                style: OutlinedButton.styleFrom(
                  foregroundColor:
                      _user.isFollowed ? AppTheme.subtext : AppTheme.primary,
                  side: BorderSide(
                    color: _user.isFollowed ? AppTheme.divider : AppTheme.primary,
                  ),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18)),
                  minimumSize: const Size(72, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                child: Text(
                  _user.isFollowed ? '已关注' : '关注',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          if (_user.bio != null && _user.bio!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              _user.bio!,
              style: const TextStyle(fontSize: 13, height: 1.5),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.people_outline,
                  size: 15, color: AppTheme.subtext),
              const SizedBox(width: 4),
              Text(
                '${_user.totalFollowers ?? 0} 关注者',
                style: const TextStyle(fontSize: 12, color: AppTheme.subtext),
              ),
              if (_loadingUser) ...[
                const SizedBox(width: 12),
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ],
            ],
          ),
          if (_userError != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '资料刷新失败：$_userError',
                style: const TextStyle(fontSize: 11, color: Colors.redAccent),
              ),
            ),
        ],
      ),
    );
  }

  Widget _illustSection(PixivClient client) {
    if (_loadingIllusts && _illusts.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_illustError != null && _illusts.isEmpty) {
      return _errorBox(_illustError!, _loadIllusts);
    }
    if (_illusts.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(child: Text('该作者还没有公开作品')),
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(4),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
        childAspectRatio: 0.68,
      ),
      itemCount: _illusts.length,
      itemBuilder: (context, i) {
        final illust = _illusts[i];
        return IllustCard(
          illust: illust,
          showUser: false,
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => IllustDetailScreen(illust: illust),
          )),
        );
      },
    );
  }

  Widget _novelSection(PixivClient client) {
    if (_loadingNovels && _novels.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_novelError != null && _novels.isEmpty) {
      return _errorBox(_novelError!, _loadNovels);
    }
    if (_novels.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(child: Text('该作者还没有公开小说')),
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(8),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 0.72,
      ),
      itemCount: _novels.length,
      itemBuilder: (context, i) => _novelCard(client, _novels[i]),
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
                      // 2 列小说缩略图限制解码尺寸。
                      memCacheWidth: 300,
                      memCacheHeight: 300,
                      fit: BoxFit.cover,
                      placeholder: (_, __) =>
                          const Center(child: CircularProgressIndicator()),
                      errorWidget: (_, __, ___) =>
                          const Icon(Icons.broken_image),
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
                  if (novel.textLength > 0)
                    Text(
                      '${novel.textLength} 字',
                      style: const TextStyle(fontSize: 10, color: AppTheme.subtext),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorBox(String message, Future<void> Function() onRetry) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_outlined, size: 48, color: Colors.grey),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('重试'),
          ),
        ],
      ),
    );
  }
}
