import 'filter_config.dart';
import '../models/illust.dart';

// ---------------------------------------------------------------------------
// 广告 / 推广内容过滤（数据层）
//
// 目标：在 API 响应解析成 Illust 列表时就把推广作品剔除，UI 无需任何改动。
// 具体启用哪几类规则由 FilterConfig（设置页）决定；总开关关闭时一律不过滤。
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

/// 低质量/暴露向标签词：需同时满足总收藏数阈值才会过滤。
const Set<String> _exposureTags = <String>{
  'r18',
  'r-18',
  'nsfw',
  '露出',
  '水着',
  'エロ',
  '成人',
  'おっぱい',
  '性器',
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

/// 多页作品 caption 中的推广/下载引导词。
const List<String> _promoGuideWords = <String>[
  '二维码',
  '加群',
  '下载',
  'htt p',
  'http',
  'https',
  'www.',
  't.me',
  'qq群',
  '微信群',
  '公众号',
];

bool _isOfficialAccount(Illust illust) {
  final user = illust.user;
  if (user == null) return false;
  // 去掉常见分隔符后精确匹配：pixiv_official / pixiv-official / pixivofficial
  final account = (user.account ?? '')
      .toLowerCase()
      .replaceAll(RegExp(r'[_\-\s.]'), '');
  return account == 'pixivofficial';
}

bool _hasTagAd(Illust illust) {
  for (final tag in illust.tags) {
    if (_tagAdWords.contains(tag.trim().toLowerCase())) return true;
  }
  return false;
}

bool _hasTitleAd(Illust illust) {
  final title = illust.title.trim();
  return title.isNotEmpty &&
      (_latinAdWord.hasMatch(title) || _cjkLeadAd.hasMatch(title));
}

bool _isLowQuality(Illust illust) {
  if (illust.totalBookmarks >= 50) return false;
  for (final tag in illust.tags) {
    if (_exposureTags.contains(tag.trim().toLowerCase())) return true;
  }
  return false;
}

bool _isFakeComic(Illust illust) {
  if (illust.pageCount <= 3) return false;
  final caption = (illust.caption ?? '').toLowerCase();
  for (final word in _promoGuideWords) {
    if (caption.contains(word)) return true;
  }
  return _hasTagAd(illust) || _hasTitleAd(illust);
}

/// 判断一个作品是否为需要屏蔽的内容。
///
/// 读取 FilterConfig.instance 的开关；总开关关闭时一律返回 false。
bool isPromotional(Illust illust) {
  final config = FilterConfig.instance;
  if (!config.enabled) return false;

  if (config.tags && _hasTagAd(illust)) return true;
  if (config.title && _hasTitleAd(illust)) return true;
  if (config.official && _isOfficialAccount(illust)) return true;
  if (config.lowQuality && _isLowQuality(illust)) return true;
  if (config.fakeComic && _isFakeComic(illust)) return true;

  return false;
}
