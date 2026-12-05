import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../core/client.dart';
import '../core/error_text.dart';
import '../core/log_center.dart';
import '../models/novel.dart';
import 'theme.dart';

/// 小说详情页：展示元数据 + 正文预览，并把 novel_text 直接写成 UTF-8 TXT。
class NovelDetailScreen extends StatefulWidget {
  final Novel novel;

  const NovelDetailScreen({super.key, required this.novel});

  @override
  State<NovelDetailScreen> createState() => _NovelDetailScreenState();
}

class _NovelDetailScreenState extends State<NovelDetailScreen> {
  final _preview = ValueNotifier<String?>(null);
  String? _textError;
  bool _downloading = false;

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  @override
  void dispose() {
    _preview.dispose();
    super.dispose();
  }

  Future<void> _loadPreview() async {
    try {
      final text = await context.read<PixivClient>().novelText(widget.novel.id);
      _preview.value = text;
    } catch (e) {
      debugPrint('原始错误: $e');
      LogCenter.instance.add('ERROR', e);
      if (mounted) setState(() => _textError = friendlyError(e));
    }
  }

  static String _safeName(String s) =>
      s.replaceAll(RegExp(r'[\\/:*?"<>|\r\n]'), '_');

  Future<void> _downloadTxt() async {
    if (_downloading) return;
    setState(() => _downloading = true);
    try {
      final client = context.read<PixivClient>();
      final text = await client.novelText(widget.novel.id);
      _preview.value = text;
      final dir = await getExternalStorageDirectory() ??
          await getApplicationDocumentsDirectory();
      final txtDir = Directory('${dir.path}/PixivClient/TXT');
      await txtDir.create(recursive: true);
      final novel = widget.novel;
      final path = '${txtDir.path}/${_safeName(novel.title)}_${novel.id}.txt';
      final content = '${novel.title}\n${novel.userName}\n\n$text';
      final file = File(path);
      await file.writeAsString(content, encoding: utf8, flush: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('TXT 已保存：$path')),
        );
      }
    } catch (e) {
      debugPrint('原始错误: $e');
      LogCenter.instance.add('ERROR', e);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('下载失败：${friendlyError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final novel = widget.novel;
    return Scaffold(
      appBar: AppBar(title: Text(novel.title)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              novel.title,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text('作者：${novel.userName}',
                style: const TextStyle(fontSize: 13, color: AppTheme.subtext)),
            if (novel.textLength > 0)
              Text('字数：${novel.textLength}',
                  style: const TextStyle(fontSize: 13, color: AppTheme.subtext)),
            if (novel.caption != null && novel.caption!.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('简介：${novel.caption}',
                  style: const TextStyle(fontSize: 14, height: 1.5)),
            ],
            if (novel.tags.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: novel.tags
                    .map((t) => Chip(
                          label: Text('#$t',
                              style: const TextStyle(fontSize: 11)),
                          visualDensity: VisualDensity.compact,
                        ))
                    .toList(),
              ),
            ],
            const SizedBox(height: 20),
            const Text('正文预览',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            ValueListenableBuilder<String?>(
              valueListenable: _preview,
              builder: (context, text, _) {
                if (_textError != null) {
                  return Text('正文加载失败：$_textError',
                      style: const TextStyle(color: Colors.red));
                }
                if (text == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (text.isEmpty) {
                  return const Text('（暂无正文）');
                }
                final preview = text.length > 1200
                    ? '${text.substring(0, 1200)}…\n\n（正文较长，下载 TXT 查看完整内容）'
                    : text;
                return Text(preview, style: const TextStyle(height: 1.6));
              },
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: ElevatedButton.icon(
            onPressed: _downloading ? null : _downloadTxt,
            icon: const Icon(Icons.download, size: 18),
            label: Text(_downloading ? '下载中…' : '下载 TXT'),
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22)),
            ),
          ),
        ),
      ),
    );
  }
}
