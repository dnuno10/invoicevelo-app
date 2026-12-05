import 'package:invoicevelo/core/services/data_backend.dart';
import 'package:invoicevelo/core/services/supabase_repositories.dart';
import 'package:invoicevelo/features/estimates/application/document_pdf_engine.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:invoicevelo/core/data/local_database.dart';

/// Entry point for estimate and invoice PDFs inside the app.
///
/// All layout lives in [DocumentPdfEngine] (pure Dart). This class installs
/// the app loader (local data, Google Fonts via `printing`, network/data-URL
/// images and bundled assets) and delegates.
class EstimatePdfService {
  static final DocumentPdfAssets _appAssets = _AppDocumentPdfAssets();

  static void _ensureAssets() {
    DocumentPdfEngine.assets = _appAssets;
  }

  static void invalidateCompanyCache() {
    _ensureAssets();
    DocumentPdfEngine.invalidateCompanyCache();
  }

  static void prewarmFonts([String preferredFamily = 'Arimo']) {
    _ensureAssets();
    DocumentPdfEngine.prewarmFonts(preferredFamily);
  }

  static Future<void> prewarmDefaultAssets() {
    _ensureAssets();
    return DocumentPdfEngine.prewarmDefaultAssets();
  }

  static Future<Uint8List> prewarmPreview(
    SalesDocument estimate, {
    CompanyProfile? companyOverride,
    Map<String, dynamic>? documentDesignOverride,
    Customer? customerOverride,
    List<DocumentLine>? detailsOverride,
  }) {
    _ensureAssets();
    return DocumentPdfEngine.prewarmPreview(
      estimate,
      companyOverride: companyOverride,
      documentDesignOverride: documentDesignOverride,
      customerOverride: customerOverride,
      detailsOverride: detailsOverride,
    );
  }

  static Future<Uint8List> prewarmFull(
    SalesDocument estimate, {
    CompanyProfile? companyOverride,
    Map<String, dynamic>? documentDesignOverride,
    Customer? customerOverride,
    List<DocumentLine>? detailsOverride,
  }) {
    _ensureAssets();
    return DocumentPdfEngine.prewarmFull(
      estimate,
      companyOverride: companyOverride,
      documentDesignOverride: documentDesignOverride,
      customerOverride: customerOverride,
      detailsOverride: detailsOverride,
    );
  }

  static Future<Uint8List> generate(
    SalesDocument estimate, {
    bool useCache = true,
    bool fastPreview = false,
    CompanyProfile? companyOverride,
    Map<String, dynamic>? documentDesignOverride,
    Customer? customerOverride,
    List<DocumentLine>? detailsOverride,
  }) {
    _ensureAssets();
    return DocumentPdfEngine.generate(
      estimate,
      useCache: useCache,
      fastPreview: fastPreview,
      companyOverride: companyOverride,
      documentDesignOverride: documentDesignOverride,
      customerOverride: customerOverride,
      detailsOverride: detailsOverride,
    );
  }
}

/// App loader backed by the local data store.
class _AppDocumentPdfAssets implements DocumentPdfAssets {
  static const Duration _googleFontsTimeout = Duration(milliseconds: 850);

  LocalDatabase get _db => LocalDatabase.instance;

  @override
  Future<CompanyProfile> loadCompany() async {
    if (DataBackend.usesSupabase) return SupabasePdfSources.company();
    final json = _db.company;
    if (json == null) throw StateError('No company has been set up yet.');
    return CompanyProfile.fromJson(json);
  }

  @override
  Future<DocumentPdfSource> loadDocumentSource(SalesDocument document) async {
    if (DataBackend.usesSupabase) {
      final customer = await SupabasePdfSources.customer(document.customerId);
      final lines = await SupabasePdfSources.lines(document.id);
      return DocumentPdfSource(
        customer: customer,
        lines: lines ?? document.lines,
      );
    }
    final customerRow = _db.find('customers', document.customerId);
    final stored = _db.find('documents', document.id);
    final lines = stored == null
        ? document.lines
        : SalesDocument.fromJson(stored).lines;
    return DocumentPdfSource(
      customer: customerRow == null ? null : Customer.fromJson(customerRow),
      lines: lines,
    );
  }

  @override
  Future<DocumentPdfFonts> loadFonts(String family) {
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

  Future<DocumentPdfFonts> _loadGoogleFontBundle({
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
      return DocumentPdfFonts(
        base: loaded[0],
        bold: loaded[1],
        italic: loaded[2],
        boldItalic: loaded[3],
      );
    } catch (_) {
      return DocumentPdfFonts.helvetica();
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
