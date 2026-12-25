import 'dart:typed_data';
import 'ocr_helper_stub.dart'
    if (dart.library.html) 'ocr_helper_web.dart'
    if (dart.library.io) 'ocr_helper_mobile.dart';

/// Extracts printed/written text from an image across Web (Tesseract.js) and
/// Android/iOS (Google ML Kit).
Future<String> extractTextFromImageBytes(
  Uint8List bytes, {
  String mimeType = 'image/jpeg',
}) =>
    extractTextFromBytesImpl(bytes, mimeType: mimeType);
