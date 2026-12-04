import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/illust.dart';

/// 本机浏览记录：只保存作品元数据，不保存任何图片文件 / 字节。
///
/// 存储格式：SharedPreferences 的 StringList，key = [storageKey]，
/// 每个元素是一条 JSON 字符串。最新浏览的条目排在最前，最多保留 [maxItems] 条。
class HistoryStore {
  HistoryStore._();

  static final HistoryStore instance = HistoryStore._();

  static const String storageKey = 'history.items';
  static const int maxItems = 200;

  SharedPreferences? _prefs;
  List<Map<String, dynamic>> _items = <Map<String, dynamic>>[];
  Future<void>? _writeChain;

  /// 启动时调用一次，把磁盘记录加载进内存缓存。
  Future<void> init({SharedPreferences? prefs}) async {
    _prefs = prefs ?? await SharedPreferences.getInstance();
    _items = _decode(_prefs!.getStringList(storageKey));
  }

  /// 同步读取缓存（按浏览时间倒序）。
  List<Map<String, dynamic>> getAll() {
    final sorted = List<Map<String, dynamic>>.from(_items)
      ..sort((a, b) => _viewedAt(b).compareTo(_viewedAt(a)));
    return List<Map<String, dynamic>>.unmodifiable(sorted);
  }

  /// 插入 / 更新一条浏览记录：同一 id 更新时间并移到最前。
  Future<void> record(Illust illust) {
    final entry = <String, dynamic>{
      'id': illust.id,
      'title': illust.title,
      'userName': illust.user?.name ?? '',
      'profileImage': illust.user?.profileImage ?? '',
      'thumbUrl': illust.image.bestThumb,
      'pageCount': illust.pageCount,
      'viewedAt': DateTime.now().toIso8601String(),
    };
    return _enqueue(() async {
      final next = _items
          .where((e) => !_sameId(e['id'], illust.id))
          .toList(growable: true);
      next.insert(0, entry);
      if (next.length > maxItems) {
        next.removeRange(maxItems, next.length);
      }
      await _persist(next);
    });
  }

  /// 清空全部浏览记录。
  Future<void> clear() =>
      _enqueue(() async => _persist(<Map<String, dynamic>>[]));

  /// 串行化写操作，避免连续打开详情时相互覆盖。
  Future<void> _enqueue(Future<void> Function() task) {
    final previous = _writeChain ?? Future<void>.value();
    final next = previous.catchError((Object _) {}).then((_) => task());
    // 链本身吞掉错误，防止一次失败堵住后续写入；返回值仍把错误交给调用方。
    _writeChain = next.catchError((Object _) {});
    return next;
  }

  Future<void> _persist(List<Map<String, dynamic>> next) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    _prefs = prefs;
    await prefs.setStringList(
      storageKey,
      next.map((e) => jsonEncode(e)).toList(growable: false),
    );
    _items = next;
  }

  static bool _sameId(Object? a, int b) {
    if (a is int) return a == b;
    return int.tryParse(a?.toString() ?? '') == b;
  }

  static DateTime _viewedAt(Map<String, dynamic> entry) =>
      DateTime.tryParse(entry['viewedAt']?.toString() ?? '') ??
      DateTime.fromMillisecondsSinceEpoch(0);

  static List<Map<String, dynamic>> _decode(List<String>? raw) {
    if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
    final result = <Map<String, dynamic>>[];
    for (final item in raw) {
      try {
        final decoded = jsonDecode(item);
        if (decoded is Map) {
          result.add(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {
        // 跳过损坏的单条记录，不影响其余历史。
      }
    }
    return result;
  }
}
