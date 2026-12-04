import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import 'widgets/illust_card.dart';
import 'illust_detail_screen.dart';
import 'theme.dart';

class RankingScreen extends StatelessWidget {
  const RankingScreen({super.key});

  static const _modes = [
    ('day', '日榜'),
    ('week', '周榜'),
    ('month', '月榜'),
    ('day_male', '男性向'),
    ('day_female', '女性向'),
    ('week_original', '原创'),
  ];

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('排行榜'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(44),
          child: SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: _modes.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final (mode, label) = _modes[i];
                final selected = state.rankMode == mode;
                return ChoiceChip(
                  label: Text(label),
                  selected: selected,
                  onSelected: (_) => state.loadRanking(mode: mode, refresh: true),
                );
              },
            ),
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () => state.loadRanking(refresh: true),
        child: state.loading
            ? const Center(child: CircularProgressIndicator())
            : MasonryGridView.count(
                crossAxisCount: 2,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
                padding: const EdgeInsets.all(4),
                itemCount: state.ranking.length,
                itemBuilder: (context, i) {
                  final illust = state.ranking[i];
                  return Stack(
                    children: [
                      IllustCard(
                        illust: illust,
                        onTap: () => Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => IllustDetailScreen(illust: illust))),
                      ),
                      Positioned(
                        left: 8,
                        top: 8,
                        child: Container(
                          width: 26,
                          height: 26,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: i < 3 ? AppTheme.primary : Colors.black54,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text('${i + 1}',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}
