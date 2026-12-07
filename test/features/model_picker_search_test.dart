import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/features/persona_model/presentation/chat_config_sheet.dart';

void main() {
  const models = [
    ModelInfo(
      id: 'gpt-4o',
      name: 'GPT-4o',
      providerId: 'openai',
      providerName: 'OpenAI',
      contextWindow: 128000,
    ),
    ModelInfo(
      id: 'claude-3-5-sonnet',
      name: 'Claude 3.5 Sonnet',
      providerId: 'anthropic',
      providerName: 'Anthropic',
      contextWindow: 200000,
    ),
    ModelInfo(
      id: 'deepseek-chat',
      name: 'DeepSeek Chat',
      providerId: 'deepseek',
      providerName: 'DeepSeek',
      contextWindow: 64000,
    ),
  ];

  Future<void> pumpPicker(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ModelPickerSheet(
            models: models,
            selected: models.first,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('filters the model list while typing', (tester) async {
    await pumpPicker(tester);
    expect(find.text('GPT-4o'), findsOneWidget);
    expect(find.text('Claude 3.5 Sonnet'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'claude');
    await tester.pump();

    expect(find.text('GPT-4o'), findsNothing);
    expect(find.text('Claude 3.5 Sonnet'), findsOneWidget);
  });

  testWidgets('shows an empty state when the query matches nothing',
      (tester) async {
    await pumpPicker(tester);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();

    expect(find.text('没有匹配的模型'), findsOneWidget);
  });

  testWidgets('clearing the query restores every model', (tester) async {
    await pumpPicker(tester);

    await tester.enterText(find.byType(TextField), 'claude');
    await tester.pump();
    expect(find.text('GPT-4o'), findsNothing);

    await tester.enterText(find.byType(TextField), '');
    await tester.pump();

    expect(find.text('GPT-4o'), findsOneWidget);
    expect(find.text('DeepSeek Chat'), findsOneWidget);
  });
}
