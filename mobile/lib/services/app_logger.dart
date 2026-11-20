import 'dart:developer' as developer;
import 'package:flutter/foundation.dart';

/// Centralized In-App Logger that filters out all unnecessary noisy framework logs
/// and prints ONLY real errors in bright RED ANSI colors marked with `[IN APP ERROR]`.
class AppLogger {
  static const String _redBold = '\x1B[1;31m';
  static const String _red = '\x1B[31m';
  static const String _reset = '\x1B[0m';

  /// Call in main() to suppress all noisy non-error logs in the terminal
  static void initialize() {
    final originalDebugPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message == null) return;
      // Only permit logs that contain [IN APP ERROR] or fatal crash traces
      if (message.contains('[IN APP ERROR]') ||
          message.contains('EXCEPTION CAUGHT BY FLUTTER') ||
          message.contains('PostgrestException') ||
          message.contains('Fatal error')) {
        originalDebugPrint(message, wrapWidth: wrapWidth);
      }
    };
  }

  /// Log an in-app error or exception in RED
  static void logError(Object error, [StackTrace? stackTrace]) {
    final formatted = '$_redBold[IN APP ERROR] $error$_reset';
    debugPrint(formatted);
    if (stackTrace != null) {
      debugPrint('$_red$stackTrace$_reset');
    }
    developer.log(
      error.toString(),
      name: 'IN_APP_ERROR',
      level: 1000,
      stackTrace: stackTrace,
      error: error,
    );
  }

  /// Log an alert message, ONLY if it is an error
  static void logAlert(String message, {bool isError = true}) {
    if (isError) {
      debugPrint('$_redBold[IN APP ERROR] $message$_reset');
      developer.log(message, name: 'IN_APP_ERROR', level: 900);
    }
  }

  /// Informational log for debug/audit purposes
  static void logInfo(String message) {
    developer.log(message, name: 'APP_INFO');
  }
}
