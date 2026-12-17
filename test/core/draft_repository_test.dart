import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/storage/profile_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('drafts are isolated per session key', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final drafts = DraftRepository(preferences: prefs);

    await drafts.write('profile-a', 'new', 'unsent new chat');
    await drafts.write('profile-a', 'sess-1', 'session one draft');

    expect(drafts.read('profile-a', 'new'), 'unsent new chat');
    expect(drafts.read('profile-a', 'sess-1'), 'session one draft');
    expect(drafts.read('profile-a', 'sess-2'), isEmpty);

    await drafts.clear('profile-a', 'new');
    expect(drafts.read('profile-a', 'new'), isEmpty);
    expect(drafts.read('profile-a', 'sess-1'), 'session one draft');
  });

  test('writing empty text removes the draft entry', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final drafts = DraftRepository(preferences: prefs);

    await drafts.write('profile-a', 'sess-1', 'keep me');
    await drafts.write('profile-a', 'sess-1', '   ');
    expect(drafts.read('profile-a', 'sess-1'), isEmpty);
  });
}
