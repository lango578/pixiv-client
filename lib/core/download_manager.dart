import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:permission_handler/permission_handler.dart';

import '../models/download_task.dart';
import '../models/illust.dart';
import 'client.dart';

/// 全局下载队列：作品图片按页下载 → 合成 PDF → 可选存入相册/共享。
class DownloadManager extends ChangeNotifier {
  DownloadManager(this.client);

  final PixivClient client;
  final List<DownloadTask> _tasks = [];
  final Map<String, CancelToken> _cancels = {};
  final Map<int, Map<int, Uint8List>> _pages = {}; // illustId -> 页号 -> 图片字节
  int _concurrency = 2;
  bool _running = false;

  List<DownloadTask> get tasks => List.unmodifiable(_tasks);
  List<DownloadTask> get active =>
      _tasks.where((t) => t.status == DownloadStatus.running ||
          t.status == DownloadStatus.queued).toList();
  bool get isRunning => _running;

  set concurrency(int v) => _concurrency = v.clamp(1, 6);

  Future<String> get saveDir async {
    final dir = await getExternalStorageDirectory() ??
        await getApplicationDocumentsDirectory();
    final p = '${dir.path}/PixivClient/PDF';
    await Directory(p).create(recursive: true);
    return p;
  }

  /// 把整个作品加入队列：下载每页图片，全部完成后导出成 PDF。
  Future<String?> enqueueIllust(Illust illust) async {
    final related = _tasks.where((t) => t.illustId == illust.id).toList();
    if (related.any((t) => t.status != DownloadStatus.done &&
        t.status != DownloadStatus.failed)) {
      return null;
    }
    final dir = await saveDir;
    final pages = illust.pages;
    _pages[illust.id] = {};
    for (var i = 0; i < pages.length; i++) {
      final key = DownloadTask.keyOf(illust, i);
      final pdfPath = '$dir/${_safeName(illust.title)}_${illust.id}.pdf';
      if (_tasks.any((t) => t.key == key && t.status == DownloadStatus.done)) {
        continue;
      }
      _tasks.add(DownloadTask.fromIllust(
        illust: illust,
        page: i,
        url: pages[i].original,
        savePath: pdfPath,
      ));
    }
    notifyListeners();
    _pump();
    return '$dir/${_safeName(illust.title)}_${illust.id}.pdf';
  }

  String _safeName(String s) =>
      s.replaceAll(RegExp(r'[\\/:*?"<>|\r\n]'), '_');

  void _pump() {
    if (_running) return;
    _running = true;
    for (var i = 0; i < _concurrency; i++) {
      _worker();
    }
  }

  Future<void> _worker() async {
    while (true) {
      DownloadTask? task;
      for (final t in _tasks) {
        if (t.status == DownloadStatus.queued) {
          t.status = DownloadStatus.running;
          task = t;
          break;
        }
      }
      if (task == null) break;
      notifyListeners();
      try {
        final cancel = CancelToken();
        _cancels[task.key] = cancel;
        final bytes = BytesBuilder();
        await for (final chunk in client.imageBytes(task.url,
            cancelToken: cancel,
            onProgress: (r, total) {
              task!.receivedBytes = r;
              if (total > 0 && task.totalBytes != total) task.totalBytes = total;
              notifyListeners();
            })) {
          bytes.add(chunk);
        }
        final imageBytes = bytes.takeBytes();
        if (imageBytes.isEmpty) throw const FileSystemException('空响应');
        _tasks
            .where((t) => t.illustId == task!.illustId)
            .forEach((t) => t.receivedBytes += imageBytes.length);
        _pages.putIfAbsent(task.illustId, () => {})[task.page] = imageBytes;
        task.status = DownloadStatus.done;
        _cancels.remove(task.key);
        notifyListeners();

        // 该作品全部页面完成 → 合成 PDF
        final related = _tasks.where((t) => t.illustId == task!.illustId).toList();
        if (related.every((t) => t.status == DownloadStatus.done)) {
          await _exportPdf(task.illustId, related.first.savePath);
        }
      } catch (e) {
        if (task.status != DownloadStatus.canceled) {
          task.status = DownloadStatus.failed;
          task.error = e.toString();
        }
        _cancels.remove(task.key);
        notifyListeners();
      }
    }
    if (!_tasks.any((t) => t.status == DownloadStatus.queued)) {
      _running = false;
      notifyListeners();
    }
  }

  Future<void> _exportPdf(int illustId, String path) async {
    final pageMap = _pages[illustId];
    if (pageMap == null || pageMap.isEmpty) return;
    final pages = pageMap.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final pdf = pw.Document();
    for (final e in pages) {
      final bytes = e.value;
      final codec = await decodeImage(bytes);
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat(
            codec.width * 1.0,
            codec.height * 1.0,
            marginAll: 0,
          ),
          build: (_) => pw.FullPage(
            ignoreMargins: true,
            child: pw.Image(pw.MemoryImage(bytes),
                width: codec.width.toDouble(),
                height: codec.height.toDouble()),
          ),
        ),
      );
    }
    final f = File(path);
    await f.writeAsBytes(await pdf.save());
    _pages.remove(illustId);
    debugPrint('PDF 已导出: $path');
  }

  /// 读取图片宽高（支持 PNG/JPEG/WebP/GIF）。
  Future<ImageSize> decodeImage(Uint8List bytes) async {
    final image = img.decodeImage(bytes);
    if (image == null) return const ImageSize(1200, 1200);
    return ImageSize(image.width, image.height);
  }

  void cancel(DownloadTask task) {
    _cancels[task.key]?.cancel('用户取消');
    task.status = DownloadStatus.canceled;
    notifyListeners();
  }

  void retry(DownloadTask task) {
    task.status = DownloadStatus.queued;
    task.error = null;
    task.receivedBytes = 0;
    notifyListeners();
    _pump();
  }

  void remove(DownloadTask task) {
    _tasks.removeWhere((t) => t.key == task.key);
    notifyListeners();
  }

  /// PDF 存到系统文件目录（Android/Download），供文件管理器直接打开。
  Future<bool> saveToGallery(DownloadTask task) async {
    if (task.status != DownloadStatus.done) return false;
    final src = File(task.savePath);
    if (!await src.exists()) return false;
    final status = await Permission.storage.request();
    if (!status.isGranted) {
      final photos = await Permission.photos.request();
      if (!photos.isGranted && !photos.isLimited) return false;
    }
    final dir = await getExternalStorageDirectory();
    if (dir == null) return false;
    final target = '${dir.parent.path}/Download/${_safeName(task.title)}_${task.illustId}.pdf';
    final f = File(target);
    await f.writeAsBytes(await src.readAsBytes());
    return true;
  }

  int get doneCount =>
      _tasks.where((t) => t.status == DownloadStatus.done).length;
}

class ImageSize {
  final int width;
  final int height;
  const ImageSize(this.width, this.height);
}
