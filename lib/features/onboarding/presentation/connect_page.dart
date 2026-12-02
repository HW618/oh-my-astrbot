import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/scope.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';

class ConnectPage extends ConsumerStatefulWidget {
  const ConnectPage({super.key, this.editing});

  final ServerProfile? editing;

  @override
  ConsumerState<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends ConsumerState<ConnectPage> {
  late final TextEditingController _urlController;
  late final TextEditingController _apiKeyController;
  late final TextEditingController _usernameController;
  late final TextEditingController _nameController;

  bool _testing = false;
  bool _saving = false;
  bool _obscureKey = true;
  String? _error;
  ScopeCheckResult? _result;
  String? _certFingerprint;

  bool get _isEditing => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    _urlController = TextEditingController(text: editing?.baseUrl ?? '');
    _apiKeyController = TextEditingController();
    _usernameController = TextEditingController(
      text: editing?.username ?? 'admin',
    );
    _nameController = TextEditingController(text: editing?.name ?? '');
    _certFingerprint = editing?.certFingerprint;
    if (editing != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final key = await ref
            .read(profilesControllerProvider.notifier)
            .apiKeyFor(editing.id);
        if (mounted && key != null) {
          _apiKeyController.text = key;
        }
      });
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    _apiKeyController.dispose();
    _usernameController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  String _normalizedUrl() {
    var value = _urlController.text.trim();
    if (value.isEmpty) {
      return value;
    }
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      value = 'https://$value';
    }
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    if (value.endsWith('/api/v1')) {
      value = value.substring(0, value.length - '/api/v1'.length);
    }
    return value;
  }

  String _defaultName() {
    final uri = Uri.tryParse(_normalizedUrl());
    return uri?.host.isNotEmpty == true ? uri!.host : 'AstrBot';
  }

  ServerProfile _buildProfile() {
    return (widget.editing ??
            ServerProfile(
              id: 'profile-${DateTime.now().microsecondsSinceEpoch}',
              name: '',
              baseUrl: '',
              username: 'admin',
            ))
        .copyWith(
      name: _nameController.text.trim().isEmpty
          ? _defaultName()
          : _nameController.text.trim(),
      baseUrl: _normalizedUrl(),
      username: _usernameController.text.trim().isEmpty
          ? 'admin'
          : _usernameController.text.trim(),
      certFingerprint: _certFingerprint,
    );
  }

  String? _validate() {
    if (_normalizedUrl().isEmpty) {
      return '请填写服务器地址';
    }
    final uri = Uri.tryParse(_normalizedUrl());
    if (uri == null || uri.host.isEmpty) {
      return '服务器地址格式不正确';
    }
    if (_apiKeyController.text.trim().isEmpty) {
      return '请填写 API Key';
    }
    if (_usernameController.text.trim().isEmpty) {
      return '请填写用户名';
    }
    return null;
  }

  Future<void> _testConnection({bool silent = false}) async {
    if (_testing) {
      return;
    }
    final validation = _validate();
    if (validation != null) {
      setState(() => _error = validation);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _testing = true;
      _error = null;
    });
    HapticFeedback.selectionClick();
    final profile = _buildProfile();
    final apiKey = _apiKeyController.text.trim();
    final result = await AstrBotApiClient.checkScopes(profile, apiKey);
    if (!mounted) {
      return;
    }
    if (result.requiresTrust && result.fingerprint != null) {
      setState(() => _testing = false);
      final trusted = await _showCertificateDialog(
        host: result.host ?? profile.host,
        fingerprint: result.fingerprint!,
        message: result.message,
      );
      if (trusted) {
        setState(() => _certFingerprint = result.fingerprint);
        await _testConnection();
      } else {
        setState(() => _error = '已取消信任该证书，无法连接。');
      }
      return;
    }
    setState(() {
      _testing = false;
      _result = result;
      if (result.fingerprint != null) {
        _certFingerprint = result.fingerprint;
      }
      if (!result.reachable) {
        _error = result.message ?? '连接失败，请检查地址与网络。';
      } else if (_nameController.text.trim().isEmpty) {
        _nameController.text = _defaultName();
      }
    });
    if (!silent && result.reachable && mounted) {
      showAppSnack(
        context,
        '连接成功 · ${result.grantedCount} 个 Scope 可用',
      );
    }
  }

  Future<bool> _showCertificateDialog({
    required String host,
    required String fingerprint,
    String? message,
  }) async {
    var trust = false;
    final trusted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final colors = AppColors.of(dialogContext);
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('确认服务器证书'),
              content: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: '无法验证 '),
                          TextSpan(
                            text: host,
                            style: AppTheme.mono(
                              size: 12.5,
                              color: colors.ink,
                            ),
                          ),
                          const TextSpan(text: ' 的证书链。请核对 SHA-256 指纹后再决定是否信任。'),
                        ],
                      ),
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.55,
                        color: colors.ink2,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colors.surfaceSoft,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: colors.line),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'SHA-256',
                            style: AppTheme.mono(
                              size: 9.5,
                              letterSpacing: 0.8,
                              color: colors.subtle,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            _prettyFingerprint(fingerprint),
                            style: AppTheme.mono(
                              size: 11.2,
                              height: 1.65,
                              color: colors.ink2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    InkWell(
                      onTap: () => setDialogState(() => trust = !trust),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 20,
                              height: 20,
                              child: Checkbox(
                                value: trust,
                                onChanged: (value) => setDialogState(
                                    () => trust = value ?? false),
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '我确认这是自己的服务器，并信任此自签名证书。仅对该实例生效，不全局跳过 SSL 校验。',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.5,
                                  color: colors.ink2,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colors.dangerSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            size: 14,
                            color: colors.danger,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              '证书变更后会再次弹出确认；指纹不会上传到任何第三方。',
                              style: TextStyle(
                                fontSize: 10.8,
                                height: 1.45,
                                color: colors.danger,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (message != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        message,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: colors.subtle,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed:
                      trust ? () => Navigator.pop(dialogContext, true) : null,
                  child: const Text('信任并继续'),
                ),
              ],
            );
          },
        );
      },
    );
    return trusted == true;
  }

  String _prettyFingerprint(String fingerprint) {
    final parts = fingerprint.split(':');
    final lines = <String>[];
    for (var index = 0; index < parts.length; index += 8) {
      final end = (index + 8).clamp(0, parts.length);
      lines.add(parts.sublist(index, end).join(':'));
    }
    return lines.join('\n');
  }

  Future<void> _showFingerprint() async {
    final validation = _validate();
    if (validation != null && _normalizedUrl().isEmpty) {
      setState(() => _error = validation);
      return;
    }
    final profile = _buildProfile();
    final probe = await AstrBotApiClient.probeTls(
      profile.baseUrl,
      pinnedFingerprint: _certFingerprint,
    );
    if (!mounted) {
      return;
    }
    if (probe.fingerprint != null && (!probe.trusted || probe.requiresTrust)) {
      final trusted = await _showCertificateDialog(
        host: probe.host ?? profile.host,
        fingerprint: probe.fingerprint!,
        message: probe.error,
      );
      if (trusted) {
        setState(() => _certFingerprint = probe.fingerprint);
        await _testConnection();
      }
      return;
    }
    if (probe.fingerprint != null) {
      await _showCertificateDialog(
        host: probe.host ?? profile.host,
        fingerprint: probe.fingerprint!,
        message: '该证书已受信任。',
      );
      return;
    }
    showAppSnack(
      context,
      probe.trusted ? '服务器证书由系统证书链信任。' : '无法读取证书：${probe.error ?? '未知错误'}',
      error: !probe.trusted,
    );
  }

  Future<void> _save() async {
    if (_saving || _testing) {
      return;
    }
    final validation = _validate();
    if (validation != null) {
      setState(() => _error = validation);
      return;
    }
    setState(() => _saving = true);
    if (_result == null || !_result!.reachable) {
      await _testConnection(silent: true);
      if (!mounted) {
        return;
      }
      if (_result == null || !_result!.reachable) {
        final saveAnyway = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('连接测试未通过'),
            content: Text(
              _error ?? '无法确认服务器可用，仍要保存这个实例吗？',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('返回检查'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('仍然保存'),
              ),
            ],
          ),
        );
        if (saveAnyway != true) {
          setState(() => _saving = false);
          return;
        }
      }
    }
    final result = _result;
    final profile = _buildProfile().copyWith(
      grantedScopes:
          result?.granted.map((status) => status.definition.id).toList(),
      deniedScopes:
          result?.denied.map((status) => status.definition.id).toList(),
      lastConnectedAt: result?.reachable == true ? DateTime.now() : null,
    );
    final hadProfiles =
        ref.read(profilesControllerProvider).profiles.isNotEmpty;
    await ref.read(profilesControllerProvider.notifier).upsert(
          profile,
          apiKey: _apiKeyController.text.trim(),
        );
    if (!mounted) {
      return;
    }
    showAppSnack(context, result?.reachable == true ? '实例已连接' : '实例已保存');
    if (hadProfiles && (_isEditing || Navigator.of(context).canPop())) {
      Navigator.of(context).pop();
    } else {
      context.go('/chat');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final scopes = _result?.statuses ?? const <ScopeStatus>[];
    final statusById = {
      for (final status in scopes) status.definition.id: status,
    };
    final granted = _result?.grantedCount ?? 0;
    final denied = _result?.deniedCount ?? 0;
    final isPrivate = _isPrivateHost(_normalizedUrl());

    return Scaffold(
      backgroundColor: colors.bg,
      body: Stack(
        children: [
          Positioned(
            top: -120,
            left: -80,
            right: -80,
            child: IgnorePointer(
              child: Container(
                height: 360,
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: [
                      colors.accent.withValues(alpha: 0.12),
                      colors.bg.withValues(alpha: 0),
                    ],
                    radius: 0.9,
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_isEditing)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Row(
                            children: [
                              IconButton(
                                onPressed: () => Navigator.pop(context),
                                icon: Icon(
                                  Icons.arrow_back_ios_new_rounded,
                                  size: 18,
                                  color: colors.ink2,
                                ),
                              ),
                              Text(
                                '编辑实例',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: colors.ink2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      Row(
                        children: [
                          const AppLogo(size: 30, radius: 9),
                          const SizedBox(width: 10),
                          Text(
                            'Oh My AstrBot',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: colors.ink,
                              letterSpacing: -0.1,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            'v0.1 · M1',
                            style: AppTheme.mono(
                              size: 9,
                              letterSpacing: 0.5,
                              color: colors.subtle,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 30),
                      Text(
                        'SELF-HOSTED · AI WORKSPACE',
                        style: AppTheme.mono(
                          size: 9.5,
                          letterSpacing: 1.6,
                          color: colors.subtle,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '把 AstrBot\n装进口袋。',
                        style: AppTheme.serif(
                          size: 40,
                          height: 1.16,
                          letterSpacing: -1.2,
                          color: colors.ink,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '连接你的自托管实例，在手机上继续 Claude 式的深度对话。',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.6,
                          color: colors.muted,
                        ),
                      ),
                      const SizedBox(height: 26),
                      _FieldLabel(
                        label: '服务器地址',
                        trailing: Text(
                          _normalizedUrl().startsWith('http://')
                              ? 'HTTP'
                              : 'HTTPS',
                          style: AppTheme.mono(
                            size: 9.5,
                            letterSpacing: 0.6,
                            color: colors.subtle,
                          ),
                        ),
                      ),
                      _InputShell(
                        icon: Icons.public_rounded,
                        controller: _urlController,
                        hint: 'https://astrbot.example.com',
                        keyboardType: TextInputType.url,
                        suffix: Text(
                          isPrivate ? '内网' : '公网',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: colors.subtle,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      _FieldLabel(
                        label: 'API KEY',
                        trailing: Text(
                          'abk_…',
                          style: AppTheme.mono(
                            size: 9.5,
                            color: colors.subtle,
                          ),
                        ),
                      ),
                      _InputShell(
                        icon: Icons.key_rounded,
                        controller: _apiKeyController,
                        hint: 'abk_xxxxxxxxxxxxxxxx',
                        obscureText: _obscureKey,
                        suffix: IconButton(
                          onPressed: () =>
                              setState(() => _obscureKey = !_obscureKey),
                          icon: Icon(
                            _obscureKey
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            size: 17,
                            color: colors.subtle,
                          ),
                          splashRadius: 18,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const _FieldLabel(label: '用户名'),
                                _InputShell(
                                  controller: _usernameController,
                                  hint: 'admin',
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const _FieldLabel(label: '实例名称'),
                                _InputShell(
                                  controller: _nameController,
                                  hint: 'Home NAS',
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _FieldLabel(
                        label: '权限预检',
                        trailing: Text(
                          _result == null ? '待检测' : '$granted 可用 · $denied 受限',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: _result == null
                                ? colors.subtle
                                : (denied == 0
                                    ? colors.success
                                    : colors.warning),
                          ),
                        ),
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final definition in kAstrBotScopes)
                            _ScopeChip(
                              label: definition.id,
                              status: statusById[definition.id],
                            ),
                        ],
                      ),
                      if (_result?.reachable == true) ...[
                        const SizedBox(height: 12),
                        _ResultCard(
                          icon: Icons.check_circle_outline_rounded,
                          color: colors.success,
                          background: colors.successSoft,
                          title: '连接成功 · $granted 个 Scope 可用',
                          detail: denied == 0
                              ? '对话、文件、配置与人格模块已就绪。'
                              : '以下权限受限：${_result!.denied.map((s) => s.definition.id).join('、')}。缺少写权限的入口会自动降级。',
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        _ResultCard(
                          icon: Icons.error_outline_rounded,
                          color: colors.danger,
                          background: colors.dangerSoft,
                          title: '连接未完成',
                          detail: _error!,
                        ),
                      ],
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _testing ? null : () => _testConnection(),
                          child: _testing
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.monitor_heart_outlined,
                                        size: 18),
                                    SizedBox(width: 8),
                                    Text('测试连接'),
                                  ],
                                ),
                        ),
                      ),
                      const SizedBox(height: 9),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          onPressed: _saving || _testing ? null : _save,
                          child: _saving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('保存并进入对话'),
                                    SizedBox(width: 4),
                                    Icon(Icons.chevron_right_rounded, size: 18),
                                  ],
                                ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.shield_outlined,
                              size: 14, color: colors.subtle),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  const TextSpan(
                                    text:
                                        'API Key 存储于 Android Keystore / iOS Keychain，日志自动掩码为 ',
                                  ),
                                  TextSpan(
                                    text: 'abk_***',
                                    style: AppTheme.mono(
                                      size: 10,
                                      color: colors.muted,
                                    ),
                                  ),
                                  const TextSpan(
                                    text: '。自签名证书仅按指纹放行。',
                                  ),
                                ],
                              ),
                              style: TextStyle(
                                fontSize: 10.8,
                                height: 1.55,
                                color: colors.subtle,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: TextButton(
                          onPressed: _showFingerprint,
                          child: const Text(
                            '查看服务器证书 SHA-256 指纹',
                            style: TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool _isPrivateHost(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    if (host.isEmpty) {
      return false;
    }
    if (host == 'localhost' ||
        host.endsWith('.lan') ||
        host.endsWith('.local') ||
        host.startsWith('192.168.') ||
        host.startsWith('10.') ||
        host.startsWith('127.')) {
      return true;
    }
    if (host.startsWith('172.')) {
      final parts = host.split('.');
      if (parts.length > 1) {
        final second = int.tryParse(parts[1]);
        if (second != null && second >= 16 && second <= 31) {
          return true;
        }
      }
    }
    return false;
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.label, this.trailing});

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label.toUpperCase(),
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.9,
                color: colors.subtle,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class _InputShell extends StatelessWidget {
  const _InputShell({
    required this.controller,
    required this.hint,
    this.icon,
    this.keyboardType,
    this.obscureText = false,
    this.suffix,
  });

  final TextEditingController controller;
  final String hint;
  final IconData? icon;
  final TextInputType? keyboardType;
  final bool obscureText;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.line),
      ),
      child: Row(
        children: [
          if (icon != null)
            Padding(
              padding: const EdgeInsets.only(left: 13, right: 8),
              child: Icon(icon, size: 17, color: colors.subtle),
            ),
          Expanded(
            child: TextField(
              controller: controller,
              keyboardType: keyboardType,
              obscureText: obscureText,
              autocorrect: false,
              enableSuggestions: false,
              style: TextStyle(fontSize: 13.5, color: colors.ink, height: 1.3),
              cursorColor: colors.accent,
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(fontSize: 13.5, color: colors.subtle),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 15),
              ),
            ),
          ),
          if (suffix != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: suffix!,
            ),
        ],
      ),
    );
  }
}

class _ScopeChip extends StatelessWidget {
  const _ScopeChip({required this.label, this.status});

  final String label;
  final ScopeStatus? status;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final state = status?.state;
    final color = switch (state) {
      ScopeState.granted => colors.success,
      ScopeState.denied => colors.danger,
      ScopeState.unknown => colors.warning,
      null => colors.subtle,
    };
    final background = switch (state) {
      ScopeState.granted => colors.successSoft,
      ScopeState.denied => colors.surfaceSoft,
      ScopeState.unknown => colors.warningSoft,
      null => colors.surfaceSoft,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.line.withValues(alpha: 0.7)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              color: state == ScopeState.granted ? colors.ink2 : colors.muted,
              fontWeight: FontWeight.w500,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({
    required this.icon,
    required this.color,
    required this.background,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final Color color;
  final Color background;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.5,
                    color: colors.ink2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
