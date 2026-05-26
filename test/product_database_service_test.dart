import 'package:flutter_test/flutter_test.dart';
import 'package:label_scanner/services/embedding/bag_of_words_embedder.dart';
import 'package:label_scanner/services/product_database_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('seeds Product_Data from bundled products.json', () async {
    final dbService = ProductDatabaseService.instance;
    final db = await dbService.database;
    await db.delete(ProductDatabaseService.tableName);
    await dbService.seedFromAssets();

    final rows = await db.query(ProductDatabaseService.tableName);
    expect(rows.length, greaterThan(50));

    final embedder = BagOfWordsEmbedder(dimensions: 32);
    await dbService.ensureEmbeddings(embedder);
    final withBlob = await db.query(
      ProductDatabaseService.tableName,
      where: 'embedding IS NOT NULL',
    );
    expect(withBlob.length, rows.length);
  });
}
