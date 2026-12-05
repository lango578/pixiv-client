import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/download_manager.dart';
import '../core/error_text.dart';
import '../models/download_task.dart';
import 'theme.dart';

class DownloadScreen extends StatelessWidget {
  const DownloadScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final dm = context.watch<DownloadManager>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('下载管理'),
        actions: [
          if (dm.tasks.isNotEmpty)
            TextButton(
              onPressed: () {
                for (final t in List.of(dm.tasks)) dm.remove(t);
              },
              child: const Text('清空'),
            ),
        ],
      ),
      body: dm.tasks.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.download_done_outlined,
                      size: 64, color: AppTheme.subtext.withValues(alpha: .4)),
                  const SizedBox(height: 16),
                  const Text('暂无下载任务',
                      style: TextStyle(color: AppTheme.subtext)),
                  const SizedBox(height: 6),
                  const Text('在作品详情页点「下载全部」',
                      style: TextStyle(fontSize: 12, color: AppTheme.subtext)),
                ],
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: dm.tasks.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final t = dm.tasks[i];
                return _TaskTile(task: t, dm: dm);
              },
            ),
    );
  }
}

class _TaskTile extends StatelessWidget {
  final DownloadTask task;
  final DownloadManager dm;

  const _TaskTile({required this.task, required this.dm});

  @override
  Widget build(BuildContext context) {
    final color = switch (task.status) {
      DownloadStatus.done => Colors.green,
      DownloadStatus.failed => Colors.red,
      DownloadStatus.canceled => AppTheme.subtext,
      _ => AppTheme.primary,
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${task.title}  P${task.page + 1}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                Text(_statusText(task.status),
                    style: TextStyle(fontSize: 11, color: color)),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: task.status == DownloadStatus.done ? 1 : task.progress,
                minHeight: 6,
                backgroundColor: AppTheme.divider,
                color: color,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Text(
                  task.totalBytes > 0
                      ? '${_fmt(task.receivedBytes)} / ${_fmt(task.totalBytes)}'
                      : _fmt(task.receivedBytes),
                  style: const TextStyle(fontSize: 11, color: AppTheme.subtext),
                ),
                const Spacer(),
                if (task.status == DownloadStatus.failed)
                  TextButton(
                    onPressed: () => dm.retry(task),
                    child: const Text('重试'),
                  ),
                if (task.status == DownloadStatus.running ||
                    task.status == DownloadStatus.queued)
                  TextButton(
                    onPressed: () => dm.cancel(task),
                    child: const Text('取消'),
                  ),
                if (task.status == DownloadStatus.done)
                  TextButton.icon(
                    onPressed: () async {
                      final ok = await dm.saveToGallery(task);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(ok ? 'PDF 已存入 Download 目录' : '保存失败或权限不足'),
                        ));
                      }
                    },
                    icon: const Icon(Icons.folder_outlined, size: 14),
                    label: const Text('存入下载目录'),
                  ),
              ],
            ),
            if (task.error != null)
              Text(friendlyError(task.error!),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10, color: Colors.red)),
          ],
        ),
      ),
    );
  }

  String _statusText(DownloadStatus s) => switch (s) {
        DownloadStatus.queued => '排队中',
        DownloadStatus.running => '下载中',
        DownloadStatus.paused => '已暂停',
        DownloadStatus.done => '完成',
        DownloadStatus.failed => '失败',
        DownloadStatus.canceled => '已取消',
      };

  String _fmt(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
}
