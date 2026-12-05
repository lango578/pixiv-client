import 'package:flutter/material.dart';

import 'web_login_screen.dart';

/// 登录入口：直接打开 Pixiv 官方 OAuth 登录页。
///
/// 官方登录页支持 Pixiv 提供的全部登录方式（Google / Apple / 邮箱等），
/// 登录成功后由 WebLoginScreen 拦截授权码并换取 token，自动返回 App。
/// 不再提供手动粘贴 refresh_token 的入口。
class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) => const WebLoginScreen();
}
