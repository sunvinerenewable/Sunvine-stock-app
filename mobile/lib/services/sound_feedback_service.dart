import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:vibration/vibration.dart';

class SoundFeedbackService {
  static final SoundFeedbackService _instance = SoundFeedbackService._internal();
  factory SoundFeedbackService() => _instance;
  SoundFeedbackService._internal();

  final AudioPlayer _audioPlayer = AudioPlayer();

  Future<void> playSuccessBeep() async {
    try {
      HapticFeedback.mediumImpact();
      final hasVibrator = await Vibration.hasVibrator();
      if (hasVibrator ?? false) {
        Vibration.vibrate(duration: 60);
      }
      // Audio cue (synthesized alert or source)
      SystemSound.play(SystemSoundType.click);
    } catch (_) {}
  }

  Future<void> playErrorWarning() async {
    try {
      HapticFeedback.heavyImpact();
      final hasVibrator = await Vibration.hasVibrator();
      if (hasVibrator ?? false) {
        Vibration.vibrate(pattern: [0, 150, 80, 150]);
      }
      SystemSound.play(SystemSoundType.alert);
    } catch (_) {}
  }

  void dispose() {
    _audioPlayer.dispose();
  }
}
