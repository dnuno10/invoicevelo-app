import 'dart:convert';

// Reads stored rich text (a Quill Delta as JSON, or plain text) without
// depending on flutter_quill. Used by the PDF engine, which also compiles for
// the server. Must behave like the functions of the same name in
// app_rich_text_editor.dart (see test/rich_text_storage_test.dart).

/// Operaciones Delta normalizadas, equivalentes a
/// `richTextDocumentFromStorage(stored).toDelta().toJson()`.
List<Map<String, dynamic>> richTextOpsFromStorage(String? stored) {
  final raw = stored ?? '';
  final parsed = _tryParseStoredDelta(raw);
  final List<Map<String, dynamic>> source;
  if (parsed != null) {
    source = parsed;
  } else if (raw.trim().isEmpty) {
    source = const [];
  } else {
    source = [
      {'insert': raw.endsWith('\n') ? raw : '$raw\n'},
    ];
  }

  final ops = <Map<String, dynamic>>[];
  for (final op in source) {
    final insert = op['insert'];
    if (insert == null) continue; // retain/delete no aplican en un documento
    if (insert is String && insert.isEmpty) continue;
    final attributes = op['attributes'] is Map
        ? Map<String, dynamic>.from(op['attributes'] as Map)
        : null;
    final normalized = <String, dynamic>{
      'insert': insert,
      if (attributes != null && attributes.isNotEmpty) 'attributes': attributes,
    };
    // Quill merges consecutive text inserts that share attributes.
    if (ops.isNotEmpty &&
        insert is String &&
        ops.last['insert'] is String &&
        _sameAttributes(ops.last['attributes'], normalized['attributes'])) {
      ops.last['insert'] = '${ops.last['insert']}$insert';
      continue;
    }
    ops.add(normalized);
  }

  // A Quill document always ends with a newline.
  final endsWithNewline =
      ops.isNotEmpty &&
      ops.last['insert'] is String &&
      (ops.last['insert'] as String).endsWith('\n');
  if (!endsWithNewline) {
    if (ops.isNotEmpty &&
        ops.last['insert'] is String &&
        ops.last['attributes'] == null) {
      ops.last['insert'] = '${ops.last['insert']}\n';
    } else {
      ops.add(<String, dynamic>{'insert': '\n'});
    }
  }
  return ops;
}

/// Texto plano recortado, equivalente a `richTextPlainTextFromStorage`.
String richTextPlainTextFromStoragePure(String? stored) {
  final buffer = StringBuffer();
  for (final op in richTextOpsFromStorage(stored)) {
    final insert = op['insert'];
    // Quill represents embeds (images, etc.) as U+FFFC.
    buffer.write(insert is String ? insert : '￼');
  }
  return buffer.toString().trim();
}

bool _sameAttributes(Object? a, Object? b) {
  if (a == null && b == null) return true;
  if (a is! Map || b is! Map) return false;
  return jsonEncode(_sorted(a)) == jsonEncode(_sorted(b));
}

Map<String, dynamic> _sorted(Map map) {
  final keys = map.keys.map((k) => k.toString()).toList()..sort();
  return {for (final k in keys) k: map[k]};
}

List<Map<String, dynamic>>? _tryParseStoredDelta(String raw) {
  if (raw.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return null;
    return decoded
        .map<Map<String, dynamic>>(
          (item) => Map<String, dynamic>.from(item as Map),
        )
        .toList(growable: false);
  } catch (_) {
    return null;
  }
}
