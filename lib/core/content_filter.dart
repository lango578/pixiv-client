import '../models/illust.dart';

// ---------------------------------------------------------------------------
// 广告 / 推广内容过滤（数据层）
//
// 目标：在 API 响应解析成 Illust 列表时就把推广作品剔除，UI 无需任何改动。
// 判定规则（满足任意一条即视为推广）：
//   a) tags 命中广告词 —— 整词精确匹配（小写后比较）。'pr' 这类短词只认独立 tag，
//      不做子串匹配，避免误伤普通作品。
//   b) title 命中广告词 —— 英文按词边界（大小写不敏感）；中文/日文按「明确前缀」
//      判定，如「【广告】新作」「PR: xxx」「広告 - xxx」，不做无脑 contains，
//      从而放过「广告牌少女」这类正常创作标题。
//   c) 发布者是 Pixiv 官方账号 —— 仅按 account 归一化后精确匹配。listFromJson
//      无法区分"推荐流"和"用户主动搜索/收藏"，所以这条刻意保守：不用宽泛的
//      user.name 包含匹配（'公式' 会误伤画师昵称），只认官方账号本身。
// ---------------------------------------------------------------------------

/// tags 中的广告词：整词精确匹配（已统一小写）。
const Set<String> _tagAdWords = <String>{
  '广告',
  '広告',
  'ad',
  'ads',
  'advertisement',
  'advertise',
  'promotion',
  'promotional',
  'pr',
  'タイアップ',
  '提供',
  'スポンサー',
  'sponsored',
  'sponsor',
};

/// 标题英文广告词：词边界匹配，大小写不敏感。
final RegExp _latinAdWord = RegExp(
  r'(?<![A-Za-z])(ad|ads|advertisement|advertise|promotion|promotional|pr|sponsored|sponsor)(?![A-Za-z])',
  caseSensitive: false,
);

/// 标题中日文广告词：仅匹配「开头明确前缀」，避免误伤标题中出现该词的普通作品。
/// 形如：【广告】xxx / [広告] xxx / PR: xxx / タイアップ - xxx
final RegExp _cjkLeadAd = RegExp(
  r'^\s*[\[【(（<＜]?\s*(广告|広告|タイアップ|提供|スポンサー|赞助|推广)\s*(?:[\]】)）>＞]|[：:]|\s|$)',
  caseSensitive: false,
);

bool _isOfficialAccount(Illust illust) {
  final user = illust.user;
  if (user == null) return false;
  // 去掉常见分隔符后精确匹配：pixiv_official / pixiv-official / pixivofficial
  final account = (user.account ?? '')
      .toLowerCase()
      .replaceAll(RegExp(r'[_\-\s.]'), '');
  return account == 'pixivofficial';
}

/// 判断一个作品是否为广告 / 推广内容。
///
/// [includeOfficialAccount] 默认开启官方账号判定（保守实现，见文件顶部说明）。
bool isPromotional(Illust illust, {bool includeOfficialAccount = true}) {
  // a) tags：整词精确匹配
  for (final tag in illust.tags) {
    if (_tagAdWords.contains(tag.trim().toLowerCase())) return true;
  }

  // b) title：英文词边界 + 中日文明确前缀
  final title = illust.title.trim();
  if (title.isNotEmpty &&
      (_latinAdWord.hasMatch(title) || _cjkLeadAd.hasMatch(title))) {
    return true;
  }

  // c) 发布者：官方账号（保守，见文件顶部说明）
  if (includeOfficialAccount && _isOfficialAccount(illust)) return true;

  return false;
}
