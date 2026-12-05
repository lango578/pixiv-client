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

class PixivApp extends StatefulWidget {
  const PixivApp({super.key});

  @override
  State<PixivApp> createState() => _PixivAppState();
}

class _PixivAppState extends State<PixivApp> {
  int _index = 0;

  final _pages = const [
    HomeScreen(),
    SearchScreen(),
    NewScreen(),
    DownloadScreen(),
    FavoritesScreen(),
    FollowingScreen(),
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
        body: IndexedStack(index: _index, children: _pages),
        bottomNavigationBar: BottomNavigationBar(
          currentIndex: _index,
          onTap: (i) => setState(() => _index = i),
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
