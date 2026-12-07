import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/features/onboarding/presentation/connect_page.dart';

void main() {
  testWidgets('TotpDialog returns the entered code and closes cleanly',
      (tester) async {
    String? code;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => FilledButton(
            onPressed: () async {
              code = await showDialog<String>(
                context: context,
                builder: (_) => const TotpDialog(),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('两步验证'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '123456');
    await tester.tap(find.text('验证'));
    await tester.pumpAndSettle();

    expect(code, '123456');
    expect(find.text('两步验证'), findsNothing);
  });
}
