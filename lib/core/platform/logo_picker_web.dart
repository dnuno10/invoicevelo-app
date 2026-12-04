// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use

import 'dart:async';
import 'dart:html' as html;

/// Lado mayor máximo del logo guardado. A su tamaño impreso en el PDF
/// equivale a más de 300 dpi; más grande solo vuelve lentos los PDF.
const int _maxLogoSide = 1200;

Future<String?> pickLogoDataUrl() async {
  final input = html.FileUploadInputElement()..accept = 'image/*';
  input.click();

  await input.onChange.first;
  final file = input.files?.first;
  if (file == null) return null;

  final reader = html.FileReader();
  final completer = Completer<String?>();

  reader.onError.first.then((_) {
    if (!completer.isCompleted) {
      completer.complete(null);
    }
  });

  reader.onLoad.first.then((_) {
    if (!completer.isCompleted) {
      completer.complete(reader.result as String?);
    }
  });

  reader.readAsDataUrl(file);
  final dataUrl = await completer.future;
  if (dataUrl == null) return null;
  return _downscaleIfNeeded(dataUrl);
}

/// Reduce el logo a [_maxLogoSide] conservando la transparencia (PNG).
/// Si no se puede procesar (p. ej. SVG), se devuelve tal cual.
Future<String> _downscaleIfNeeded(String dataUrl) async {
  if (dataUrl.startsWith('data:image/svg')) return dataUrl;
  try {
    final image = html.ImageElement(src: dataUrl);
    await image.onLoad.first.timeout(const Duration(seconds: 10));
    final width = image.naturalWidth;
    final height = image.naturalHeight;
    if (width <= 0 || height <= 0) return dataUrl;
    final longest = width > height ? width : height;
    if (longest <= _maxLogoSide) return dataUrl;

    final scale = _maxLogoSide / longest;
    final targetWidth = (width * scale).round();
    final targetHeight = (height * scale).round();
    final canvas = html.CanvasElement(width: targetWidth, height: targetHeight);
    final context = canvas.context2D
      ..imageSmoothingEnabled = true
      ..imageSmoothingQuality = 'high';
    context.drawImageScaled(image, 0, 0, targetWidth, targetHeight);
    return canvas.toDataUrl('image/png');
  } catch (_) {
    return dataUrl;
  }
}
