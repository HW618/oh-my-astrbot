import 'package:intl/intl.dart';

String formatClock(DateTime value) =>
    DateFormat('HH:mm').format(value.toLocal());

String formatSessionStamp(DateTime value, {DateTime? now}) {
  final date = value.toLocal();
  final current = (now ?? DateTime.now()).toLocal();
  final today = DateTime(current.year, current.month, current.day);
  final day = DateTime(date.year, date.month, date.day);
  final difference = today.difference(day).inDays;
  if (difference == 0) {
    return formatClock(date);
  }
  if (difference == 1) {
    return '昨天';
  }
  if (difference > 1 && difference < 7) {
    const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    return weekdays[(date.weekday - 1).clamp(0, 6)];
  }
  if (date.year == current.year) {
    return '${date.month}月${date.day}日';
  }
  return '${date.year}年${date.month}月${date.day}日';
}

String formatMessageHeaderTime(DateTime value) => formatClock(value);

String formatDayDivider(DateTime value, {DateTime? now}) {
  final date = value.toLocal();
  final current = (now ?? DateTime.now()).toLocal();
  final today = DateTime(current.year, current.month, current.day);
  final day = DateTime(date.year, date.month, date.day);
  final difference = today.difference(day).inDays;
  if (difference == 0) {
    return '今天 ${formatClock(date)}';
  }
  if (difference == 1) {
    return '昨天 ${formatClock(date)}';
  }
  if (date.year == current.year) {
    return '${date.month}月${date.day}日 ${formatClock(date)}';
  }
  return '${date.year}年${date.month}月${date.day}日 ${formatClock(date)}';
}

String formatDuration(int? milliseconds) {
  if (milliseconds == null || milliseconds <= 0) {
    return '';
  }
  if (milliseconds < 1000) {
    return '${milliseconds}ms';
  }
  final seconds = milliseconds / 1000;
  if (seconds < 60) {
    return '${seconds.toStringAsFixed(seconds >= 10 ? 0 : 1)}s';
  }
  final minutes = seconds ~/ 60;
  final rest = (seconds % 60).round();
  return '$minutes分$rest秒';
}

String formatBytes(int? bytes) {
  if (bytes == null || bytes <= 0) {
    return '';
  }
  const units = ['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var index = 0;
  while (value >= 1024 && index < units.length - 1) {
    value /= 1024;
    index++;
  }
  return '${value.toStringAsFixed(value >= 10 || index == 0 ? 0 : 1)}${units[index]}';
}

String truncateText(String value, int maxLength) {
  final trimmed = value.trim();
  if (trimmed.length <= maxLength) {
    return trimmed;
  }
  return '${trimmed.substring(0, maxLength)}…';
}

String maskApiKey(String value) {
  final trimmed = value.trim();
  if (trimmed.length <= 8) {
    return 'abk_***';
  }
  final prefix = trimmed.startsWith('abk_') ? 'abk_' : trimmed.substring(0, 4);
  return '$prefix••••${trimmed.substring(trimmed.length - 4)}';
}
