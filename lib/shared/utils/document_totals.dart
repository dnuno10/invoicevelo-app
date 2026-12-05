/// US sales tax math for estimates and invoices.
///
/// Rules implemented:
/// * Sales tax is charged on the **taxable** subtotal only (lines flagged as
///   taxable, plus shipping when it is taxable in the state).
/// * A seller-provided discount reduces the taxable base. Document-level
///   discounts are prorated across lines by amount, so taxable and
///   non-taxable lines share it fairly.
/// * Exempt customers (valid certificate on file) pay no tax.
/// * Tax is computed once at document level and rounded half-up to the cent,
///   which is what state returns expect.
class DocumentTotals {
  const DocumentTotals({
    required this.subtotal,
    required this.discount,
    required this.taxableSubtotal,
    required this.tax,
    required this.shipping,
    required this.total,
  });

  /// Sum of line amounts (qty × price, after per-line discounts).
  final double subtotal;

  /// Document-level discount, already capped at [subtotal].
  final double discount;

  /// Base on which sales tax was charged.
  final double taxableSubtotal;
  final double tax;
  final double shipping;
  final double total;

  static const zero = DocumentTotals(
    subtotal: 0,
    discount: 0,
    taxableSubtotal: 0,
    tax: 0,
    shipping: 0,
    total: 0,
  );

  static DocumentTotals compute({
    required List<TotalsLine> lines,
    String discountType = 'amount',
    double discountValue = 0,
    double taxPercent = 0,
    double shipping = 0,
    bool shippingTaxable = false,
    bool taxExempt = false,
  }) {
    final subtotal = roundCents(
      lines.fold<double>(0, (sum, line) => sum + line.netAmount),
    );
    if (subtotal <= 0 && shipping <= 0) return zero;

    var discount = 0.0;
    if (discountValue > 0 && subtotal > 0) {
      discount = discountType == 'percent'
          ? subtotal * discountValue.clamp(0, 100) / 100
          : discountValue;
      discount = roundCents(discount.clamp(0, subtotal).toDouble());
    }

    final taxableLines = lines
        .where((l) => l.taxable)
        .fold<double>(0, (sum, l) => sum + l.netAmount);
    final discountShare = subtotal <= 0
        ? 0.0
        : discount * taxableLines / subtotal;
    final shippingAmount = shipping < 0 ? 0.0 : shipping;
    var taxable = taxableLines - discountShare;
    if (shippingTaxable) taxable += shippingAmount;
    taxable = roundCents(taxable.clamp(0, double.infinity).toDouble());

    final rate = taxExempt ? 0.0 : taxPercent.clamp(0, 100).toDouble();
    final tax = roundCents(taxable * rate / 100);
    final total = roundCents(subtotal - discount + shippingAmount + tax);

    return DocumentTotals(
      subtotal: subtotal,
      discount: discount,
      taxableSubtotal: taxExempt ? 0 : taxable,
      tax: tax,
      shipping: roundCents(shippingAmount),
      total: total,
    );
  }
}

class TotalsLine {
  const TotalsLine({
    required this.quantity,
    required this.unitPrice,
    this.discountPercent = 0,
    this.taxable = true,
  });

  final double quantity;
  final double unitPrice;
  final double discountPercent;
  final bool taxable;

  double get grossAmount => quantity * unitPrice;

  double get netAmount {
    final pct = discountPercent.clamp(0, 100);
    return roundCents(grossAmount * (1 - pct / 100));
  }
}

/// Half-up rounding to cents (avoids binary floating point surprises such as
/// 1.005 → 1.00).
double roundCents(double value) {
  final scaled = (value * 100);
  final rounded = value >= 0
      ? (scaled + 1e-9).roundToDouble()
      : -((-scaled + 1e-9).roundToDouble());
  return rounded / 100;
}
