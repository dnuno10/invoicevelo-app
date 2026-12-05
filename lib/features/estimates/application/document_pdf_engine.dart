import 'package:invoicevelo/core/services/data_backend.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:invoicevelo/shared/utils/rich_text_storage.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:invoicevelo/core/data/local_database.dart';
import 'package:invoicevelo/core/plans/plan.dart';
import 'package:invoicevelo/core/services/app_repositories.dart';

// =============================================================================
// Estimate and invoice PDF engine (pure Dart, no Flutter).
//
// Holds ALL of the layout (corporate, industrial, minimal, featured,
// editorial and generic templates). It does not know where data or fonts
// come from: it asks [QuotePdfEngine.assets].
//   - In the app: QuotePdfEngine installs a loader backed by the local
//     repositories and the printing package.
// =============================================================================

/// Document fonts (regular, bold, italic, bold italic).
class DocumentPdfFonts {
  DocumentPdfFonts({
    required this.base,
    required this.bold,
    required this.italic,
    required this.boldItalic,
  });

  final pw.Font base;
  final pw.Font bold;
  final pw.Font italic;
  final pw.Font boldItalic;

  static DocumentPdfFonts helvetica() => DocumentPdfFonts(
    base: pw.Font.helvetica(),
    bold: pw.Font.helveticaBold(),
    italic: pw.Font.helveticaOblique(),
    boldItalic: pw.Font.helveticaBoldOblique(),
  );
}

/// Customer and line items of a document.
class DocumentPdfSource {
  DocumentPdfSource({required this.customer, required this.lines});

  /// null when the customer no longer exists.
  final Customer? customer;
  final List<DocumentLine> lines;
}

/// Data and file loader used by the engine.
abstract class DocumentPdfAssets {
  /// Current company profile (branding, design, localization).
  Future<CompanyProfile> loadCompany();

  /// Customer and line items of the document.
  Future<DocumentPdfSource> loadDocumentSource(SalesDocument document);

  /// Fonts for the family chosen in Document design
  /// (Arimo, Montserrat, Lora, Poppins, Playfair Display, Merriweather, Open Sans).
  Future<DocumentPdfFonts> loadFonts(String family);

  /// Remote or data-URL image (logo or product image). null if it fails.
  Future<pw.ImageProvider?> loadImage(String url);

  /// Bytes of a bundled asset. null if not available.
  Future<Uint8List?> loadAssetBytes(String path);
}

class DocumentPdfEngine {
  /// Cargador activo. Debe instalarse antes de generar.
  static DocumentPdfAssets? assets;

  static DocumentPdfAssets get _assets {
    final current = assets;
    if (current == null) {
      throw StateError('DocumentPdfEngine.assets is not configured.');
    }
    return current;
  }

  static const int _pdfLayoutVersion = 5;
  static Future<DocumentPdfFonts>? _fontsFuture;
  static String? _cachedFontFamily;
  static final Map<String, Uint8List> _pdfCache = <String, Uint8List>{};
  static final Map<String, Future<Uint8List>> _pdfInFlight =
      <String, Future<Uint8List>>{};
  static final Map<String, Future<pw.ImageProvider?>> _logoCache =
      <String, Future<pw.ImageProvider?>>{};
  static final Map<String, Future<pw.ImageProvider?>> _productImageCache =
      <String, Future<pw.ImageProvider?>>{};
  static final Map<String, _DocumentPdfSourceData> _estimateDataCache =
      <String, _DocumentPdfSourceData>{};
  static final Map<String, Future<_DocumentPdfSourceData>>
  _estimateDataInFlight = <String, Future<_DocumentPdfSourceData>>{};
  static CompanyProfile? _currentCompanyCache;
  static DateTime? _currentCompanyCacheAt;

  static void invalidateCompanyCache() {
    _currentCompanyCache = null;
    _currentCompanyCacheAt = null;
    _pdfCache.clear();
    _estimateDataCache.clear();
  }

  static void prewarmFonts([String preferredFamily = 'Arimo']) {
    unawaited(_loadFonts(preferredFamily));
  }

  static Future<void> prewarmDefaultAssets() async {
    try {
      final company = await _getCurrentCompanyCached();
      prewarmFonts(company.documentPrimaryFont);
      final logoUrl = company.logoUrl.trim();
      if (logoUrl.isNotEmpty) {
        unawaited(_loadLogoProvider(logoUrl));
      }
    } catch (_) {
      // Best effort only.
    }
  }

