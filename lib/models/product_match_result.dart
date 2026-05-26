import 'dart:convert';

/// Structured catalog match shown in the label dialog.
class ProductMatchResult {
  const ProductMatchResult({
    required this.productName,
    required this.companyName,
    required this.quantity,
    required this.score,
    this.productId,
  });

  final String productName;
  final String companyName;
  final String quantity;
  final double score;
  final int? productId;

  Map<String, String> toStructuredMap() => {
        'product_name': productName,
        'company_name': companyName,
        'quantity': quantity,
      };

  String toStructuredJson() => jsonEncode(toStructuredMap());

  @override
  String toString() => toStructuredJson();
}
