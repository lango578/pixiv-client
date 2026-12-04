import 'dart:convert';

import '../core/content_filter.dart';
import 'user.dart';

/// 作品类型：插画 / 漫画 / 动图（ugoira）
enum IllustType { illust, manga, ugoira }

extension IllustTypeX on IllustType {
  String get apiValue => switch (this) {
        IllustType.illust => 'illust',
        IllustType.manga => 'manga',
        IllustType.ugoira => 'ugoira',
      };

  static IllustType from(String? v) => switch (v) {
        'manga' => IllustType.manga,
        'ugoira' => IllustType.ugoira,
        _ => IllustType.illust,
      };
}

/// 单张图（含 Pixiv 特有的大图 / 中等图 / 缩略图地址）
class PixivImage {
  final String original;
  final String? large;
  final String? medium;
  final String? squareMedium;

  const PixivImage({
    required this.original,
    this.large,
    this.medium,
    this.squareMedium,
  });

  String get bestThumb => squareMedium ?? medium ?? large ?? original;
  String get bestPreview => large ?? medium ?? original;

  factory PixivImage.fromJson(Map<String, dynamic>? j) {
    j ??= const {};
    return PixivImage(
      original: (j['original_image_url'] ?? j['original'] ?? '') as String,
      large: j['large_image_url'] as String?,
      medium: j['medium_image_url'] as String?,
      squareMedium: j['square_medium_image_url'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'original_image_url': original,
        'large_image_url': large,
        'medium_image_url': medium,
        'square_medium_image_url': squareMedium,
      };
}

/// ugoira 动图帧信息
class UgoiraMeta {
  final String originalSrc;
  final String mimeType;
  final List<Map<String, dynamic>> frames;

  const UgoiraMeta({
    required this.originalSrc,
    required this.mimeType,
    required this.frames,
  });

  factory UgoiraMeta.fromJson(Map<String, dynamic>? j) {
    j ??= const {};
    return UgoiraMeta(
      originalSrc: (j['original_src'] ?? '') as String,
      mimeType: (j['mime_type'] ?? 'image/jpeg') as String,
      frames: (j['frames'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
    );
  }
}

/// 一个作品（可能含多张图，多图作品 id 相同、page 不同）
class Illust {
  final int id;
  final String title;
  final String? caption;
  final IllustType type;
  final int pageCount;
  final bool isBookmarked;
  final bool isFollowed;
  final int totalBookmarks;
  final int totalView;
  final int width;
  final int height;
  final DateTime createDate;
  final PixivUser? user;
  final PixivImage image;
  final List<PixivImage>? metaPages;
  final List<String> tags;
  final UgoiraMeta? ugoiraMeta;

  const Illust({
    required this.id,
    required this.title,
    this.caption,
    required this.type,
    this.pageCount = 1,
    this.isBookmarked = false,
    this.isFollowed = false,
    this.totalBookmarks = 0,
    this.totalView = 0,
    this.width = 0,
    this.height = 0,
    required this.createDate,
    this.user,
    required this.image,
    this.metaPages,
    this.tags = const [],
    this.ugoiraMeta,
  });

  /// 多图作品里展开出的每一页图片地址
  List<PixivImage> get pages {
    if (pageCount <= 1) return [image];
    final src = metaPages ?? const <PixivImage>[];
    if (src.length == pageCount) return src;
    return List.generate(pageCount, (i) => _synthesizePage(i));
  }

  PixivImage _synthesizePage(int index) {
    // Pixiv 多图 original 地址形如 ..._p0.jpg，按顺序替换页码
    final original = _replacePage(image.original, index);
    return PixivImage(
      original: original,
      large: _replacePage(image.large ?? image.original, index),
      medium: _replacePage(image.medium ?? image.original, index),
      squareMedium: image.squareMedium,
    );
  }

  static String _replacePage(String url, int index) {
    return url.replaceFirstMapped(RegExp(r'_p\d+'), (m) => '_p$index');
  }

  factory Illust.fromJson(Map<String, dynamic> j) {
    final meta = j['meta_pages'] as List?;
    return Illust(
      id: j['id'] is int ? j['id'] as int : int.tryParse('${j['id']}') ?? 0,
      title: (j['title'] ?? '') as String,
      caption: j['caption'] as String?,
      type: IllustTypeX.from(j['type'] as String?),
      pageCount: (j['page_count'] as num?)?.toInt() ?? 1,
      isBookmarked: j['is_bookmarked'] as bool? ?? false,
      isFollowed: j['is_followed'] as bool? ?? false,
      totalBookmarks: (j['total_bookmarks'] as num?)?.toInt() ?? 0,
      totalView: (j['total_view'] as num?)?.toInt() ?? 0,
      width: (j['width'] as num?)?.toInt() ?? 0,
      height: (j['height'] as num?)?.toInt() ?? 0,
      createDate: DateTime.tryParse((j['create_date'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      user: j['user'] != null
          ? PixivUser.fromJson(Map<String, dynamic>.from(j['user'] as Map))
          : null,
      image: PixivImage.fromJson(Map<String, dynamic>.from(
          (j['meta_single_page'] as Map? ?? j['image_urls'] as Map?) ?? const {})),
      metaPages: meta
          ?.map((e) => PixivImage.fromJson(
              Map<String, dynamic>.from((e as Map)['image_urls'] as Map? ?? const {})))
          .toList(),
      tags: (j['tags'] as List? ?? [])
          .map((e) => (e is Map ? (e['name'] ?? e['translated_name'] ?? '') : e).toString())
          .where((s) => s.isNotEmpty)
          .toList(),
      ugoiraMeta: j['ugoira_meta'] != null
          ? UgoiraMeta.fromJson(Map<String, dynamic>.from(j['ugoira_meta'] as Map))
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'caption': caption,
        'type': type.apiValue,
        'page_count': pageCount,
        'is_bookmarked': isBookmarked,
        'total_bookmarks': totalBookmarks,
        'image_urls': image.toJson(),
        'tags': tags,
        'create_date': createDate.toIso8601String(),
      };

  String toStorageJson() => jsonEncode(toJson());

  /// 从 API 响应解析列表，并在数据层过滤广告/推广作品。
  /// 所有列表（推荐 / 排行 / 搜索 / 收藏）都走这里，因此统一保持干净。
  static List<Illust> listFromJson(Map<String, dynamic> body) {
    final list = (body['illusts'] ?? body['works'] ?? []) as List? ?? const [];
    return list
        .whereType<Map>()
        .map((e) => Illust.fromJson(Map<String, dynamic>.from(e)))
        .where((illust) => !isPromotional(illust))
        .toList();
  }
}
