import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';
import '../theme/awaaz_theme.dart';

class FlowCaptureCard extends StatefulWidget {
  const FlowCaptureCard({
    super.key,
    required this.onSubmit,
    required this.isActiveView,
    this.onTranscribeAudio,
    this.focusTick = 0,
  });

  final Future<bool> Function(String rawText, String residentUnit) onSubmit;
  final Future<String> Function(Uint8List wavBytes)? onTranscribeAudio;
  final bool isActiveView;
  final int focusTick;

  @override
  State<FlowCaptureCard> createState() => _FlowCaptureCardState();
}

class _FlowCaptureCardState extends State<FlowCaptureCard>
    with SingleTickerProviderStateMixin {
  static final RegExp _wordContentRegex = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static const int _sampleRate = 16000;
  static const int _maxRecordSeconds = 45;
  static const int _maxPcmBytes = _sampleRate * 2 * _maxRecordSeconds;

  final TextEditingController _textController = TextEditingController();
  final TextEditingController _unitController = TextEditingController();
  final FocusNode _unitFocus = FocusNode();
  late final FocusNode _canvasFocus;

  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;

  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _audioSub;
  BytesBuilder? _pcmBuffer;
  Timer? _recordTicker;
  Timer? _pauseTimer;
  DateTime? _lastInputAt;
  String _lastText = '';

  bool _isFocused = false;
  bool _isReceivingVoice = false;
  bool _isRecording = false;
  bool _isTranscribing = false;
  int _recordSeconds = 0;
  bool _ctaHighlighted = false;
  bool _isSubmitting = false;

  bool get _isBusy => _isSubmitting || _isTranscribing;

  int get _wordCount {
    final trimmed = _textController.text.trim();
    if (trimmed.isEmpty) return 0;
    return trimmed
        .split(RegExp(r'\s+'))
        .where((w) => _wordContentRegex.hasMatch(w))
        .length;
  }

  int _insertedCharCount(String previous, String current) {
    int prefix = 0;
    final minLen =
        previous.length < current.length ? previous.length : current.length;
    while (prefix < minLen &&
        previous.codeUnitAt(prefix) == current.codeUnitAt(prefix)) {
      prefix++;
    }
    int suffix = 0;
    while (suffix < (minLen - prefix) &&
        previous.codeUnitAt(previous.length - 1 - suffix) ==
            current.codeUnitAt(current.length - 1 - suffix)) {
      suffix++;
    }
    return current.length - prefix - suffix;
  }

  /// Wraps raw 16-bit mono PCM audio in a standard 44-byte RIFF/WAVE header.
  Uint8List _encodeWav(Uint8List pcmBytes) {
    final dataSize = pcmBytes.length;
    final header = ByteData(44);
    const channels = 1;
    const bitsPerSample = 16;
    const byteRate = _sampleRate * channels * (bitsPerSample ~/ 8);
    const blockAlign = channels * (bitsPerSample ~/ 8);

    // "RIFF"
    header.setUint8(0, 0x52);
    header.setUint8(1, 0x49);
    header.setUint8(2, 0x46);
    header.setUint8(3, 0x46);
    header.setUint32(4, 36 + dataSize, Endian.little);
    // "WAVE"
    header.setUint8(8, 0x57);
    header.setUint8(9, 0x41);
    header.setUint8(10, 0x56);
    header.setUint8(11, 0x45);
    // "fmt "
    header.setUint8(12, 0x66);
    header.setUint8(13, 0x6D);
    header.setUint8(14, 0x74);
    header.setUint8(15, 0x20);
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little); // PCM
    header.setUint16(22, channels, Endian.little);
    header.setUint32(24, _sampleRate, Endian.little);
    header.setUint32(28, byteRate, Endian.little);
    header.setUint16(32, blockAlign, Endian.little);
    header.setUint16(34, bitsPerSample, Endian.little);
    // "data"
    header.setUint8(36, 0x64);
    header.setUint8(37, 0x61);
    header.setUint8(38, 0x74);
    header.setUint8(39, 0x61);
    header.setUint32(40, dataSize, Endian.little);

    final out = Uint8List(44 + dataSize);
    out.setRange(0, 44, header.buffer.asUint8List());
    out.setRange(44, 44 + dataSize, pcmBytes);
    return out;
  }

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
    _pulseAnimation =
        Tween<double>(begin: 0.35, end: 1.0).animate(_pulseController);

    _canvasFocus = FocusNode(
      onKeyEvent: (node, event) {
        if ((event is KeyDownEvent || event is KeyRepeatEvent) &&
            (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
          final hasModifier = (HardwareKeyboard.instance.isControlPressed ||
                  HardwareKeyboard.instance.isMetaPressed) &&
              !HardwareKeyboard.instance.isAltPressed;
          if (hasModifier) {
            if (event is KeyDownEvent) {
              _submitNow();
            }
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
    );

    _canvasFocus.addListener(() {
      if (mounted && _isFocused != _canvasFocus.hasFocus) {
        setState(() => _isFocused = _canvasFocus.hasFocus);
      }
    });

    _requestCanvasFocus();
  }

  @override
  void didUpdateWidget(covariant FlowCaptureCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActiveView && !oldWidget.isActiveView) {
      if (!_isBusy) _ctaHighlighted = _wordCount >= 4;
      _requestCanvasFocus();
    } else if (widget.isActiveView &&
        widget.focusTick != oldWidget.focusTick &&
        !_unitFocus.hasFocus) {
      _requestCanvasFocus();
    } else if (!widget.isActiveView && oldWidget.isActiveView) {
      _pauseTimer?.cancel();
      if (_isRecording) {
        unawaited(_cancelRecording());
      }
      _setReceivingVoice(false);
      if (!_isBusy) _ctaHighlighted = _wordCount >= 4;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.isActiveView) {
          _canvasFocus.unfocus();
          _unitFocus.unfocus();
        }
      });
    }
  }

  void _setReceivingVoice(bool receiving) {
    if (_isReceivingVoice == receiving) return;
    _isReceivingVoice = receiving;
    _syncPulse();
  }

  void _syncPulse() {
    if (_isReceivingVoice || _isRecording) {
      if (!_pulseController.isAnimating) {
        _pulseController.repeat(reverse: true);
      }
    } else {
      _pulseController.stop();
      _pulseController.value = 1.0;
    }
  }

  void _requestCanvasFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.isActiveView) {
        _canvasFocus.requestFocus();
      }
    });
  }

  void _showSnack(String text, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 3),
          behavior: SnackBarBehavior.floating,
          backgroundColor:
              isError ? const Color(0xFFDC2626) : const Color(0xFF12141B),
          content: Text(text, style: const TextStyle(color: Colors.white)),
        ),
      );
  }

  Future<void> _toggleMicRecording() async {
    if (_isBusy) return;
    if (_isRecording) {
      await _stopAndTranscribe();
      return;
    }
    if (widget.onTranscribeAudio == null) {
      _showSnack(
        'Connect Supabase + GROQ_API_KEY to use built-in voice, or speak via Wispr Flow.',
      );
      return;
    }

    try {
      _recorder ??= AudioRecorder();
      final allowed = await _recorder!.hasPermission();
      if (!allowed) {
        _showSnack('Microphone permission denied.', isError: true);
        return;
      }

      final buffer = BytesBuilder(copy: false);
      final stream = await _recorder!.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: _sampleRate,
          numChannels: 1,
        ),
      );

      _pcmBuffer = buffer;
      _audioSub = stream.listen(
        (chunk) {
          if (buffer.length + chunk.length <= _maxPcmBytes) {
            buffer.add(chunk);
          } else {
            unawaited(_stopAndTranscribe());
          }
        },
        onError: (Object err) {
          _showSnack('Mic stream error: $err', isError: true);
          unawaited(_cancelRecording());
        },
      );

      _recordTicker?.cancel();
      _recordSeconds = 0;
      _recordTicker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_isRecording) return;
        setState(() => _recordSeconds++);
        if (_recordSeconds >= _maxRecordSeconds) {
          unawaited(_stopAndTranscribe());
        }
      });

      if (mounted) {
        setState(() {
          _isRecording = true;
          _ctaHighlighted = false;
        });
        _syncPulse();
      }
    } catch (e) {
      await _cancelRecording();
      _showSnack('Could not start microphone: $e', isError: true);
    }
  }

  Future<void> _cancelRecording() async {
    _recordTicker?.cancel();
    _recordTicker = null;
    await _audioSub?.cancel();
    _audioSub = null;
    _pcmBuffer = null;
    try {
      await _recorder?.stop();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _isRecording = false;
        _recordSeconds = 0;
      });
      _syncPulse();
    }
  }

  Future<void> _stopAndTranscribe() async {
    if (!_isRecording) return;
    _recordTicker?.cancel();
    _recordTicker = null;
    final sub = _audioSub;
    _audioSub = null;
    final buffer = _pcmBuffer;
    _pcmBuffer = null;

    if (mounted) {
      setState(() {
        _isRecording = false;
        _isTranscribing = true;
      });
      _syncPulse();
    }

    try {
      await sub?.cancel();
      await _recorder?.stop();

      final pcm = buffer?.takeBytes() ?? Uint8List(0);
      if (pcm.length < _sampleRate ~/ 2) {
        _showSnack('Recording too short — tap mic and speak clearly.');
        return;
      }

      final wav = _encodeWav(pcm);
      final transcript = await widget.onTranscribeAudio!(wav);
      if (!mounted) return;

      final existing = _textController.text.trim();
      final combined =
          existing.isEmpty ? transcript : '$existing $transcript';
      _textController.value = TextEditingValue(
        text: combined,
        selection: TextSelection.collapsed(offset: combined.length),
      );
      _lastText = combined;
      _lastInputAt = DateTime.now();
      setState(() => _ctaHighlighted = _wordCount >= 4);
      _requestCanvasFocus();
    } catch (e) {
      _showSnack(
        e is StateError ? e.message : 'Transcription failed: $e',
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() {
          _isTranscribing = false;
          _recordSeconds = 0;
        });
      }
    }
  }

  void _handleTextChanged(String value) {
    final now = DateTime.now();
    final insertedChars = _insertedCharCount(_lastText, value);
    final elapsedMs = _lastInputAt == null
        ? 9999
        : now.difference(_lastInputAt!).inMilliseconds;

    _lastText = value;
    _lastInputAt = now;

    // Multi-char burst insertion (Wispr Flow paste/stream/replace), never single-key typing
    final isBurst =
        insertedChars >= 4 || (insertedChars >= 2 && elapsedMs < 150);

    _pauseTimer?.cancel();

    if (value.trim().isEmpty) {
      setState(() {
        _setReceivingVoice(false);
        _ctaHighlighted = false;
      });
      return;
    }

    setState(() {
      if (insertedChars == 0) {
        _setReceivingVoice(false);
      } else if (isBurst) {
        _setReceivingVoice(true);
      }
      _ctaHighlighted = false;
    });

    _pauseTimer = Timer(const Duration(milliseconds: 1200), () {
      if (!mounted) return;
      setState(() {
        _setReceivingVoice(false);
        _ctaHighlighted = _wordCount >= 4;
      });
    });
  }

  void _clearDraft() {
    _pauseTimer?.cancel();
    _textController.clear();
    _lastText = '';
    _lastInputAt = null;
    setState(() {
      _setReceivingVoice(false);
      _ctaHighlighted = false;
    });
    _requestCanvasFocus();
  }

  Future<void> _submitNow() async {
    final text = _textController.text.trim();
    if (!widget.isActiveView ||
        _isBusy ||
        _isRecording ||
        _wordCount == 0 ||
        text.isEmpty) {
      return;
    }

    _pauseTimer?.cancel();
    setState(() {
      _isSubmitting = true;
      _setReceivingVoice(false);
    });

    var saved = false;
    try {
      final unit = _unitController.text.trim().isEmpty
          ? 'General'
          : _unitController.text.trim();
      saved = await widget.onSubmit(text, unit);
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          if (saved) {
            _textController.clear();
            _lastText = '';
            _lastInputAt = null;
            _ctaHighlighted = false;
          } else {
            _ctaHighlighted = _wordCount >= 4;
          }
        });
        _requestCanvasFocus();
      }
    }
  }

  String _formatDuration(int seconds) {
    final mins = seconds ~/ 60;
    final secs = (seconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  void dispose() {
    _pauseTimer?.cancel();
    _recordTicker?.cancel();
    unawaited(_audioSub?.cancel());
    unawaited(_recorder?.dispose());
    _pulseController.dispose();
    _textController.dispose();
    _unitController.dispose();
    _unitFocus.dispose();
    _canvasFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.awaazColors;
    final isDesktopPlatform = defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux;
    final shortcutLabel =
        defaultTargetPlatform == TargetPlatform.macOS ? '⌘↵' : 'Ctrl↵';
    final wordCount = _wordCount;

    final statusText = _isRecording
        ? 'Listening… ${_formatDuration(_recordSeconds)}'
        : _isTranscribing
            ? 'Transcribing audio…'
            : _isReceivingVoice
                ? 'Receiving voice input...'
                : 'Ready — tap mic or dictate';

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(
          LogicalKeyboardKey.enter,
          control: true,
          includeRepeats: false,
        ): _submitNow,
        const SingleActivator(
          LogicalKeyboardKey.enter,
          meta: true,
          includeRepeats: false,
        ): _submitNow,
        const SingleActivator(
          LogicalKeyboardKey.numpadEnter,
          control: true,
          includeRepeats: false,
        ): _submitNow,
        const SingleActivator(
          LogicalKeyboardKey.numpadEnter,
          meta: true,
          includeRepeats: false,
        ): _submitNow,
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Report an issue',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: colors.inkPrimary,
              letterSpacing: -0.5,
            ),
          ),

          const SizedBox(height: 16),

          TextField(
            controller: _unitController,
            focusNode: _unitFocus,
            readOnly: _isBusy || _isRecording,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _canvasFocus.requestFocus(),
            inputFormatters: [LengthLimitingTextInputFormatter(80)],
            style: TextStyle(
              color: colors.inkPrimary,
              fontSize: 14.5,
              fontWeight: FontWeight.w500,
            ),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Flat, Block, or Ward (optional)',
              hintStyle: TextStyle(
                color: colors.inkSecondary.withValues(alpha: 0.75),
                fontSize: 14,
              ),
              prefixIcon: Icon(
                Icons.place_outlined,
                size: 18,
                color: colors.inkSecondary,
              ),
            ),
          ),

          const SizedBox(height: 14),

          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: _isRecording
                    ? const Color(0xFFEF4444)
                    : _isFocused
                        ? colors.accent
                        : colors.border,
                width: (_isRecording || _isFocused) ? 1.6 : 1.0,
              ),
              boxShadow: (_isRecording || _isFocused)
                  ? [
                      BoxShadow(
                        color: (_isRecording
                                ? const Color(0xFFEF4444)
                                : colors.accent)
                            .withValues(alpha: 0.14),
                        blurRadius: 20,
                      ),
                    ]
                  : [
                      BoxShadow(
                        color: colors.cardShadow,
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (_isRecording || _isReceivingVoice)
                      FadeTransition(
                        opacity: _pulseAnimation,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: _isRecording
                                ? const Color(0xFFEF4444)
                                : colors.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      )
                    else
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: _isFocused
                              ? colors.accent
                              : colors.inkSecondary.withValues(alpha: 0.4),
                          shape: BoxShape.circle,
                        ),
                      ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        statusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: _isRecording
                              ? const Color(0xFFEF4444)
                              : (_isReceivingVoice || _isFocused)
                                  ? colors.accent
                                  : colors.inkSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (wordCount > 0)
                      Text(
                        '$wordCount ${wordCount == 1 ? 'word' : 'words'}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.inkSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),

                const SizedBox(height: 14),

                TextField(
                  controller: _textController,
                  focusNode: _canvasFocus,
                  readOnly: _isBusy || _isRecording,
                  onChanged: _handleTextChanged,
                  inputFormatters: [
                    LengthLimitingTextInputFormatter(4000),
                  ],
                  minLines: 5,
                  maxLines: 10,
                  keyboardType: TextInputType.multiline,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    height: 1.55,
                    color: colors.inkPrimary,
                  ),
                  decoration: InputDecoration(
                    filled: false,
                    hoverColor: Colors.transparent,
                    hintText:
                        'Speak or type in Hindi, Bengali, Tamil, Telugu, Marathi, Kannada, Malayalam, Gujarati, Punjabi, Odia, Urdu, Assamese, or English…',
                    hintStyle: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.inkSecondary.withValues(alpha: 0.65),
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),

                const SizedBox(height: 12),
                const Divider(height: 1),
                const SizedBox(height: 12),

                Wrap(
                  spacing: 8,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Tooltip(
                          message: _isRecording
                              ? 'Stop & transcribe'
                              : 'Record voice',
                          child: FilledButton.tonalIcon(
                            onPressed: _isBusy ? null : _toggleMicRecording,
                            style: FilledButton.styleFrom(
                              backgroundColor: _isRecording
                                  ? const Color(0xFFEF4444)
                                  : colors.surfaceSubtle,
                              foregroundColor: _isRecording
                                  ? Colors.white
                                  : colors.inkPrimary,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                            ),
                            icon: _isTranscribing
                                ? SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: colors.accent,
                                    ),
                                  )
                                : Icon(
                                    _isRecording
                                        ? Icons.stop_rounded
                                        : Icons.mic_none_rounded,
                                    size: 18,
                                  ),
                            label: Text(
                              _isRecording
                                  ? 'Stop'
                                  : _isTranscribing
                                      ? 'Transcribing'
                                      : 'Voice',
                            ),
                          ),
                        ),
                        if (_textController.text.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          TextButton(
                            onPressed:
                                (_isBusy || _isRecording) ? null : _clearDraft,
                            style: TextButton.styleFrom(
                              foregroundColor: colors.inkSecondary,
                            ),
                            child: const Text('Clear'),
                          ),
                        ],
                      ],
                    ),
                    AnimatedScale(
                      scale: _ctaHighlighted ? 1.02 : 1.0,
                      duration: const Duration(milliseconds: 160),
                      child: FilledButton.icon(
                        onPressed:
                            (_isBusy || _isRecording || wordCount == 0)
                                ? null
                                : _submitNow,
                        style: FilledButton.styleFrom(
                          backgroundColor: _ctaHighlighted
                              ? colors.accent
                              : colors.pillActiveBg,
                          foregroundColor: _ctaHighlighted
                              ? Colors.white
                              : colors.pillActiveFg,
                          disabledBackgroundColor: _isSubmitting
                              ? colors.accent.withValues(alpha: 0.85)
                              : null,
                          disabledForegroundColor:
                              _isSubmitting ? Colors.white : null,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                        ),
                        icon: _isSubmitting
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.arrow_upward_rounded, size: 17),
                        label: Text(
                          _isSubmitting
                              ? 'Triaging...'
                              : isDesktopPlatform
                                  ? 'Submit ($shortcutLabel)'
                                  : 'Submit',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
