import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/features/persona_model/application/model_search.dart';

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
      supportsThinking: true,
    ),
    ModelInfo(
      id: 'deepseek-chat',
      name: 'DeepSeek Chat',
      providerId: 'deepseek',
      providerName: 'DeepSeek',
      contextWindow: 64000,
    ),
  ];

  test('an empty or blank query returns every model', () {
    expect(filterModels(models, ''), equals(models));
    expect(filterModels(models, '   '), equals(models));
  });

  test('matches model names case-insensitively', () {
    expect(
      filterModels(models, 'CLAUDE').map((model) => model.id),
      equals(['claude-3-5-sonnet']),
    );
  });

  test('matches model ids', () {
    expect(
      filterModels(models, 'gpt-4o').map((model) => model.id),
      equals(['gpt-4o']),
    );
  });

  test('matches provider names', () {
    expect(
      filterModels(models, 'anthropic').map((model) => model.id),
      equals(['claude-3-5-sonnet']),
    );
  });

  test('matches context and capability subtitles', () {
    expect(
      filterModels(models, '200k').map((model) => model.id),
      equals(['claude-3-5-sonnet']),
    );
  });

  test('trims the query', () {
    expect(
      filterModels(models, '  deepseek  ').map((model) => model.id),
      equals(['deepseek-chat']),
    );
  });

  test('returns no results for an unknown query', () {
    expect(filterModels(models, 'not-a-model'), isEmpty);
  });

  test('keeps the original order of matches', () {
    expect(
      filterModels(models, 'o').map((model) => model.id),
      equals(['gpt-4o', 'claude-3-5-sonnet']),
    );
  });
}
