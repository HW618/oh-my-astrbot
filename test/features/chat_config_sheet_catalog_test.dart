import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';
import 'package:oh_my_astrbot/features/persona_manager/application/persona_catalog.dart';
import 'package:oh_my_astrbot/features/persona_model/presentation/chat_config_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 'test-token';
}

class _SheetClient extends AstrBotApiClient {
  _SheetClient()
      : super(
          profile: const ServerProfile(
            id: 'p1',
            name: 'Home',
            baseUrl: 'http://127.0.0.1:6185',
            username: 'admin',
          ),
          tokenProvider: _TokenProvider(),
        );

  int fetchPersonasCalls = 0;

  @override
  Future<List<ChatConfigProfile>> fetchConfigProfiles() async => const [];

  @override
  Future<List<ProviderInfo>> fetchProviders() async => const [];

  @override
  Future<List<PersonaInfo>> fetchPersonas() async {
    fetchPersonasCalls += 1;
    return const [];
  }
}

class _SeededCatalog extends PersonaCatalog {
  _SeededCatalog(super.ref, List<PersonaInfo> seed) {
    state = PersonaCatalogState(personas: seed);
  }

  @override
  Future<void> load({bool force = false}) async {}
}

void main() {
  const profile = ServerProfile(
    id: 'p1',
    name: 'Home',
    baseUrl: 'http://127.0.0.1:6185',
    username: 'admin',
  );

  testWidgets('sheet paints seeded catalog personas without fetchPersonas',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'astrbot_profiles_v1': jsonEncode([profile.toJson()]),
      'astrbot_active_profile_v1': 'p1',
    });
    final bootstrap = await AppBootstrap.load();
    final client = _SheetClient();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bootstrapProvider.overrideWithValue(bootstrap),
          apiClientProvider.overrideWith((ref) async => client),
          personaCatalogProvider.overrideWith(
            (ref) => _SeededCatalog(
              ref,
              const [
                PersonaInfo(
                  id: 'writer',
                  name: 'Writer Chip',
                  systemPrompt: 'write',
                ),
              ],
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: ChatConfigSheet()),
        ),
      ),
    );

    // First frame: catalog already has personas, so chips paint before configs
    // finish. Seeded catalog.load is a no-op, so fetchPersonas stays unused.
    await tester.pump();

    expect(find.text('Writer Chip'), findsOneWidget);
    expect(client.fetchPersonasCalls, 0);

    await tester.pumpAndSettle();
    expect(find.text('Writer Chip'), findsOneWidget);
    expect(client.fetchPersonasCalls, 0);
  });
}
