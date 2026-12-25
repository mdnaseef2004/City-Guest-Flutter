import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'web_speech_helper.dart';

/// Handles bilingual (Malayalam `ml-IN` & English `en-IN`) speech recognition
/// and text-to-speech playback across Android, iOS, and Web.
class VoiceAgentService {
  static final VoiceAgentService _instance = VoiceAgentService._internal();
  factory VoiceAgentService() => _instance;
  VoiceAgentService._internal();

  final SpeechToText _speech = SpeechToText();
  final FlutterTts _tts = FlutterTts();

  bool _speechInitialized = false;
  bool _ttsInitialized = false;
  bool _isSpeaking = false;
  bool _hasMalayalamVoice = false;
  String _selectedLocale = 'ml-IN'; // Mic mode: ml-IN or en-IN

  final ValueNotifier<bool> speakingNotifier = ValueNotifier<bool>(false);

  String get selectedLocale => _selectedLocale;
  bool get isMalayalamMode => _selectedLocale.startsWith('ml');
  bool get isListening => _speech.isListening;
  bool get isSpeaking => _isSpeaking;
  bool get hasMalayalamVoice => _hasMalayalamVoice;

  void setLocale(String localeId) {
    _selectedLocale = localeId;
  }

  /// Must be called synchronously inside a user tap/click so Web browsers
  /// keep speechSynthesis and audio playback unlocked after async API queries.
  void unlockAudio() {
    if (kIsWeb) {
      unlockWebAudioAndSpeech();
    }
  }

  void _setSpeaking(bool value) {
    _isSpeaking = value;
    if (speakingNotifier.value != value) {
      speakingNotifier.value = value;
    }
  }

  Future<void> _ensureTtsInit() async {
    if (_ttsInitialized) return;
    _ttsInitialized = true;
    if (kIsWeb) return;

    try {
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      await _tts.setSpeechRate(0.48);
      await _tts.awaitSpeakCompletion(true);

      _tts.setStartHandler(() => _setSpeaking(true));
      _tts.setCompletionHandler(() => _setSpeaking(false));
      _tts.setCancelHandler(() => _setSpeaking(false));
      _tts.setErrorHandler((_) => _setSpeaking(false));

      final dynamic rawLangs = await _tts.getLanguages;
      if (rawLangs is List) {
        final langs = rawLangs.map((e) => e.toString().toLowerCase()).toList();
        _hasMalayalamVoice = langs.any((l) => l.startsWith('ml'));
      }
    } catch (_) {}
  }

  Future<bool> initSpeech({
    void Function(String status)? onStatus,
    void Function(String error)? onError,
  }) async {
    if (_speechInitialized) return _speech.isAvailable;
    try {
      final ok = await _speech.initialize(
        onStatus: (status) => onStatus?.call(status),
        onError: (err) => onError?.call(err.errorMsg),
      );
      _speechInitialized = ok;
      return ok;
    } catch (_) {
      return false;
    }
  }

  Future<bool> startListening({
    required void Function(String recognizedText, bool isFinal) onResult,
    void Function(String status)? onStatus,
    void Function(String error)? onError,
  }) async {
    unlockAudio();
    await stopSpeaking();

    final ok = await initSpeech(onStatus: onStatus, onError: onError);
    if (!ok) return false;

    String localeToUse = _selectedLocale;
    try {
      final locales = await _speech.locales();
      if (locales.isNotEmpty) {
        final targetPrefix = _selectedLocale.split('-').first.toLowerCase();
        final match = locales
            .where((l) => l.localeId.toLowerCase().startsWith(targetPrefix))
            .toList();
        if (match.isNotEmpty) {
          localeToUse = match.first.localeId;
        }
      }
    } catch (_) {}

    await _speech.listen(
      localeId: localeToUse,
      listenFor: const Duration(seconds: 25),
      pauseFor: const Duration(seconds: 2),
      listenOptions: SpeechListenOptions(
        partialResults: true,
        cancelOnError: true,
      ),
      onResult: (result) {
        onResult(result.recognizedWords, result.finalResult);
      },
    );
    return true;
  }

  Future<void> stopListening() async {
    try {
      if (_speech.isListening) {
        await _speech.stop();
        // Give Android/Web audio session a moment to release mic focus cleanly
        await Future<void>.delayed(const Duration(milliseconds: 180));
      }
    } catch (_) {}
  }

  Future<void> speak(String text, {bool? forceMalayalam}) async {
    final bool containsMalayalam = RegExp(r'[\u0D00-\u0D7F]').hasMatch(text);
    final bool useMl = forceMalayalam ?? (containsMalayalam || isMalayalamMode);
    final clean = _cleanForSpeech(text, useMl);
    if (clean.isEmpty) return;

    if (kIsWeb) {
      final ok = await speakOnWeb(
        clean,
        isMalayalam: useMl,
        onSpeakingChanged: _setSpeaking,
      );
      if (ok) return;
      // Fallback to flutter_tts web if needed
    }

    await _ensureTtsInit();
    if (_isSpeaking) {
      await stopSpeaking();
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }

    try {
      if (useMl) {
        await _selectNativeVoice('ml');
        await _tts.setLanguage('ml-IN');
      } else {
        await _selectNativeVoice('en');
        await _tts.setLanguage('en-IN');
      }
      _setSpeaking(true);
      await _tts.speak(clean);
    } catch (_) {
      try {
        await _tts.setLanguage('en-IN');
        await _tts.speak(_cleanForSpeech(text, false));
      } catch (_) {}
    } finally {
      _setSpeaking(false);
    }
  }

  Future<void> _selectNativeVoice(String langPrefix) async {
    try {
      final dynamic rawVoices = await _tts.getVoices;
      if (rawVoices is! List) return;
      Map<String, String>? fallback;
      for (final item in rawVoices) {
        if (item is! Map) continue;
        final name = item['name']?.toString() ?? '';
        final locale = item['locale']?.toString() ?? '';
        final low = locale.toLowerCase();
        if (low == '${langPrefix}_in' || low == '$langPrefix-in') {
          await _tts.setVoice({'name': name, 'locale': locale});
          return;
        }
        if (fallback == null && low.startsWith(langPrefix) && name.isNotEmpty) {
          fallback = {'name': name, 'locale': locale};
        }
      }
      if (fallback != null) {
        await _tts.setVoice(fallback);
      }
    } catch (_) {}
  }

  Future<void> stopSpeaking() async {
    _setSpeaking(false);
    if (kIsWeb) {
      stopOnWeb();
    }
    try {
      await _tts.stop();
    } catch (_) {}
  }

  String _cleanForSpeech(String text, bool useMalayalam) {
    return text
        .replaceAll('₹', useMalayalam ? 'രൂപ ' : 'Rupees ')
        .replaceAll('•', ', ')
        .replaceAll('\n', '. ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
