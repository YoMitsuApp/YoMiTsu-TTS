# YoMiTsu-TTS

Cross-platform device Text-to-Speech package for **YoMiTsu** (`YoMitsuApp/YoMiTsu`).

## Features
- Native `flutter_tts` wrapper across **Android, iOS, macOS, and Windows**
- Real **Linux** `espeak-ng` / `spd-say` (speech-dispatcher) fallback backend
- Enumerates all installed system voices (`getVoices`) with language & voice picker
- Speech rate & pitch controls
- Active paragraph highlighting + auto-advance across seamless chapters (`onChapterFinished`)
- Lock-screen / media notification hook (`onMediaNotificationUpdate`) + listening-time telemetry (`onSecondsListened`)

## License
MIT
