import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/core/models/activity_display.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/astrbot_http.dart';
import 'package:oh_my_astrbot/core/network/chat_history_parser.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/message_view.dart';
import 'package:oh_my_astrbot/features/persona_model/application/model_catalog.dart';
import 'package:oh_my_astrbot/features/config_manager/domain/config_json.dart';
import 'package:oh_my_astrbot/features/config_manager/domain/plugin_config_draft.dart';
import 'package:oh_my_astrbot/features/config_manager/presentation/schema_form.dart';
import 'package:oh_my_astrbot/features/sessions/application/sessions_controller.dart';

void main() {
  test('HTTP client asks AstrBot to translate schema labels', () {
    final dio = createAstrBotDio(
      const ServerProfile(
        id: 'p1',
        name: 'Home',
        baseUrl: 'https://bot.example',
        username: 'admin',
      ),
    );
    expect(dio.options.headers['Accept-Language'], 'zh-CN');
  });

  test('plugin schema flattens nested object metadata instead of one blob', () {
    final fields = fieldsFromPluginMetadata({
      'astrbot_plugin_bilivideo': {
        'description': 'astrbot_plugin_bilivideo 配置',
        'type': 'object',
        'items': {
          'cookie': {
            'type': 'string',
            'description': 'B 站 Cookie',
            'secret': true,
          },
          'enable': {'type': 'bool', 'description': '启用'},
        },
      },
    });

    expect(fields.map((field) => field.path), ['cookie', 'enable']);
    expect(fields.first.label, 'B 站 Cookie');
    expect(fields.first.secret, isTrue);
  });

  test('plugin schema resolves i18n description keys', () {
    final fields = fieldsFromPluginMetadata(
      {
        'cookie': {
          'type': 'string',
          'description': 'config.cookie.description',
        },
      },
      i18n: {
        'zh-CN': {'config.cookie.description': 'B 站 Cookie'},
      },
    );
    expect(fields.single.label, 'B 站 Cookie');
  });

  test('AI schema labels fall back when the server returns raw i18n keys', () {
    final fields = fieldsFromAiMetadata({
      'ai_group': {
        'metadata': {
          'agent': {
            'items': {
              'provider_settings.enable': {
                'type': 'bool',
                'description':
                    'ai_group.agent.provider_settings.enable.description',
              },
            },
          },
        },
      },
    });
    expect(fields.single.label, isNot(contains('.description')));
    expect(fields.single.label, isNotEmpty);
  });

  test('AI schema labels resolve nested zh-CN config metadata', () {
    final fields = fieldsFromAiMetadata(
      {
        'ai_group': {
          'metadata': {
            'agent': {
              'items': {
                'provider_settings.enable': {
                  'type': 'bool',
                  'description':
                      'ai_group.agent.provider_settings.enable.description',
                },
              },
            },
          },
        },
      },
      i18n: {
        'ai_group': {
          'agent': {
            'provider_settings': {
              'enable': {'description': '启用'},
            },
          },
        },
      },
    );
    expect(fields.single.label, '启用');
  });

  test('AI schema hides other runtime fields for the current executor', () {
    final fields = fieldsFromAiMetadata(
      {
        'ai_group': {
          'metadata': {
            'agent': {
              'items': {
                'agent.runtime': {
                  'type': 'string',
                  'description': 'runtime',
                },
                'agent.config.dify_api_type': {
                  'type': 'string',
                  'description': 'dify api type',
                },
                'agent.config.model.provider_id': {
                  'type': 'string',
                  'description': 'provider id',
                },
              },
            },
            'coze_runner': {
              'items': {
                'agent.config.bot_id': {
                  'type': 'string',
                  'description': 'Bot ID',
                },
              },
            },
          },
        },
      },
      runtime: 'astrbot',
    );
    expect(fields.map((field) => field.path), [
      'agent.runtime',
      'agent.config.model.provider_id',
    ]);
  });

  test('AI schema uses nested path labels when the server sends English copy',
      () {
    final fields = fieldsFromAiMetadata(
      {
        'ai_group': {
          'metadata': {
            'truncate_and_compress': {
              'items': {
                'agent.config.compression.instruction': {
                  'type': 'string',
                  'description': 'instruction',
                },
              },
            },
          },
        },
      },
      i18n: {
        'ai_group': {
          'truncate_and_compress': {
            'agent': {
              'config': {
                'compression': {
                  'instruction': {'description': '上下文压缩提示词'},
                },
              },
            },
          },
        },
      },
    );
    expect(fields.single.label, '上下文压缩提示词');
  });

  test('history preview skips empty error-only assistant text', () {
    final parsed = ChatHistoryParser.parseSession({
      'session': {'session_id': 's1', 'display_name': null},
      'history': [
        {
          'role': 'user',
          'content': {
            'type': 'user',
            'message': [
              {'type': 'plain', 'text': '请只回复：收到'}
            ]
          },
        },
        {
          'role': 'assistant',
          'content': {'type': 'bot', 'message': []},
          'error': 'LLM 响应错误',
        },
      ],
    });
    expect(parsed.session.preview, 'LLM 响应错误');
    expect(parsed.session.displayTitle, '请只回复：收到');
  });

  test('history preview strips markdown markers from the last reply', () {
    final parsed = ChatHistoryParser.parseSession({
      'session': {'session_id': 's2', 'display_name': null},
      'history': [
        {
          'role': 'user',
          'content': {
            'type': 'user',
            'message': [
              {'type': 'plain', 'text': 'impetus'},
            ],
          },
        },
        {
          'role': 'assistant',
          'content': {
            'type': 'bot',
            'message': [
              {
                'type': 'plain',
                'text': '## 📚 impetus ### 1. 词义分析 | 项目 | 内容 |',
              },
            ],
          },
        },
      ],
    });
    expect(parsed.session.displayTitle, 'impetus');
    expect(parsed.session.preview, isNot(contains('##')));
    expect(parsed.session.preview, contains('impetus'));
  });

  test('history preview strips horizontal rules from the last reply', () {
    final parsed = ChatHistoryParser.parseSession({
      'session': {'session_id': 's3', 'display_name': 'reel 与 coil 的区别是什么'},
      'history': [
        {
          'role': 'user',
          'content': {
            'type': 'user',
            'message': [
              {'type': 'plain', 'text': 'reel 与 coil 的区别是什么'},
            ],
          },
        },
        {
          'role': 'assistant',
          'content': {
            'type': 'bot',
            'message': [
              {
                'type': 'plain',
                'text':
                    '这两个词的中文翻译都是“卷”。\n---\n📚 易混词对比：reel vs coil',
              },
            ],
          },
        },
      ],
    });
    expect(parsed.session.preview, isNot(contains('---')));
    expect(parsed.session.preview, contains('易混词对比'));
  });

  test('a brand new conversation keeps the 新对话 title until a preview exists',
      () {
    final session = ChatSession(
      id: 's-new',
      title: '新对话',
      preview: '',
      updatedAt: DateTime(2026, 12, 31, 17, 54),
    );
    expect(session.displayTitle, '新对话');
  });

  test('grouped plugin schema reads nested config values', () {
    final schema = {
      'general': {
        'description': '通用设置',
        'type': 'object',
        'items': {
          'processing_timeout': {
            'type': 'int',
            'description': '单次总结超时(秒)',
          },
          'debug_mode': {'type': 'bool', 'description': '调试模式'},
        },
      },
      'llm': {
        'description': 'LLM 模型',
        'type': 'object',
        'items': {
          'llm_api_key': {
            'type': 'string',
            'description': 'API Key',
            'secret': true,
          },
        },
      },
    };
    final config = {
      'general': {
        'processing_timeout': 300,
        'debug_mode': false,
      },
      'llm': {
        'llm_api_key': 'plugin-secret-REDACTED',
      },
    };
    final fields = fieldsFromPluginMetadata(schema, config: config);
    expect(
      fields.map((field) => field.path),
      ['general.processing_timeout', 'general.debug_mode', 'llm.llm_api_key'],
    );
    expect(fields.first.group, '通用设置');
    expect(readPluginConfigValue(config, 'general.processing_timeout'), 300);
    expect(readPluginConfigValue(config, 'llm.llm_api_key'),
        'plugin-secret-REDACTED');

    final draft = PluginConfigDraft(
      pluginName: 'astrbot_plugin_bilivideo',
      originalConfig: deepCopyConfig(config),
      draftConfig: deepCopyConfig(config),
      schema: schema,
    );
    writePluginConfigValue(
        draft.draftConfig, 'general.processing_timeout', 180);
    draft.recomputeDirty();
    expect(draft.isDirty, isTrue);
    expect(
      readPluginConfigValue(
          draft.payloadForSave(), 'general.processing_timeout'),
      180,
    );
    writePluginConfigValue(
      draft.draftConfig,
      'llm.llm_api_key',
      '********',
    );
    expect(
      readPluginConfigValue(draft.payloadForSave(), 'llm.llm_api_key'),
      'plugin-secret-REDACTED',
    );
  });

  test('cached catalog labels drop the repeated current model suffix', () {
    final snapshot = ChatConfigSnapshot.fromJson({
      'configs': [],
      'models': [
        {
          'id': 'bigcode/starcoder2-15b',
          'name': 'bigcode/starcoder2-15b',
          'provider_name': 'nvidia · z-ai/glm-5.3-flash',
        },
      ],
    });
    expect(snapshot.models.single.providerName, 'nvidia');
  });

  test('catalog model subtitles use the provider id, not its current model',
      () {
    final provider = ProviderInfo.fromJson(const {
      'id': 'nvidia/z-ai/glm-5.3-flash',
      'provider': 'nvidia',
      'provider_source_id': 'nvidia',
      'model': 'z-ai/glm-5.3-flash',
    });
    expect(provider.catalogLabel, 'nvidia');
  });

  test('untitled sessions fall back to the last message preview', () {
    final session = ChatSession(
      id: 's1',
      title: '未命名对话',
      preview: '请只回复：收到',
      updatedAt: DateTime(2026, 12, 31, 17, 5),
    );
    expect(session.displayTitle, '请只回复：收到');
  });

  test('session list refresh keeps a local title when the server has none', () {
    final merged = mergeSessionSummaries(
      remote: [
        ChatSession(
          id: 's1',
          title: '未命名对话',
          updatedAt: DateTime(2026, 12, 31, 18),
        ),
      ],
      local: [
        ChatSession(
          id: 's1',
          title: '请只回复：收到',
          preview: '请只回复：收到',
          updatedAt: DateTime(2026, 12, 31, 17, 5),
        ),
      ],
    );
    expect(merged.single.displayTitle, '请只回复：收到');
    expect(merged.single.preview, '请只回复：收到');
  });

  test('nested plugin schema still finds secret field metadata', () {
    final draft = PluginConfigDraft(
      pluginName: 'astrbot_plugin_bilivideo',
      originalConfig: const {'cookie': 'secret-value'},
      draftConfig: {'cookie': '********'},
      schema: {
        'astrbot_plugin_bilivideo': {
          'type': 'object',
          'description': '配置',
          'items': {
            'cookie': {'type': 'string', 'secret': true},
          },
        },
      },
    );
    expect(draft.payloadForSave()['cookie'], 'secret-value');
  });

  testWidgets('day divider shows the first message time, not midnight',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final createdAt = DateTime(2026, 12, 31, 17, 5);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageListView(
            messages: [
              ChatMessage(
                id: 'u1',
                role: ChatRole.user,
                parts: const [TextPart('请只回复：收到')],
                createdAt: createdAt,
              ),
            ],
            scrollController: controller,
            activityDisplay: ActivityDisplay.autoCollapse,
          ),
        ),
      ),
    );

    expect(find.text('今天 17:05'), findsOneWidget);
    expect(find.text('今天 00:00'), findsNothing);
  });
}
