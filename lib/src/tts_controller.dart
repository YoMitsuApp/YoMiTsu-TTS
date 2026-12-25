import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'tts_models.dart';

/// Native `flutter_tts` backend for Android, iOS, macOS, and Windows.
class FlutterTtsBackend implements TtsPlatformBackend {
  FlutterTtsBackend() {
    _tts.awaitSpeakCompletion(false);
    _tts.setCompletionHandler(() => _onComplete?.call());
  }

  final FlutterTts _tts = FlutterTts();
  void Function()? _onComplete;

  @override
  void setCompletionHandler(void Function() onComplete) {
    _onComplete = onComplete;
  }

  @override
  Future<List<TtsVoiceInfo>> getVoices() async {
    try {
      final raw = await _tts.getVoices;
      if (raw is! List) return const [];
      final out = <TtsVoiceInfo>[];
      for (final item in raw) {
        if (item is Map) {
          final name = (item['name'] ?? '').toString();
          final locale = (item['locale'] ?? '').toString();
          if (name.isNotEmpty) {
            out.add(TtsVoiceInfo(name: name, locale: locale, id: name));
          }
        }
      }
      out.sort((a, b) => a.displayLabel.compareTo(b.displayLabel));
      return out;
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> setVoice(TtsVoiceInfo voice) async {
    try {
      await _tts.setVoice({'name': voice.name, 'locale': voice.locale});
    } catch (_) {}
  }

  @override
  Future<void> setRate(double rate) async {
    try {
      await _tts.setSpeechRate((rate * 0.5).clamp(0.15, 1.0));
    } catch (_) {}
  }

  @override
  Future<void> setPitch(double pitch) async {
    try {
      await _tts.setPitch(pitch.clamp(0.5, 2.0));
    } catch (_) {}
  }

  @override
  Future<void> speak(String text) async {
    await _tts.speak(text);
  }

  @override
  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }

  @override
  void dispose() {
    unawaited(stop());
  }
}

/// Real Linux backend using `spd-say` (speech-dispatcher) or `espeak-ng` / `espeak`.
class LinuxProcessTtsBackend implements TtsPlatformBackend {
  Process? _active;
  double _rate = 1.0;
  double _pitch = 1.0;
  TtsVoiceInfo? _voice;
  void Function()? _onComplete;
  int _generation = 0;

  @override
  void setCompletionHandler(void Function() onComplete) {
    _onComplete = onComplete;
  }

  @override
  Future<List<TtsVoiceInfo>> getVoices() async {
    try {
      final res = await Process.run('espeak-ng', ['--voices']);
      if (res.exitCode == 0) {
        final lines = (res.stdout as String).split('\n').skip(1);
        final out = <TtsVoiceInfo>[];
        for (final line in lines) {
          final cols = line.trim().split(RegExp(r'\s+'));
          if (cols.length >= 4) {
            out.add(TtsVoiceInfo(name: cols[3], locale: cols[1], id: cols[3]));
          }
        }
        if (out.isNotEmpty) return out;
      }
    } catch (_) {}
    return const [
      TtsVoiceInfo(name: 'default', locale: 'en-US', id: 'default'),
    ];
  }

  @override
  Future<void> setVoice(TtsVoiceInfo voice) async => _voice = voice;

  @override
  Future<void> setRate(double rate) async => _rate = rate.clamp(0.5, 2.5);

  @override
  Future<void> setPitch(double pitch) async => _pitch = pitch.clamp(0.5, 2.0);

  @override
  Future<void> speak(String text) async {
    await stop();
    final gen = ++_generation;
    final wpm = (165 * _rate).round().clamp(80, 420);
    final pitchVal = (50 * _pitch).round().clamp(0, 99);
    try {
      final p = await Process.start('espeak-ng', [
        '-s',
        '$wpm',
        '-p',
        '$pitchVal',
        if (_voice != null && _voice!.name != 'default') ...['-v', _voice!.name],
        text,
      ]);
      _active = p;
      unawaited(p.exitCode.then((code) {
        if (gen == _generation && code == 0) {
          _onComplete?.call();
        }
      }));
    } catch (_) {
      try {
        final p = await Process.start('spd-say', ['-w', text]);
        _active = p;
        unawaited(p.exitCode.then((code) {
          if (gen == _generation && code == 0) {
            _onComplete?.call();
          }
        }));
      } catch (_) {}
    }
  }

  @override
  Future<void> stop() async {
    _generation++;
    _active?.kill();
    _active = null;
  }

  @override
  void dispose() {
    unawaited(stop());
  }
}

/// Unified controller for paragraph-synced TTS reading, voice selection,
/// rate/pitch control, seamless chapter auto-advance, and media-control hooks.
class YoMiTsuTtsController extends ChangeNotifier {
  YoMiTsuTtsController({
    TtsPlatformBackend? backend,
    this.onMediaNotificationUpdate,
    this.onSecondsListened,
  }) : _backend = backend ??
            (!kIsWeb && Platform.isLinux
                ? LinuxProcessTtsBackend()
                : FlutterTtsBackend()) {
    _backend.setCompletionHandler(_handleParagraphComplete);
  }

