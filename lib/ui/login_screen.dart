import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/client.dart';
import '../core/constants.dart';
import '../core/vpn_bridge.dart';
import 'theme.dart';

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
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(PrefKeys.refreshToken, token);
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
            const Text('粘贴 Refresh Token',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text(
              '在浏览器登录 Pixiv，通过开发者工具或抓包获取 OAuth refresh_token。'
              'token 仅保存在本机，客户端会自动续期。',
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
            OutlinedButton.icon(
              onPressed: () async {
                await VpnBridge.instance.start(host: '127.0.0.1', port: 10809);
              },
              icon: const Icon(Icons.vpn_key_outlined),
              label: const Text('先开启内置 VPN 加速'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.primary,
                minimumSize: const Size(0, 44),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
