import 'dart:async';
import 'dart:convert';
import 'dart:io';

const _jsonEndpoints = <String, String>{
  'sessions_list': '/chat/sessions',
  'bots': '/bots',
  'bots_stats': '/bots/stats',
  'mcp_servers': '/mcp/servers',
  'plugins': '/plugins',
  'skills': '/skills',
  'im_bots': '/im/bots',
  'config_profiles': '/config-profiles',
  'personas': '/personas?scope=persona',
  'providers': '/providers',
};

Future<void> main(List<String> args) async {
  if (args.contains('--help') || args.contains('-h')) {
    _printHelp();
    return;
  }

  final env = Platform.environment;
  final baseUrl = env['ASTRBOT_BASE_URL'];
  final username = env['ASTRBOT_USERNAME'];
  final password = env['ASTRBOT_PASSWORD'];
  if (baseUrl == null ||
      baseUrl.isEmpty ||
      username == null ||
      username.isEmpty ||
      password == null ||
      password.isEmpty) {
    stderr.writeln('缺少 ASTRBOT_BASE_URL / ASTRBOT_USERNAME / ASTRBOT_PASSWORD。');
    _printHelp();
    exitCode = 64;
    return;
  }

  final apiBase = _normalizeBaseUrl(baseUrl);
  final outDir = Directory(env['ASTRBOT_FIXTURE_DIR'] ?? 'test/fixtures/raw');
  await outDir.create(recursive: true);

  final client = HttpClient();
  if (env['ASTRBOT_INSECURE'] == '1') {
    client.badCertificateCallback = (_, __, ___) => true;
    stderr.writeln('警告：已允许自签名证书，仅用于本地抓包。');
  }

  try {
    final login = await _requestJson(
      client,
      'POST',
      '$apiBase/auth/login',
      body: {
        'username': username,
        'password': password,
        if ((env['ASTRBOT_TOTP'] ?? '').isNotEmpty)
          'code': env['ASTRBOT_TOTP'],
      },
    );
    _writeJson(outDir, 'auth_login', login.body);

    final token = _extractToken(login.body);
    if (token == null) {
      stderr.writeln('登录响应中没有 token，停止抓取。');
      exitCode = 1;
      return;
    }
    stdout.writeln('登录成功（HTTP ${login.status}）。');

    for (final entry in _jsonEndpoints.entries) {
      try {
        final response = await _requestJson(
          client,
          'GET',
          '$apiBase${entry.value}',
          token: token,
        );
        _writeJson(outDir, entry.key, response.body);
        stdout.writeln('captured ${entry.key} (HTTP ${response.status})');
      } catch (error) {
        stderr.writeln('skip ${entry.key}: $error');
      }
    }

    final sessionId = env['ASTRBOT_SESSION_ID'];
    if (sessionId != null && sessionId.isNotEmpty) {
      try {
        final detail = await _requestJson(
          client,
          'GET',
          '$apiBase/chat/sessions/$sessionId'
          '?page=1&page_size=50'
          '&username=${Uri.encodeQueryComponent(username)}',
          token: token,
        );
        _writeJson(outDir, 'session_detail', detail.body);
        stdout.writeln('captured session_detail (HTTP ${detail.status})');
      } catch (error) {
        stderr.writeln('skip session_detail: $error');
      }
    } else {
      stdout.writeln('未设置 ASTRBOT_SESSION_ID，跳过 session_detail。');
    }

    if (env['ASTRBOT_CAPTURE_CHAT'] == '1') {
      await _captureChatStream(client, apiBase, token, env, outDir);
    } else {
      stdout.writeln(
        '未设置 ASTRBOT_CAPTURE_CHAT=1，跳过 chat_stream（会向实例发送一条消息）。',
      );
    }
  } finally {
    client.close(force: true);
  }
}

String _normalizeBaseUrl(String value) {
  var base = value.trim();
  if (base.isEmpty) {
    return base;
  }
  if (!base.startsWith('http://') && !base.startsWith('https://')) {
    base = 'https://$base';
  }
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  if (base.endsWith('/api/v1')) {
    return base;
  }
  return '$base/api/v1';
}

