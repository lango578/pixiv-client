import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import 'widgets/illust_card.dart';
import 'illust_detail_screen.dart';
import 'novel_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  final _tags = ['原神', '初音ミク', '女の子', '風景', 'オリジナル', '二次元'];
  bool _novelMode = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    if (_novelMode) {
      return NovelScreen(
        initialKeyword: _controller.text.trim(),
        onBackToIllust: () => setState(() => _novelMode = false),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          autofocus: false,
          textInputAction: TextInputAction.search,
          onSubmitted: (v) => state.search(v),
          decoration: InputDecoration(
            hintText: '搜索作品 / 标签 / 画师',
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
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () => state.search(_controller.text),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Center(
              child: OutlinedButton(
                onPressed: () => setState(() => _novelMode = true),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(56, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
                child: const Text('小说', style: TextStyle(fontSize: 12)),
              ),
            ),
          ),
        ],
      ),
      body: state.searchKeyword.isEmpty
          ? _hotTags(state)
          : state.loading
              ? const Center(child: CircularProgressIndicator())
              : MasonryGridView.count(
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
                          builder: (_) => IllustDetailScreen(illust: illust))),
                    );
                  },
                ),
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
                      state.search(t);
                    },
                  ))
              .toList(),
        ),
      ],
    );
  }
}
