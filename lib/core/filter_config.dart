import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'constants.dart';

/// 内容过滤配置（单例）。
///
/// 内存中的 6 个开关与 SharedPreferences 双向同步；每次修改都会
/// [revision]++，首页等列表监听后可以立即刷新，不必重启 App。
class FilterConfig {
  FilterConfig._();

  static final FilterConfig instance = FilterConfig._();

  SharedPreferences? _prefs;

  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  bool _enabled = true;
  bool _tags = true;
  bool _title = true;
  bool _official = true;
  bool _lowQuality = false;
  bool _fakeComic = false;

  bool get enabled => _enabled;
  bool get tags => _tags;
  bool get title => _title;
  bool get official => _official;
  bool get lowQuality => _lowQuality;
  bool get fakeComic => _fakeComic;

  /// 从 SharedPreferences 读取配置。启动时调用一次。
  Future<void> init({SharedPreferences? prefs}) async {
    _prefs = prefs ?? await SharedPreferences.getInstance();
    _enabled = _prefs!.getBool(PrefKeys.filterEnabled) ?? true;
    _tags = _prefs!.getBool(PrefKeys.filterTags) ?? true;
    _title = _prefs!.getBool(PrefKeys.filterTitle) ?? true;
    _official = _prefs!.getBool(PrefKeys.filterOfficial) ?? true;
    _lowQuality = _prefs!.getBool(PrefKeys.filterLowQuality) ?? false;
    _fakeComic = _prefs!.getBool(PrefKeys.filterFakeComic) ?? false;
    revision.value++;
  }

  Future<void> _set(String key, bool value, void Function(bool) assign) async {
    assign(value);
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    _prefs = prefs;
    await prefs.setBool(key, value);
    revision.value++;
  }

  Future<void> setEnabled(bool value) =>
      _set(PrefKeys.filterEnabled, value, (v) => _enabled = v);

  Future<void> setTags(bool value) =>
      _set(PrefKeys.filterTags, value, (v) => _tags = v);

  Future<void> setTitle(bool value) =>
      _set(PrefKeys.filterTitle, value, (v) => _title = v);

  Future<void> setOfficial(bool value) =>
      _set(PrefKeys.filterOfficial, value, (v) => _official = v);

  Future<void> setLowQuality(bool value) =>
      _set(PrefKeys.filterLowQuality, value, (v) => _lowQuality = v);

  Future<void> setFakeComic(bool value) =>
      _set(PrefKeys.filterFakeComic, value, (v) => _fakeComic = v);
}
