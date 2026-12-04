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

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'account': account,
        'profile_image_url': profileImage,
        'is_followed': isFollowed,
      };
}
