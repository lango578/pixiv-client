import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../core/download_manager.dart';
import 'theme.dart';
import 'home_screen.dart';
import 'ranking_screen.dart';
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
    RankingScreen(),
    SearchScreen(),
    DownloadScreen(),
    SettingsScreen(),
  ];

  @override
  void initState() {
    super.initState();
    final state = context.read<AppState>();
    state.loadFeed();
    state.loadRanking();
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
          items: [
            const BottomNavigationBarItem(
                icon: Icon(Icons.explore_outlined),
                activeIcon: Icon(Icons.explore),
                label: '首页'),
            const BottomNavigationBarItem(
                icon: Icon(Icons.bar_chart_outlined),
                activeIcon: Icon(Icons.bar_chart),
                label: '排行'),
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
