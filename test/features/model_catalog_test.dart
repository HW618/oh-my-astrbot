import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/features/persona_model/application/model_catalog.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 'token';
}

class _CatalogClient extends AstrBotApiClient {
  _CatalogClient()
      : super(
          profile: const ServerProfile(
            id: 'p1',
            name: 'Home',
            baseUrl: 'http://127.0.0.1:6185',
            username: 'admin',
          ),
          tokenProvider: _TokenProvider(),
        );

  final List<String> fetchedSourceIds = [];

  @override
  Future<List<ProviderInfo>> fetchProviders() async => const [
        ProviderInfo(
          id: 'prov-a',
          name: 'nvidia · a',
          sourceId: 'src-shared',
        ),
        ProviderInfo(
          id: 'prov-b',
          name: 'nvidia · b',
          sourceId: 'src-shared',
        ),
        ProviderInfo(
          id: 'prov-c',
          name: 'openai · c',
          sourceId: 'src-other',
        ),
      ];

  @override
  Future<List<ModelInfo>> fetchProviderModels(ProviderInfo provider) async {
    final sourceId =
        provider.sourceId.trim().isEmpty ? provider.id : provider.sourceId;
    fetchedSourceIds.add(sourceId);
    if (sourceId == 'src-shared') {
      return const [
        ModelInfo(id: 'glm', name: 'GLM'),
        ModelInfo(id: 'deepseek', name: 'DeepSeek'),
      ];
    }
    return const [
      ModelInfo(id: 'gpt', name: 'GPT'),
    ];
  }

  @override
  Future<List<ChatConfigProfile>> fetchConfigProfiles() async => const [
        ChatConfigProfile(id: 'cfg', name: 'Default', isDefault: true),
      ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    ChatConfigCatalogCache.debugReset();
    ChatConfigCatalogCache.bind(prefs);
  });

  tearDown(ChatConfigCatalogCache.debugReset);

  test('loadAllProviderModels fetches each unique source once', () async {
    final client = _CatalogClient();
    final models = await loadAllProviderModels(client);

    expect(client.fetchedSourceIds.toSet(), {'src-shared', 'src-other'});
    expect(client.fetchedSourceIds, hasLength(2));
    // Shared source is re-tagged onto each configured provider.
    expect(
      models.where((model) => model.id == 'glm').map((model) => model.providerId),
      unorderedEquals(['prov-a', 'prov-b']),
    );
    expect(
      models.singleWhere((model) => model.id == 'gpt').providerId,
      'prov-c',
    );
  });

  test('ChatConfigCatalogCache survives across reads within TTL', () async {
    final client = _CatalogClient();
    final snapshot = await refreshChatConfigCatalog(
      client: client,
      profileId: 'p1',
    );

    expect(snapshot.models, isNotEmpty);
    expect(ChatConfigCatalogCache.isFresh('p1'), isTrue);
    expect(
      ChatConfigCatalogCache.readModels('p1')?.map((model) => model.id),
      containsAll(['glm', 'deepseek', 'gpt']),
    );

    // A second refresh would hit the network again; cached sheet opens should
    // reuse the warm snapshot instead.
    final cached = ChatConfigCatalogCache.read('p1');
    expect(cached?.configs.single.id, 'cfg');
  });

  test('ChatConfigCatalogCache rehydrates from disk after process death',
      () async {
    final client = _CatalogClient();
    await refreshChatConfigCatalog(client: client, profileId: 'p1');
    await ChatConfigCatalogCache.debugFlush();

    ChatConfigCatalogCache.debugClearMemory();

    final restored = ChatConfigCatalogCache.read('p1');
    expect(restored, isNotNull);
    expect(restored!.configs.single.id, 'cfg');
    expect(
      restored.models.map((model) => model.id),
      containsAll(['glm', 'deepseek', 'gpt']),
    );
  });
}
