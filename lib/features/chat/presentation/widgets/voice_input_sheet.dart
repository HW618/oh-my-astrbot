import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:speech_to_text/speech_to_text.dart';

Future<String?> showVoiceInputSheet(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      final colors = AppColors.of(sheetContext);
      return Container(
        height: MediaQuery.sizeOf(sheetContext).height * 0.56,
        decoration: BoxDecoration(
          color: colors.bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: const VoiceInputSheet(),
      );
    },
  );
}

class VoiceInputSheet extends StatefulWidget {
  const VoiceInputSheet({super.key});

  @override
  State<VoiceInputSheet> createState() => _VoiceInputSheetState();
}

class _VoiceInputSheetState extends State<VoiceInputSheet>
    with SingleTickerProviderStateMixin {
  final SpeechToText _speech = SpeechToText();
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  bool _initializing = true;
  bool _listening = false;
  bool _available = false;
  String _text = '';
  String? _error;
  double _level = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _pulse.dispose();
    _speech.stop();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      _available = await _speech.initialize(
        onError: (error) {
          if (!mounted) {
            return;
          }
          setState(() {
            _listening = false;
            _error = error.errorMsg.contains('permission')
                ? '需要麦克风权限，请在系统设置中允许。'
                : '语音识别中断：${error.errorMsg}';
          });
        },
        onStatus: (status) {
          if (!mounted) {
            return;
          }
          if (status == 'done' || status == 'notListening') {
            setState(() => _listening = false);
          }
        },
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _initializing = false;
        _available = _available;
      });
      if (_available) {
        await _listen();
      } else {
        setState(() {
          _error = '当前设备不支持端侧语音识别。';
        });
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _initializing = false;
        _error = '语音服务初始化失败：$error';
      });
    }
  }

  Future<void> _listen() async {
    if (!_available) {
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _listening = true;
      _error = null;
    });
    await _speech.listen(
      onResult: (result) {
        if (!mounted) {
          return;
        }
        setState(() {
          _text = result.recognizedWords;
          if (result.finalResult) {
            _listening = false;
          }
        });
      },
      onSoundLevelChange: (level) {
        if (!mounted) {
          return;
        }
        setState(() => _level = level);
      },
      listenOptions: SpeechListenOptions(
        listenFor: const Duration(seconds: 90),
        pauseFor: const Duration(seconds: 4),
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.dictation,
        localeId: 'zh_CN',
      ),
    );
  }

  Future<void> _stopAndReturn() async {
    await _speech.stop();
    if (!mounted) {
      return;
    }
    final text = _text.trim();
    Navigator.pop(context, text.isEmpty ? null : text);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final loudness = (1 + (_level / 12)).clamp(1.0, 1.35);
    return Column(
      children: [
        const SizedBox(height: 10),
        Container(
          width: 38,
          height: 4,
          decoration: BoxDecoration(
            color: colors.lineStrong,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 16, 14, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '语音输入',
                  style: AppTheme.serif(size: 24, color: colors.ink),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: Icon(Icons.close_rounded, size: 20, color: colors.muted),
              ),
            ],
          ),
        ),
        Text(
          '端侧语音识别 · 识别结果会填入输入框供你确认',
          style: TextStyle(fontSize: 11.5, color: colors.muted),
        ),
        const Spacer(),
        if (_initializing)
          const CircularProgressIndicator()
        else
          GestureDetector(
            onTap: _listening ? _stopAndReturn : _listen,
            child: AnimatedBuilder(
              animation: _pulse,
              builder: (context, child) {
                final scale =
                    _listening ? (1 + _pulse.value * 0.06) * loudness : 1.0;
                return Transform.scale(scale: scale, child: child);
              },
              child: Container(
                width: 108,
                height: 108,
                decoration: BoxDecoration(
                  color: _listening ? colors.accent : colors.surfaceSoft,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: _listening ? colors.accentDeep : colors.lineStrong,
                    width: 1.4,
                  ),
                  boxShadow: _listening
                      ? [
                          BoxShadow(
                            color: colors.accent.withValues(alpha: 0.28),
                            blurRadius: 34,
                            spreadRadius: 4,
                          ),
                        ]
                      : null,
                ),
                child: Icon(
                  _listening ? Icons.stop_rounded : Icons.mic_none_rounded,
                  size: 44,
                  color: _listening ? colors.onAccent : colors.muted,
                ),
              ),
            ),
          ),
        const SizedBox(height: 18),
        Text(
          _listening ? '正在聆听…' : (_text.isEmpty ? '点击麦克风开始' : '识别完成'),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: _listening ? colors.accent : colors.ink2,
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(30, 8, 30, 0),
            child: Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                color: colors.danger,
                height: 1.4,
              ),
            ),
          ),
        const SizedBox(height: 14),
        if (_text.isNotEmpty)
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                _text,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.6,
                  color: colors.ink2,
                ),
              ),
            ),
          )
        else
          const Spacer(),
        Padding(
          padding: EdgeInsets.fromLTRB(
            22,
            10,
            22,
            14 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    await _speech.cancel();
                    if (context.mounted) {
                      Navigator.pop(context);
                    }
                  },
                  child: const Text('取消'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: _text.trim().isEmpty ? null : _stopAndReturn,
                  child: const Text('使用这段文字'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
