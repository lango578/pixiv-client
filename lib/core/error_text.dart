import 'package:dio/dio.dart';

/// 把任意异常/错误文本转换成用户可读的简短中文提示。
String friendlyError(Object? error) {
  if (error is DioException) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
        return '连接超时，请检查网络或稍后重试';
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return '网络较慢，请稍后重试';
      case DioExceptionType.badResponse:
        final status = error.response?.statusCode;
        if (status == 400) {
          return '请求被服务器拒绝，请先登录或稍后重试';
        }
        if (status == 401 || status == 403) {
          return '登录已失效，请重新登录';
        }
        if (status == 429) {
          return '请求太频繁，请稍后再试';
        }
        if (status != null && status >= 500 && status < 600) {
          return '服务器暂时不可用，请稍后重试';
        }
        return '网络请求失败，请稍后重试';
      case DioExceptionType.connectionError:
        return '网络连接失败，请检查代理或网络';
      default:
        return '网络请求失败，请稍后重试';
    }
  }

  final text = error?.toString();
  if (text != null) {
    const techKeys = <String>[
      'DioException',
      'validateStatus',
      'SocketException',
      'HandshakeException',
      '400',
    ];
    if (techKeys.any(text.contains)) {
      return '网络请求失败，请检查网络或登录后重试';
    }
    if (text.length <= 60) {
      return text;
    }
    return '${text.substring(0, 60)}…';
  }

  return '加载失败，请稍后重试';
}
