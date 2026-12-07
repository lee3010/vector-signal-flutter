import 'dart:ui';

import 'package:flutter/foundation.dart';

/// Records uncaught Flutter and platform errors as `$error` events while
/// keeping whatever handlers were installed before (e.g. Firebase Crashlytics):
/// the previous handler is always called and its result returned.
///
/// [onError] gets the error's type, its message and the top of its stack
/// trace (see [topFrames]); the stack is null when there is none.
class ErrorCapture {
  final void Function(String type, String message, String? stack) onError;

  FlutterExceptionHandler? _previousFlutter;
  ErrorCallback? _previousPlatform;
  bool _installed = false;

  ErrorCapture(this.onError);

  static const int maxMessageLength = 300;
  static const int maxFrames = 6;
  static const int maxStackLength = 500;

  /// The first [maxFrames] frames of [stack], one per line, as
  /// `Class.method (package:app/file.dart:12)`. Async gaps, frames from the
  /// Dart SDK and from Flutter itself are skipped, so the app's own code shows
  /// first. Only code locations are kept: never values.
  static String? topFrames(StackTrace? stack) {
    if (stack == null) return null;
    final frame = RegExp(r'^#\d+\s+(.+?) \((.+?)(?::(\d+))?(?::\d+)?\)$');
    final lines = <String>[];
    for (final raw in stack.toString().split('\n')) {
      final match = frame.firstMatch(raw.trim());
      if (match == null) continue;
      final location = match.group(2)!;
      if (location.startsWith('dart:') ||
          location.startsWith('package:flutter/')) {
        continue;
      }
      final line = match.group(3);
      lines.add('${match.group(1)} ($location${line == null ? '' : ':$line'})');
      if (lines.length == maxFrames) break;
    }
    if (lines.isEmpty) return null;
    final text = lines.join('\n');
    return text.length > maxStackLength
        ? text.substring(0, maxStackLength)
        : text;
  }

  void install() {
    if (_installed) return;
    _installed = true;

    _previousFlutter = FlutterError.onError;
    FlutterError.onError = (details) {
      _record(details.exception, details.stack);
      final previous = _previousFlutter;
      if (previous != null) {
        previous(details);
      } else {
        FlutterError.presentError(details);
      }
    };

    _previousPlatform = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      _record(error, stack);
      return _previousPlatform?.call(error, stack) ?? false;
    };
  }

  /// Puts the previous handlers back.
  void uninstall() {
    if (!_installed) return;
    FlutterError.onError = _previousFlutter;
    PlatformDispatcher.instance.onError = _previousPlatform;
    _installed = false;
  }

  void _record(Object error, StackTrace? stack) {
    try {
      var message = error.toString();
      if (message.length > maxMessageLength) {
        message = message.substring(0, maxMessageLength);
      }
      onError(error.runtimeType.toString(), message, topFrames(stack));
    } catch (_) {
      // Never let error reporting cause another error.
    }
  }
}
