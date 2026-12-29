import 'package:flutter_tts/flutter_tts.dart';

/// Arabic Voice Coach using flutter_tts for rest-timer alerts.
/// Configured so it mixes with / does not permanently stop background music.
class VoiceCoachService {
  VoiceCoachService._();
  static final VoiceCoachService instance = VoiceCoachService._();

  final FlutterTts _tts = FlutterTts();
  bool _initialized = false;

  Future<void> _ensureInit() async {
    if (_initialized) return;
    try {
      await _tts.setLanguage('ar-SA');
    } catch (_) {
      try {
        await _tts.setLanguage('ar');
      } catch (_) {}
    }
    try {
      await _tts.setSpeechRate(0.5);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      await _tts.setQueueMode(1); // flush=0, add=1
    } catch (_) {}
    _initialized = true;
  }

  Future<void> speakRestFinished() async {
    try {
      await _ensureInit();
      await _tts.speak('انتهت الراحة، ابدأ التمرين التالي');
    } catch (_) {}
  }

  Future<void> speak(String text) async {
    try {
      await _ensureInit();
      await _tts.speak(text);
    } catch (_) {}
  }

  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
