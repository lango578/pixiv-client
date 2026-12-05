/// Pixiv 小说条目（列表 / 搜索接口返回的对象）。
class Novel {
  final int id;
  final String title;
  final String? caption;
  final String userName;
  final int userId;
  final String thumbUrl;
  final List<String> tags;
  final int textLength;

  const Novel({
    required this.id,
    required this.title,
    this.caption,
    this.userName = '',
    this.userId = 0,
    this.thumbUrl = '',
    this.tags = const [],
    this.textLength = 0,
  });

  factory Novel.fromJson(Map<String, dynamic> j) {
    final user = j['user'] is Map ? Map<String, dynamic>.from(j['user'] as Map) : const {};
    final images = j['image_urls'] is Map
        ? Map<String, dynamic>.from(j['image_urls'] as Map)
        : const <String, dynamic>{};
    final cover = j['cover'] is Map
        ? Map<String, dynamic>.from(j['cover'] as Map)
        : const <String, dynamic>{};
    final thumb = images['square_medium'] ??
        images['medium'] ??
        images['large'] ??
        cover['square_medium'] ??
        cover['medium'] ??
        cover['large'] ??
        j['thumbnail_url'] ??
        '';
    return Novel(
      id: j['id'] is int ? j['id'] as int : int.tryParse('${j['id']}') ?? 0,
      title: (j['title'] ?? '') as String,
      caption: j['caption'] as String?,
      userName: (user['name'] ?? '') as String,
      userId: user['id'] is int
          ? user['id'] as int
          : int.tryParse('${user['id'] ?? 0}') ?? 0,
      thumbUrl: thumb as String,
      tags: (j['tags'] as List? ?? [])
          .map((e) => (e is Map ? (e['name'] ?? e['translated_name'] ?? '') : e).toString())
          .where((s) => s.isNotEmpty)
          .toList(),
      textLength: (j['text_length'] as num?)?.toInt() ?? 0,
    );
  }

  static List<Novel> listFromJson(Map<String, dynamic> body) {
    final list = (body['novels'] as List?) ?? const [];
    return list
        .whereType<Map>()
        .map((e) => Novel.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }
}
