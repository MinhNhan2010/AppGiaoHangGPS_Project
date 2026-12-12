import 'voice_input_bridge.dart';

class _StubVoiceInputHandle implements GhstVoiceInputHandle {
  @override
  bool get isSupported => false;

  @override
  bool get isListening => false;

  @override
  Future<bool> start({
    String locale = 'vi-VN',
    required void Function(String text, bool isFinal) onResult,
    required void Function(bool listening) onListeningChanged,
    required void Function(String error) onError,
  }) async {
    onListeningChanged(false);
    onError(
      'Thiết bị hiện tại chưa hỗ trợ nhận diện giọng nói trực tiếp. '
      'Hãy dùng trình duyệt Chrome hoặc Edge trên Web để đọc tiếng Việt.',
    );
    return false;
  }

  @override
  void stop() {}

  @override
  void dispose() {}
}

GhstVoiceInputHandle createPlatformVoiceInputHandle() =>
    _StubVoiceInputHandle();
