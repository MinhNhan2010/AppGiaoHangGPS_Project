import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'voice_input_bridge.dart';

class _WebSpeechVoiceInputHandle implements GhstVoiceInputHandle {
  JSObject? _recognition;
  bool _listening = false;
  bool _disposed = false;

  JSFunction? _resolveConstructor() {
    try {
      final win = web.window as JSObject;
      final std = win.getProperty<JSAny?>('SpeechRecognition'.toJS);
      if (std != null && std.isA<JSFunction>()) {
        return std as JSFunction;
      }
      final webkit = win.getProperty<JSAny?>('webkitSpeechRecognition'.toJS);
      if (webkit != null && webkit.isA<JSFunction>()) {
        return webkit as JSFunction;
      }
    } catch (_) {}
    return null;
  }

  @override
  bool get isSupported => _resolveConstructor() != null;

  @override
  bool get isListening => _listening;

  String _mapSpeechError(String rawCode) {
    switch (rawCode) {
      case 'not-allowed':
      case 'service-not-allowed':
        return 'Trình duyệt chưa cấp quyền Micro. Vui lòng bật quyền Micro và thử lại.';
      case 'no-speech':
        return 'Không nghe thấy giọng nói. Hãy nói rõ gần micro rồi thử lại.';
      case 'audio-capture':
        return 'Không tìm thấy thiết bị Micro đang kết nối.';
      case 'network':
        return 'Kết nối mạng bị gián đoạn khi nhận diện giọng nói.';
      case 'aborted':
        return '';
      default:
        return 'Không thể nhận diện giọng nói ($rawCode).';
    }
  }

  @override
  Future<bool> start({
    String locale = 'vi-VN',
    required void Function(String text, bool isFinal) onResult,
    required void Function(bool listening) onListeningChanged,
    required void Function(String error) onError,
  }) async {
    if (_disposed) return false;
    final ctor = _resolveConstructor();
    if (ctor == null) {
      onListeningChanged(false);
      onError(
        'Trình duyệt này chưa hỗ trợ Web Speech API. '
        'Hãy mở bằng Chrome hoặc Edge để nhập văn bản bằng giọng nói.',
      );
      return false;
    }

    stop();

    try {
      final rec = ctor.callAsConstructor<JSObject>();
      rec.setProperty('lang'.toJS, locale.toJS);
      rec.setProperty('interimResults'.toJS, true.toJS);
      rec.setProperty('continuous'.toJS, false.toJS);
      rec.setProperty('maxAlternatives'.toJS, 1.toJS);

      rec.setProperty(
        'onstart'.toJS,
        ((JSAny? _) {
          if (_disposed) return;
          _listening = true;
          onListeningChanged(true);
        }).toJS,
      );

      rec.setProperty(
        'onend'.toJS,
        ((JSAny? _) {
          if (_disposed) return;
          _listening = false;
          _recognition = null;
          onListeningChanged(false);
        }).toJS,
      );

      rec.setProperty(
        'onerror'.toJS,
        ((JSAny? event) {
          if (_disposed) return;
          _listening = false;
          _recognition = null;
          onListeningChanged(false);
          var code = 'unknown';
          if (event != null && event.isA<JSObject>()) {
            final errProp = (event as JSObject).getProperty<JSAny?>(
              'error'.toJS,
            );
            if (errProp != null && errProp.isA<JSString>()) {
              code = (errProp as JSString).toDart;
            }
          }
          final friendly = _mapSpeechError(code);
          if (friendly.isNotEmpty) {
            onError(friendly);
          }
        }).toJS,
      );

      rec.setProperty(
        'onresult'.toJS,
        ((JSAny? event) {
          if (_disposed || event == null || !event.isA<JSObject>()) return;
          final resultsAny = (event as JSObject).getProperty<JSAny?>(
            'results'.toJS,
          );
          if (resultsAny == null || !resultsAny.isA<JSObject>()) return;
          final results = resultsAny as JSObject;
          final lenAny = results.getProperty<JSAny?>('length'.toJS);
          final length = (lenAny != null && lenAny.isA<JSNumber>())
              ? (lenAny as JSNumber).toDartInt
              : 0;
          if (length <= 0) return;

          final buffer = StringBuffer();
          var finalChunk = false;
          for (var i = 0; i < length; i++) {
            final itemAny = results.getProperty<JSAny?>('$i'.toJS);
            if (itemAny == null || !itemAny.isA<JSObject>()) continue;
            final resultObj = itemAny as JSObject;
            final isFinalAny = resultObj.getProperty<JSAny?>('isFinal'.toJS);
            if (isFinalAny != null && isFinalAny.isA<JSBoolean>()) {
              finalChunk = (isFinalAny as JSBoolean).toDart;
            }
            final altAny = resultObj.getProperty<JSAny?>('0'.toJS);
            if (altAny == null || !altAny.isA<JSObject>()) continue;
            final transcriptAny = (altAny as JSObject).getProperty<JSAny?>(
              'transcript'.toJS,
            );
            if (transcriptAny != null && transcriptAny.isA<JSString>()) {
              final piece = (transcriptAny as JSString).toDart;
              if (piece.isNotEmpty) {
                if (buffer.isNotEmpty) buffer.write(' ');
                buffer.write(piece.trim());
              }
            }
          }

          final combined = buffer.toString().trim();
          if (combined.isNotEmpty) {
            onResult(combined, finalChunk);
          }
        }).toJS,
      );

      _recognition = rec;
      rec.callMethod<JSAny?>('start'.toJS);
      _listening = true;
      onListeningChanged(true);
      return true;
    } catch (e) {
      _listening = false;
      _recognition = null;
      onListeningChanged(false);
      onError('Không khởi động được Micro: $e');
      return false;
    }
  }

  @override
  void stop() {
    final rec = _recognition;
    _recognition = null;
    final wasListening = _listening;
    _listening = false;
    if (rec != null && wasListening) {
      try {
        rec.callMethod<JSAny?>('stop'.toJS);
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final rec = _recognition;
    _recognition = null;
    _listening = false;
    if (rec != null) {
      try {
        rec.callMethod<JSAny?>('abort'.toJS);
      } catch (_) {}
    }
  }
}

GhstVoiceInputHandle createPlatformVoiceInputHandle() =>
    _WebSpeechVoiceInputHandle();
