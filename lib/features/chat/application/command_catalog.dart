import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/ops_models.dart';

/// Commands and skills available to the `/` composer palette.
class CommandCatalog {
  const CommandCatalog({
    this.commands = const [],
    this.skills = const [],
  });

  final List<ChatCommand> commands;
  final List<SkillInfo> skills;

  bool get isEmpty => commands.isEmpty && skills.isEmpty;
}

/// Loads the WebChat command list plus the instance's skills once per chat
/// screen; both are optional, so a failing endpoint degrades to an empty list
/// instead of breaking the composer.
final commandCatalogProvider =
    FutureProvider.autoDispose<CommandCatalog>((ref) async {
  final client = await ref.watch(apiClientProvider.future);
  if (client == null) {
    return const CommandCatalog();
  }
  final commands = await _tryLoad(client.fetchChatCommands);
  final skills = await _tryLoad(client.fetchSkills);
  return CommandCatalog(
    commands: commands,
    skills: [
      for (final skill in skills)
        if (skill.enabled) skill,
    ],
  );
});

Future<List<T>> _tryLoad<T>(Future<List<T>> Function() load) async {
  try {
    return await load();
  } catch (_) {
    return const [];
  }
}
