import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:provider/provider.dart';

import '../core/client.dart';
import '../core/error_text.dart';
import '../core/log_center.dart';
import '../models/novel.dart';
import '../models/user.dart';
import '../state/app_state.dart';
import 'illust_detail_screen.dart';
import 'novel_detail_screen.dart';
import 'theme.dart';
import 'user_detail_screen.dart';
import 'widgets/illust_card.dart';

enum _SearchMode { illust, novel, user }

class SearchScreen extends StatefulWidget {
  final String? initialKeyword;

  const SearchScreen({super.key, this.initialKeyword});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen>
    with SingleTickerProviderStateMixin {
  final _controller = TextEditingController();
  final _tags = ['原神', '初音ミク', '女の子', '風景', 'オリジナル', '二次元'];

  late final TabController _tab;
  _SearchMode _mode = _SearchMode.illust;

  List<Novel> _novels = [];
  bool _novelLoading = false;
  String? _novelError;
  String _novelKeyword = '';

  List<UserPreview> _users = [];
  bool _userLoading = false;
  String? _userError;
  String _userKeyword = '';

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 3, vsync: this);
    _tab.addListener(() {
      if (mounted && _tab.index != _mode.index) {
        setState(() => _mode = _SearchMode.values[_tab.index]);
        final keyword = _controller.text.trim();
        if (keyword.isNotEmpty) _runSearch(keyword);
      }
    });
    _controller.addListener(() {
      if (mounted) setState(() {});
    });
    final initial = widget.initialKeyword?.trim();
    if (initial != null && initial.isNotEmpty) {
      _controller.text = initial;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _runSearch(initial);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _tab.dispose();
    super.dispose();
  }

  Future<void> _runSearch(String value) async {
    final keyword = value.trim();
    if (keyword.isEmpty) return;
    FocusScope.of(context).unfocus();
    switch (_mode) {
      case _SearchMode.illust:
        await context.read<AppState>().search(keyword);
        break;
      case _SearchMode.novel:
        _novelKeyword = keyword;
        await _searchNovels(keyword);
        break;
      case _SearchMode.user:
        _userKeyword = keyword;
        await _searchUsers(keyword);
        break;
    }
  }

  Future<void> _searchNovels(String keyword) async {
    if (_novelLoading) return;
    setState(() {
      _novelLoading = true;
      _novelError = null;
    });
    try {
      final list = await context.read<PixivClient>().searchNovels(keyword);
      if (mounted) setState(() => _novels = list);
    } catch (e) {
      debugPrint('原始错误: $e');
      LogCenter.instance.add('ERROR', e);
      if (mounted) setState(() => _novelError = friendlyError(e));
    } finally {
      if (mounted) setState(() => _novelLoading = false);
    }
  }

  Future<void> _searchUsers(String keyword) async {
    if (_userLoading) return;
    setState(() {
      _userLoading = true;
      _userError = null;
    });
    try {
      final list =
          await context.read<PixivClient>().searchUserPreviews(keyword);
      if (mounted) setState(() => _users = list);
    } catch (e) {
      debugPrint('原始错误: $e');
      LogCenter.instance.add('ERROR', e);
      if (mounted) setState(() => _userError = friendlyError(e));
    } finally {
      if (mounted) setState(() => _userLoading = false);
    }
  }

