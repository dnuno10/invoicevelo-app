// =============================================================================
// Cotimax · Motor de PDF compilado a JavaScript para la Edge Function.
//
// Compilar:  bash tool/pdf/build_pdf_js.sh
// Expone en globalThis:
//   cotimaxRenderQuotePdf(payloadJson: string, binaries: {
//     fonts: { regular, bold, italic, boldItalic }: Uint8Array,
//     images: { [url]: Uint8Array }
//   }) => Promise<Uint8Array>
//
// payloadJson = { cotizacion, cliente, detalles, empresa }  (filas de Supabase)
// Usa QuotePdfEngine, el MISMO código de diseño que la app.
// =============================================================================

import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:cotimax/features/cotizaciones/application/quote_pdf_engine.dart';
import 'package:cotimax/shared/enums/app_enums.dart';
import 'package:cotimax/shared/models/domain_models.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pdf/widgets.dart' as pw;

void main() {
  globalContext['cotimaxRenderQuotePdf'] = _render.toJS;
}

bool _dateSymbolsReady = false;

JSPromise<JSUint8Array> _render(JSString payloadJson, JSObject binaries) {
  return (() async {
    if (!_dateSymbolsReady) {
      await initializeDateFormatting();
      _dateSymbolsReady = true;
    }
    final payload = (jsonDecode(payloadJson.toDart) as Map)
        .cast<String, dynamic>();
    QuotePdfEngine.assets = _ServerAssets(payload, binaries);
    // Cada llamada es independiente: sin cachés compartidos entre empresas.
    QuotePdfEngine.invalidateCompanyCache();
    final cotizacion = _cotizacionFromRow(
      (payload['cotizacion'] as Map).cast<String, dynamic>(),
    );
    final bytes = await QuotePdfEngine.generate(cotizacion, useCache: false);
    return bytes.toJS;
  })().toJS;
}

class _ServerAssets implements QuotePdfAssets {
  _ServerAssets(this._payload, this._binaries);

  final Map<String, dynamic> _payload;
  final JSObject _binaries;

  @override
  Future<Map<String, dynamic>> loadEmpresaJson() async =>
      (_payload['empresa'] as Map).cast<String, dynamic>();

  @override
  Future<QuotePdfSourceRows> loadQuoteSourceRows(Cotizacion cotizacion) async {
    final cliente = _payload['cliente'];
    return QuotePdfSourceRows(
      cliente: cliente is Map ? cliente.cast<String, dynamic>() : null,
      detalles: (_payload['detalles'] as List?) ?? const [],
    );
  }

  @override
  Future<QuotePdfFonts> loadFonts(String family) async {
    final fonts = _binaries['fonts'] as JSObject?;
    if (fonts == null) return QuotePdfFonts.helvetica();
    pw.Font load(String key, pw.Font fallback) {
      final data = fonts[key] as JSUint8Array?;
      if (data == null) return fallback;
      return pw.Font.ttf(data.toDart.buffer.asByteData());
    }

    return QuotePdfFonts(
      base: load('regular', pw.Font.helvetica()),
      bold: load('bold', pw.Font.helveticaBold()),
      italic: load('italic', pw.Font.helveticaOblique()),
      boldItalic: load('boldItalic', pw.Font.helveticaBoldOblique()),
    );
  }

  @override
  Future<pw.ImageProvider?> loadImage(String url) async {
    final images = _binaries['images'] as JSObject?;
    final data = images?[url.trim()] as JSUint8Array?;
    if (data == null) return null;
    try {
      return pw.MemoryImage(data.toDart);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Uint8List?> loadAssetBytes(String path) async => null;
}

// --- Misma conversión que _cotizacionFromRow en app_repositories.dart --------

Cotizacion _cotizacionFromRow(Map<String, dynamic> row) {
  return Cotizacion(
    id: row['id'] as String,
    folio: (row['folio'] ?? '') as String,
    clienteId: (row['cliente_id'] ?? '').toString(),
    fechaEmision: _dateTimeFrom(row['fecha_emision']),
    fechaVencimiento: _dateTimeFrom(row['fecha_vencimiento']),
    impuestoPorcentaje: _doubleFrom(row['impuesto_porcentaje']),
    retIsr: row['ret_isr'] == true,
    subtotal: _doubleFrom(row['subtotal']),
    descuentoTotal: _doubleFrom(row['descuento_total']),
    impuestoTotal: _doubleFrom(row['impuesto_total']),
    total: _doubleFrom(row['total']),
    notas: (row['notas'] ?? '') as String,
    notasPrivadas: (row['notas_privadas'] ?? '') as String,
    terminos: (row['terminos'] ?? '') as String,
    piePagina: (row['pie_pagina'] ?? '') as String,
    estatus: QuoteStatus.values.firstWhere(
      (status) => status.name == row['estatus']?.toString(),
      orElse: () => QuoteStatus.borrador,
    ),
    usuarioId: (row['usuario_id'] ?? '').toString(),
    empresaId: (row['empresa_id'] ?? '').toString(),
    createdAt: _dateTimeFrom(row['created_at']),
    updatedAt: _dateTimeFrom(row['updated_at']),
    pagadoTotal: _doubleFrom(row['pagado_total']),
    saldoTotal: _doubleFrom(row['saldo_total']),
  );
}

DateTime _dateTimeFrom(Object? value) {
  if (value is DateTime) return value;
  return DateTime.tryParse(value?.toString() ?? '') ?? DateTime(2026);
}

double _doubleFrom(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}
