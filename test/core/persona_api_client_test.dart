import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';

class _TokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 'test-token';
}

class _AdapterResponse {
  const _AdapterResponse(this.status, this.body, {this.headers = const {}});

  final int status;
  final Object body;
  final Map<String, List<String>> headers;
}

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.respond);

  final _AdapterResponse Function(RequestOptions options) respond;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final response = respond(options);
    return ResponseBody.fromString(
      response.body is String
          ? response.body as String
          : jsonEncode(response.body),
      response.status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        ...response.headers,
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _profile = ServerProfile(
  id: 'p1',
  name: 'Home',
  baseUrl: 'http://127.0.0.1:6185',
  username: 'admin',
);

({AstrBotApiClient client, _RecordingAdapter adapter}) _client(
  _AdapterResponse Function(RequestOptions options) respond,
) {
  final adapter = _RecordingAdapter(respond);
  final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
  dio.httpClientAdapter = adapter;
  final client = AstrBotApiClient(
    profile: _profile,
    tokenProvider: _TokenProvider(),
    dio: dio,
  );
  return (client: client, adapter: adapter);
}

void main() {
  const draft = PersonaDraft(
    personaId: 'reviewer',
    systemPrompt: 'You are a careful reviewer.',
    beginDialogs: ['hi', 'hello'],
    tools: [
      PersonaSelectionEntry.group(
        kind: 'tool',
        source: 'plugin',
        sourceId: 'plugin-1',
        items: ['search'],
      ),
    ],
    skills: null,
    customErrorMessage: 'failed',
    folderId: 'folder-1',
  );

  test('createPersona posts the full persona payload', () async {
    final setup = _client(
      (_) => const _AdapterResponse(200, {
        'status': 'ok',
        'message': null,
        'data': {'message': '人格创建成功', 'persona': {}},
      }),
    );
    await setup.client.createPersona(draft);

    expect(setup.adapter.requests, hasLength(1));
    final request = setup.adapter.requests.single;
    expect(request.method, 'POST');
    expect(request.path, '/personas');
    final body = Map<String, dynamic>.from(request.data as Map);
    expect(body['persona_id'], 'reviewer');
    expect(body['system_prompt'], 'You are a careful reviewer.');
    expect(body['begin_dialogs'], ['hi', 'hello']);
    expect(body['tools'], [
      {
        'kind': 'tool',
        'source': 'plugin',
        'source_id': 'plugin-1',
        'items': ['search'],
      },
    ]);
    expect(body.containsKey('skills'), isTrue);
    expect(body['skills'], isNull);
    expect(body['custom_error_message'], 'failed');
    expect(body['folder_id'], 'folder-1');
  });

  test('createPersona surfaces HTTP 200 business errors', () async {
    final setup = _client(
      (_) => const _AdapterResponse(200, {
        'status': 'error',
        'message': '人格ID不能为空',
        'data': null,
      }),
    );
    await expectLater(
      setup.client.createPersona(draft),
      throwsA(
        isA<ApiException>().having((e) => e.message, 'message', '人格ID不能为空'),
      ),
    );
  });

  test('updatePersona uses by-id route with full body', () async {
    final setup = _client(
      (_) => const _AdapterResponse(200, {
        'status': 'ok',
        'message': null,
        'data': {'message': '人格更新成功'},
      }),
    );
    await setup.client.updatePersona(draft);

    final request = setup.adapter.requests.single;
    expect(request.method, 'PUT');
    expect(request.path, '/personas/by-id');
    final body = request.data as Map;
    expect(body['persona_id'], 'reviewer');
    expect(body['tools'], isNotEmpty);
    expect(body['skills'], isNull);
  });

  test('updatePersona falls back to path route on 404', () async {
    final setup = _client((options) {
      if (options.path == '/personas/by-id') {
        return const _AdapterResponse(
            404, {'status': 'error', 'message': 'not found'});
      }
      return const _AdapterResponse(200, {
        'status': 'ok',
        'data': {'message': '人格更新成功'},
      });
    });
    const personaId = PersonaDraft(
      personaId: 'a/b',
      systemPrompt: 'You are a careful reviewer.',
    );
    await setup.client.updatePersona(personaId);

    expect(setup.adapter.requests.map((r) => r.path).toList(), [
      '/personas/by-id',
      '/personas/a%2Fb',
    ]);
    expect(setup.adapter.requests.last.method, 'PUT');
  });

  test('deletePersona uses by-id query and falls back to path', () async {
    final ok = _client(
      (_) => const _AdapterResponse(200, {
        'status': 'ok',
        'data': {'message': '人格删除成功'},
      }),
    );
    await ok.client.deletePersona('reviewer');
    final request = ok.adapter.requests.single;
    expect(request.method, 'DELETE');
    expect(request.path, '/personas/by-id');
    expect(request.queryParameters, {'persona_id': 'reviewer'});

    final fallback = _client((options) {
      if (options.path == '/personas/by-id') {
        return const _AdapterResponse(
            404, {'status': 'error', 'message': 'not found'});
      }
      return const _AdapterResponse(200, {
        'status': 'ok',
        'data': {'message': '人格删除成功'},
      });
    });
    await fallback.client.deletePersona('reviewer');
    expect(fallback.adapter.requests.last.path, '/personas/reviewer');
    expect(fallback.adapter.requests.last.method, 'DELETE');
  });

  test('probePersonaWriteSupport confirms routes through OpenAPI schema',
      () async {
    final writable = _client((options) {
      if (options.path == '/openapi.json') {
        return const _AdapterResponse(200, {
          'status': 'ok',
          'paths': {
            '/api/v1/personas': {'get': {}, 'post': {}},
            '/api/v1/personas/by-id': {'put': {}, 'delete': {}},
          },
        });
      }
      return const _AdapterResponse(404, {'status': 'error'});
    });
    expect(await writable.client.probePersonaWriteSupport(), isTrue);
    expect(writable.adapter.requests.single.method, 'GET');
    expect(writable.adapter.requests.single.path, '/openapi.json');

    final itemPath = _client((options) {
      if (options.path == '/openapi.json') {
        return const _AdapterResponse(200, {
          'paths': {
            '/api/v1/personas': {'get': {}, 'post': {}},
            '/api/v1/personas/{persona_id}': {'put': {}, 'delete': {}},
          },
        });
      }
      return const _AdapterResponse(404, {'status': 'error'});
    });
    expect(await itemPath.client.probePersonaWriteSupport(), isTrue);

    final readOnly = _client((options) {
      if (options.path == '/openapi.json') {
        return const _AdapterResponse(200, {
          'paths': {
            '/api/v1/personas': {'get': {}},
          },
        });
      }
      return const _AdapterResponse(404, {'status': 'error'});
    });
    expect(await readOnly.client.probePersonaWriteSupport(), isFalse);

    final missingDelete = _client((options) {
      if (options.path == '/openapi.json') {
        return const _AdapterResponse(200, {
          'paths': {
            '/api/v1/personas': {'get': {}, 'post': {}},
            '/api/v1/personas/by-id': {'put': {}},
          },
        });
      }
      return const _AdapterResponse(404, {'status': 'error'});
    });
    expect(await missingDelete.client.probePersonaWriteSupport(), isFalse);
  });

  test('probe falls back to OPTIONS and treats ambiguous Allow as unknown',
      () async {
    final ambiguous = _client((options) {
      if (options.path == '/openapi.json') {
        return const _AdapterResponse(404, {'status': 'error'});
      }
      return const _AdapterResponse(
        405,
        {'status': 'error', 'message': 'Method Not Allowed'},
        headers: {
          'allow': ['GET, HEAD']
        },
      );
    });
    expect(await ambiguous.client.probePersonaWriteSupport(), isNull);
    expect(
      ambiguous.adapter.requests
          .map((request) => '${request.method} ${request.path}')
          .toList(),
      ['GET /openapi.json', 'OPTIONS /personas'],
    );

    final postAllowed = _client((options) {
      if (options.path == '/openapi.json') {
        return const _AdapterResponse(404, {'status': 'error'});
      }
      return const _AdapterResponse(
        200,
        {},
        headers: {
          'allow': ['GET, POST']
        },
      );
    });
    expect(await postAllowed.client.probePersonaWriteSupport(), isTrue);

    final forbidden = _client((options) {
      if (options.path == '/openapi.json') {
        return const _AdapterResponse(404, {'status': 'error'});
      }
      return const _AdapterResponse(403, {'status': 'error'});
    });
    expect(await forbidden.client.probePersonaWriteSupport(), isFalse);
  });

  test('fetchPersonaToolOptions filters and maps plugin/MCP tools', () async {
    final setup = _client(
      (_) => const _AdapterResponse(200, {
        'status': 'ok',
        'data': [
          {
            'name': 'web_search',
            'description': 'Search the web',
            'active': true,
            'origin': 'plugin',
            'origin_name': 'web-search',
            'origin_display_name': 'Web Search',
            'resource': {
              'source': 'plugin',
              'source_id': 'plugin-1',
              'name': 'web_search',
              'key': 'tool:plugin:plugin-1:web_search',
            },
          },
          {
            'name': 'mcp_fetch',
            'description': 'Fetch URL',
            'active': false,
            'origin': 'mcp',
            'origin_name': 'fetch',
            'resource': {
              'source': 'mcp',
              'source_id': 'server-1',
              'name': 'mcp_fetch',
              'key': 'tool:mcp:server-1:mcp_fetch',
            },
          },
          {
            'name': 'internal',
            'origin': 'unknown',
            'resource': {
              'source': 'astrbot',
              'source_id': null,
              'name': 'internal',
              'key': 'internal',
            },
          },
        ],
      }),
    );
    final options = await setup.client.fetchPersonaToolOptions();
    expect(options, hasLength(2));
    expect(options.first.kind, 'tool');
    expect(options.first.name, 'web_search');
    expect(options.first.legacyName, 'web_search');
    expect(options.first.source, 'plugin');
    expect(options.first.sourceId, 'plugin-1');
    expect(options.first.label, 'Web Search');
    expect(options.first.active, isTrue);
    expect(options[1].source, 'mcp');
    expect(options[1].label, 'fetch');
    expect(options[1].active, isFalse);
  });

  test(
      'applyPersona resolves session id via conversations then patches with user_id',
      () async {
    final setup = _client((options) {
      if (options.method == 'GET' && options.path == '/conversations') {
        return const _AdapterResponse(200, {
          'status': 'ok',
          'data': [
            {
              'cid': 'conv-cid-1',
              'user_id': 'webchat:admin!sess-abc',
            },
          ],
        });
      }
      return const _AdapterResponse(200, {'status': 'ok', 'data': {}});
    });

    await setup.client.applyPersona(
      personaId: 'reviewer',
      conversationId: 'sess-abc',
    );

    expect(
      setup.adapter.requests.map((r) => '${r.method} ${r.path}').toList(),
      ['GET /conversations', 'PATCH /conversations/conv-cid-1'],
    );
    final patch = setup.adapter.requests.last;
    expect(patch.queryParameters, {'user_id': 'webchat:admin!sess-abc'});
    expect(patch.data, {'persona_id': 'reviewer'});
  });

  test('applyPersona prefers cid match and falls back to profile username',
      () async {
    final setup = _client((options) {
      if (options.method == 'GET' && options.path == '/conversations') {
        return const _AdapterResponse(200, {
          'status': 'ok',
          'data': [
            {
              'cid': 'other-cid',
              'user_id': 'webchat:admin!already-a-cid',
            },
            {
              'cid': 'already-a-cid',
            },
          ],
        });
      }
      return const _AdapterResponse(200, {'status': 'ok', 'data': {}});
    });

    await setup.client.applyPersona(
      personaId: 'reviewer',
      conversationId: 'already-a-cid',
    );

    final patch = setup.adapter.requests.last;
    expect(patch.method, 'PATCH');
    expect(patch.path, '/conversations/already-a-cid');
    expect(patch.queryParameters, {'user_id': 'admin'});
    expect(patch.data, {'persona_id': 'reviewer'});
  });

  test('applyPersona throws when conversations list has no match', () async {
    final setup = _client((options) {
      if (options.method == 'GET' && options.path == '/conversations') {
        return const _AdapterResponse(200, {
          'status': 'ok',
          'data': [
            {
              'cid': 'other',
              'user_id': 'webchat:admin!other-sess',
            },
          ],
        });
      }
      return const _AdapterResponse(200, {'status': 'ok', 'data': {}});
    });

    await expectLater(
      setup.client.applyPersona(
        personaId: 'reviewer',
        conversationId: 'missing-sess',
      ),
      throwsA(
        isA<ApiException>().having(
          (e) => e.message,
          'message',
          contains('尚未建立'),
        ),
      ),
    );
    expect(setup.adapter.requests, isNotEmpty);
    for (final request in setup.adapter.requests) {
      expect(request.method, 'GET');
      expect(request.path, '/conversations');
      expect(request.queryParameters['page'], isNotNull);
      expect(request.queryParameters['page_size'], 100);
    }
  });

  test('applyPersona finds a conversation on a later page', () async {
    final setup = _client((options) {
      if (options.method == 'GET' && options.path == '/conversations') {
        if (options.queryParameters['page'] == 1) {
          return const _AdapterResponse(200, {
            'status': 'ok',
            'data': [
              {
                'cid': 'conv-page-1',
                'user_id': 'webchat:admin!other-sess',
              },
            ],
          });
        }
        return const _AdapterResponse(200, {
          'status': 'ok',
          'data': [
            {
              'cid': 'conv-page-2',
              'user_id': 'webchat:admin!target-sess',
            },
          ],
        });
      }
      return const _AdapterResponse(200, {'status': 'ok', 'data': {}});
    });

    await setup.client.applyPersona(
      personaId: 'reviewer',
      conversationId: 'target-sess',
    );

    expect(
      setup.adapter.requests.map((r) => '${r.method} ${r.path}').toList(),
      [
        'GET /conversations',
        'GET /conversations',
        'PATCH /conversations/conv-page-2',
      ],
    );
    expect(setup.adapter.requests[0].queryParameters['page'], 1);
    expect(setup.adapter.requests[1].queryParameters['page'], 2);
    final patch = setup.adapter.requests.last;
    expect(patch.queryParameters, {'user_id': 'webchat:admin!target-sess'});
  });

  test('fetchPersonaSkillOptions maps resource metadata and active', () async {
    final setup = _client(
      (_) => const _AdapterResponse(200, {
        'status': 'ok',
        'data': {
          'skills': [
            {
              'name': 'review',
              'description': 'Code review',
              'active': true,
              'resource': {
                'source': 'local',
                'source_id': null,
                'name': 'review',
                'key': 'skill:local::review',
              },
            },
            {
              'name': 'documents',
              'description': 'Docs',
              'active': true,
              'plugin_active': true,
              'plugin_name': 'astrbot',
              'plugin_display_name': 'AstrBot Built-in',
              'resource': {
                'source': 'plugin',
                'source_id': 'astrbot team/astrbot',
                'name': 'documents',
                'key': 'skill:plugin:astrbot:documents',
              },
            },
            {
              'name': 'disabled-plugin-skill',
              'active': true,
              'plugin_active': false,
              'resource': {
                'source': 'plugin',
                'source_id': 'p2',
                'name': 'disabled-plugin-skill',
                'key': 'skill:plugin:p2:disabled',
              },
            },
            {
              'name': 'sandbox',
              'active': true,
              'resource': {'source': 'sandbox', 'name': 'sandbox', 'key': 'sb'},
            },
          ],
        },
      }),
    );
    final options = await setup.client.fetchPersonaSkillOptions();
    expect(options, hasLength(3));
    expect(options[0].kind, 'skill');
    expect(options[0].source, 'local');
    expect(options[0].sourceId, isNull);
    expect(options[0].label, '本地技能');
    expect(options[0].active, isTrue);
    expect(options[1].source, 'plugin');
    expect(options[1].sourceId, 'astrbot team/astrbot');
    expect(options[1].label, 'AstrBot Built-in');
    expect(options[2].active, isFalse);
  });
}
