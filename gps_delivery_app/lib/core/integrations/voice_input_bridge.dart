import 'package:flutter/foundation.dart';

import 'voice_input_bridge_stub.dart'
    if (dart.library.js_interop) 'voice_input_bridge_web.dart'
    as impl;

/// Platform-agnostic interface for browser / native speech-to-text dictation.
abstract class GhstVoiceInputHandle {
  bool get isSupported;
  bool get isListening;

  /// Optional test hook allowing deterministic voice dictation tests on VM.
  @visibleForTesting
  static GhstVoiceInputHandle Function()? debugFactoryOverride;

  Future<bool> start({
    String locale = 'vi-VN',
    required void Function(String text, bool isFinal) onResult,
    required void Function(bool listening) onListeningChanged,
    required void Function(String error) onError,
  });

  void stop();

  void dispose();
}

/// Creates a [GhstVoiceInputHandle] for the active platform (Web Speech API on Web).
GhstVoiceInputHandle createGhstVoiceInputHandle() {
  final override = GhstVoiceInputHandle.debugFactoryOverride;
  if (override != null) {
    return override();
  }
  return impl.createPlatformVoiceInputHandle();
}
