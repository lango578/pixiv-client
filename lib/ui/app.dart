import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../core/download_manager.dart';
import 'theme.dart';
import 'home_screen.dart';
import 'new_screen.dart';
import 'following_screen.dart';
import 'favorites_screen.dart';
import 'search_screen.dart';
import 'download_screen.dart';

/// 首页收藏入口请求切换到底部导航的收藏页（索引 4）。
final ValueNotifier<int> tabSwitchNotifier = ValueNotifier<int>(0);

class PixivApp extends StatefulWidget {
  const PixivApp({super.key});

  @override
  State<PixivApp> createState() => _PixivAppState();
}

class _PixivAppState extends State<PixivApp> {
  static const int _pageCount = 6;

  int _index = 0;

  /// 页面按需构造：首页先建好，其它页首次切到时才实例化，
  /// 避免 IndexedStack 一次 initState 六个页面、首屏并发拉四路数据。
  final List<Widget?> _pages = [
    const HomeScreen(),
    null,
    null,
    null,
    null,
    null,
  ];

  void _ensurePage(int index) {
    if (index < 0 || index >= _pageCount || _pages[index] != null) return;
    switch (index) {
      case 1:
        _pages[index] = const SearchScreen();
        break;
      case 2:
        _pages[index] = const NewScreen();
        break;
      case 3:
        _pages[index] = const DownloadScreen();
        break;
      case 4:
        _pages[index] = const FavoritesScreen();
        break;
      case 5:
        _pages[index] = const FollowingScreen();
        break;
    }
  }

  void _switchTo(int i) {
    if (i < 0 || i >= _pageCount) return;
    if (_index != i) {
      setState(() {
        _index = i;
        _ensurePage(i);
      });
    }
    if (tabSwitchNotifier.value != i) tabSwitchNotifier.value = i;
  }

  void _onTabSwitch() {
    if (!mounted || _index == tabSwitchNotifier.value) return;
    _switchTo(tabSwitchNotifier.value);
  }

  @override
  void initState() {
    super.initState();
    tabSwitchNotifier.addListener(_onTabSwitch);
    final state = context.read<AppState>();
    state.loadFeed();
  }

  @override
  void dispose() {
    tabSwitchNotifier.removeListener(_onTabSwitch);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final downloads = context.watch<DownloadManager>();
    return MaterialApp(
      title: 'Pixiv',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: Scaffold(
        body: IndexedStack(
          index: _index,
          children: List.generate(
            _pageCount,
            (i) => _pages[i] ?? const SizedBox.shrink(),
          ),
        ),
        bottomNavigationBar: BottomNavigationBar(
          currentIndex: _index,
          onTap: _switchTo,
          type: BottomNavigationBarType.fixed,
          iconSize: 22,
          selectedFontSize: 11,
          unselectedFontSize: 10,
          items: [
            const BottomNavigationBarItem(
                icon: Icon(Icons.home_outlined),
                activeIcon: Icon(Icons.home),
                label: '主页'),
            const BottomNavigationBarItem(
                icon: Icon(Icons.search_outlined),
                activeIcon: Icon(Icons.search),
                label: '搜索'),
            const BottomNavigationBarItem(
                icon: Icon(Icons.auto_awesome_outlined),
                activeIcon: Icon(Icons.auto_awesome),
                label: '新作'),
            BottomNavigationBarItem(
              icon: Badge(
                isLabelVisible: downloads.active.isNotEmpty,
                label: Text('${downloads.active.length}'),
                child: const Icon(Icons.download_outlined),
              ),
              activeIcon: const Icon(Icons.download),
              label: '下载',
            ),
            const BottomNavigationBarItem(
                icon: Icon(Icons.favorite_border),
                activeIcon: Icon(Icons.favorite),
                label: '收藏'),
            const BottomNavigationBarItem(
                icon: Icon(Icons.people_outline),
                activeIcon: Icon(Icons.people),
                label: '关注'),
          ],
        ),
      ),
    );
  }
}
