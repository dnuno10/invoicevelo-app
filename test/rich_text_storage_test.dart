import 'dart:convert';

import 'package:cotimax/shared/utils/rich_text_storage.dart';
import 'package:cotimax/shared/widgets/cotimax_rich_text_editor.dart';
import 'package:flutter_test/flutter_test.dart';

/// El motor de PDF usa la versión pura; debe ser idéntica a la de Quill.
void main() {
  final samples = <String, String>{
    'vacío': '',
    'espacios': '   ',
    'texto plano': 'Precios más IVA. Anticipo 50%.',
    'texto plano multilínea': 'Línea 1\nLínea 2\n\nLínea 4',
    'texto plano con salto final': 'Hola\n',
    'delta simple': jsonEncode([
      {'insert': 'Gracias por su preferencia\n'},
    ]),
    'delta con formato': jsonEncode([
      {'insert': 'Términos', 'attributes': {'bold': true}},
      {'insert': '\n', 'attributes': {'header': 2}},
      {'insert': 'Pago a '},
      {'insert': '30 días', 'attributes': {'italic': true, 'color': '#e60000'}},
      {'insert': '.\n'},
      {'insert': 'Uno'},
      {'insert': '\n', 'attributes': {'list': 'bullet'}},
      {'insert': 'Dos'},
      {'insert': '\n', 'attributes': {'list': 'bullet'}},
      {'insert': 'Centrado', 'attributes': {'size': 'large'}},
      {'insert': '\n', 'attributes': {'align': 'center'}},
    ]),
    'inserciones consecutivas iguales': jsonEncode([
      {'insert': 'Hola '},
      {'insert': 'mundo'},
      {'insert': '\n'},
      {'insert': 'A', 'attributes': {'bold': true}},
      {'insert': 'B', 'attributes': {'bold': true}},
      {'insert': '\n'},
    ]),
    'json que no es delta': '{"hola": 1}',
  };

  test('delta sin salto final (Quill lo rechaza; la versión pura lo tolera)', () {
    final stored = jsonEncode([
      {'insert': 'Sin salto'},
    ]);
    expect(richTextOpsFromStorage(stored), [
      {'insert': 'Sin salto\n'},
    ]);
    expect(richTextPlainTextFromStoragePure(stored), 'Sin salto');
  });

  samples.forEach((name, stored) {
    test('ops idénticas: $name', () {
      expect(richTextOpsFromStorage(stored), richTextDeltaOpsFromStorage(stored));
    });
    test('texto plano idéntico: $name', () {
      expect(
        richTextPlainTextFromStoragePure(stored),
        richTextPlainTextFromStorage(stored),
      );
    });
  });
}