  final TtsPlatformBackend _backend;
  final void Function(TtsMediaMetadata? meta, bool playing)?
      onMediaNotificationUpdate;
  final void Function(int seconds)? onSecondsListened;

  List<TtsVoiceInfo> _voices = const [];
  TtsVoiceInfo? _selectedVoice;
  double _rate = 1.0;
  double _pitch = 1.0;
  bool _isPlaying = false;
  bool _isPaused = false;
  int _activeParagraphIndex = -1;
  List<String> _paragraphs = const [];
  VoidCallback? _onChapterFinished;
  TtsMediaMetadata? _metadata;
  DateTime? _segmentStartedAt;

  List<TtsVoiceInfo> get voices => _voices;
  TtsVoiceInfo? get selectedVoice => _selectedVoice;
  double get rate => _rate;
  double get pitch => _pitch;
  bool get isPlaying => _isPlaying;
  bool get isPaused => _isPaused;
  int get activeParagraphIndex => _activeParagraphIndex;
  TtsMediaMetadata? get metadata => _metadata;

  Future<void> loadVoices() async {
    _voices = await _backend.getVoices();
    if (_selectedVoice == null && _voices.isNotEmpty) {
      _selectedVoice = _voices.first;
    }
    notifyListeners();
  }

  Future<void> selectVoice(TtsVoiceInfo voice) async {
    _selectedVoice = voice;
    await _backend.setVoice(voice);
    notifyListeners();
  }

  Future<void> setRate(double value) async {
    _rate = value.clamp(0.5, 2.5);
    await _backend.setRate(_rate);
    notifyListeners();
  }

  Future<void> setPitch(double value) async {
    _pitch = value.clamp(0.5, 2.0);
    await _backend.setPitch(_pitch);
    notifyListeners();
  }

  Future<void> playParagraphs(
    List<String> paragraphs, {
    int startIndex = 0,
    TtsMediaMetadata? metadata,
    VoidCallback? onChapterFinished,
  }) async {
    if (paragraphs.isEmpty) return;
    _paragraphs = paragraphs;
    _metadata = metadata;
    _onChapterFinished = onChapterFinished;
    _activeParagraphIndex = startIndex.clamp(0, paragraphs.length - 1);
    _isPlaying = true;
    _isPaused = false;
    await _speakCurrent();
  }

  Future<void> _speakCurrent() async {
    if (_activeParagraphIndex < 0 || _activeParagraphIndex >= _paragraphs.length) {
      await stop();
      return;
    }
    _segmentStartedAt = DateTime.now();
    onMediaNotificationUpdate?.call(_metadata, true);
    notifyListeners();
    await _backend.setRate(_rate);
    await _backend.setPitch(_pitch);
    if (_selectedVoice != null) {
      await _backend.setVoice(_selectedVoice!);
    }
    await _backend.speak(_paragraphs[_activeParagraphIndex]);
  }

  void _flushListeningTime() {
    if (_segmentStartedAt == null) return;
    final secs = DateTime.now().difference(_segmentStartedAt!).inSeconds;
    _segmentStartedAt = null;
    if (secs > 0) onSecondsListened?.call(secs);
  }

  void _handleParagraphComplete() {
    _flushListeningTime();
    if (!_isPlaying || _isPaused) return;
    if (_activeParagraphIndex + 1 < _paragraphs.length) {
      _activeParagraphIndex++;
      unawaited(_speakCurrent());
    } else {
      _isPlaying = false;
      onMediaNotificationUpdate?.call(_metadata, false);
      notifyListeners();
      _onChapterFinished?.call();
    }
  }

  Future<void> pause() async {
    if (!_isPlaying) return;
    _flushListeningTime();
    _isPaused = true;
    _isPlaying = false;
    await _backend.stop();
    onMediaNotificationUpdate?.call(_metadata, false);
    notifyListeners();
  }

  Future<void> resume() async {
    if (!_isPaused || _paragraphs.isEmpty) return;
    _isPaused = false;
    _isPlaying = true;
    await _speakCurrent();
  }

  Future<void> skipNext() async {
    if (_paragraphs.isEmpty) return;
    _flushListeningTime();
    if (_activeParagraphIndex + 1 < _paragraphs.length) {
      _activeParagraphIndex++;
      _isPlaying = true;
      _isPaused = false;
      await _speakCurrent();
    } else {
      _onChapterFinished?.call();
    }
  }

  Future<void> skipPrevious() async {
    if (_paragraphs.isEmpty) return;
    _flushListeningTime();
    _activeParagraphIndex = (_activeParagraphIndex - 1).clamp(0, _paragraphs.length - 1);
    _isPlaying = true;
    _isPaused = false;
    await _speakCurrent();
  }

  Future<void> stop() async {
    _flushListeningTime();
    _isPlaying = false;
    _isPaused = false;
    _activeParagraphIndex = -1;
    await _backend.stop();
    onMediaNotificationUpdate?.call(null, false);
    notifyListeners();
  }

  @override
  void dispose() {
    _flushListeningTime();
    _backend.dispose();
    super.dispose();
  }
}
