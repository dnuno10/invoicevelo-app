import 'package:cotimax/features/cotizaciones/application/quote_pdf_engine.dart';
import 'package:cotimax/shared/models/domain_models.dart';
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Punto de entrada del PDF de cotizaciones dentro de la app.
///
/// Todo el diseño vive en [QuotePdfEngine] (Dart puro, compartido con el
/// servidor). Esta clase solo instala el cargador de la app (Supabase, Google
/// Fonts vía `printing`, imágenes de red y assets) y delega.
class CotizacionPdfService {
  static final QuotePdfAssets _appAssets = _AppQuotePdfAssets();

  static void _ensureAssets() {
    QuotePdfEngine.assets = _appAssets;
  }

  static void invalidateCompanyCache() {
    _ensureAssets();
    QuotePdfEngine.invalidateCompanyCache();
  }

  static void prewarmFonts([String preferredFamily = 'Arimo']) {
    _ensureAssets();
    QuotePdfEngine.prewarmFonts(preferredFamily);
  }

  static Future<void> prewarmDefaultAssets() {
    _ensureAssets();
    return QuotePdfEngine.prewarmDefaultAssets();
  }

  static Future<Uint8List> prewarmPreview(
    Cotizacion cotizacion, {
    EmpresaPerfil? empresaOverride,
    Map<String, dynamic>? disenoQuoteOverride,
    Cliente? clienteOverride,
    List<DetalleCotizacion>? detallesOverride,
  }) {
    _ensureAssets();
    return QuotePdfEngine.prewarmPreview(
      cotizacion,
      empresaOverride: empresaOverride,
      disenoQuoteOverride: disenoQuoteOverride,
      clienteOverride: clienteOverride,
      detallesOverride: detallesOverride,
    );
  }

  static Future<Uint8List> prewarmFull(
    Cotizacion cotizacion, {
    EmpresaPerfil? empresaOverride,
    Map<String, dynamic>? disenoQuoteOverride,
    Cliente? clienteOverride,
    List<DetalleCotizacion>? detallesOverride,
  }) {
    _ensureAssets();
    return QuotePdfEngine.prewarmFull(
      cotizacion,
      empresaOverride: empresaOverride,
      disenoQuoteOverride: disenoQuoteOverride,
      clienteOverride: clienteOverride,
      detallesOverride: detallesOverride,
    );
  }

  static Future<Uint8List> generate(
    Cotizacion cotizacion, {
    bool useCache = true,
    bool fastPreview = false,
    EmpresaPerfil? empresaOverride,
    Map<String, dynamic>? disenoQuoteOverride,
    Cliente? clienteOverride,
    List<DetalleCotizacion>? detallesOverride,
  }) {
    _ensureAssets();
    return QuotePdfEngine.generate(
      cotizacion,
      useCache: useCache,
      fastPreview: fastPreview,
      empresaOverride: empresaOverride,
      disenoQuoteOverride: disenoQuoteOverride,
      clienteOverride: clienteOverride,
      detallesOverride: detallesOverride,
    );
  }
}

/// Cargador de la app: mismas consultas y tiempos de espera que tenía el
/// servicio antes de separar el motor.
class _AppQuotePdfAssets implements QuotePdfAssets {
  static const Duration _googleFontsTimeout = Duration(milliseconds: 850);

  SupabaseClient get _client => Supabase.instance.client;

  @override
  Future<Map<String, dynamic>> loadEmpresaJson() async {
    final raw = await _client.rpc('get_empresa_actual');
    return (raw as Map).cast<String, dynamic>();
  }

