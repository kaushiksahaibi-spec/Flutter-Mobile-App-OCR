import 'package:flutter/material.dart';
import 'package:label_scanner/models/product_match_result.dart';

/// Displays structured catalog match JSON on the label-read dialog.
class ProductMatchPanel extends StatelessWidget {
  const ProductMatchPanel({
    super.key,
    required this.match,
    this.isLoading = false,
    this.errorMessage,
  });

  final ProductMatchResult? match;
  final bool isLoading;
  final String? errorMessage;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 20),
        Text(
          'Catalog match (SQLite + fuzzy + embeddings)',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (isLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (errorMessage != null)
          Text(
            errorMessage!,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
          )
        else if (match == null)
          Text(
            'No confident match in Product_Data catalog.',
            style: Theme.of(context).textTheme.bodyMedium,
          )
        else
          Card(
            elevation: 0,
            color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.35),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: SelectableText(
                match!.toStructuredJson(),
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      fontFamily: 'monospace',
                    ),
              ),
            ),
          ),
      ],
    );
  }
}
