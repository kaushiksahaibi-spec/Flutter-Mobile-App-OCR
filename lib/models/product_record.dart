/// Row from SQLite [Product_Data] (mirrors [products.json] fields).
class ProductRecord {
  const ProductRecord({
    required this.id,
    required this.productName,
    required this.companyName,
    this.quantity,
    this.storeLocation,
    this.imagePath,
    required this.searchText,
    this.embedding,
  });

  final int id;
  final String productName;
  final String companyName;
  final String? quantity;
  final String? storeLocation;
  final String? imagePath;

  /// Concatenated text used for fuzzy + embedding indexing.
  final String searchText;

  /// L2-normalized MiniLM (or fallback) vector; null until computed.
  final List<double>? embedding;

  factory ProductRecord.fromJsonMap(Map<String, dynamic> json, {int? id}) {
    final productName = (json['product_name'] as String?)?.trim() ?? '';
    final companyName = (json['company_name'] as String?)?.trim() ?? '';
    final quantity = (json['quantity'] as String?)?.trim();
    final storeLocation = (json['store_location'] as String?)?.trim();
    final imagePath = (json['image_path'] as String?)?.trim();
    final searchText = _buildSearchText(
      productName: productName,
      companyName: companyName,
      quantity: quantity,
    );
    return ProductRecord(
      id: id ?? 0,
      productName: productName,
      companyName: companyName,
      quantity: quantity?.isEmpty == true ? null : quantity,
      storeLocation: storeLocation?.isEmpty == true ? null : storeLocation,
      imagePath: imagePath?.isEmpty == true ? null : imagePath,
      searchText: searchText,
    );
  }

  static String _buildSearchText({
    required String productName,
    required String companyName,
    String? quantity,
  }) {
    final parts = <String>[productName, companyName];
    if (quantity != null && quantity.isNotEmpty) {
      parts.add(quantity);
    }
    return parts.join(' ').trim();
  }

  Map<String, dynamic> toJsonMap() => {
        'product_name': productName,
        'company_name': companyName,
        if (quantity != null) 'quantity': quantity,
        if (storeLocation != null) 'store_location': storeLocation,
        if (imagePath != null) 'image_path': imagePath,
      };
}
