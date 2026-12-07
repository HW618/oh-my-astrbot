import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';

void main() {
  group('ChatCommand', () {
    test('reads the dashboard command shape', () {
      final command = ChatCommand.fromJson({
        'effective_command': 'B站登录',
        'plugin': 'astrbot_plugin_bilivideo',
        'plugin_display_name': 'biliVideo 视频总结',
        'aliases': ['bili_login', 'bvlogin'],
        'permission': 'admin',
        'enabled': true,
        'plugin_activated': true,
        'description': '',
      });

      expect(command.name, 'B站登录');
      expect(command.pluginLabel, 'biliVideo 视频总结');
      expect(command.aliases, ['bili_login', 'bvlogin']);
      expect(command.isAdminOnly, isTrue);
      expect(command.enabled, isTrue);
    });

    test('treats a deactivated plugin as a disabled command', () {
      final command = ChatCommand.fromJson({
        'effective_command': 'reset',
        'plugin': 'builtin_commands',
        'enabled': true,
        'plugin_activated': false,
      });

      expect(command.enabled, isFalse);
      expect(command.pluginLabel, '内置命令');
    });

    test('matches name, alias, description and plugin label', () {
      const command = ChatCommand(
        name: 'help',
        description: 'Show help message',
        aliases: ['帮助', '菜单'],
        plugin: 'astrbot_plugin_helper',
        pluginDisplayName: '小助手',
      );

      expect(command.matches(''), isTrue);
      expect(command.matches('HELP'), isTrue);
      expect(command.matches('帮助'), isTrue);
      expect(command.matches('show'), isTrue);
      expect(command.matches('小助手'), isTrue);
      expect(command.matches('weather'), isFalse);
    });

    test('falls back to the plugin id when no display name exists', () {
      const command = ChatCommand(
        name: 'search',
        plugin: 'astrbot_plugin_search',
      );

      expect(command.pluginLabel, 'astrbot_plugin_search');
      expect(command.isAdminOnly, isFalse);
    });
  });
}
