import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/client.dart';
import 'theme.dart';
import 'web_login_screen.dart';

/// 第三方客户端常用登录方式：用 refresh_token 换取令牌。
/// 用户在 Pixiv 网页端/官方 App 取得 token 后粘贴进来即可。
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loginInApp() async {
    setState(() => _error = null);
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const WebLoginScreen()),
    );
    if (ok == true && mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _login() async {
    final token = _controller.text.trim();
    if (token.isEmpty) {
      setState(() => _error = '请输入 refresh_token');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final client = context.read<PixivClient>();
      // 先用 token 换取有效令牌，校验通过后才由 client 内部持久化；
      // 无效 token 不再写盘（修复：校验前落盘）。
      await client.loginWithRefreshToken(token);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('登录 Pixiv')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.account_circle_outlined,
                size: 72, color: AppTheme.primary),
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _busy ? null : _loginInApp,
                icon: const Icon(Icons.open_in_browser),
                label: const Text('在 App 内登录（推荐，无需抓包）'),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              '在网页中登录你的 Pixiv 账号，登录完成后会自动返回 App。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppTheme.subtext, height: 1.5),
            ),
            const SizedBox(height: 24),
            const Divider(),
            const SizedBox(height: 12),
            const Text('高级：已有 refresh_token 时可用',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text(
              '已有 refresh_token 时可粘贴登录；token 仅保存在本机，客户端会自动续期。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppTheme.subtext, height: 1.5),
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _controller,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: 'refresh_token',
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!,
                  style: const TextStyle(fontSize: 12, color: Colors.red)),
            ],
            const SizedBox(height: 20),
            SizedBox(
              height: 46,
              child: ElevatedButton(
                onPressed: _busy ? null : _login,
                child: _busy
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(color: Colors.white),
                      )
                    : const Text('登录'),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              '提示：Pixiv 已强制要求登录后才能浏览。内置加速会在 App 启动时自动开启，'
              '无需在这里手动开 VPN。若登录后仍加载失败，请到设置页点「测速并选最优」换一个节点。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: AppTheme.subtext, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}
