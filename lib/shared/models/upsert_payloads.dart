import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';

export 'package:invoicevelo/shared/models/domain_models.dart'
    show ProductComponentInput, ProductPriceRangeInput;

class ProductUpsertPayload {
  ProductUpsertPayload({
    this.id,
    required this.type,
    required this.name,
    required this.description,
    required this.basePrice,
    required this.baseCost,
    required this.autoCalculateBaseCost,
    required this.pricingMode,
    required this.defaultQuantity,
    required this.maxQuantity,
    required this.categoryName,
    required this.taxable,
    required this.measureUnit,
    required this.sku,
    required this.imageUrl,
    required this.active,
    required this.components,
    required this.rangePrices,
  });

  final String? id;
  final ProductType type;
  final String name;
  final String description;
  final double basePrice;
  final double baseCost;
  final bool autoCalculateBaseCost;
  final String pricingMode;
  final double? defaultQuantity;
  final double? maxQuantity;
  final String categoryName;
  final bool taxable;
  final String measureUnit;
  final String sku;
  final String imageUrl;
  final bool active;
  final List<ProductComponentInput> components;
  final List<ProductPriceRangeInput> rangePrices;
}

class DocumentLineInput {
  DocumentLineInput({
    required this.productId,
    required this.concept,
    required this.description,
    required this.unitPrice,
    required this.unit,
    this.discount = 0,
    required this.quantity,
    required this.taxable,
    required this.amount,
    required this.order,
  });

  final String? productId;
  final String concept;
  final String description;
  final double unitPrice;
  final String unit;
  final double discount;
  final double quantity;
  final bool taxable;
  final double amount;
  final int order;
}

class DocumentUpsertPayload {
  DocumentUpsertPayload({
    this.id,
    required this.kind,
    required this.customerId,
    required this.issueDate,
    required this.dueDate,
    required this.paymentTerms,
    required this.partialDeposit,
    required this.number,
    required this.poNumber,
    required this.discountType,
    required this.discountValue,
    required this.taxRateId,
    required this.taxRateName,
    required this.taxPercent,
    required this.shippingAmount,
    required this.shippingTaxable,
    required this.notes,
    required this.privateNotes,
    required this.terms,
    required this.footer,
    required this.status,
    required this.lines,
    this.sourceDocumentId = '',
  });

  final String? id;
  final DocumentKind kind;
  final String customerId;
  final DateTime issueDate;
  final DateTime dueDate;
  final PaymentTerms paymentTerms;
  final double partialDeposit;
  final String number;
  final String poNumber;

  /// 'amount' or 'percent'.
  final String discountType;
  final double discountValue;
  final String taxRateId;
  final String taxRateName;
  final double taxPercent;
  final double shippingAmount;
  final bool shippingTaxable;
  final String notes;
  final String privateNotes;
  final String terms;
  final String footer;
  final DocumentStatus status;
  final List<DocumentLineInput> lines;
  final String sourceDocumentId;
}
