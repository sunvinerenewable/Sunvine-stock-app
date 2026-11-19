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
      if (hasVibrator == true) {
        Vibration.vibrate(duration: 60);
      }
      try {
        await _audioPlayer.stop();
        await _audioPlayer.play(AssetSource('sounds/scan_success.wav'), volume: 1.0);
      } catch (_) {
        SystemSound.play(SystemSoundType.click);
      }
    } catch (_) {}
  }

  Future<void> playErrorWarning() async {
    try {
      HapticFeedback.heavyImpact();
      final hasVibrator = await Vibration.hasVibrator();
      if (hasVibrator == true) {
        Vibration.vibrate(pattern: [0, 150, 80, 150]);
      }
      try {
        await _audioPlayer.stop();
        await _audioPlayer.play(AssetSource('sounds/scan_duplicate.wav'), volume: 1.0);
      } catch (_) {
        SystemSound.play(SystemSoundType.alert);
      }
    } catch (_) {}
  }

  Future<void> playBatchSaved() async {
    try {
      HapticFeedback.heavyImpact();
      final hasVibrator = await Vibration.hasVibrator();
      if (hasVibrator == true) {
        Vibration.vibrate(pattern: [0, 70, 40, 90, 40, 140]);
      }
      try {
        await _audioPlayer.stop();
        await _audioPlayer.play(AssetSource('sounds/batch_saved.wav'), volume: 1.0);
      } catch (_) {
        SystemSound.play(SystemSoundType.click);
      }
    } catch (_) {}
  }

  Future<void> playItemRemoved() async {
    try {
      HapticFeedback.lightImpact();
      try {
        await _audioPlayer.stop();
        await _audioPlayer.play(AssetSource('sounds/item_remove.wav'), volume: 0.85);
      } catch (_) {
        SystemSound.play(SystemSoundType.click);
      }
    } catch (_) {}
  }

  Future<void> playSaveError() async {
    try {
      HapticFeedback.heavyImpact();
      final hasVibrator = await Vibration.hasVibrator();
      if (hasVibrator == true) {
        Vibration.vibrate(pattern: [0, 180, 80, 200]);
      }
      try {
        await _audioPlayer.stop();
        await _audioPlayer.play(AssetSource('sounds/save_error.wav'), volume: 1.0);
      } catch (_) {
        SystemSound.play(SystemSoundType.alert);
      }
    } catch (_) {}
  }

  void dispose() {
    _audioPlayer.dispose();
  }
}
