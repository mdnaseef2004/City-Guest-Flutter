// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use

import 'dart:async';
import 'dart:html' as html;

html.AudioElement? _sharedAudio;
bool _audioUnlocked = false;
bool _webSpeakingCancelled = false;

const String _silentWavDataUri =
    'data:audio/wav;base64,UklGRigAAABXQVZFZm10IBIAAAABAAEARKwAAIhYAQACABAAAABkYXRhAgAAAAEA';

html.AudioElement _getAudio() {
  return _sharedAudio ??= html.AudioElement();
}

/// Must be called synchronously inside user gestures (mic tap, send tap, Enter key,
/// chip tap, or text field tap) so Chrome/Edge/Safari allow async audio replies
/// after waiting on Supabase queries.
void unlockWebAudioAndSpeech() {
  try {
    final synth = html.window.speechSynthesis;
    if (synth != null) {
      synth.getVoices();
      if (synth.paused == true) {
        synth.resume();
      }
    }
  } catch (_) {}

  if (!_audioUnlocked) {
    try {
      final audio = _getAudio();
      audio.muted = true;
      audio.src = _silentWavDataUri;
      final fut = audio.play();
      fut.then((_) {
        _audioUnlocked = true;
        audio.pause();
        audio.muted = false;
      }).catchError((_) {
        audio.muted = false;
      });
    } catch (_) {}
  }
}

void stopOnWeb() {
  _webSpeakingCancelled = true;
  try {
    final synth = html.window.speechSynthesis;
    if (synth != null && (synth.speaking == true || synth.pending == true)) {
      synth.cancel();
    }
  } catch (_) {}
  try {
    final audio = _sharedAudio;
    if (audio != null && !audio.paused) {
      audio.pause();
    }
  } catch (_) {}
}

List<String> _chunkText(String text, int maxLen) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.length <= maxLen) return [clean];
  final chunks = <String>[];
  final parts = clean.split(RegExp(r'(?<=[.!?,\n])\s+'));
  var current = StringBuffer();
  for (final p in parts) {
    if (current.length + p.length + 1 > maxLen && current.isNotEmpty) {
      chunks.add(current.toString().trim());
      current = StringBuffer();
    }
    if (p.length > maxLen) {
      if (current.isNotEmpty) {
        chunks.add(current.toString().trim());
        current = StringBuffer();
      }
      for (int i = 0; i < p.length; i += maxLen) {
        final end = (i + maxLen < p.length) ? i + maxLen : p.length;
        chunks.add(p.substring(i, end).trim());
      }
    } else {
      if (current.isNotEmpty) current.write(' ');
      current.write(p);
    }
  }
  if (current.isNotEmpty) {
    chunks.add(current.toString().trim());
  }
  return chunks.where((c) => c.isNotEmpty).toList();
}

Future<bool> _playCloudTtsChunks(
  String text, {
  required String langCode,
  required void Function(bool speaking) onSpeakingChanged,
}) async {
  try {
    onSpeakingChanged(true);
    final chunks = _chunkText(text, 165);
    final audio = _getAudio();
    audio.muted = false;

    for (final chunk in chunks) {
      if (_webSpeakingCancelled) break;
      final urls = [
        'https://translate.googleapis.com/translate_tts?ie=UTF-8&tl=$langCode&client=gtx&q=${Uri.encodeComponent(chunk)}',
        'https://translate.google.com/translate_tts?ie=UTF-8&tl=$langCode&client=tw-ob&q=${Uri.encodeComponent(chunk)}',
      ];

      bool playedChunk = false;
      for (final url in urls) {
        if (_webSpeakingCancelled || playedChunk) break;
        final c = Completer<bool>();
        final subEnd = audio.onEnded.listen((_) {
          if (!c.isCompleted) c.complete(true);
        });
        final subErr = audio.onError.listen((_) {
          if (!c.isCompleted) c.complete(false);
        });
        try {
          audio.src = url;
          await audio.play();
          playedChunk = await c.future.timeout(
            const Duration(seconds: 15),
            onTimeout: () => true,
          );
        } catch (_) {
          playedChunk = false;
        } finally {
          await subEnd.cancel();
          await subErr.cancel();
        }
      }
      if (!playedChunk && !_webSpeakingCancelled) {
        onSpeakingChanged(false);
        return false;
      }
    }
    onSpeakingChanged(false);
    return true;
  } catch (_) {
    onSpeakingChanged(false);
    return false;
  }
}

Future<bool> speakOnWeb(
  String text, {
  required bool isMalayalam,
  required void Function(bool speaking) onSpeakingChanged,
}) async {
  stopOnWeb();
  _webSpeakingCancelled = false;
  await Future<void>.delayed(const Duration(milliseconds: 50));
  if (_webSpeakingCancelled) return true;

  final synth = html.window.speechSynthesis;
  html.SpeechSynthesisVoice? matchedVoice;
  if (synth != null) {
    try {
      var voices = synth.getVoices();
      if (voices.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        voices = synth.getVoices();
      }
      for (final v in voices) {
        final lang = (v.lang ?? '').toLowerCase();
        if (isMalayalam) {
          if (lang.startsWith('ml')) {
            matchedVoice = v;
            break;
          }
        } else {
          if (lang == 'en-in' || lang.startsWith('en_in')) {
            matchedVoice = v;
            break;
          }
          matchedVoice ??= lang.startsWith('en') ? v : null;
        }
      }
    } catch (_) {}
  }

  // Prefer natural browser voice when available (English or Edge Malayalam voice)
  if (synth != null && (!isMalayalam || matchedVoice != null)) {
    final completer = Completer<bool>();
    try {
      onSpeakingChanged(true);
      final utterance = html.SpeechSynthesisUtterance(text);
      utterance.lang = isMalayalam ? 'ml-IN' : 'en-IN';
      if (matchedVoice != null) {
        utterance.voice = matchedVoice;
      }
      utterance.rate = 0.98;
      utterance.pitch = 1.0;
      utterance.volume = 1.0;

      late html.EventListener endListener;
      late html.EventListener errListener;
      endListener = (_) {
        utterance.removeEventListener('end', endListener);
        utterance.removeEventListener('error', errListener);
        onSpeakingChanged(false);
        if (!completer.isCompleted) completer.complete(true);
      };
      errListener = (_) {
        utterance.removeEventListener('end', endListener);
        utterance.removeEventListener('error', errListener);
        onSpeakingChanged(false);
        if (!completer.isCompleted) completer.complete(false);
      };
      utterance.addEventListener('end', endListener);
      utterance.addEventListener('error', errListener);

      if (synth.paused == true) {
        synth.resume();
      }
      synth.speak(utterance);

      final bool spoken = await completer.future.timeout(
        const Duration(seconds: 25),
        onTimeout: () {
          onSpeakingChanged(false);
          return true;
        },
      );
      if (spoken) return true;
    } catch (_) {
      onSpeakingChanged(false);
    }
  }

  // Reliable cloud audio fallback (handles Windows Chrome Malayalam & any failed SpeechSynthesis)
  if (!_webSpeakingCancelled) {
    return _playCloudTtsChunks(
      text,
      langCode: isMalayalam ? 'ml' : 'en',
      onSpeakingChanged: onSpeakingChanged,
    );
  }

  return false;
}
