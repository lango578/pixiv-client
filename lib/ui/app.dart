import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../core/download_manager.dart';
import 'theme.dart';
import 'home_screen.dart';
import 'favorites_screen.dart';
import 'search_screen.dart';
import 'download_screen.dart';
import 'settings_screen.dart';

class PixivApp extends StatefulWidget {
  const PixivApp({super.key});

  @override
  State<PixivApp> createState() => _PixivAppState();
}

class _PixivAppState extends State<PixivApp> {
  int _index = 0;

  final _pages = const [
    HomeScreen(),
    FavoritesScreen(),
    SearchScreen(),
    DownloadScreen(),
    SettingsScreen(),
  ];

  @override
  void initState() {
    super.initState();
    final state = context.read<AppState>();
    state.loadFeed();
  }

  @override
  Widget build(BuildContext context) {
    final downloads = context.watch<DownloadManager>();
    return MaterialApp(
      title: 'Pixiv',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: Scaffold(
        // Android 15/16/17 强制 edge-to-edge，用 SafeArea 避开状态栏/刘海/手势条
        body: SafeArea(
          top: true,
          bottom: false, // 底部导航自己处理手势条
          child: IndexedStack(index: _index, children: _pages),
        ),
        bottomNavigationBar: BottomNavigationBar(
          currentIndex: _index,
          onTap: (i) => setState(() => _index = i),
          items: [
            const BottomNavigationBarItem(
                icon: Icon(Icons.explore_outlined),
                activeIcon: Icon(Icons.explore),
                label: '首页'),
            const BottomNavigationBarItem(
                icon: Icon(Icons.favorite_border),
                activeIcon: Icon(Icons.favorite),
                label: '收藏'),
            const BottomNavigationBarItem(
                icon: Icon(Icons.search_outlined),
                activeIcon: Icon(Icons.search),
                label: '搜索'),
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
                icon: Icon(Icons.settings_outlined),
                activeIcon: Icon(Icons.settings),
                label: '设置'),
          ],
        ),
      ),
    );
  }
}
