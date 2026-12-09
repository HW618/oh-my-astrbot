import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/models/activity_display.dart';
import 'package:oh_my_astrbot/core/storage/profile_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const reasoningKey = 'chat_show_reasoning_v1';
  const activityKey = 'chat_activity_display_v1';

  late SettingsRepository repository;
  late SharedPreferences preferences;

  Future<void> load(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues(values);
    preferences = await SharedPreferences.getInstance();
    repository = SettingsRepository(preferences: preferences);
  }

  test('defaults to auto collapse when nothing is stored', () async {
    await load({});

    expect(repository.loadActivityDisplay(), ActivityDisplay.autoCollapse);
  });

  test('migrates the legacy enabled reasoning switch to auto collapse',
      () async {
    await load({reasoningKey: true});

    expect(repository.loadActivityDisplay(), ActivityDisplay.autoCollapse);
  });

  test('migrates the legacy disabled reasoning switch to hidden', () async {
    await load({reasoningKey: false});

    expect(repository.loadActivityDisplay(), ActivityDisplay.hidden);
    await Future<void>.delayed(Duration.zero);
    expect(preferences.getString(activityKey), 'hidden');
  });

  test('prefers the stored three-state value over the legacy switch', () async {
    await load({
      reasoningKey: false,
      activityKey: 'alwaysExpand',
    });

    expect(repository.loadActivityDisplay(), ActivityDisplay.alwaysExpand);
  });

  test('persists the selected display mode and the legacy flag', () async {
    await load({});

    await repository.saveActivityDisplay(ActivityDisplay.hidden);

    expect(repository.loadActivityDisplay(), ActivityDisplay.hidden);
    expect(preferences.getBool(reasoningKey), isFalse);

    await repository.saveActivityDisplay(ActivityDisplay.alwaysExpand);
    expect(preferences.getBool(reasoningKey), isTrue);
  });
}