  static Future<Uint8List> prewarmPreview(
    SalesDocument estimate, {
    CompanyProfile? companyOverride,
    Map<String, dynamic>? documentDesignOverride,
    Customer? customerOverride,
    List<DocumentLine>? detailsOverride,
  }) {
    return generate(
      estimate,
      useCache: true,
      fastPreview: true,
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
    return generate(
      estimate,
      useCache: true,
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
  }) async {
    final companyBase = companyOverride ?? await _getCurrentCompanyCached();
    final storedDocumentDesignJson = _documentDesignFromCompany(companyBase);
    // Free plan: default template, colors and fonts, plus a watermark.
    final isPro = DataBackend.usesSupabase
        ? (PlanStatusCache.isPro ?? false)
        : PlanGuard.isPro(LocalDatabase.instance);
    final documentDesignJson = <String, dynamic>{
      ...storedDocumentDesignJson,
      ...?documentDesignOverride,
      if (!isPro) ...{
        'design_preset': PlanLimits.freeTemplate,
        'primary_font': PlanLimits.freeFont,
        'secondary_font': PlanLimits.freeFont,
      },
    };
    final primaryFont = (documentDesignJson['primary_font'] ?? 'Arimo')
        .toString();
    final fonts = fastPreview
        ? DocumentPdfFonts.helvetica()
        : await _loadFonts(primaryFont);
    final pdf = pw.Document(
      title: '${estimate.kind.label} ${estimate.number}',
      creator: 'InvoiceVelo',
      theme: pw.ThemeData.withFont(
        base: fonts.base,
        bold: fonts.bold,
        italic: fonts.italic,
        boldItalic: fonts.boldItalic,
      ),
    );
    final localization = companyBase.localization;
    final currencyCode = _normalizeCurrencyCode(localization.currency);
    final locale = _localeFromLanguageTag(localization.language);
    final intlLocale = locale.countryCode == null || locale.countryCode!.isEmpty
        ? locale.languageCode
        : '${locale.languageCode}_${locale.countryCode}';
    const isEnglish = true;
    final currency = NumberFormat.simpleCurrency(
      locale: intlLocale,
      name: currencyCode,
    );
    final dateFormat = DateFormat(
      localization.dateFormat.trim().isEmpty
          ? 'MM/dd/yyyy'
          : localization.dateFormat,
      intlLocale,
    );
    final company = companyBase.copyWith(
      selectedTheme: _normalizeThemePreset(
        (documentDesignJson['design_preset'] ?? companyBase.selectedTheme)
            .toString(),
      ),
      primaryColor: isPro ? null : PlanLimits.freePrimaryColor,
      secondaryColor: isPro ? null : PlanLimits.freeSecondaryColor,
      backgroundColor: isPro ? null : PlanLimits.freeBackgroundColor,
      neutralColor: isPro ? null : PlanLimits.freeNeutralColor,
      documentPrimaryFont: isPro ? null : PlanLimits.freeFont,
      documentSecondaryFont: isPro ? null : PlanLimits.freeFont,
    );
    final pdfTheme = _DocumentPdfTheme.fromCompany(company);
    final documentFontSize =
        (documentDesignJson['font_size'] as num?)?.toDouble() ?? 18;
    final logoSize =
        (documentDesignJson['logo_size_value'] as num?)?.toDouble() ?? 24;
    final logoSizeMode = (documentDesignJson['logo_size_mode'] ?? 'percent')
        .toString();
    final showPaidStamp =
        estimate.isInvoice && estimate.isPaid && company.documentShowPaidStamp;
    final embedAttachments =
        !fastPreview && documentDesignJson['embed_attachments'] == true;
    final showPageNumber =
        !fastPreview && documentDesignJson['show_page_number'] == true;
    final pageOrientation =
        (documentDesignJson['page_orientation'] ?? 'portrait').toString();
    final pageSize = (documentDesignJson['page_size'] ?? 'Letter').toString();
    final companyUpdated = companyOverride == null
        ? company.updatedAt.toIso8601String()
        : 'override-${companyOverride.updatedAt.microsecondsSinceEpoch}';
    final designSignature = _stableJsonSignature(documentDesignJson);
    final overrideSignature = companyOverride == null
        ? ''
        : [
            companyOverride.selectedTheme,
            companyOverride.primaryColor,
            companyOverride.secondaryColor,
            companyOverride.backgroundColor,
            companyOverride.neutralColor,
            companyOverride.documentPageSize,
            companyOverride.documentPageOrientation,
            companyOverride.documentFontSize,
            companyOverride.documentLogoSizeMode,
            companyOverride.documentLogoSizeValue,
            companyOverride.documentPrimaryFont,
            companyOverride.documentSecondaryFont,
          ].join('|');
    final effectiveTerms = _withPaymentInstructions(
      _effectiveEstimateRichText(estimate.terms, company.termsDefault),
      estimate,
      company,
    );
    final effectiveNotes = _effectiveEstimateRichText(
      estimate.notes,
      company.notesDefault,
    );
    final effectiveFooter = _effectiveEstimateRichText(
      estimate.footer,
      company.footerDefault,
    );
    final previewTerms = fastPreview ? '' : effectiveTerms;
    final previewNotes = fastPreview ? '' : effectiveNotes;
    final previewFooter = fastPreview ? '' : effectiveFooter;
    final contentSignature = _stableJsonSignature(<String, dynamic>{
      'notas': previewNotes,
      'terminos': previewTerms,
      'pie_pagina': previewFooter,
    });
    final hasSourceOverride =
        customerOverride != null && detailsOverride != null;
    final sourceOverrideSignature = hasSourceOverride
        ? _stableJsonSignature(<String, dynamic>{
            'cliente': <String, dynamic>{
              'nombre': customerOverride.name,
              'empresa': customerOverride.company,
              'rfc': customerOverride.taxId,
              'direccion': customerOverride.address,
              'telefono': customerOverride.phone,
              'correo': customerOverride.email,
            },
            'detalles': detailsOverride
                .map(
                  (item) => <String, dynamic>{
                    'concepto': item.concept,
                    'descripcion': item.description,
                    'precio': item.unitPrice,
                    'cantidad': item.quantity,
                    'taxable': item.taxable,
                    'importe': item.amount,
                  },
                )
                .toList(growable: false),
          })
        : '';
    final cacheKey = [
      _pdfLayoutVersion,
      isPro ? 'pro' : 'free',
      estimate.id,
      estimate.updatedAt.microsecondsSinceEpoch,
      estimate.total,
      estimate.paidTotal,
      estimate.balanceTotal,
      fastPreview ? 1 : 0,
      contentSignature,
      sourceOverrideSignature,
      companyUpdated,
      company.selectedTheme,
      documentFontSize,
      pageSize,
      pageOrientation,
      designSignature,
      overrideSignature,
    ].join('|');
    if (useCache) {
      final cached = _pdfCache[cacheKey];
      if (cached != null) return cached;
      final inFlight = _pdfInFlight[cacheKey];
      if (inFlight != null) return inFlight;
    }

    Completer<Uint8List>? inFlightCompleter;
    if (useCache) {
      inFlightCompleter = Completer<Uint8List>();
      _pdfInFlight[cacheKey] = inFlightCompleter.future;
    }

    try {
      final estimateSourceFuture = hasSourceOverride
          ? Future<_DocumentPdfSourceData>.value(
              _DocumentPdfSourceData(
                customer: customerOverride,
                details: detailsOverride,
              ),
            )
          : _loadEstimateSourceData(estimate, isEnglish, useCache: useCache);
      final logoFuture = fastPreview
          ? _loadLogoProviderFast(company.logoUrl)
          : _loadLogoProvider(company.logoUrl);
      final parallelData = await Future.wait<dynamic>([
        estimateSourceFuture,
        logoFuture,
      ]);
      final estimateSource = parallelData[0] as _DocumentPdfSourceData;
      final logoProvider = parallelData[1] as pw.ImageProvider?;
      final customer = estimateSource.customer;
      final details = fastPreview && estimateSource.details.length > 8
          ? estimateSource.details.take(8).toList(growable: false)
          : estimateSource.details;
      final productImagesById = await _loadProductImagesByProductId(
        details,
        fastPreview: fastPreview,
      );
      final documentEstimate = fastPreview
          ? _buildFastPreviewEstimate(estimate)
          : estimate;
      final themePreset = _normalizeThemePreset(company.selectedTheme);
      final isCorporateTemplate = themePreset == 'corporate';
      final isIndustrialTemplate = themePreset == 'industrial';
      final isMinimalTemplate = themePreset == 'minimal';
      final isFeaturedTemplate = themePreset == 'featured';
      final isEditorialTemplate = themePreset == 'editorial';

      final resolvedPageFormat = _resolvePageFormat(
        pageSize: pageSize,
        pageOrientation: pageOrientation,
      );
      final fontScale = _resolveFontScale(
        documentFontSize: documentFontSize,
        pageFormat: resolvedPageFormat,
      );
      final logoExtent = _resolveLogoExtent(
        logoSize: logoSize,
        logoSizeMode: logoSizeMode,
        pageFormat: resolvedPageFormat,
      );
      final pageMargin = _resolvePageMargin(resolvedPageFormat);

      pdf.addPage(
        pw.MultiPage(
          pageTheme: pw.PageTheme(
            pageFormat: resolvedPageFormat,
            margin: pw.EdgeInsets.all(pageMargin),
            buildBackground: (context) => pw.FullPage(
              ignoreMargins: true,
              child: pw.Container(color: pdfTheme.background),
            ),
            buildForeground: (context) {
              if (!showPaidStamp) {
                return pw.SizedBox.shrink();
              }
              return pw.FullPage(
                ignoreMargins: true,
                child: pw.Stack(
                  children: [
                    if (showPaidStamp)
                      pw.Center(
                        child: pw.Opacity(
                          opacity: 0.3,
                          child: _buildPaidWatermark(
                            pageFormat: resolvedPageFormat,
                            isEnglish: isEnglish,
                            background: pdfTheme.background,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
          footer: (showPageNumber || !isPro)
              ? (context) => pw.Row(
                  children: [
                    if (!isPro)
                      pw.Expanded(
                        child: pw.Text(
                          'Made with InvoiceVelo · invoicevelo.com',
                          style: pw.TextStyle(
                            fontSize: 8.5,
                            color: pdfTheme.textMuted,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                      )
                    else
                      pw.Spacer(),
                    if (showPageNumber)
                      pw.Text(
                        '${'Page'} ${context.pageNumber} / ${context.pagesCount} • $pageSize',
                        style: pw.TextStyle(
                          fontSize: 8,
                          color: pdfTheme.textMuted,
                        ),
                      ),
                  ],
                )
              : null,
          build: (context) => isCorporateTemplate
              ? _buildCorporateEstimateBody(
                  estimate: documentEstimate,
                  customer: customer,
                  details: details,
                  company: company,
                  pdfTheme: pdfTheme,
                  currency: currency,
                  dateFormat: dateFormat,
                  isEnglish: isEnglish,
                  logoProvider: logoProvider,
                  productImagesById: productImagesById,
                  fontScale: fontScale,
                  logoExtent: logoExtent,
                )
              : isIndustrialTemplate
              ? _buildIndustrialEstimateBody(
                  estimate: documentEstimate,
                  customer: customer,
                  details: details,
                  company: company,
                  pdfTheme: pdfTheme,
                  currency: currency,
                  dateFormat: dateFormat,
                  isEnglish: isEnglish,
                  logoProvider: logoProvider,
                  productImagesById: productImagesById,
                  fontScale: fontScale,
                  logoExtent: logoExtent,
                )
              : isMinimalTemplate
              ? _buildMinimalEstimateBody(
                  estimate: documentEstimate,
                  customer: customer,
                  details: details,
                  company: company,
                  pdfTheme: pdfTheme,
                  currency: currency,
                  dateFormat: dateFormat,
                  isEnglish: isEnglish,
                  logoProvider: logoProvider,
                  productImagesById: productImagesById,
                  fontScale: fontScale,
                  logoExtent: logoExtent,
                )
              : isFeaturedTemplate
              ? _buildFeaturedEstimateBody(
                  estimate: documentEstimate,
                  customer: customer,
                  details: details,
                  company: company,
                  pdfTheme: pdfTheme,
                  currency: currency,
                  dateFormat: dateFormat,
                  isEnglish: isEnglish,
                  logoProvider: logoProvider,
                  productImagesById: productImagesById,
                  fontScale: fontScale,
                  logoExtent: logoExtent,
                )
              : isEditorialTemplate
              ? _buildEditorialEstimateBody(
                  estimate: documentEstimate,
                  customer: customer,
                  details: details,
                  company: company,
                  pdfTheme: pdfTheme,
                  currency: currency,
                  dateFormat: dateFormat,
                  isEnglish: isEnglish,
                  logoProvider: logoProvider,
                  productImagesById: productImagesById,
                  fontScale: fontScale,
                  logoExtent: logoExtent,
                )
              : [
                  pw.Container(
                    padding: const pw.EdgeInsets.all(14),
                    decoration: pw.BoxDecoration(
                      color: pdfTheme.background,
                      borderRadius: pw.BorderRadius.circular(pdfTheme.radius),
                      border: pw.Border.all(color: pdfTheme.border),
                    ),
                    child: pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        if (logoProvider != null) ...[
                          pw.Container(
                            width: logoExtent,
                            height: logoExtent,
                            alignment: pw.Alignment.center,
                            child: pw.Image(
                              logoProvider,
                              fit: pw.BoxFit.contain,
                            ),
                          ),
                          pw.SizedBox(width: 12),
                        ],
                        pw.Expanded(
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text(
                                company.tradeName,
                                style: pw.TextStyle(
                                  fontSize: 20 * fontScale,
                                  fontWeight: pw.FontWeight.bold,
                                  color: pdfTheme.primary,
                                ),
                              ),
                              pw.SizedBox(height: 4),
                              pw.Text(company.legalName),
                              pw.Text(
                                '${'EIN'}: ${company.taxId}',
                                style: pw.TextStyle(color: pdfTheme.textMuted),
                              ),
                              pw.Text(company.email),
                              if (company.phone.trim().isNotEmpty)
                                pw.Text(company.phone),
                              if (company.website.trim().isNotEmpty)
                                pw.Text(company.website),
                            ],
                          ),
                        ),
                        pw.SizedBox(width: 12),
                        pw.SizedBox(
                          width: 190,
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text(
                                company.addressComplete,
                                style: pw.TextStyle(
                                  color: pdfTheme.textMuted,
                                  fontSize: 9 * fontScale,
                                  fontWeight: pw.FontWeight.bold,
                                  lineSpacing: 2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  pw.SizedBox(height: 20),
                  pw.Text(
                    estimate.kind.label.toUpperCase(),
                    style: pw.TextStyle(
                      fontSize: 16 * fontScale,
                      fontWeight: pw.FontWeight.bold,
                      color: pdfTheme.primary,
                      letterSpacing: 0.6,
                    ),
                  ),
                  pw.SizedBox(height: 8),
                  pw.Container(
                    height: pdfTheme.ruleThickness,
                    color: pdfTheme.rule,
                  ),
                  pw.SizedBox(height: 14),
                  pw.Wrap(
                    spacing: 24,
                    runSpacing: 10,
                    children: [
                      _metaInline('Number', estimate.folio, pdfTheme),
                      _metaInline(
                        'Issue date',
                        dateFormat.format(estimate.issueDate),
                        pdfTheme,
                      ),
                      _metaInline(
                        estimate.isInvoice ? 'Due date' : 'Valid until',
                        dateFormat.format(estimate.dueDate),
                        pdfTheme,
                      ),
                      _metaInline('Client', customer.name, pdfTheme),
                      _metaInline(
                        estimate.isInvoice ? 'Amount due' : 'Estimate total',
                        currency.format(estimate.total),
                        pdfTheme,
                      ),
                    ],
                  ),
                  pw.SizedBox(height: 16),
                  pw.Table(
                    border: pw.TableBorder.all(color: pdfTheme.border),
                    columnWidths: {
                      0: const pw.FlexColumnWidth(2),
                      1: const pw.FlexColumnWidth(3),
                      2: const pw.FlexColumnWidth(2),
                      3: const pw.FlexColumnWidth(1.2),
                      4: const pw.FlexColumnWidth(1.2),
                      5: const pw.FlexColumnWidth(1.6),
                    },
                    children: [
                      pw.TableRow(
                        decoration: pw.BoxDecoration(
                          color: pdfTheme.accentPanel,
                        ),
                        children: [
                          _cell('Item', header: true, color: pdfTheme.primary),
                          _cell(
                            'Description',
                            header: true,
                            color: pdfTheme.primary,
                          ),
                          _cell(
                            'Unit Cost',
                            header: true,
                            color: pdfTheme.primary,
                          ),
                          _cell(
                            'Quantity',
                            header: true,
                            color: pdfTheme.primary,
                          ),
                          _cell('Tax', header: true, color: pdfTheme.primary),
                          _cell('Total', header: true, color: pdfTheme.primary),
                        ],
                      ),
                      ...details.map(
                        (d) => pw.TableRow(
                          children: [
                            _cell(d.concept, color: pdfTheme.textPrimary),
                            _cell(d.description, color: pdfTheme.textPrimary),
                            _cell(
                              currency.format(d.unitPrice),
                              color: pdfTheme.textPrimary,
                            ),
                            _cell(
                              d.quantity.toStringAsFixed(2),
                              color: pdfTheme.textPrimary,
                            ),
                            _cell(
                              d.taxable ? 'T' : '',
                              color: pdfTheme.textPrimary,
                            ),
                            _cell(
                              currency.format(d.amount),
                              color: pdfTheme.primary,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  pw.SizedBox(height: 14),
                  pw.Align(
                    alignment: pw.Alignment.centerRight,
                    child: pw.Container(
                      width: 260,
                      padding: const pw.EdgeInsets.all(10),
                      decoration: pw.BoxDecoration(
                        color: pdfTheme.surface,
                        border: pw.Border.all(color: pdfTheme.border),
                        borderRadius: pw.BorderRadius.circular(pdfTheme.radius),
                      ),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                        children: [
                          for (final line in _summaryLines(estimate, currency))
                            _totalLine(
                              line.label,
                              line.value,
                              strong: line.strong,
                              labelColor: pdfTheme.textMuted,
                              valueColor: line.strong
                                  ? pdfTheme.secondary
                                  : pdfTheme.textPrimary,
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (embedAttachments) ...[
                    pw.SizedBox(height: 14),
                    pw.Container(
                      width: double.infinity,
                      padding: const pw.EdgeInsets.all(10),
                      decoration: pw.BoxDecoration(
                        color: pdfTheme.surface,
                        border: pw.Border.all(color: pdfTheme.border),
                        borderRadius: pw.BorderRadius.circular(pdfTheme.radius),
                      ),
                      child: pw.Text(
                        'Attachments included: spec-sheet.pdf, site-photos.jpg',
                        style: pw.TextStyle(
                          color: pdfTheme.textMuted,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                  ..._buildRichTextSection(
                    label: 'Terms',
                    stored: previewTerms,
                    labelStyle: pw.TextStyle(
                      fontSize: 10,
                      fontWeight: pw.FontWeight.bold,
                      color: pdfTheme.textPrimary,
                    ),
                    contentStyle: const pw.TextStyle(fontSize: 10),
                  ),
                  ..._buildRichTextSection(
                    label: 'Notes',
                    stored: previewNotes,
                    labelStyle: pw.TextStyle(
                      fontSize: 10,
                      fontWeight: pw.FontWeight.bold,
                      color: pdfTheme.textPrimary,
                    ),
                    contentStyle: const pw.TextStyle(fontSize: 10),
                  ),
                  if (richTextPlainTextFromStoragePure(
                    previewFooter,
                  ).isNotEmpty) ...[
                    pw.SizedBox(height: 18),
                    _buildRichTextDocument(
                      previewFooter,
                      baseStyle: pw.TextStyle(
                        fontSize: 9,
                        color: pdfTheme.textMuted,
                      ),
                    ),
                  ],
                ],
        ),
      );

      final bytes = await pdf.save();
      if (useCache) {
        _pdfCache[cacheKey] = bytes;
        if (_pdfCache.length > 48) {
          _pdfCache.remove(_pdfCache.keys.first);
        }
      }
      inFlightCompleter?.complete(bytes);
      return bytes;
    } catch (error, stackTrace) {
      inFlightCompleter?.completeError(error, stackTrace);
      rethrow;
    } finally {
      if (useCache) {
        _pdfInFlight.remove(cacheKey);
      }
    }
  }

  static Future<CompanyProfile> _getCurrentCompanyCached() async {
    final now = DateTime.now();
    final cached = _currentCompanyCache;
    if (cached != null && _currentCompanyCacheAt != null) {
      if (now.difference(_currentCompanyCacheAt!).inSeconds <= 10) {
        return cached;
      }
    }
    final company = await _assets.loadCompany();
    _currentCompanyCache = company;
    _currentCompanyCacheAt = now;
    return company;
  }

  static Map<String, dynamic> _documentDesignFromCompany(
    CompanyProfile company,
  ) {
    return <String, dynamic>{
      'design_preset': company.selectedTheme,
      'page_orientation': company.documentPageOrientation,
      'page_size': company.documentPageSize,
      'font_size': company.documentFontSize,
      'logo_size_mode': company.documentLogoSizeMode,
      'logo_size_value': company.documentLogoSizeValue,
      'primary_font': company.documentPrimaryFont,
      'secondary_font': company.documentSecondaryFont,
      'embed_attachments': company.documentEmbedAttachments,
      'show_page_number': company.documentShowPageNumber,
    };
  }

  static String _stableJsonSignature(Map<String, dynamic> value) {
    final entries = value.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final sorted = <String, dynamic>{};
    for (final entry in entries) {
      sorted[entry.key] = entry.value;
    }
    return jsonEncode(sorted);
  }

  static Future<_DocumentPdfSourceData> _loadEstimateSourceData(
    SalesDocument estimate,
    bool isEnglish, {
    required bool useCache,
  }) async {
    final sourceKey = [
      estimate.id,
      estimate.customerId,
      estimate.updatedAt.microsecondsSinceEpoch,
    ].join('|');

    if (useCache) {
      final cached = _estimateDataCache[sourceKey];
      if (cached != null) return cached;
      final inFlight = _estimateDataInFlight[sourceKey];
      if (inFlight != null) return inFlight;
    }

    final future = () async {
      final source = await _assets.loadDocumentSource(estimate);
      final now = DateTime.now();
      final customer =
          source.customer ??
          Customer(
            id: 'na',
            number: '',
            name: 'Customer not found',
            company: '',
            contact: '',
            phone: '',
            email: '',
            notes: '',
            active: true,
            createdAt: now,
            updatedAt: now,
          );
      final details = [...source.lines]
        ..sort((a, b) => a.order.compareTo(b.order));

      return _DocumentPdfSourceData(customer: customer, details: details);
    }();

    if (useCache) {
      _estimateDataInFlight[sourceKey] = future;
    }

    try {
      final result = await future;
      if (useCache) {
        _estimateDataCache[sourceKey] = result;
        if (_estimateDataCache.length > 48) {
          _estimateDataCache.remove(_estimateDataCache.keys.first);
        }
      }
      return result;
    } finally {
      _estimateDataInFlight.remove(sourceKey);
    }
  }

  static Future<DocumentPdfFonts> _loadFonts(String preferredFamily) {
    if (_fontsFuture != null && _cachedFontFamily == preferredFamily) {
      return _fontsFuture!;
    }
    _cachedFontFamily = preferredFamily;
    _fontsFuture = () async {
      try {
        return await _assets.loadFonts(preferredFamily);
      } catch (_) {
        return DocumentPdfFonts.helvetica();
      }
    }();
    return _fontsFuture!;
  }

  static List<pw.Widget> _buildRichTextSection({
    required String label,
    required String stored,
    required pw.TextStyle labelStyle,
    required pw.TextStyle contentStyle,
  }) {
    if (richTextPlainTextFromStoragePure(stored).isEmpty) {
      return const [];
    }

    return [
      pw.SizedBox(height: 16),
      pw.Text(label, style: labelStyle),
      pw.SizedBox(height: 6),
      _buildRichTextDocument(stored, baseStyle: contentStyle),
    ];
  }

  /// Appends the company's "How to pay" instructions to invoice terms.
  static String _withPaymentInstructions(
    String terms,
    SalesDocument estimate,
    CompanyProfile company,
  ) {
    final instructions = company.paymentInstructions.trim();
    if (!estimate.isInvoice || instructions.isEmpty) return terms;
    final ops = richTextPlainTextFromStoragePure(terms).isEmpty
        ? <Map<String, dynamic>>[]
        : [
            ...richTextOpsFromStorage(terms),
            <String, dynamic>{'insert': '\n'},
          ];
    ops.addAll([
      <String, dynamic>{
        'insert': 'How to pay',
        'attributes': <String, dynamic>{'bold': true},
      },
      <String, dynamic>{'insert': '\n$instructions\n'},
    ]);
    return jsonEncode(ops);
  }

  static String _effectiveEstimateRichText(String preferred, String fallback) {
    if (richTextPlainTextFromStoragePure(preferred).isNotEmpty) {
      return preferred;
    }
    if (richTextPlainTextFromStoragePure(fallback).isNotEmpty) {
      return fallback;
    }
    return '';
  }

  static pw.Widget _buildRichTextDocument(
    String stored, {
    required pw.TextStyle baseStyle,
  }) {
    final lines = _parseRichTextLines(stored);
    if (lines.isEmpty) {
      return pw.SizedBox.shrink();
    }

    final children = <pw.Widget>[];
    var orderedIndex = 1;
    for (final line in lines) {
      final listType = line.attributes['list']?.toString();
      if (listType != 'ordered') {
        orderedIndex = 1;
      }

      children.add(
        _buildRichTextLine(
          line,
          baseStyle: baseStyle,
          orderedIndex: listType == 'ordered' ? orderedIndex++ : null,
        ),
      );
      children.add(pw.SizedBox(height: 4));
    }

    children.removeLast();
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: children,
    );
  }

  static pw.Widget _buildRichTextLine(
    _PdfRichTextLine line, {
    required pw.TextStyle baseStyle,
    int? orderedIndex,
  }) {
    if (line.spans.isEmpty) {
      return pw.SizedBox(height: baseStyle.fontSize ?? 10);
    }

    final lineStyle = _lineBaseStyle(baseStyle, line.attributes);
    final text = pw.RichText(
      text: pw.TextSpan(
        children: line.spans
            .map((span) {
              return pw.TextSpan(
                text: span.text,
                style: _spanStyle(
                  baseStyle: lineStyle,
                  attributes: span.attributes,
                ),
              );
            })
            .toList(growable: false),
      ),
      textAlign: _textAlignForAttributes(line.attributes),
    );

    final indent = ((line.attributes['indent'] as num?)?.toInt() ?? 0) * 12.0;
    final listType = line.attributes['list']?.toString();
    final quoted = line.attributes['blockquote'] == true;

    pw.Widget child = indent > 0
        ? pw.Padding(
            padding: pw.EdgeInsets.only(left: indent),
            child: text,
          )
        : text;

    if (listType == 'bullet' ||
        listType == 'ordered' ||
        listType == 'checked' ||
        listType == 'unchecked') {
      final marker = switch (listType) {
        'ordered' => '${orderedIndex ?? 1}.',
        'checked' => '[x]',
        'unchecked' => '[ ]',
        _ => '•',
      };
      child = pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Padding(
            padding: const pw.EdgeInsets.only(right: 6),
            child: pw.Text(marker, style: lineStyle),
          ),
          pw.Expanded(child: child),
        ],
      );
    }

    if (quoted) {
      child = pw.Container(
        padding: const pw.EdgeInsets.only(left: 10),
        decoration: pw.BoxDecoration(
          border: pw.Border(
            left: pw.BorderSide(color: PdfColor.fromHex('#D1D5DB'), width: 2),
          ),
        ),
        child: child,
      );
    }

    return child;
  }

  static List<_PdfRichTextLine> _parseRichTextLines(String stored) {
    final ops = richTextOpsFromStorage(stored);
    final lines = <_PdfRichTextLine>[];
    final currentSpans = <_PdfRichTextSpan>[];

    for (final operation in ops) {
      final insert = operation['insert'];
      final attributes = Map<String, dynamic>.from(
        (operation['attributes'] as Map?) ?? const <String, dynamic>{},
      );

      if (insert is! String) {
        continue;
      }

      final segments = insert.split('\n');
      for (var index = 0; index < segments.length; index++) {
        final segment = segments[index];
        if (segment.isNotEmpty) {
          currentSpans.add(
            _PdfRichTextSpan(text: segment, attributes: attributes),
          );
        }

        final closesLine = index < segments.length - 1;
        if (closesLine) {
          lines.add(
            _PdfRichTextLine(
              spans: List<_PdfRichTextSpan>.from(currentSpans),
              attributes: _lineAttributes(attributes),
            ),
          );
          currentSpans.clear();
        }
      }
    }

    if (currentSpans.isNotEmpty) {
      lines.add(
        _PdfRichTextLine(
          spans: List<_PdfRichTextSpan>.from(currentSpans),
          attributes: const <String, dynamic>{},
        ),
      );
    }

    return lines;
  }

  static Map<String, dynamic> _lineAttributes(Map<String, dynamic> attributes) {
    const blockKeys = <String>{
      'header',
      'align',
      'list',
      'blockquote',
      'code-block',
      'indent',
      'direction',
    };
    return {
      for (final entry in attributes.entries)
        if (blockKeys.contains(entry.key)) entry.key: entry.value,
    };
  }

  static pw.TextStyle _lineBaseStyle(
    pw.TextStyle baseStyle,
    Map<String, dynamic> attributes,
  ) {
    final header = (attributes['header'] as num?)?.toInt();
    if (header == null) {
      return baseStyle;
    }

    final size = switch (header) {
      1 => 20.0,
      2 => 18.0,
      3 => 16.0,
      4 => 14.0,
      5 => 12.0,
      _ => 11.0,
    };

    return baseStyle.copyWith(fontSize: size, fontWeight: pw.FontWeight.bold);
  }

  static pw.TextStyle _spanStyle({
    required pw.TextStyle baseStyle,
    required Map<String, dynamic> attributes,
  }) {
    final decorations = <pw.TextDecoration>[];
    if (attributes['underline'] == true) {
      decorations.add(pw.TextDecoration.underline);
    }
    if (attributes['strike'] == true) {
      decorations.add(pw.TextDecoration.lineThrough);
    }

    return baseStyle.copyWith(
      fontWeight: attributes['bold'] == true
          ? pw.FontWeight.bold
          : baseStyle.fontWeight,
      fontStyle: attributes['italic'] == true
          ? pw.FontStyle.italic
          : baseStyle.fontStyle,
      fontSize: _fontSizeFromAttributes(attributes) ?? baseStyle.fontSize,
      color: _pdfColorFromAttribute(attributes['color']) ?? baseStyle.color,
      background: _pdfColorFromAttribute(attributes['background']) != null
          ? pw.BoxDecoration(
              color: _pdfColorFromAttribute(attributes['background']),
            )
          : baseStyle.background,
      decoration: decorations.isEmpty
          ? baseStyle.decoration
          : pw.TextDecoration.combine(decorations),
    );
  }

  static double? _fontSizeFromAttributes(Map<String, dynamic> attributes) {
    if (attributes['small'] == true) {
      return 10;
    }
    final size = attributes['size'];
    if (size is num) {
      return size.toDouble();
    }
    return switch (size?.toString()) {
      '12' => 12,
      '14' => 14,
      '16' => 16,
      '18' => 18,
      '24' => 24,
      'small' => 10,
      'large' => 18,
      'huge' => 24,
      _ => null,
    };
  }

  static PdfColor? _pdfColorFromAttribute(Object? value) {
    if (value == null) return null;
    final raw = value.toString().trim();
    if (raw.isEmpty) return null;
    final normalized = raw.startsWith('#') ? raw : '#$raw';
    try {
      return PdfColor.fromHex(normalized);
    } catch (_) {
      return null;
    }
  }

  static pw.TextAlign _textAlignForAttributes(Map<String, dynamic> attributes) {
    return switch (attributes['align']?.toString()) {
      'center' => pw.TextAlign.center,
      'right' => pw.TextAlign.right,
      'justify' => pw.TextAlign.justify,
      _ => pw.TextAlign.left,
    };
  }

  static pw.Widget _cell(
    String text, {
    bool header = false,
    PdfColor? color,
    pw.TextAlign align = pw.TextAlign.left,
    pw.FontWeight? fontWeight,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(8),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: header ? 10 : 9,
          fontWeight:
              fontWeight ??
              (header ? pw.FontWeight.bold : pw.FontWeight.normal),
          color: color ?? PdfColor.fromHex(header ? '#1F2937' : '#374151'),
        ),
      ),
    );
  }

  static pw.Widget _cellWithThumbnail(
    String text, {
    required pw.ImageProvider? thumbnail,
    PdfColor? color,
    pw.TextAlign align = pw.TextAlign.left,
    pw.FontWeight? fontWeight,
  }) {
    if (thumbnail == null) {
      return _cell(text, color: color, align: align, fontWeight: fontWeight);
    }
    final resolvedColor = color ?? PdfColor.fromHex('#374151');
    return pw.Padding(
      padding: const pw.EdgeInsets.all(8),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Container(
            width: 22,
            height: 22,
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColor.fromHex('#D1D5DB')),
            ),
            child: pw.Image(thumbnail, fit: pw.BoxFit.cover),
          ),
          pw.SizedBox(width: 6),
          pw.Expanded(
            child: pw.Text(
              text,
              textAlign: align,
              style: pw.TextStyle(
                fontSize: 9,
                fontWeight: fontWeight ?? pw.FontWeight.normal,
                color: resolvedColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Future<Map<String, pw.ImageProvider?>> _loadProductImagesByProductId(
    List<DocumentLine> details, {
    required bool fastPreview,
  }) async {
    final urlsByProductId = <String, String>{};
    for (final item in details) {
      final productId = item.productId.trim();
      final url = item.productImageUrl.trim();
      if (productId.isEmpty || url.isEmpty) continue;
      urlsByProductId[productId] = url;
    }
    if (urlsByProductId.isEmpty) return const {};

    final entries = urlsByProductId.entries.toList(growable: false);
    final limited = fastPreview && entries.length > 4
        ? entries.take(4).toList()
        : entries;

    final futures = <Future<MapEntry<String, pw.ImageProvider?>>>[];
    for (final entry in limited) {
      final future = _productImageCache.putIfAbsent(entry.value, () async {
        try {
          return await DocumentPdfEngine._assets
              .loadImage(entry.value)
              .timeout(
                fastPreview
                    ? const Duration(milliseconds: 320)
                    : const Duration(milliseconds: 900),
              );
        } catch (_) {
          return null;
        }
      });
      futures.add(future.then((provider) => MapEntry(entry.key, provider)));
    }

    final results = await Future.wait(futures);
    return {for (final item in results) item.key: item.value};
  }

  static pw.Widget _totalLine(
    String label,
    String value, {
    bool strong = false,
    PdfColor? labelColor,
    PdfColor? valueColor,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            label,
            style: pw.TextStyle(
              fontWeight: strong ? pw.FontWeight.bold : pw.FontWeight.normal,
              color: labelColor,
            ),
          ),
          pw.Text(
            value,
            style: pw.TextStyle(
              fontWeight: strong ? pw.FontWeight.bold : pw.FontWeight.normal,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _metaInline(
    String label,
    String value,
    _DocumentPdfTheme theme,
  ) {
    return pw.SizedBox(
      width: 118,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            label,
            style: pw.TextStyle(
              fontSize: 8,
              color: theme.textMuted,
              fontWeight: pw.FontWeight.normal,
            ),
          ),
          pw.SizedBox(height: 3),
          pw.Text(
            value,
            style: pw.TextStyle(
              fontSize: 9.4,
              color: theme.textPrimary,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  static List<pw.Widget> _buildCorporateEstimateBody({
    required SalesDocument estimate,
    required Customer customer,
    required List<DocumentLine> details,
    required CompanyProfile company,
    required _DocumentPdfTheme pdfTheme,
    required NumberFormat currency,
    required DateFormat dateFormat,
    required bool isEnglish,
    required pw.ImageProvider? logoProvider,
    required Map<String, pw.ImageProvider?> productImagesById,
    required double fontScale,
    required double logoExtent,
  }) {
    final effectiveTerms = _withPaymentInstructions(
      _effectiveEstimateRichText(estimate.terms, company.termsDefault),
      estimate,
      company,
    );
    final effectiveNotes = _effectiveEstimateRichText(
      estimate.notes,
      company.notesDefault,
    );
    final effectiveFooter = _effectiveEstimateRichText(
      estimate.footer,
      company.footerDefault,
    );
    final orderNumber = customer.idNumber.trim().isNotEmpty
        ? customer.idNumber.trim()
        : (customer.number.trim().isNotEmpty ? customer.number.trim() : '-');
    final clientBlockLines = <String>[
      if (customer.company.trim().isNotEmpty) customer.company.trim(),
      if (customer.name.trim().isNotEmpty) customer.name.trim(),
      if (customer.idNumber.trim().isNotEmpty) customer.idNumber.trim(),
      if (customer.taxId.trim().isNotEmpty) customer.taxId.trim(),
      ..._compactAddressLines(customer.address),
      if (customer.phone.trim().isNotEmpty) customer.phone.trim(),
      if (customer.email.trim().isNotEmpty) customer.email.trim(),
    ];

    return [
      pw.Container(
        padding: const pw.EdgeInsets.all(12),
        decoration: pw.BoxDecoration(color: pdfTheme.background),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(
              width: (logoExtent * 2.2).clamp(110, 220),
              child: logoProvider == null
                  ? pw.SizedBox()
                  : pw.Container(
                      height: logoExtent,
                      alignment: pw.Alignment.centerLeft,
                      child: pw.Image(logoProvider, fit: pw.BoxFit.contain),
                    ),
            ),
            pw.SizedBox(width: 12),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  _corpHeaderText(
                    company.tradeName,
                    size: 11 * fontScale,
                    bold: true,
                  ),
                  if (company.taxId.trim().isNotEmpty)
                    _corpHeaderText(company.taxId, size: 10 * fontScale),
                  if (company.phone.trim().isNotEmpty)
                    _corpHeaderText(company.phone, size: 10 * fontScale),
                  if (company.website.trim().isNotEmpty)
                    _corpHeaderText(company.website, size: 10 * fontScale),
                  if (company.email.trim().isNotEmpty)
                    _corpHeaderText(company.email, size: 10 * fontScale),
                ],
              ),
            ),
            pw.SizedBox(width: 12),
            pw.SizedBox(
              width: 180,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  for (final line in _compactAddressLines(
                    company.addressComplete,
                  ))
                    _corpHeaderText(line, size: 10 * fontScale),
                ],
              ),
            ),
          ],
        ),
      ),
      pw.SizedBox(height: 14),
      pw.Text(
        estimate.kind.label.toUpperCase(),
        style: pw.TextStyle(
          fontSize: 15 * fontScale,
          color: pdfTheme.textPrimary,
          fontWeight: pw.FontWeight.bold,
        ),
      ),
      pw.SizedBox(height: 8),
      pw.Container(height: 1, color: PdfColor.fromHex('#C9CDD3')),
      pw.SizedBox(height: 10),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Column(
              children: [
                _corpMetaRow('Number', estimate.folio),
                _corpMetaRow('P.O. Number', orderNumber),
                _corpMetaRow(
                  'Issue Date',
                  dateFormat.format(estimate.issueDate),
                ),
                _corpMetaRow(
                  estimate.isInvoice ? 'Due Date' : 'Valid Until',
                  dateFormat.format(estimate.dueDate),
                ),
                _corpMetaRow(
                  estimate.isInvoice ? 'Amount Due' : 'Estimate Total',
                  currency.format(estimate.total),
                ),
              ],
            ),
          ),
          pw.SizedBox(width: 28),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  customer.name.trim().isEmpty
                      ? ('Client')
                      : customer.name.trim(),
                  style: pw.TextStyle(
                    fontSize: 10,
                    color: pdfTheme.textPrimary,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 4),
                for (final line in clientBlockLines)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 2),
                    child: pw.Text(
                      line,
                      style: pw.TextStyle(
                        fontSize: 9.5,
                        color: pdfTheme.textPrimary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      pw.SizedBox(height: 10),
      _buildCorporateItemsTable(
        rows: details,
        currency: currency,
        isEnglish: isEnglish,
        productImagesById: productImagesById,
      ),
      pw.SizedBox(height: 12),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                ..._buildRichTextSection(
                  label: 'Terms',
                  stored: effectiveTerms,
                  labelStyle: pw.TextStyle(
                    fontSize: 10,
                    color: pdfTheme.textPrimary,
                    fontWeight: pw.FontWeight.bold,
                  ),
                  contentStyle: pw.TextStyle(
                    fontSize: 9.5,
                    color: pdfTheme.textPrimary,
                  ),
                ),
                ..._buildRichTextSection(
                  label: 'Notes',
                  stored: effectiveNotes,
                  labelStyle: pw.TextStyle(
                    fontSize: 10,
                    color: pdfTheme.textPrimary,
                    fontWeight: pw.FontWeight.bold,
                  ),
                  contentStyle: pw.TextStyle(
                    fontSize: 9.5,
                    color: pdfTheme.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(width: 20),
          pw.SizedBox(
            width: 210,
            child: pw.Column(
              children: [
                for (final line in _summaryLines(estimate, currency))
                  _corpTotalRow(line.label, line.value, strong: line.strong),
              ],
            ),
          ),
        ],
      ),
      if (richTextPlainTextFromStoragePure(effectiveFooter).isNotEmpty) ...[
        pw.SizedBox(height: 14),
        _buildRichTextDocument(
          effectiveFooter,
          baseStyle: pw.TextStyle(fontSize: 9.2, color: pdfTheme.textMuted),
        ),
      ],
    ];
  }

  /// Bill-to block in US order: company, attention, street, city/state/ZIP.
  static List<String> _clientBlockLines(Customer customer) {
    final address = customer.billingAddress;
    return <String>[
      if (customer.company.trim().isNotEmpty) customer.company.trim(),
      if (customer.name.trim().isNotEmpty &&
          customer.name.trim() != customer.company.trim())
        customer.company.trim().isNotEmpty
            ? 'Attn: ${customer.name.trim()}'
            : customer.name.trim(),
      ...(address.isEmpty
          ? _compactAddressLines(customer.address)
          : address.lines),
      if (customer.phone.trim().isNotEmpty) customer.phone.trim(),
      if (customer.email.trim().isNotEmpty) customer.email.trim(),
      if (customer.taxExempt && customer.exemptionCertificate.trim().isNotEmpty)
        'Tax exempt · Cert. ${customer.exemptionCertificate.trim()}',
    ];
  }

  static List<String> _companyBlockLines(CompanyProfile company) {
    final address = company.postalAddress;
    return <String>[
      if (company.legalName.trim().isNotEmpty) company.legalName.trim(),
      ...(address.isEmpty
          ? _compactAddressLines(company.address)
          : address.lines),
      if (company.phone.trim().isNotEmpty) company.phone.trim(),
      if (company.email.trim().isNotEmpty) company.email.trim(),
      if (company.website.trim().isNotEmpty) company.website.trim(),
      if (company.taxId.trim().isNotEmpty) 'EIN ${company.taxId.trim()}',
    ];
  }

  static List<String> _compactAddressLines(String raw) {
    return raw
        .split(RegExp(r'\n|,'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
  }

  static pw.Widget _corpHeaderText(
    String value, {
    required double size,
    bool bold = false,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 2),
      child: pw.Text(
        value,
        style: pw.TextStyle(
          fontSize: size,
          color: PdfColor.fromHex('#111111'),
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );
  }

  static pw.Widget _corpMetaRow(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 4),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 95,
            child: pw.Text(
              label,
              style: pw.TextStyle(
                fontSize: 10,
                color: PdfColor.fromHex('#111111'),
              ),
            ),
          ),
          pw.Expanded(
            child: pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: 10,
                color: PdfColor.fromHex('#111111'),
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildCorporateItemsTable({
    required List<DocumentLine> rows,
    required NumberFormat currency,
    required bool isEnglish,
    required Map<String, pw.ImageProvider?> productImagesById,
  }) {
    final contentRows = rows.isEmpty ? <DocumentLine?>[null] : rows;
    return pw.Table(
      border: pw.TableBorder(
        horizontalInside: pw.BorderSide(color: PdfColor.fromHex('#D1D5DB')),
      ),
      columnWidths: {
        0: const pw.FlexColumnWidth(1.5),
        1: const pw.FlexColumnWidth(2.4),
        2: const pw.FlexColumnWidth(1.7),
        3: const pw.FlexColumnWidth(1.0),
        4: const pw.FlexColumnWidth(1.0),
        5: const pw.FlexColumnWidth(1.5),
      },
      children: [
        pw.TableRow(
          decoration: pw.BoxDecoration(color: PdfColor.fromHex('#E5E7EB')),
          children: [
            _cell('Item', header: true),
            _cell('Description', header: true),
            _cell('Unit Cost', header: true),
            _cell('Qty', header: true),
            _cell('Tax', header: true),
            _cell('Total', header: true, align: pw.TextAlign.right),
          ],
        ),
        for (var index = 0; index < contentRows.length; index++)
          pw.TableRow(
            decoration: pw.BoxDecoration(
              color: index.isEven
                  ? PdfColor.fromHex('#F3F4F6')
                  : PdfColor.fromHex('#E5E7EB'),
            ),
            children: [
              _cellWithThumbnail(
                contentRows[index]?.concept ?? '-',
                thumbnail: contentRows[index] == null
                    ? null
                    : productImagesById[contentRows[index]!.productId],
              ),
              _cell(contentRows[index]?.description ?? '-'),
              _cell(
                contentRows[index] == null
                    ? '-'
                    : currency.format(contentRows[index]!.unitPrice),
              ),
              _cell(
                contentRows[index] == null
                    ? '-'
                    : _compactNumber(contentRows[index]!.quantity),
              ),
              _cell(
                contentRows[index] == null
                    ? '-'
                    : (contentRows[index]!.taxable ? 'T' : ''),
              ),
              _cell(
                contentRows[index] == null
                    ? '-'
                    : currency.format(contentRows[index]!.amount),
                align: pw.TextAlign.right,
                fontWeight: pw.FontWeight.bold,
              ),
            ],
          ),
      ],
    );
  }

  static pw.Widget _corpTotalRow(
    String label,
    String value, {
    bool strong = false,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 4),
      child: pw.Row(
        children: [
          pw.Expanded(
            child: pw.Text(
              label,
              style: pw.TextStyle(
                fontSize: 10,
                color: PdfColor.fromHex('#111111'),
                fontWeight: strong ? pw.FontWeight.bold : pw.FontWeight.normal,
              ),
            ),
          ),
          pw.Text(
            value,
            style: pw.TextStyle(
              fontSize: 10,
              color: PdfColor.fromHex('#111111'),
              fontWeight: strong ? pw.FontWeight.bold : pw.FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }

  static String _compactNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toStringAsFixed(0);
    }
    return value.toStringAsFixed(2);
  }

  static List<pw.Widget> _buildMinimalEstimateBody({
    required SalesDocument estimate,
    required Customer customer,
    required List<DocumentLine> details,
    required CompanyProfile company,
    required _DocumentPdfTheme pdfTheme,
    required NumberFormat currency,
    required DateFormat dateFormat,
    required bool isEnglish,
    required pw.ImageProvider? logoProvider,
    required Map<String, pw.ImageProvider?> productImagesById,
    required double fontScale,
    required double logoExtent,
  }) {
    final effectiveTerms = _withPaymentInstructions(
      _effectiveEstimateRichText(estimate.terms, company.termsDefault),
      estimate,
      company,
    );
    final effectiveNotes = _effectiveEstimateRichText(
      estimate.notes,
      company.notesDefault,
    );
    final effectiveFooter = _effectiveEstimateRichText(
      estimate.footer,
      company.footerDefault,
    );
    final accent = pdfTheme.primary;
    final lightAccent = pdfTheme.rule;
    final textDark = pdfTheme.textPrimary;
    final textMuted = pdfTheme.textMuted;
    final rowItems = details.isEmpty ? <DocumentLine?>[null] : details;
    final companyBlockLines = _companyBlockLines(company);
    final introText = richTextPlainTextFromStoragePure(estimate.notes).trim();
    final estimateIntro = introText;
    final clientAddress = _compactAddressLines(customer.address);
    final clientPhone = customer.phone.trim();
    final leftContacts = <String>[
      if (company.email.trim().isNotEmpty) company.email.trim(),
      if (company.phone.trim().isNotEmpty) 'Call us at ${company.phone.trim()}',
      if (company.addressComplete.trim().isNotEmpty)
        ..._compactAddressLines(company.addressComplete),
    ];

    return [
      pw.Container(
        color: pdfTheme.background,
        padding: const pw.EdgeInsets.fromLTRB(14, 8, 14, 12),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.SizedBox(
                  width: (logoExtent * 2.35).clamp(120, 240),
                  child: logoProvider == null
                      ? pw.SizedBox(height: logoExtent)
                      : pw.Container(
                          height: logoExtent,
                          alignment: pw.Alignment.centerLeft,
                          child: pw.Image(logoProvider, fit: pw.BoxFit.contain),
                        ),
                ),
                pw.SizedBox(width: 12),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      if (company.tradeName.trim().isNotEmpty)
                        pw.Text(
                          company.tradeName.trim().toUpperCase(),
                          style: pw.TextStyle(
                            color: accent,
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 22 * fontScale,
                            letterSpacing: 0.8,
                          ),
                          textAlign: pw.TextAlign.right,
                        ),
                      pw.SizedBox(height: 2),
                      for (final line in companyBlockLines.take(5))
                        pw.Text(
                          line,
                          style: pw.TextStyle(color: textMuted, fontSize: 9.8),
                          textAlign: pw.TextAlign.right,
                        ),
                    ],
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 22),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  estimate.kind.label,
                  style: pw.TextStyle(
                    color: accent,
                    fontWeight: pw.FontWeight.bold,
                    fontSize: 56 * 0.36 * fontScale,
                  ),
                ),
                pw.SizedBox(height: 4),
                if (estimateIntro.isNotEmpty)
                  pw.SizedBox(
                    width: 420,
                    child: pw.Text(
                      estimateIntro,
                      style: pw.TextStyle(
                        color: textDark,
                        fontSize: 10.2,
                        lineSpacing: 2,
                      ),
                    ),
                  ),
                pw.SizedBox(height: 12),
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            'CLIENT:',
                            style: pw.TextStyle(
                              color: accent,
                              fontWeight: pw.FontWeight.bold,
                              fontSize: 12.5,
                            ),
                          ),
                          pw.SizedBox(height: 6),
                          if (customer.name.trim().isNotEmpty)
                            pw.Text(
                              customer.name.trim(),
                              style: pw.TextStyle(
                                color: textDark,
                                fontSize: 11,
                                fontWeight: pw.FontWeight.bold,
                              ),
                            ),
                          if (clientAddress.isNotEmpty)
                            pw.Padding(
                              padding: const pw.EdgeInsets.only(top: 2),
                              child: pw.Wrap(
                                spacing: 10,
                                runSpacing: 2,
                                children: clientAddress
                                    .map(
                                      (line) => pw.Text(
                                        line,
                                        style: pw.TextStyle(
                                          color: textDark,
                                          fontSize: 10.2,
                                        ),
                                      ),
                                    )
                                    .toList(growable: false),
                              ),
                            ),
                          if (clientPhone.isNotEmpty)
                            pw.Padding(
                              padding: const pw.EdgeInsets.only(top: 4),
                              child: pw.Text(
                                clientPhone,
                                style: pw.TextStyle(
                                  color: textDark,
                                  fontSize: 10.5,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    pw.SizedBox(width: 16),
                    pw.SizedBox(
                      width: 190,
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: [
                          pw.Text(
                            '${estimate.kind.label.toUpperCase()} # ${estimate.number}',
                            style: pw.TextStyle(
                              color: accent,
                              fontSize: 11,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                          pw.SizedBox(height: 4),
                          pw.Text(
                            dateFormat.format(estimate.issueDate),
                            style: pw.TextStyle(
                              color: textMuted,
                              fontSize: 9.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 18),
            pw.Container(height: 1, color: lightAccent),
            pw.SizedBox(height: 24),
            _buildMinimalTable(
              rows: rowItems,
              currency: currency,
              textDark: textDark,
              isEnglish: isEnglish,
              productImagesById: productImagesById,
            ),
            pw.SizedBox(height: 18),
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.SizedBox(
                width: 220,
                child: pw.Column(
                  children: [
                    for (final line in _summaryLines(estimate, currency))
                      _minimalSummaryRow(
                        line.label.toUpperCase(),
                        line.value,
                        textDark,
                        strong: line.strong,
                      ),
                  ],
                ),
              ),
            ),
            pw.SizedBox(height: 28),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'Contacts:',
                        style: pw.TextStyle(
                          color: accent,
                          fontWeight: pw.FontWeight.bold,
                          fontSize: 15 * 0.78,
                        ),
                      ),
                      pw.SizedBox(height: 6),
                      pw.Wrap(
                        spacing: 12,
                        runSpacing: 6,
                        children:
                            (leftContacts.isEmpty
                                    ? [
                                        'hello@velohomeservices.com',
                                        'Call us at 123 456 789',
                                        '123 Any Street, Any City',
                                      ]
                                    : leftContacts)
                                .map(
                                  (line) => pw.Text(
                                    line,
                                    style: pw.TextStyle(
                                      color: textDark,
                                      fontSize: 10.3,
                                    ),
                                  ),
                                )
                                .toList(growable: false),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            ..._buildRichTextSection(
              label: 'Terms',
              stored: effectiveTerms,
              labelStyle: pw.TextStyle(
                fontSize: 10,
                fontWeight: pw.FontWeight.bold,
                color: accent,
              ),
              contentStyle: pw.TextStyle(fontSize: 10, color: textDark),
            ),
            ..._buildRichTextSection(
              label: 'Notes',
              stored: effectiveNotes,
              labelStyle: pw.TextStyle(
                fontSize: 10,
                fontWeight: pw.FontWeight.bold,
                color: accent,
              ),
              contentStyle: pw.TextStyle(fontSize: 10, color: textDark),
            ),
            if (richTextPlainTextFromStoragePure(
              effectiveFooter,
            ).isNotEmpty) ...[
              pw.SizedBox(height: 12),
              _buildRichTextDocument(
                effectiveFooter,
                baseStyle: pw.TextStyle(fontSize: 9.5, color: textMuted),
              ),
            ],
          ],
        ),
      ),
    ];
  }

  static pw.Widget _buildMinimalTable({
    required List<DocumentLine?> rows,
    required NumberFormat currency,
    required PdfColor textDark,
    required bool isEnglish,
    required Map<String, pw.ImageProvider?> productImagesById,
  }) {
    return pw.Table(
      columnWidths: {
        0: const pw.FlexColumnWidth(0.7),
        1: const pw.FlexColumnWidth(3.2),
        2: const pw.FlexColumnWidth(1.6),
        3: const pw.FlexColumnWidth(1.4),
        4: const pw.FlexColumnWidth(1.8),
      },
      children: [
        pw.TableRow(
          children: [
            _cell('NO', header: true, color: textDark),
            _cell('DESCRIPTION', header: true, color: textDark),
            _cell('PRICE', header: true, color: textDark),
            _cell('QTY', header: true, color: textDark),
            _cell(
              'TOTAL',
              header: true,
              color: textDark,
              align: pw.TextAlign.right,
            ),
          ],
        ),
        for (var index = 0; index < rows.length; index++)
          pw.TableRow(
            children: [
              _cell('${index + 1}', color: textDark),
              _cellWithThumbnail(
                rows[index]?.description.trim().isNotEmpty == true
                    ? rows[index]!.description
                    : (rows[index]?.concept ?? '-'),
                thumbnail: rows[index] == null
                    ? null
                    : productImagesById[rows[index]!.productId],
                color: textDark,
              ),
              _cell(
                rows[index] == null
                    ? '-'
                    : currency.format(rows[index]!.unitPrice),
                color: textDark,
              ),
              _cell(
                rows[index] == null
                    ? '-'
                    : _compactNumber(rows[index]!.quantity),
                color: textDark,
              ),
              _cell(
                rows[index] == null
                    ? '-'
                    : currency.format(rows[index]!.amount),
                color: textDark,
                align: pw.TextAlign.right,
                fontWeight: pw.FontWeight.bold,
              ),
            ],
          ),
      ],
    );
  }

  static pw.Widget _minimalSummaryRow(
    String label,
    String value,
    PdfColor textColor, {
    bool strong = false,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 7),
      child: pw.Row(
        children: [
          pw.Expanded(
            child: pw.Text(
              label,
              style: pw.TextStyle(
                color: textColor,
                fontSize: 11,
                fontWeight: strong ? pw.FontWeight.bold : pw.FontWeight.normal,
              ),
              textAlign: pw.TextAlign.right,
            ),
          ),
          pw.SizedBox(width: 12),
          pw.SizedBox(
            width: 86,
            child: pw.Text(
              value,
              style: pw.TextStyle(
                color: textColor,
                fontSize: 11,
                fontWeight: strong ? pw.FontWeight.bold : pw.FontWeight.normal,
              ),
              textAlign: pw.TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }

  static List<pw.Widget> _buildFeaturedEstimateBody({
    required SalesDocument estimate,
    required Customer customer,
    required List<DocumentLine> details,
    required CompanyProfile company,
    required _DocumentPdfTheme pdfTheme,
    required NumberFormat currency,
    required DateFormat dateFormat,
    required bool isEnglish,
    required pw.ImageProvider? logoProvider,
    required Map<String, pw.ImageProvider?> productImagesById,
    required double fontScale,
    required double logoExtent,
  }) {
    final effectiveTerms = _withPaymentInstructions(
      _effectiveEstimateRichText(estimate.terms, company.termsDefault),
      estimate,
      company,
    );
    final effectiveNotes = _effectiveEstimateRichText(
      estimate.notes,
      company.notesDefault,
    );
    final effectiveFooter = _effectiveEstimateRichText(
      estimate.footer,
      company.footerDefault,
    );
    final primary = pdfTheme.primary;
    final secondary = pdfTheme.secondary;
    final dark = pdfTheme.textPrimary;
    final rows = details.isEmpty ? <DocumentLine?>[null] : details;
    final orderNumber = estimate.poNumber.trim();
    final companyBlockLines = _companyBlockLines(company);
    final clientBlockLines = _clientBlockLines(customer);

    return [
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  estimate.kind.label.toUpperCase(),
                  style: pw.TextStyle(
                    color: primary,
                    fontSize: 24 * fontScale,
                    fontWeight: pw.FontWeight.bold,
                    letterSpacing: 0.8,
                  ),
                ),
                pw.SizedBox(height: 6),
                pw.Container(width: 96, height: 2, color: secondary),
                pw.SizedBox(height: 8),
                if (logoProvider != null)
                  pw.Container(
                    width: logoExtent,
                    height: logoExtent,
                    margin: const pw.EdgeInsets.only(bottom: 8),
                    child: pw.Image(logoProvider, fit: pw.BoxFit.contain),
                  ),
                pw.Text(
                  company.tradeName.trim().toUpperCase(),
                  style: pw.TextStyle(
                    color: dark,
                    fontSize: 12,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 8),
                pw.Text(
                  '${'Folio'} ${estimate.folio} • ${dateFormat.format(estimate.issueDate)}',
                  style: pw.TextStyle(
                    color: secondary,
                    fontSize: 10.5,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 8),
                for (final line in companyBlockLines.take(5))
                  pw.Text(
                    line,
                    style: pw.TextStyle(color: dark, fontSize: 9.5),
                  ),
              ],
            ),
          ),
        ],
      ),
      pw.SizedBox(height: 14),
      pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          color: pdfTheme.surface,
          border: pw.Border.all(color: pdfTheme.border),
        ),
        child: pw.Row(
          children: [
            pw.Expanded(
              child: pw.Text(
                '${'Client'}: ${customer.name.trim().isEmpty ? '-' : customer.name.trim()} · ${'Order'}: $orderNumber',
                style: pw.TextStyle(
                  color: dark,
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
            pw.Text(
              currency.format(estimate.total),
              style: pw.TextStyle(
                color: secondary,
                fontSize: 18,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
      if (clientBlockLines.isNotEmpty)
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 6),
          child: pw.Wrap(
            spacing: 12,
            runSpacing: 4,
            children: clientBlockLines
                .take(6)
                .map(
                  (line) => pw.Text(
                    line,
                    style: pw.TextStyle(color: dark, fontSize: 9.5),
                  ),
                )
                .toList(growable: false),
          ),
        ),
      pw.SizedBox(height: 12),
      pw.Table(
        border: pw.TableBorder.all(color: pdfTheme.border),
        columnWidths: {
          0: const pw.FlexColumnWidth(0.8),
          1: const pw.FlexColumnWidth(3),
          2: const pw.FlexColumnWidth(1.4),
          3: const pw.FlexColumnWidth(1.2),
          4: const pw.FlexColumnWidth(1.6),
        },
        children: [
          pw.TableRow(
            decoration: pw.BoxDecoration(color: pdfTheme.surface),
            children: [
              _cell('NO', header: true, color: dark),
              _cell('DESCRIPTION', header: true, color: dark),
              _cell('PRICE', header: true, color: dark),
              _cell('QTY', header: true, color: dark),
              _cell(
                'TOTAL',
                header: true,
                color: dark,
                align: pw.TextAlign.right,
              ),
            ],
          ),
          for (var i = 0; i < rows.length; i++)
            pw.TableRow(
              decoration: pw.BoxDecoration(
                color: i.isEven ? pdfTheme.surface : pdfTheme.background,
              ),
              children: [
                _cell('${i + 1}', color: dark),
                _cellWithThumbnail(
                  rows[i]?.description ?? '-',
                  thumbnail: rows[i] == null
                      ? null
                      : productImagesById[rows[i]!.productId],
                  color: dark,
                ),
                _cell(
                  rows[i] == null ? '-' : currency.format(rows[i]!.unitPrice),
                  color: dark,
                ),
                _cell(
                  rows[i] == null ? '-' : _compactNumber(rows[i]!.quantity),
                  color: dark,
                ),
                _cell(
                  rows[i] == null ? '-' : currency.format(rows[i]!.amount),
                  color: dark,
                  align: pw.TextAlign.right,
                  fontWeight: pw.FontWeight.bold,
                ),
              ],
            ),
        ],
      ),
      pw.SizedBox(height: 12),
      pw.Row(
        children: [
          pw.Expanded(
            child: pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: pdfTheme.accentPanel,
                border: pw.Border.all(color: pdfTheme.border),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Quote details',
                    style: pw.TextStyle(
                      color: secondary,
                      fontWeight: pw.FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    '${'Issue date'}: ${dateFormat.format(estimate.issueDate)}',
                    style: pw.TextStyle(color: dark, fontSize: 10),
                  ),
                  pw.Text(
                    '${estimate.isInvoice ? 'Due date' : 'Valid until'}: ${dateFormat.format(estimate.dueDate)}',
                    style: pw.TextStyle(color: dark, fontSize: 10),
                  ),
                  if (customer.email.trim().isNotEmpty)
                    pw.Text(
                      '${'Email'}: ${customer.email.trim()}',
                      style: pw.TextStyle(color: dark, fontSize: 10),
                    ),
                  if (customer.phone.trim().isNotEmpty)
                    pw.Text(
                      '${'Phone'}: ${customer.phone.trim()}',
                      style: pw.TextStyle(color: dark, fontSize: 10),
                    ),
                ],
              ),
            ),
          ),
          pw.SizedBox(width: 12),
          pw.SizedBox(
            width: 240,
            child: pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: pdfTheme.accentPanel,
                border: pw.Border.all(color: pdfTheme.border),
              ),
              child: pw.Column(
                children: [
                  for (final line in _summaryLines(estimate, currency))
                    _minimalSummaryRow(
                      line.label.toUpperCase(),
                      line.value,
                      dark,
                      strong: line.strong,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
      pw.SizedBox(height: 10),
      pw.Text(
        '${estimate.isInvoice ? 'Due date' : 'Valid until'}: ${dateFormat.format(estimate.dueDate)}',
        style: pw.TextStyle(color: dark, fontSize: 10),
      ),
      ..._buildRichTextSection(
        label: 'Terms',
        stored: effectiveTerms,
        labelStyle: pw.TextStyle(
          fontSize: 10,
          fontWeight: pw.FontWeight.bold,
          color: dark,
        ),
        contentStyle: pw.TextStyle(fontSize: 10, color: dark),
      ),
      ..._buildRichTextSection(
        label: 'Notes',
        stored: effectiveNotes,
        labelStyle: pw.TextStyle(
          fontSize: 10,
          fontWeight: pw.FontWeight.bold,
          color: dark,
        ),
        contentStyle: pw.TextStyle(fontSize: 10, color: dark),
      ),
      if (richTextPlainTextFromStoragePure(effectiveFooter).isNotEmpty) ...[
        pw.SizedBox(height: 14),
        _buildRichTextDocument(
          effectiveFooter,
          baseStyle: pw.TextStyle(fontSize: 9.5, color: pdfTheme.textMuted),
        ),
      ],
    ];
  }

  static List<pw.Widget> _buildEditorialEstimateBody({
    required SalesDocument estimate,
    required Customer customer,
    required List<DocumentLine> details,
    required CompanyProfile company,
    required _DocumentPdfTheme pdfTheme,
    required NumberFormat currency,
    required DateFormat dateFormat,
    required bool isEnglish,
    required pw.ImageProvider? logoProvider,
    required Map<String, pw.ImageProvider?> productImagesById,
    required double fontScale,
    required double logoExtent,
  }) {
    final effectiveTerms = _withPaymentInstructions(
      _effectiveEstimateRichText(estimate.terms, company.termsDefault),
      estimate,
      company,
    );
    final effectiveNotes = _effectiveEstimateRichText(
      estimate.notes,
      company.notesDefault,
    );
    final effectiveFooter = _effectiveEstimateRichText(
      estimate.footer,
      company.footerDefault,
    );
    final ink = pdfTheme.textPrimary;
    final secondary = pdfTheme.secondary;
    final containerBg = _mix(secondary, pdfTheme.background, 0.975);
    final tableHeaderBg = _mix(secondary, pdfTheme.background, 0.965);
    final rows = details.isEmpty ? <DocumentLine?>[null] : details;
    final orderNumber = estimate.poNumber.trim();
    final companyBlockLines = _companyBlockLines(company);
    final clientBlockLines = _clientBlockLines(customer);

    return [
      pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.only(bottom: 10),
        decoration: pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: secondary, width: 1)),
        ),
        child: pw.Column(
          children: [
            if (logoProvider != null)
              pw.Container(
                width: (logoExtent * 1.15).clamp(44, 180),
                height: (logoExtent * 1.15).clamp(44, 180),
                margin: const pw.EdgeInsets.only(bottom: 8),
                child: pw.Image(logoProvider, fit: pw.BoxFit.contain),
              ),
            if (companyBlockLines.isNotEmpty) pw.SizedBox(height: 4),
            for (final line in companyBlockLines.take(5))
              pw.Text(
                line,
                style: pw.TextStyle(color: pdfTheme.textMuted, fontSize: 9.3),
              ),
          ],
        ),
      ),
      pw.SizedBox(height: 12),
      pw.Row(
        children: [
          pw.Expanded(
            child: pw.Text(
              '${estimate.kind.label} ${estimate.folio}',
              style: pw.TextStyle(
                color: secondary,
                fontSize: 15,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
          pw.Text(
            dateFormat.format(estimate.issueDate),
            style: pw.TextStyle(color: ink, fontSize: 10.5),
          ),
        ],
      ),
      pw.SizedBox(height: 4),
      pw.Text(
        '${'For'}: ${customer.name.trim().isEmpty ? '-' : customer.name.trim()} • ${'Order'}: $orderNumber',
        style: pw.TextStyle(color: ink, fontSize: 11),
      ),
      pw.SizedBox(height: 4),
      if (clientBlockLines.isNotEmpty)
        pw.Wrap(
          spacing: 10,
          runSpacing: 4,
          children: clientBlockLines
              .take(6)
              .map(
                (line) => pw.Text(
                  line,
                  style: pw.TextStyle(color: pdfTheme.textMuted, fontSize: 9.5),
                ),
              )
              .toList(growable: false),
        ),
      pw.SizedBox(height: 4),
      if (customer.email.trim().isNotEmpty)
        pw.Text(
          '${'Email'}: ${customer.email.trim()}',
          style: pw.TextStyle(color: pdfTheme.textMuted, fontSize: 10),
        ),
      if (customer.phone.trim().isNotEmpty)
        pw.Text(
          '${'Phone'}: ${customer.phone.trim()}',
          style: pw.TextStyle(color: pdfTheme.textMuted, fontSize: 10),
        ),
      pw.SizedBox(height: 12),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: containerBg,
                border: pw.Border.all(color: pdfTheme.border),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Company data',
                    style: pw.TextStyle(
                      color: ink,
                      fontSize: 10.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  for (final line in companyBlockLines.take(6))
                    pw.Text(
                      line,
                      style: pw.TextStyle(color: ink, fontSize: 9.5),
                    ),
                ],
              ),
            ),
          ),
          pw.SizedBox(width: 10),
          pw.SizedBox(
            width: 250,
            child: pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: containerBg,
                border: pw.Border.all(color: pdfTheme.border),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Quote data',
                    style: pw.TextStyle(
                      color: secondary,
                      fontSize: 10.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    '${'Order number'}: $orderNumber',
                    style: pw.TextStyle(color: ink, fontSize: 9.8),
                  ),
                  pw.Text(
                    '${'Issue date'}: ${dateFormat.format(estimate.issueDate)}',
                    style: pw.TextStyle(color: ink, fontSize: 9.8),
                  ),
                  pw.Text(
                    '${estimate.isInvoice ? 'Due date' : 'Valid until'}: ${dateFormat.format(estimate.dueDate)}',
                    style: pw.TextStyle(color: ink, fontSize: 9.8),
                  ),
                  pw.Text(
                    '${'Total quoted'}: ${currency.format(estimate.total)}',
                    style: pw.TextStyle(
                      color: secondary,
                      fontSize: 9.8,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      pw.SizedBox(height: 12),
      pw.Table(
        border: pw.TableBorder(
          horizontalInside: pw.BorderSide(color: pdfTheme.border),
        ),
        columnWidths: {
          0: const pw.FlexColumnWidth(0.8),
          1: const pw.FlexColumnWidth(3.2),
          2: const pw.FlexColumnWidth(1.3),
          3: const pw.FlexColumnWidth(1.1),
          4: const pw.FlexColumnWidth(1.7),
        },
        children: [
          pw.TableRow(
            decoration: pw.BoxDecoration(color: tableHeaderBg),
            children: [
              _cell('N°', header: true, color: ink),
              _cell('ITEM', header: true, color: ink),
              _cell('UNIT', header: true, color: ink),
              _cell('QTY', header: true, color: ink),
              _cell(
                'TOTAL',
                header: true,
                color: ink,
                align: pw.TextAlign.right,
              ),
            ],
          ),
          for (var i = 0; i < rows.length; i++)
            pw.TableRow(
              children: [
                _cell('${i + 1}', color: ink),
                _cellWithThumbnail(
                  rows[i]?.concept.trim().isNotEmpty == true
                      ? rows[i]!.concept
                      : (rows[i]?.description ?? '-'),
                  thumbnail: rows[i] == null
                      ? null
                      : productImagesById[rows[i]!.productId],
                  color: ink,
                ),
                _cell(
                  rows[i] == null ? '-' : currency.format(rows[i]!.unitPrice),
                  color: ink,
                ),
                _cell(
                  rows[i] == null ? '-' : _compactNumber(rows[i]!.quantity),
                  color: ink,
                ),
                _cell(
                  rows[i] == null ? '-' : currency.format(rows[i]!.amount),
                  color: ink,
                  align: pw.TextAlign.right,
                  fontWeight: pw.FontWeight.bold,
                ),
              ],
            ),
        ],
      ),
      pw.SizedBox(height: 12),
      pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Container(
          width: 230,
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            color: containerBg,
            border: pw.Border.all(color: pdfTheme.border),
          ),
          child: pw.Column(
            children: [
              for (final line in _summaryLines(estimate, currency))
                _minimalSummaryRow(
                  line.label.toUpperCase(),
                  line.value,
                  ink,
                  strong: line.strong,
                ),
            ],
          ),
        ),
      ),
      pw.SizedBox(height: 14),
      pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          color: containerBg,
          border: pw.Border.all(color: pdfTheme.border),
        ),
        child: pw.Row(
          children: [
            pw.Expanded(
              child: pw.Text(
                '${'Issue date'}: ${dateFormat.format(estimate.issueDate)}',
                style: pw.TextStyle(color: ink, fontSize: 10),
              ),
            ),
            pw.Expanded(
              child: pw.Text(
                '${estimate.isInvoice ? 'Due date' : 'Valid until'}: ${dateFormat.format(estimate.dueDate)}',
                style: pw.TextStyle(color: ink, fontSize: 10),
                textAlign: pw.TextAlign.right,
              ),
            ),
          ],
        ),
      ),
      ..._buildRichTextSection(
        label: 'Terms',
        stored: effectiveTerms,
        labelStyle: pw.TextStyle(
          fontSize: 10,
          fontWeight: pw.FontWeight.bold,
          color: ink,
        ),
        contentStyle: pw.TextStyle(fontSize: 10, color: ink),
      ),
      ..._buildRichTextSection(
        label: 'Notes',
        stored: effectiveNotes,
        labelStyle: pw.TextStyle(
          fontSize: 10,
          fontWeight: pw.FontWeight.bold,
          color: ink,
        ),
        contentStyle: pw.TextStyle(fontSize: 10, color: ink),
      ),
      if (richTextPlainTextFromStoragePure(effectiveFooter).isNotEmpty) ...[
        pw.SizedBox(height: 14),
        _buildRichTextDocument(
          effectiveFooter,
          baseStyle: pw.TextStyle(fontSize: 9.5, color: pdfTheme.textMuted),
        ),
      ],
    ];
  }

  static List<pw.Widget> _buildIndustrialEstimateBody({
    required SalesDocument estimate,
    required Customer customer,
    required List<DocumentLine> details,
    required CompanyProfile company,
    required _DocumentPdfTheme pdfTheme,
    required NumberFormat currency,
    required DateFormat dateFormat,
    required bool isEnglish,
    required pw.ImageProvider? logoProvider,
    required Map<String, pw.ImageProvider?> productImagesById,
    required double fontScale,
    required double logoExtent,
  }) {
    final effectiveTerms = _withPaymentInstructions(
      _effectiveEstimateRichText(estimate.terms, company.termsDefault),
      estimate,
      company,
    );
    final effectiveNotes = _effectiveEstimateRichText(
      estimate.notes,
      company.notesDefault,
    );
    final effectiveFooter = _effectiveEstimateRichText(
      estimate.footer,
      company.footerDefault,
    );
    final headerBlue = pdfTheme.primary;
    final stripeBlue = pdfTheme.accentPanel;
    final lightBorder = pdfTheme.border;
    final lineGray = pdfTheme.rule;
    final textDark = pdfTheme.textPrimary;
    final muted = pdfTheme.textMuted;
    final onHeader = _contrastColor(headerBlue);
    final rows = details.isEmpty ? <DocumentLine?>[null] : details;
    final orderNumber = estimate.poNumber.trim();
    final companyBlockLines = _companyBlockLines(company);
    final clientBlockLines = _clientBlockLines(customer);
    final leftContact = <String>[
      if (company.phone.trim().isNotEmpty) company.phone.trim(),
      if (company.email.trim().isNotEmpty) company.email.trim(),
      if (company.addressComplete.trim().isNotEmpty)
        company.addressComplete.trim(),
    ];

    return [
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Expanded(
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                if (logoProvider != null)
                  pw.Container(
                    width: logoExtent,
                    height: logoExtent,
                    alignment: pw.Alignment.center,
                    child: pw.Image(logoProvider, fit: pw.BoxFit.contain),
                  ),
                if (logoProvider != null) pw.SizedBox(width: 10),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        company.tradeName.trim().toUpperCase(),
                        style: pw.TextStyle(
                          color: textDark,
                          fontWeight: pw.FontWeight.bold,
                          fontSize: 17 * fontScale,
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      if (companyBlockLines.isNotEmpty) pw.SizedBox(height: 3),
                      for (final line in companyBlockLines.take(4))
                        pw.Text(
                          line,
                          style: pw.TextStyle(color: muted, fontSize: 9.2),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(width: 14),
          pw.Text(
            'INVOICE',
            style: pw.TextStyle(
              color: headerBlue,
              fontWeight: pw.FontWeight.bold,
              fontSize: 26 * fontScale,
              letterSpacing: 1.4,
            ),
          ),
        ],
      ),
      pw.SizedBox(height: 8),
      pw.Row(
        children: [
          pw.Expanded(
            child: pw.Container(
              height: 2,
              color: lineGray,
              child: pw.Align(
                alignment: pw.Alignment.centerLeft,
                child: pw.Container(width: 42, color: headerBlue),
              ),
            ),
          ),
          pw.SizedBox(width: 10),
          pw.Text(
            company.website.trim().toUpperCase(),
            style: pw.TextStyle(
              color: textDark,
              fontSize: 10 * fontScale,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ],
      ),
      pw.SizedBox(height: 22),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'Invoice to :',
                  style: pw.TextStyle(
                    color: textDark,
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 5),
                pw.Text(
                  customer.name.trim().isEmpty ? '-' : customer.name.trim(),
                  style: pw.TextStyle(
                    color: textDark,
                    fontSize: 15,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 6),
                if (customer.phone.trim().isNotEmpty)
                  pw.Text(
                    customer.phone.trim(),
                    style: pw.TextStyle(color: muted, fontSize: 10),
                  ),
                if (customer.email.trim().isNotEmpty)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 2),
                    child: pw.Text(
                      customer.email.trim(),
                      style: pw.TextStyle(color: muted, fontSize: 10),
                    ),
                  ),
                if (customer.address.trim().isNotEmpty)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 2),
                    child: pw.Text(
                      customer.address.trim(),
                      style: pw.TextStyle(color: muted, fontSize: 10),
                    ),
                  ),
              ],
            ),
          ),
          pw.SizedBox(width: 22),
          pw.SizedBox(
            width: 210,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  '${'Invoice no'} : ${estimate.folio}',
                  style: pw.TextStyle(
                    color: textDark,
                    fontSize: 13,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 5),
                pw.Text(
                  '${'Order number'} : $orderNumber',
                  style: pw.TextStyle(color: textDark, fontSize: 10.5),
                ),
                pw.SizedBox(height: 3),
                pw.Text(
                  dateFormat.format(estimate.issueDate),
                  style: pw.TextStyle(color: textDark, fontSize: 11),
                ),
                pw.Text(
                  '${'Due'}: ${dateFormat.format(estimate.dueDate)}',
                  style: pw.TextStyle(color: muted, fontSize: 10),
                ),
              ],
            ),
          ),
        ],
      ),
      if (clientBlockLines.isNotEmpty)
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 8),
          child: pw.Wrap(
            spacing: 10,
            runSpacing: 4,
            children: clientBlockLines
                .take(6)
                .map(
                  (line) => pw.Text(
                    line,
                    style: pw.TextStyle(color: muted, fontSize: 9.6),
                  ),
                )
                .toList(growable: false),
          ),
        ),
      pw.SizedBox(height: 14),
      _buildIndustrialTable(
        rows: rows,
        currency: currency,
        headerBlue: headerBlue,
        headerTextColor: onHeader,
        surfaceColor: pdfTheme.surface,
        stripeBlue: stripeBlue,
        borderColor: lightBorder,
        textColor: textDark,
        isEnglish: isEnglish,
        productImagesById: productImagesById,
      ),
      pw.SizedBox(height: 8),
      pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.SizedBox(
          width: 235,
          child: pw.Column(
            children: [
              for (final line in _summaryLines(estimate, currency))
                _industrialSummaryLine('${line.label} :', line.value, textDark),
            ],
          ),
        ),
      ),
      pw.SizedBox(height: 10),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                ..._buildRichTextSection(
                  label: 'Terms',
                  stored: effectiveTerms,
                  labelStyle: pw.TextStyle(
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                    color: textDark,
                  ),
                  contentStyle: pw.TextStyle(fontSize: 10, color: muted),
                ),
                ..._buildRichTextSection(
                  label: 'Notes',
                  stored: effectiveNotes,
                  labelStyle: pw.TextStyle(
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                    color: textDark,
                  ),
                  contentStyle: pw.TextStyle(fontSize: 10, color: muted),
                ),
              ],
            ),
          ),
          pw.SizedBox(width: 16),
          pw.SizedBox(
            width: 210,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  '${'Issue date'}: ${dateFormat.format(estimate.issueDate)}',
                  style: pw.TextStyle(color: textDark, fontSize: 10),
                  textAlign: pw.TextAlign.right,
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  '${estimate.isInvoice ? 'Due date' : 'Valid until'}: ${dateFormat.format(estimate.dueDate)}',
                  style: pw.TextStyle(color: textDark, fontSize: 10),
                  textAlign: pw.TextAlign.right,
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  '${'Order number'}: $orderNumber',
                  style: pw.TextStyle(color: muted, fontSize: 9.5),
                  textAlign: pw.TextAlign.right,
                ),
              ],
            ),
          ),
        ],
      ),
      pw.SizedBox(height: 14),
      pw.Row(
        children: [
          pw.Expanded(
            child: pw.Container(
              height: 2,
              color: lineGray,
              child: pw.Align(
                alignment: pw.Alignment.centerLeft,
                child: pw.Container(width: 42, color: headerBlue),
              ),
            ),
          ),
          pw.Container(width: 42, height: 2, color: headerBlue),
        ],
      ),
      pw.SizedBox(height: 8),
      pw.Wrap(
        spacing: 14,
        runSpacing: 6,
        children: leftContact
            .map(
              (line) => pw.Text(
                line,
                style: pw.TextStyle(color: muted, fontSize: 10.5),
              ),
            )
            .toList(growable: false),
      ),
      if (richTextPlainTextFromStoragePure(effectiveFooter).isNotEmpty) ...[
        pw.SizedBox(height: 12),
        _buildRichTextDocument(
          effectiveFooter,
          baseStyle: pw.TextStyle(fontSize: 9.2, color: muted),
        ),
      ],
    ];
  }

  static pw.Widget _buildIndustrialTable({
    required List<DocumentLine?> rows,
    required NumberFormat currency,
    required PdfColor headerBlue,
    required PdfColor headerTextColor,
    required PdfColor surfaceColor,
    required PdfColor stripeBlue,
    required PdfColor borderColor,
    required PdfColor textColor,
    required bool isEnglish,
    required Map<String, pw.ImageProvider?> productImagesById,
  }) {
    return pw.Table(
      border: pw.TableBorder.all(color: borderColor, width: 0.8),
      columnWidths: {
        0: const pw.FlexColumnWidth(0.6),
        1: const pw.FlexColumnWidth(3.1),
        2: const pw.FlexColumnWidth(1.0),
        3: const pw.FlexColumnWidth(1.5),
        4: const pw.FlexColumnWidth(1.5),
      },
      children: [
        pw.TableRow(
          decoration: pw.BoxDecoration(color: headerBlue),
          children: [
            _cell('NO', header: true, color: headerTextColor),
            _cell('DESCRIPTION', header: true, color: headerTextColor),
            _cell('QTY', header: true, color: headerTextColor),
            _cell('PRICE', header: true, color: headerTextColor),
            _cell(
              'TOTAL',
              header: true,
              color: headerTextColor,
              align: pw.TextAlign.right,
            ),
          ],
        ),
        for (var index = 0; index < rows.length; index++)
          pw.TableRow(
            decoration: pw.BoxDecoration(
              color: index.isEven ? surfaceColor : stripeBlue,
            ),
            children: [
              _cell('${index + 1}', color: textColor),
              _cellWithThumbnail(
                rows[index]?.concept.trim().isNotEmpty == true
                    ? rows[index]!.concept
                    : (rows[index]?.description ?? '-'),
                thumbnail: rows[index] == null
                    ? null
                    : productImagesById[rows[index]!.productId],
                color: textColor,
              ),
              _cell(
                rows[index] == null
                    ? '-'
                    : _compactNumber(rows[index]!.quantity),
                color: textColor,
              ),
              _cell(
                rows[index] == null
                    ? '-'
                    : currency.format(rows[index]!.unitPrice),
                color: textColor,
              ),
              _cell(
                rows[index] == null
                    ? '-'
                    : currency.format(rows[index]!.amount),
                color: textColor,
                align: pw.TextAlign.right,
                fontWeight: pw.FontWeight.bold,
              ),
            ],
          ),
      ],
    );
  }

  static pw.Widget _industrialSummaryLine(
    String label,
    String value,
    PdfColor textColor,
  ) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 4),
      child: pw.Row(
        children: [
          pw.Expanded(
            child: pw.Text(
              label,
              style: pw.TextStyle(color: textColor, fontSize: 11),
              textAlign: pw.TextAlign.right,
            ),
          ),
          pw.SizedBox(width: 10),
          pw.SizedBox(
            width: 80,
            child: pw.Text(
              value,
              textAlign: pw.TextAlign.right,
              style: pw.TextStyle(color: textColor, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}

class _DocumentPdfSourceData {
  _DocumentPdfSourceData({required this.customer, required this.details});

  final Customer customer;
  final List<DocumentLine> details;
}

class _DocumentPdfTheme {
  _DocumentPdfTheme({
    required this.primary,
    required this.secondary,
    required this.background,
    required this.surface,
    required this.accentPanel,
    required this.border,
    required this.rule,
    required this.ruleThickness,
    required this.radius,
    required this.textPrimary,
    required this.textMuted,
  });

  final PdfColor primary;
  final PdfColor secondary;
  final PdfColor background;
  final PdfColor surface;
  final PdfColor accentPanel;
  final PdfColor border;
  final PdfColor rule;
  final double ruleThickness;
  final double radius;
  final PdfColor textPrimary;
  final PdfColor textMuted;

  static _DocumentPdfTheme fromCompany(CompanyProfile company) {
    final rawPrimary = _safePdfHex(company.primaryColor, '#1E5BB8');
    final rawSecondary = _safePdfHex(company.secondaryColor, '#F04A2A');
    final baseBackground = _safePdfHex(company.backgroundColor, '#F7F9FC');
    final baseNeutral = _safePdfHex(company.neutralColor, '#1F2937');
    final basePrimary = _mix(rawPrimary, baseBackground, 0.08);
    final baseSecondary = _mix(rawSecondary, baseBackground, 0.16);
    return _DocumentPdfTheme(
      primary: basePrimary,
      secondary: baseSecondary,
      background: baseBackground,
      surface: _mix(baseBackground, baseSecondary, 0.985),
      accentPanel: _mix(baseSecondary, baseBackground, 0.955),
      border: _mix(baseNeutral, baseBackground, 0.82),
      rule: _mix(basePrimary, baseBackground, 0.48),
      ruleThickness: 1,
      radius: 8,
      textPrimary: baseNeutral,
      textMuted: _mix(baseNeutral, baseBackground, 0.55),
    );
  }
}

PdfColor _contrastColor(PdfColor color) {
  final luminance =
      0.299 * color.red + 0.587 * color.green + 0.114 * color.blue;
  return luminance > 0.55 ? PdfColor(0, 0, 0) : PdfColor(1, 1, 1);
}

String _normalizeThemePreset(String raw) {
  switch (raw.trim().toLowerCase()) {
    case 'corporativo':
    case 'corporate':
      return 'corporate';
    case 'industrial':
      return 'industrial';
    case 'minimal':
    case 'minimalista':
      return 'minimal';
    case 'destacado':
    case 'featured':
    case 'highlight':
      return 'featured';
    case 'editorial':
      return 'editorial';
    default:
      return 'corporate';
  }
}

SalesDocument _buildFastPreviewEstimate(SalesDocument source) {
  return SalesDocument.fromJson({
    ...source.toJson(),
    'notes': '',
    'private_notes': '',
    'terms': '',
    'footer': '',
    'lines': const <Map<String, dynamic>>[],
  }).withPayments(
    paidTotal: source.paidTotal,
    balanceTotal: source.balanceTotal,
  );
}

PdfColor _safePdfHex(String raw, String fallback) {
  var normalized = raw.trim();
  if (normalized.isEmpty) normalized = fallback;
  if (!normalized.startsWith('#')) normalized = '#$normalized';
  if (!RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(normalized)) {
    normalized = fallback;
  }
  return PdfColor.fromHex(normalized);
}

pw.Widget _buildPaidWatermark({
  required PdfPageFormat pageFormat,
  required bool isEnglish,
  required PdfColor background,
}) {
  final stampRed = PdfColor.fromHex('#C62828');
  final borderRed = _mix(stampRed, background, 0.18);
  final textRed = _mix(stampRed, background, 0.1);
  final width = (pageFormat.width * 0.62).clamp(260.0, 430.0).toDouble();
  final height = (width * 0.34).clamp(88.0, 138.0).toDouble();
  final label = 'PAID';

  return pw.Transform.rotate(
    angle: -math.pi / 7.2,
    child: pw.Container(
      width: width,
      height: height,
      alignment: pw.Alignment.center,
      decoration: pw.BoxDecoration(
        borderRadius: pw.BorderRadius.circular(10),
        border: pw.Border.all(color: borderRed, width: 6),
      ),
      child: pw.Container(
        margin: const pw.EdgeInsets.all(10),
        alignment: pw.Alignment.center,
        decoration: pw.BoxDecoration(
          borderRadius: pw.BorderRadius.circular(6),
          border: pw.Border.all(color: borderRed, width: 2.6),
        ),
        child: pw.Text(
          label,
          style: pw.TextStyle(
            color: textRed,
            fontWeight: pw.FontWeight.bold,
            fontSize: height * 0.48,
            letterSpacing: 2.2,
          ),
        ),
      ),
    ),
  );
}

PdfColor _mix(PdfColor a, PdfColor b, double t) {
  final clamped = t.clamp(0.0, 1.0);
  return PdfColor(
    a.red * (1 - clamped) + b.red * clamped,
    a.green * (1 - clamped) + b.green * clamped,
    a.blue * (1 - clamped) + b.blue * clamped,
  );
}

Future<pw.ImageProvider?> _loadLogoProvider(String rawUrl) async {
  final url = rawUrl.trim();
  if (url.isEmpty) return null;
  final existing = DocumentPdfEngine._logoCache[url];
  if (existing != null) {
    return existing;
  }
  final future = () async {
    try {
      return await DocumentPdfEngine._assets
          .loadImage(url)
          .timeout(const Duration(milliseconds: 450));
    } catch (_) {
      return null;
    }
  }();
  DocumentPdfEngine._logoCache[url] = future;
  return future;
}

Future<pw.ImageProvider?> _loadLogoProviderFast(String rawUrl) async {
  final url = rawUrl.trim();
  if (url.isEmpty) return null;
  final existing = DocumentPdfEngine._logoCache[url];
  if (existing == null) return null;
  try {
    return await existing.timeout(const Duration(milliseconds: 120));
  } catch (_) {
    return null;
  }
}

PdfPageFormat _pageFormatFromName(String raw) {
  switch (raw.trim().toLowerCase()) {
    case 'letter':
      return PdfPageFormat.letter;
    case 'legal':
      return PdfPageFormat.legal;
    case 'oficio':
      return PdfPageFormat(8.5 * PdfPageFormat.inch, 13 * PdfPageFormat.inch);
    case 'tabloid':
      return PdfPageFormat(11 * PdfPageFormat.inch, 17 * PdfPageFormat.inch);
    case 'a4':
    default:
      return PdfPageFormat.a4;
  }
}

PdfPageFormat _resolvePageFormat({
  required String pageSize,
  required String pageOrientation,
}) {
  final base = _pageFormatFromName(pageSize);
  if (_isHorizontalOrientation(pageOrientation)) {
    return PdfPageFormat(base.height, base.width);
  }
  return base;
}

bool _isHorizontalOrientation(String raw) {
  final normalized = raw.trim().toLowerCase();
  return normalized == 'horizontal' || normalized == 'landscape';
}

double _resolvePageMargin(PdfPageFormat pageFormat) {
  final shortSide = pageFormat.width < pageFormat.height
      ? pageFormat.width
      : pageFormat.height;
  if (shortSide <= 595) return 24;
  if (shortSide <= 650) return 26;
  if (shortSide <= 760) return 28;
  return 30;
}

double _resolveFontScale({
  required double documentFontSize,
  required PdfPageFormat pageFormat,
}) {
  final baseScale = (documentFontSize / 18).clamp(0.70, 1.45);
  final area = pageFormat.width * pageFormat.height;
  final a4Area = PdfPageFormat.a4.width * PdfPageFormat.a4.height;
  final pageScale = (area / a4Area).clamp(0.85, 1.40);
  final normalizedPageScale = math
      .sqrt(pageScale.toDouble())
      .clamp(0.92, 1.18)
      .toDouble();
  return (baseScale * normalizedPageScale).clamp(0.70, 1.55).toDouble();
}

double _resolveLogoExtent({
  required double logoSize,
  required String logoSizeMode,
  required PdfPageFormat pageFormat,
}) {
  final value = logoSize.clamp(1, 300).toDouble();
  final shortSide = pageFormat.width < pageFormat.height
      ? pageFormat.width
      : pageFormat.height;
  switch (logoSizeMode.trim().toLowerCase()) {
    case 'percent':
    case 'percentage':
    case 'porcentaje':
      return (shortSide * (value / 100) * 0.45).clamp(28, 180).toDouble();
    case 'px':
    default:
      return value.clamp(28, 180).toDouble();
  }
}

class _PdfRichTextLine {
  _PdfRichTextLine({required this.spans, required this.attributes});

  final List<_PdfRichTextSpan> spans;
  final Map<String, dynamic> attributes;
}

class _PdfRichTextSpan {
  _PdfRichTextSpan({required this.text, required this.attributes});

  final String text;
  final Map<String, dynamic> attributes;
}

// --- Localization without Flutter (same logic as app_localization.dart) ----

class _PdfLocale {
  const _PdfLocale(this.languageCode, [this.countryCode]);

  final String languageCode;
  final String? countryCode;
}

String _normalizeSupportedLanguageTag(String raw) => 'en-US';

_PdfLocale _localeFromLanguageTag(String raw) {
  final normalized = _normalizeSupportedLanguageTag(raw);
  final parts = normalized.split(RegExp(r'[-_]'));
  if (parts.length >= 2) {
    return _PdfLocale(parts[0], parts[1].toUpperCase());
  }
  return _PdfLocale(parts.first);
}

String _normalizeCurrencyCode(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return 'USD';
  final match = RegExp(r'^[A-Z]{3}').firstMatch(trimmed.toUpperCase());
  return match?.group(0) ?? 'USD';
}

/// "Sales tax (Austin, TX 8.25%)", or "Sales tax (exempt)".
/// Rows of the totals block. Discount and shipping only appear when used;
/// invoices always end with the balance due.
List<({String label, String value, bool strong})> _summaryLines(
  SalesDocument d,
  NumberFormat currency,
) {
  final invoice = d.isInvoice;
  return [
    (label: 'Subtotal', value: currency.format(d.subtotal), strong: false),
    if (d.discountTotal > 0.005)
      (
        label: 'Discount',
        value: '-${currency.format(d.discountTotal)}',
        strong: false,
      ),
    if (d.shippingAmount > 0.005)
      (
        label: d.shippingTaxable ? 'Shipping (taxable)' : 'Shipping',
        value: currency.format(d.shippingAmount),
        strong: false,
      ),
    (
      label: _salesTaxLabel(d),
      value: currency.format(d.taxTotal),
      strong: false,
    ),
    (label: 'Total', value: currency.format(d.total), strong: !invoice),
    if (invoice && d.paidTotal > 0.005)
      (
        label: 'Amount paid',
        value: '-${currency.format(d.paidTotal)}',
        strong: false,
      ),
    if (invoice)
      (
        label: 'Balance due',
        value: currency.format(d.isVoid ? 0 : d.balanceTotal),
        strong: true,
      ),
  ];
}

String _salesTaxLabel(SalesDocument document) {
  if (document.taxExempt) return 'Sales tax (exempt)';
  final rate = document.taxPercent;
  if (rate <= 0) return 'Sales tax';
  final pct = rate
      .toStringAsFixed(3)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
  final name = document.taxRateName.trim();
  return name.isEmpty ? 'Sales tax ($pct%)' : 'Sales tax ($name $pct%)';
}
