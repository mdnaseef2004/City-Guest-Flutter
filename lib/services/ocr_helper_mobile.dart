import 'dart:io';
import 'dart:typed_data';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

Future<String> extractTextFromBytesImpl(
  Uint8List bytes, {
  String mimeType = 'image/jpeg',
}) async {
  if (!Platform.isAndroid && !Platform.isIOS) {
    throw UnsupportedError(
      'Photo text recognition is supported on Android, iOS, and Web browsers.',
    );
  }

  final ext = mimeType.contains('png') ? 'png' : 'jpg';
  final tempFile = File(
    '${Directory.systemTemp.path}${Platform.pathSeparator}cg_ocr_${DateTime.now().microsecondsSinceEpoch}.$ext',
  );
  await tempFile.writeAsBytes(bytes, flush: true);

  final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    final inputImage = InputImage.fromFilePath(tempFile.path);
    final recognized = await recognizer.processImage(inputImage);
    return recognized.text.trim();
  } finally {
    await recognizer.close();
    if (await tempFile.exists()) {
      await tempFile.delete().catchError((_) => tempFile);
    }
  }
}
