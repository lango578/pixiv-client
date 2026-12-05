import 'illust.dart';
import 'novel.dart';

class PixivUser {
  final int id;
  final String name;
  final String? account;
  final String? profileImage;
  final bool isFollowed;
  final String? bio;
  final int? totalFollowers;

  const PixivUser({
    required this.id,
    required this.name,
    this.account,
    this.profileImage,
    this.isFollowed = false,
    this.bio,
    this.totalFollowers,
  });

  factory PixivUser.fromJson(Map<String, dynamic> j) => PixivUser(
        id: j['id'] is int ? j['id'] as int : int.tryParse('${j['id']}') ?? 0,
        name: (j['name'] ?? '') as String,
        account: j['account'] as String?,
        profileImage: j['profile_image_url'] as String?,
        isFollowed: j['is_followed'] as bool? ?? false,
        bio: j['comment'] as String?,
        totalFollowers: (j['total_followers'] as num?)?.toInt(),
      );

  PixivUser copyWith({
    int? id,
    String? name,
    String? account,
    String? profileImage,
    bool? isFollowed,
    String? bio,
    int? totalFollowers,
  }) =>
      PixivUser(
        id: id ?? this.id,
        name: name ?? this.name,
        account: account ?? this.account,
        profileImage: profileImage ?? this.profileImage,
        isFollowed: isFollowed ?? this.isFollowed,
        bio: bio ?? this.bio,
        totalFollowers: totalFollowers ?? this.totalFollowers,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'account': account,
        'profile_image_url': profileImage,
        'is_followed': isFollowed,
      };
}

/// /v1/search/user 的每个 user_preview：作者 + 最新插画 + 最新小说。
class UserPreview {
  final PixivUser user;
  final List<Illust> illusts;
  final List<Novel> novels;

  const UserPreview({
    required this.user,
    this.illusts = const [],
    this.novels = const [],
  });

  factory UserPreview.fromJson(Map<String, dynamic> j) {
    final userJson = j['user'] is Map
        ? Map<String, dynamic>.from(j['user'] as Map)
        : const <String, dynamic>{};
    final illustJson = (j['illusts'] as List?) ?? const [];
    final novelJson = (j['novels'] as List?) ?? const [];
    return UserPreview(
      user: PixivUser.fromJson(userJson),
      illusts: illustJson
          .whereType<Map>()
          .map((e) => Illust.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      novels: novelJson
          .whereType<Map>()
          .map((e) => Novel.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }

  UserPreview copyWith({
    PixivUser? user,
    List<Illust>? illusts,
    List<Novel>? novels,
  }) =>
      UserPreview(
        user: user ?? this.user,
        illusts: illusts ?? this.illusts,
        novels: novels ?? this.novels,
      );
}
