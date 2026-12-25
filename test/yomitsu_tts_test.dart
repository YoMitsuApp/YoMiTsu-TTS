import 'package:flutter_test/flutter_test.dart';
import 'package:yomitsu_tts/yomitsu_tts.dart';

class _FakeBackend implements TtsPlatformBackend {
  final List<String> spoken = [];
  void Function()? _complete;

  @override
  void setCompletionHandler(void Function() onComplete) => _complete = onComplete;

  @override
  Future<List<TtsVoiceInfo>> getVoices() async => const [
        TtsVoiceInfo(name: 'en-US-Neural', locale: 'en-US'),
        TtsVoiceInfo(name: 'ja-JP-Nanami', locale: 'ja-JP'),
      ];

  @override
  Future<void> setVoice(TtsVoiceInfo voice) async {}

  @override
  Future<void> setRate(double rate) async {}

  @override
  Future<void> setPitch(double pitch) async {}

  @override
  Future<void> speak(String text) async => spoken.add(text);

  @override
  Future<void> stop() async {}

  void finish() => _complete?.call();

  @override
  void dispose() {}
}

void main() {
  test('enumerates voices, advances paragraphs, and triggers seamless chapter callback', () async {
    final backend = _FakeBackend();
    var chapterFinished = false;
    final ctrl = YoMiTsuTtsController(backend: backend);

    await ctrl.loadVoices();
    expect(ctrl.voices.length, 2);

    await ctrl.playParagraphs(
      const ['Para 1', 'Para 2'],
      metadata: const TtsMediaMetadata(seriesTitle: 'Test Novel', chapterTitle: 'Ch 1'),
      onChapterFinished: () => chapterFinished = true,
    );
    expect(ctrl.activeParagraphIndex, 0);
    expect(backend.spoken, ['Para 1']);

    backend.finish();
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.activeParagraphIndex, 1);
    expect(backend.spoken, ['Para 1', 'Para 2']);

    backend.finish();
    expect(chapterFinished, isTrue);
    expect(ctrl.isPlaying, isFalse);
  });
}