  @override
  Future<QuotePdfSourceRows> loadQuoteSourceRows(Cotizacion cotizacion) async {
    dynamic clienteQuery = _client
        .from('clientes')
        .select()
        .eq('id', cotizacion.clienteId);
    if (cotizacion.empresaId.trim().isNotEmpty) {
      clienteQuery = clienteQuery.eq('empresa_id', cotizacion.empresaId);
    }
    final clienteFuture = clienteQuery.maybeSingle();
    final detalleFuture = _client.rpc(
      'list_cotizacion_detalles',
      params: {'p_cotizacion_id': cotizacion.id},
    );
    final parallelData = await Future.wait<dynamic>([
      clienteFuture,
      detalleFuture,
    ]);
    return QuotePdfSourceRows(
      cliente: parallelData[0] as Map<String, dynamic>?,
      detalles: parallelData[1] as List,
    );
  }

  @override
  Future<QuotePdfFonts> loadFonts(String family) {
    switch (family.toLowerCase()) {
      case 'montserrat':
        return _loadGoogleFontBundle(
          regular: PdfGoogleFonts.montserratRegular,
          bold: PdfGoogleFonts.montserratBold,
          italic: PdfGoogleFonts.montserratItalic,
          boldItalic: PdfGoogleFonts.montserratBoldItalic,
        );
      case 'lora':
        return _loadGoogleFontBundle(
          regular: PdfGoogleFonts.loraRegular,
          bold: PdfGoogleFonts.loraBold,
          italic: PdfGoogleFonts.loraItalic,
          boldItalic: PdfGoogleFonts.loraBoldItalic,
        );
      case 'poppins':
        return _loadGoogleFontBundle(
          regular: PdfGoogleFonts.poppinsRegular,
          bold: PdfGoogleFonts.poppinsBold,
          italic: PdfGoogleFonts.poppinsItalic,
          boldItalic: PdfGoogleFonts.poppinsBoldItalic,
        );
      case 'playfair display':
        return _loadGoogleFontBundle(
          regular: PdfGoogleFonts.playfairDisplayRegular,
          bold: PdfGoogleFonts.playfairDisplayBold,
          italic: PdfGoogleFonts.playfairDisplayItalic,
          boldItalic: PdfGoogleFonts.playfairDisplayBoldItalic,
        );
      case 'merriweather':
        return _loadGoogleFontBundle(
          regular: PdfGoogleFonts.merriweatherRegular,
          bold: PdfGoogleFonts.merriweatherBold,
          italic: PdfGoogleFonts.merriweatherItalic,
          boldItalic: PdfGoogleFonts.merriweatherBoldItalic,
        );
      case 'open sans':
        return _loadGoogleFontBundle(
          regular: PdfGoogleFonts.openSansRegular,
          bold: PdfGoogleFonts.openSansBold,
          italic: PdfGoogleFonts.openSansItalic,
          boldItalic: PdfGoogleFonts.openSansBoldItalic,
        );
      case 'arimo':
      default:
        return _loadGoogleFontBundle(
          regular: PdfGoogleFonts.arimoRegular,
          bold: PdfGoogleFonts.arimoBold,
          italic: PdfGoogleFonts.arimoItalic,
          boldItalic: PdfGoogleFonts.arimoBoldItalic,
        );
    }
  }

  Future<QuotePdfFonts> _loadGoogleFontBundle({
    required Future<pw.Font> Function() regular,
    required Future<pw.Font> Function() bold,
    required Future<pw.Font> Function() italic,
    required Future<pw.Font> Function() boldItalic,
  }) async {
    try {
      final loaded = await Future.wait<pw.Font>([
        regular(),
        bold(),
        italic(),
        boldItalic(),
      ]).timeout(_googleFontsTimeout);
      return QuotePdfFonts(
        base: loaded[0],
        bold: loaded[1],
        italic: loaded[2],
        boldItalic: loaded[3],
      );
    } catch (_) {
      return QuotePdfFonts.helvetica();
    }
  }

  @override
  Future<pw.ImageProvider?> loadImage(String url) => networkImage(url);

  @override
  Future<Uint8List?> loadAssetBytes(String path) async {
    final asset = await rootBundle.load(path);
    return asset.buffer.asUint8List();
  }
}
