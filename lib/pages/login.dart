import 'dart:async';

import 'package:fl_clash/account/passkey_session.dart';
import 'package:fl_clash/account/account.dart';
import 'package:fl_clash/account/panel_api.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 未登录时的根页面：panel 账号登录，成功后由 Application 切回主页。
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _emailFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();
  final _codeController = TextEditingController();
  bool _usingCode = false;
  bool _sending = false;
  int _remaining = 0;
  Timer? _cooldown;
  PasskeySession? _passkey;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _cooldown?.cancel();
    _passkey?.cancel();
    _codeController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _emailFocusNode.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    if (_sending || _saving || _remaining > 0) return;
    final email = _emailController.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = '请填写有效邮箱');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await PanelApi.sendLoginCode(defaultPanelBaseUrl, email);
      if (!mounted) return;
      setState(() => _remaining = 90);
      _cooldown = Timer.periodic(const Duration(seconds: 1), (timer) {
        setState(() => _remaining--);
        if (_remaining == 0) timer.cancel();
      });
      _passwordFocusNode.requestFocus();
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = userFacingErrorMessage(e, context.appLocalizations),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _submit({bool passkey = false}) async {
    if (_saving || _sending) return;
    final email = _emailController.text.trim();
    final secret = _usingCode
        ? _codeController.text.trim()
        : _passwordController.text;
    if (!passkey && (email.isEmpty || secret.isEmpty)) {
      setState(() => _error = _usingCode ? '请填写邮箱和验证码' : '请填写邮箱和密码');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final api = defaultPanelBaseUrl;
      final account = ref.read(accountProvider.notifier);
      if (passkey) {
        final session = PasskeySession();
        setState(() => _passkey = session);
        final result = await session.run(api, defaultPanelWebUrl);
        if (!mounted || result == null) return;
        setState(() => _passkey = null);
        await account.loginWithPasskey(
          api,
          result.assertionId,
          result.domain,
          result.credential,
        );
      } else if (_usingCode) {
        await account.loginWithCode(api, email, secret);
      } else {
        await account.login(api, email, secret);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = userFacingErrorMessage(e, context.appLocalizations);
      });
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _passkey = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      title: '登录',
      body: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: 16).copyWith(
          top: context.sectionsTopPadding,
          bottom: 20 + context.bottomInset,
        ),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [
                  ErrorBanner(message: _error),
                  generateSection(
                    title: '米白云账号',
                    items: [
                      FormRow(
                        title: '邮箱',
                        trailing: FormRowTextField(
                          controller: _emailController,
                          focusNode: _emailFocusNode,
                          hintText: 'name@example.com',
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autocorrect: false,
                          onFieldSubmitted: (_) =>
                              _passwordFocusNode.requestFocus(),
                        ),
                      ),
                      if (_usingCode)
                        FormRow(
                          title: '验证码',
                          trailing: FormRowTextField(
                            controller: _codeController,
                            focusNode: _passwordFocusNode,
                            hintText: '6 位邮箱验证码',
                            autocorrect: false,
                            enableSuggestions: false,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _submit(),
                          ),
                        )
                      else
                        FormRow(
                          title: '密码',
                          trailing: FormRowSecretTextField(
                            controller: _passwordController,
                            focusNode: _passwordFocusNode,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _submit(),
                          ),
                        ),
                    ],
                  ),
                  if (_usingCode)
                    OutlinedButton(
                      onPressed: _remaining > 0 || _sending || _saving
                          ? null
                          : _sendCode,
                      child: Text(
                        _sending
                            ? '发送中…'
                            : _remaining > 0
                            ? '已发送，$_remaining 秒后重发'
                            : '发送邮箱验证码',
                      ),
                    ),
                  ElasticButton(
                    child: FilledButton(
                      onPressed: _saving || _sending ? null : () => _submit(),
                      child: _saving
                          ? const SizedBox.square(
                              dimension: 18,
                              child: ActivityIndicator(),
                            )
                          : const Text('登录'),
                    ),
                  ),
                  if (_passkey != null) ...[
                    const Text(
                      '请在系统浏览器中完成验证，然后返回米白云。',
                      textAlign: TextAlign.center,
                    ),
                    TextButton(
                      onPressed: _passkey!.cancel,
                      child: const Text('取消验证'),
                    ),
                  ] else
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 12,
                      children: [
                        TextButton(
                          onPressed: _saving || _sending
                              ? null
                              : () {
                                  _passwordFocusNode.unfocus();
                                  setState(() {
                                    _usingCode = !_usingCode;
                                    _error = null;
                                  });
                                },
                          child: Text(_usingCode ? '密码登录' : '验证码登录'),
                        ),
                        TextButton(
                          onPressed: _saving || _sending
                              ? null
                              : () => _submit(passkey: true),
                          child: const Text('通行密钥登录'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
