import 'illust.dart';

enum DownloadStatus { queued, running, paused, done, failed, canceled }

/// 一个下载条目 = 一个作品的一页
class DownloadTask {
  final String key; // '${illustId}_p$page'
  final int illustId;
  final int page;
  final String title;
  final String url;
  final String savePath;
  int totalBytes;
  int receivedBytes;
  DownloadStatus status;
  String? error;
  final DateTime createdAt;

  DownloadTask({
    required this.key,
    required this.illustId,
    required this.page,
    required this.title,
    required this.url,
    required this.savePath,
    this.totalBytes = 0,
    this.receivedBytes = 0,
    this.status = DownloadStatus.queued,
    this.error,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  double get progress =>
      totalBytes <= 0 ? 0 : (receivedBytes / totalBytes).clamp(0.0, 1.0);

  static String keyOf(Illust illust, int page) => '${illust.id}_p$page';

  static DownloadTask fromIllust({
    required Illust illust,
    required int page,
    required String url,
    required String savePath,
  }) {
    return DownloadTask(
      key: keyOf(illust, page),
      illustId: illust.id,
      page: page,
      title: illust.title,
      url: url,
      savePath: savePath,
    );
  }
}