  Widget _searchField(AppState state) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: TextField(
        controller: _controller,
        textInputAction: TextInputAction.search,
        onSubmitted: _runSearch,
        decoration: InputDecoration(
          hintText: switch (_mode) {
            _SearchMode.illust => '搜索插画 / 漫画 / 标签 / 画师',
            _SearchMode.novel => '搜索小说 / 标签',
            _SearchMode.user => '搜索用户 / 作者',
          },
          prefixIcon: const Icon(Icons.search, size: 20),
          filled: true,
          fillColor: const Color(0xFFF1F3F5),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(20),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
          suffixIcon: _controller.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () {
                    _controller.clear();
                    setState(() {});
                  },
                )
              : null,
        ),
      ),
    );
  }

  Widget _modeTabs() {
    return TabBar(
      controller: _tab,
      labelColor: AppTheme.primary,
      unselectedLabelColor: AppTheme.subtext,
      indicatorColor: AppTheme.primary,
      indicatorWeight: 2,
      labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      unselectedLabelStyle: const TextStyle(fontSize: 13),
      tabs: const [
        Tab(text: '插画/漫画'),
        Tab(text: '小说'),
        Tab(text: '用户'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final client = context.read<PixivClient>();
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: Navigator.canPop(context),
        titleSpacing: 0,
        toolbarHeight: 112,
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: _searchField(state)),
                IconButton(
                  icon: const Icon(Icons.search),
                  tooltip: '搜索',
                  onPressed: () => _runSearch(_controller.text),
                ),
                const SizedBox(width: 4),
              ],
            ),
            _modeTabs(),
          ],
        ),
      ),
      body: switch (_mode) {
        _SearchMode.illust => _illustBody(state),
        _SearchMode.novel => _novelBody(client),
        _SearchMode.user => _userBody(client),
      },
    );
  }

  Widget _illustBody(AppState state) {
    final keyword = _controller.text.trim();
    if (state.searchKeyword.isEmpty) return _hotTags(state);
    if (state.loading) return const Center(child: CircularProgressIndicator());
    if (state.error != null && state.searchResults.isEmpty) {
      return _errorBox(friendlyError(state.error), () => _runSearch(keyword));
    }
    if (state.searchResults.isEmpty) {
      return const Center(child: Text('没有找到相关插画或漫画'));
    }
    return MasonryGridView.count(
      crossAxisCount: 2,
      mainAxisSpacing: 4,
      crossAxisSpacing: 4,
      padding: const EdgeInsets.all(4),
      itemCount: state.searchResults.length,
      itemBuilder: (context, i) {
        final illust = state.searchResults[i];
        return IllustCard(
          illust: illust,
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => IllustDetailScreen(illust: illust),
          )),
        );
      },
    );
  }

  Widget _novelBody(PixivClient client) {
    final keyword = _novelKeyword;
    if (keyword.isEmpty) {
      return const Center(child: Text('输入关键词搜索小说'));
    }
    if (_novelLoading && _novels.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_novelError != null && _novels.isEmpty) {
      return _errorBox(_novelError!, () => _searchNovels(keyword));
    }
    if (_novels.isEmpty) {
      return const Center(child: Text('没有找到相关小说'));
    }
    return GridView.builder(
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

  Widget _userBody(PixivClient client) {
    final keyword = _userKeyword;
    if (keyword.isEmpty) {
      return const Center(child: Text('输入关键词搜索用户'));
    }
    if (_userLoading && _users.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_userError != null && _users.isEmpty) {
      return _errorBox(_userError!, () => _searchUsers(keyword));
    }
    if (_users.isEmpty) {
      return const Center(child: Text('没有找到相关用户'));
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _users.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, i) => _userRow(client, _users[i], i),
    );
  }

  Widget _hotTags(AppState state) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: const [
            Icon(Icons.local_fire_department, color: Colors.orange, size: 18),
            SizedBox(width: 6),
            Text('热门标签', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: _tags
              .map((t) => ActionChip(
                    label: Text(t),
                    onPressed: () {
                      _controller.text = t;
                      _runSearch(t);
                    },
                  ))
              .toList(),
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
                  const SizedBox(height: 4),
                  Text(
                    novel.userName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(fontSize: 11, color: AppTheme.subtext),
                  ),
                  if (novel.textLength > 0)
                    Text(
                      '${novel.textLength} 字',
                      style: const TextStyle(
                          fontSize: 10, color: AppTheme.subtext),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _userRow(PixivClient client, UserPreview preview, int index) {
    final user = preview.user;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: () => _openUser(user),
                child: CircleAvatar(
                  radius: 22,
                  backgroundColor: AppTheme.divider,
                  backgroundImage: user.profileImage != null
                      ? CachedNetworkImageProvider(
                          user.profileImage!,
                          headers: client.imageHeaders(),
                        )
                      : null,
                  child: user.profileImage == null
                      ? const Icon(Icons.person,
                          size: 22, color: AppTheme.subtext)
                      : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  onTap: () => _openUser(user),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        user.account?.isNotEmpty == true
                            ? '@${user.account}'
                            : '用户 ID: ${user.id}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11, color: AppTheme.subtext),
                      ),
                    ],
                  ),
                ),
              ),
              OutlinedButton(
                onPressed: () => _toggleFollow(index),
                style: OutlinedButton.styleFrom(
                  foregroundColor:
                      user.isFollowed ? AppTheme.subtext : AppTheme.primary,
                  side: BorderSide(
                    color:
                        user.isFollowed ? AppTheme.divider : AppTheme.primary,
                  ),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18)),
                  minimumSize: const Size(68, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                child: Text(
                  user.isFollowed ? '已关注' : '关注',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (preview.illusts.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('暂无公开作品',
                  style: TextStyle(fontSize: 11, color: AppTheme.subtext)),
            )
          else
            Row(
              children: preview.illusts.take(3).map((illust) {
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: GestureDetector(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => IllustDetailScreen(illust: illust),
                        ),
                      ),
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: CachedNetworkImage(
                            imageUrl: illust.image.bestThumb,
                            httpHeaders: client.imageHeaders(),
                            fit: BoxFit.cover,
                            placeholder: (_, __) => Container(
                                color: AppTheme.divider,
                                child: const Center(
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))),
                            errorWidget: (_, __, ___) => Container(
                                color: AppTheme.divider,
                                child: const Icon(Icons.broken_image,
                                    size: 18, color: AppTheme.subtext)),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  void _openUser(PixivUser user) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => UserDetailScreen(user: user),
    ));
  }

  Future<void> _toggleFollow(int index) async {
    final preview = _users[index];
    final add = !preview.user.isFollowed;
    setState(() {
      _users[index] =
          preview.copyWith(user: preview.user.copyWith(isFollowed: add));
    });
    try {
      await context.read<PixivClient>().follow(preview.user.id, add: add);
    } catch (e) {
      debugPrint('原始错误: $e');
      LogCenter.instance.add('ERROR', e);
      if (!mounted) return;
      setState(() {
        _users[index] =
            preview.copyWith(user: preview.user.copyWith(isFollowed: !add));
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('关注操作失败：${friendlyError(e)}')),
      );
    }
  }

  Widget _errorBox(String message, Future<void> Function() onRetry) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_outlined, size: 48, color: Colors.grey),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(message, textAlign: TextAlign.center),
          ),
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