String? _extractToken(dynamic body) {
  if (body is! Map) {
    return null;
  }
  final data = body['data'];
  final token = (data is Map ? data['token'] : null) ?? body['token'];
  return token is String && token.isNotEmpty ? token : null;
}

Future<_CapturedResponse> _requestJson(
  HttpClient client,
  String method,
  String url, {
  String? token,
  Map<String, dynamic>? body,
}) async {
  final request = await client.openUrl(method, Uri.parse(url));
  request.headers.set('Accept', 'application/json');
  if (token != null) {
    request.headers.set('Authorization', 'Bearer $token');
  }
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }

  final response = await request.close();
  final text = await utf8.decoder.bind(response).join();
  dynamic decoded;
  try {
    decoded = jsonDecode(text);
  } catch (_) {
    decoded = text;
  }
  return _CapturedResponse(response.statusCode, decoded);
}

Future<void> _captureChatStream(
  HttpClient client,
  String apiBase,
  String token,
  Map<String, String> env,
  Directory outDir,
) async {
  final request = await client.postUrl(Uri.parse('$apiBase/chat'));
  request.headers.contentType = ContentType.json;
  request.headers.set('Accept', 'text/event-stream');
  request.headers.set('Authorization', 'Bearer $token');

  final body = <String, dynamic>{
    'message': env['ASTRBOT_CAPTURE_MESSAGE'] ?? 'fixture capture ping',
    'username': env['ASTRBOT_USERNAME'],
    'enable_streaming': true,
    'flags': <String, dynamic>{
      'enable_streaming': true,
      'enable_reasoning': true,
    },
    if ((env['ASTRBOT_SESSION_ID'] ?? '').isNotEmpty)
      'session_id': env['ASTRBOT_SESSION_ID'],
    if ((env['ASTRBOT_CONFIG_ID'] ?? '').isNotEmpty)
      'config_id': env['ASTRBOT_CONFIG_ID'],
  };
  request.write(jsonEncode(body));

  final response = await request.close();
  final sink = File('${outDir.path}/chat_stream.sse').openWrite();
  try {
    await for (final chunk in response.timeout(const Duration(seconds: 120))) {
      sink.add(chunk);
    }
  } on TimeoutException {
    stderr.writeln('chat_stream 抓取超时，已保留收到的内容。');
  } finally {
    await sink.flush();
    await sink.close();
  }
  stdout.writeln('captured chat_stream (HTTP ${response.statusCode})');
}

void _writeJson(Directory dir, String name, dynamic body) {
  final file = File('${dir.path}/$name.json');
  const encoder = JsonEncoder.withIndent('  ');
  file.writeAsStringSync(encoder.convert(body));
}

void _printHelp() {
  stdout.writeln('''
抓取 AstrBot 真实响应到 test/fixtures/raw/

用法：
  ASTRBOT_BASE_URL=http://192.168.1.10:6185 \\
  ASTRBOT_USERNAME=admin \\
  ASTRBOT_PASSWORD=面板密码 \\
  ASTRBOT_SESSION_ID=会话ID \\
  dart run tool/capture_fixtures.dart

可选：
  ASTRBOT_TOTP=123456          TOTP 动态码
  ASTRBOT_INSECURE=1           允许自签名证书（仅抓包时使用）
  ASTRBOT_CAPTURE_CHAT=1       发送一条短消息并抓取 SSE
  ASTRBOT_CAPTURE_MESSAGE=...  抓取 SSE 时发送的内容
  ASTRBOT_CONFIG_ID=...        抓取 SSE 时指定 Config Profile
  ASTRBOT_FIXTURE_DIR=...      输出目录，默认 test/fixtures/raw

注意：raw 目录包含真实会话内容，已被 .gitignore 忽略，切勿直接提交。
''');
}

class _CapturedResponse {
  const _CapturedResponse(this.status, this.body);

  final int status;
  final dynamic body;
}
