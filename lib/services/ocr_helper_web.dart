// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use

import 'dart:async';
import 'dart:html' as html;
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

const String _tesseractCdnUrl =
    'https://cdn.jsdelivr.net/npm/tesseract.js@5/dist/tesseract.min.js';

Completer<void>? _loadCompleter;

bool _hasTesseract() => globalContext.has('Tesseract');

Future<void> _ensureTesseractLoaded() async {
  if (_hasTesseract()) return;
  if (_loadCompleter != null) {
    return _loadCompleter!.future;
  }

  final completer = Completer<void>();
  _loadCompleter = completer;

  try {
    final existing = html.document.querySelector('script[data-ocr="tesseract"]');
    if (existing != null) {
      for (int i = 0; i < 60; i++) {
        if (_hasTesseract()) {
          completer.complete();
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      if (!completer.isCompleted) {
        completer.completeError(Exception('Timed out loading OCR engine.'));
      }
      return completer.future;
    }

    final script = html.ScriptElement()
      ..src = _tesseractCdnUrl
      ..async = true
      ..setAttribute('data-ocr', 'tesseract');

    script.onLoad.listen((_) {
      if (!completer.isCompleted) completer.complete();
    });
    script.onError.listen((_) {
      _loadCompleter = null;
      if (!completer.isCompleted) {
        completer.completeError(
          Exception('Unable to load OCR library. Check your internet connection.'),
        );
      }
    });

    html.document.head?.append(script);
  } catch (e) {
    _loadCompleter = null;
    if (!completer.isCompleted) completer.completeError(e);
  }

  return completer.future.timeout(const Duration(seconds: 25));
}

Future<String> extractTextFromBytesImpl(
  Uint8List bytes, {
  String mimeType = 'image/jpeg',
}) async {
  await _ensureTesseractLoaded();

  final blob = html.Blob([bytes], mimeType);
  final objectUrl = html.Url.createObjectUrlFromBlob(blob);

  try {
    final tesseract = globalContext.getProperty<JSObject>('Tesseract'.toJS);
    final promise = tesseract.callMethod<JSPromise<JSObject>>(
      'recognize'.toJS,
      objectUrl.toJS,
      'eng'.toJS,
    );
    final result = await promise.toDart.timeout(const Duration(seconds: 45));
    final data = result.getProperty<JSObject>('data'.toJS);
    final text = data.getProperty<JSString?>('text'.toJS)?.toDart ?? '';
    return text.trim();
  } finally {
    html.Url.revokeObjectUrl(objectUrl);
  }
}
