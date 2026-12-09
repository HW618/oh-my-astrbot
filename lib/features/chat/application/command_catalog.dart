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

/// Loads the WebChat command list plus the instance's skills once per active
/// client; both endpoints run in parallel and are kept cached so typing `/`
/// opens the palette immediately.
final commandCatalogProvider =
    FutureProvider<CommandCatalog>((ref) async {
  final client = await ref.watch(apiClientProvider.future);
  if (client == null) {
    return const CommandCatalog();
  }
  final results = await Future.wait([
    _tryLoad(client.fetchChatCommands),
    _tryLoad(client.fetchSkills),
  ]);
  final commands = results[0] as List<ChatCommand>;
  final skills = results[1] as List<SkillInfo>;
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
