import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:label_scanner/models/product_record.dart';
import 'package:label_scanner/services/embedding/embedding_codec.dart';
import 'package:label_scanner/services/embedding/text_embedder.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

/// SQLite access for [Product_Data] seeded from [assets/data/products.json].
class ProductDatabaseService {
  ProductDatabaseService._();

  static final ProductDatabaseService instance = ProductDatabaseService._();

  static const String tableName = 'Product_Data';
  static const String assetPath = 'assets/data/products.json';

  Database? _db;

  Future<Database> get database async {
    final existing = _db;
    if (existing != null) {
      return existing;
    }
    final opened = await openDatabase(
      join(await getDatabasesPath(), 'label_scanner.db'),
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
CREATE TABLE $tableName (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  product_name TEXT NOT NULL,
  company_name TEXT NOT NULL,
  quantity TEXT,
  store_location TEXT,
  image_path TEXT,
  search_text TEXT NOT NULL,
  embedding BLOB
)
''');
      },
    );
    _db = opened;
    return opened;
  }

  Future<void> initialize({bool seedIfEmpty = true}) async {
    final db = await database;
    if (!seedIfEmpty) {
      return;
    }
    final count =
        Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM $tableName')) ??
            0;
    if (count > 0) {
      return;
    }
    await seedFromAssets();
  }

  Future<void> seedFromAssets() async {
    final raw = await rootBundle.loadString(assetPath);
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      throw StateError('products.json must be a JSON array');
    }
    final db = await database;
    final batch = db.batch();
    for (final item in decoded) {
      if (item is! Map<String, dynamic>) {
        continue;
      }
      final record = ProductRecord.fromJsonMap(item);
      batch.insert(tableName, {
        'product_name': record.productName,
        'company_name': record.companyName,
        'quantity': record.quantity,
        'store_location': record.storeLocation,
        'image_path': record.imagePath,
        'search_text': record.searchText,
      });
    }
    await batch.commit(noResult: true);
  }

  Future<List<ProductRecord>> fetchAll() async {
    final db = await database;
    final rows = await db.query(tableName, orderBy: 'id ASC');
    return rows.map(_rowToRecord).toList();
  }

  Future<void> ensureEmbeddings(TextEmbedder embedder) async {
    await embedder.ensureReady();
    final db = await database;
    final rows = await db.query(
      tableName,
      columns: ['id', 'search_text', 'embedding'],
    );
    for (final row in rows) {
      final blob = row['embedding'] as Uint8List?;
      if (blob != null && blob.isNotEmpty) {
        continue;
      }
      final id = row['id'] as int;
      final text = row['search_text'] as String;
      final vector = await embedder.embed(text);
      await db.update(
        tableName,
        {'embedding': EmbeddingCodec.encode(vector)},
        where: 'id = ?',
        whereArgs: [id],
      );
    }
  }

  ProductRecord _rowToRecord(Map<String, Object?> row) {
    final blob = row['embedding'];
    List<double>? embedding;
    if (blob is Uint8List && blob.isNotEmpty) {
      embedding = EmbeddingCodec.decode(blob);
    }
    return ProductRecord(
      id: row['id'] as int,
      productName: row['product_name'] as String,
      companyName: row['company_name'] as String,
      quantity: row['quantity'] as String?,
      storeLocation: row['store_location'] as String?,
      imagePath: row['image_path'] as String?,
      searchText: row['search_text'] as String,
      embedding: embedding,
    );
  }
}
