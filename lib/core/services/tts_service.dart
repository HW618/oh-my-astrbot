import 'package:flutter_tts/flutter_tts.dart';

/// Thin wrapper around `flutter_tts` used by the chat action bar.
///
/// Text-to-speech is best-effort: if the platform has no Chinese voice the
/// engine falls back to its default voice instead of failing the UI.
class TtsService {
  TtsService({FlutterTts? engine}) : _tts = engine ?? FlutterTts();

  final FlutterTts _tts;
  bool _configured = false;
  bool _speaking = false;

  bool get isSpeaking => _speaking;

  Future<void> _configure() async {
    if (_configured) {
      return;
    }
    _configured = true;
    try {
      await _tts.setLanguage('zh-CN');
      await _tts.setSpeechRate(0.5);
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(true);
    } catch (_) {
      // A missing locale must not prevent the button from working.
    }
    _tts.setCompletionHandler(() => _speaking = false);
    _tts.setCancelHandler(() => _speaking = false);
    _tts.setErrorHandler((_) => _speaking = false);
  }

  /// Speaks [text], or stops playback if already speaking.
  ///
  /// Returns `true` when playback started, `false` when it was stopped or the
  /// text was empty.
  Future<bool> toggle(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return false;
    }
    await _configure();
    if (_speaking) {
      await stop();
      return false;
    }
    _speaking = true;
    try {
      await _tts.speak(trimmed);
    } catch (_) {
      _speaking = false;
    }
    return _speaking;
  }

  Future<void> stop() async {
    _speaking = false;
    try {
      await _tts.stop();
    } catch (_) {
      // Ignore platform channel failures.
    }
  }

  void dispose() {
    _speaking = false;
    _tts.stop();
  }
}
