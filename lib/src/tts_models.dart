class TtsVoiceInfo {
  const TtsVoiceInfo({
    required this.name,
    required this.locale,
    this.id,
  });

  final String name;
  final String locale;
  final String? id;

  String get displayLabel => locale.isEmpty ? name : '$name ($locale)';

  @override
  bool operator ==(Object other) =>
      other is TtsVoiceInfo && other.name == name && other.locale == locale;

  @override
  int get hashCode => Object.hash(name, locale);
}

class TtsMediaMetadata {
  const TtsMediaMetadata({
    required this.seriesTitle,
    required this.chapterTitle,
    this.coverUrl,
  });

  final String seriesTitle;
  final String chapterTitle;
  final String? coverUrl;
}

abstract interface class TtsPlatformBackend {
  Future<List<TtsVoiceInfo>> getVoices();
  Future<void> setVoice(TtsVoiceInfo voice);
  Future<void> setRate(double rate);
  Future<void> setPitch(double pitch);
  Future<void> speak(String text);
  Future<void> stop();
  void setCompletionHandler(void Function() onComplete);
  void dispose();
}
