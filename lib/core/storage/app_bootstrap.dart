import 'package:oh_my_astrbot/core/storage/pending_run_store.dart';
import 'package:oh_my_astrbot/core/storage/profile_repository.dart';
import 'package:oh_my_astrbot/core/storage/secure_storage.dart';
import 'package:oh_my_astrbot/features/chat/data/queued_prompt_store.dart';
import 'package:oh_my_astrbot/features/persona_model/application/model_catalog.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Loads every local store once before the widget tree starts, so routing and
/// theme selection can be decided synchronously.
class AppBootstrap {
  AppBootstrap({
    required this.preferences,
    required this.profiles,
    required this.settings,
    required this.drafts,
    required this.sessionCache,
    required this.pendingRuns,
    required this.queuedPrompts,
  });

  final SharedPreferences preferences;
  final ProfileRepository profiles;
  final SettingsRepository settings;
  final DraftRepository drafts;
  final SessionCache sessionCache;
  final PendingRunStore pendingRuns;
  final QueuedPromptStore queuedPrompts;

  static Future<AppBootstrap> load() async {
    final preferences = await SharedPreferences.getInstance();
    // Hydrate the disk-backed model catalog before any chat UI reads it, so a
    // cold start can open 对话配置 without waiting on provider-source fetches.
    ChatConfigCatalogCache.bind(preferences);
    return AppBootstrap(
      preferences: preferences,
      profiles: ProfileRepository(
        preferences: preferences,
        secureStorage: SecureCredentialStorage(),
      ),
      settings: SettingsRepository(preferences: preferences),
      drafts: DraftRepository(preferences: preferences),
      sessionCache: SessionCache(preferences: preferences),
      pendingRuns: PendingRunStore(preferences: preferences),
      queuedPrompts: QueuedPromptStore(preferences: preferences),
    );
  }
}
