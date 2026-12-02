import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/app/app.dart';

void main() {
  testWidgets('App boots to chat screen', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: OhMyAstrBotApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('AstrBot'), findsOneWidget);
  });
}
