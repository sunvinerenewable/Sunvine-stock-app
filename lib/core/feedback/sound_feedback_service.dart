import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:vibration/vibration.dart';

import 'package:sunvine_scanner/core/logging/app_logger.dart';

class SoundFeedbackService {
  static final SoundFeedbackService _instance = SoundFeedbackService._internal();
  factory SoundFeedbackService() => _instance;
  SoundFeedbackService._internal() {
    _initAudioContext();
  }

  final AudioPlayer _audioPlayer = AudioPlayer();

  void _initAudioContext() {
    try {
      AudioPlayer.global.setAudioContext(
        AudioContextConfig(
          focus: AudioContextConfigFocus.mixWithOthers,
          respectSilence: false,
        ).build(),
      );
    } catch (_) {
      // In headless unit test environments, native audio channels are unavailable.
    }
  }

  Future<void> playSuccessBeep() async {
    try {
      AppLogger.record(LogEvent.feedbackVibration, LogCategory.ui, LogOutcome.started);
      final hasVibrator = await Vibration.hasVibrator();
      if (hasVibrator == true) {
        await Vibration.vibrate(duration: 60);
      } else {
        await HapticFeedback.mediumImpact();
      }
      AppLogger.record(LogEvent.feedbackVibration, LogCategory.ui, LogOutcome.success);
      try {
        AppLogger.record(LogEvent.feedbackSound, LogCategory.ui, LogOutcome.started);
        await _audioPlayer.stop();
        await _audioPlayer.play(AssetSource('sounds/scan_success.wav'), volume: 1.0);
        AppLogger.record(LogEvent.feedbackSound, LogCategory.ui, LogOutcome.success);
      } catch (_) {
        AppLogger.record(LogEvent.feedbackSound, LogCategory.ui, LogOutcome.fallback, level: LogLevel.warning);
      }
    } catch (error) {
      AppLogger.record(LogEvent.feedbackVibration, LogCategory.ui, LogOutcome.failed, level: LogLevel.warning, error: error);
    }
  }

  Future<void> playErrorWarning() async {
    try {
      AppLogger.record(LogEvent.feedbackVibration, LogCategory.ui, LogOutcome.started);
      final hasVibrator = await Vibration.hasVibrator();
      if (hasVibrator == true) {
        await Vibration.vibrate(pattern: [0, 150, 80, 150]);
      } else {
        await HapticFeedback.heavyImpact();
      }
      AppLogger.record(LogEvent.feedbackVibration, LogCategory.ui, LogOutcome.success);
      try {
        AppLogger.record(LogEvent.feedbackSound, LogCategory.ui, LogOutcome.started);
        await _audioPlayer.stop();
        await _audioPlayer.play(AssetSource('sounds/scan_duplicate.wav'), volume: 1.0);
        AppLogger.record(LogEvent.feedbackSound, LogCategory.ui, LogOutcome.success);
      } catch (_) {
        AppLogger.record(LogEvent.feedbackSound, LogCategory.ui, LogOutcome.fallback, level: LogLevel.warning);
        SystemSound.play(SystemSoundType.alert);
      }
    } catch (error) {
      AppLogger.record(LogEvent.feedbackVibration, LogCategory.ui, LogOutcome.failed, level: LogLevel.warning, error: error);
    }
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
      } catch (_) {}
    } catch (_) {}
  }

  Future<void> playItemRemoved() async {
    try {
      HapticFeedback.lightImpact();
      try {
        await _audioPlayer.stop();
        await _audioPlayer.play(AssetSource('sounds/item_remove.wav'), volume: 0.85);
      } catch (_) {}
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
