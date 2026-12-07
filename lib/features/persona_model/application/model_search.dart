import 'package:oh_my_astrbot/core/models/chat_models.dart';

/// Returns the models that match [query].
///
/// The query is trimmed and matched case-insensitively against the model name,
/// id, provider and subtitle (context window / Thinking support). An empty
/// query returns the original list unchanged.
List<ModelInfo> filterModels(List<ModelInfo> models, String query) {
  final keyword = query.trim().toLowerCase();
  if (keyword.isEmpty) {
    return models;
  }
  return models.where((model) => _matches(model, keyword)).toList();
}

bool _matches(ModelInfo model, String keyword) {
  final fields = [
    model.name,
    model.id,
    model.providerName ?? '',
    model.subtitle,
  ];
  for (final field in fields) {
    if (field.toLowerCase().contains(keyword)) {
      return true;
    }
  }
  return false;
}
