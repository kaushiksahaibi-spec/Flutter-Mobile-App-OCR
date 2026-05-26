import 'dart:typed_data';

class EmbeddingCodec {
  EmbeddingCodec._();

  static Uint8List encode(List<double> vector) {
    final floats = Float32List.fromList(vector);
    return floats.buffer.asUint8List();
  }

  static List<double> decode(Uint8List bytes) {
    if (bytes.isEmpty) {
      return const [];
    }
    final aligned = bytes.buffer.asByteData(
      bytes.offsetInBytes,
      bytes.lengthInBytes,
    );
    final count = bytes.length ~/ 4;
    return List<double>.generate(
      count,
      (i) => aligned.getFloat32(i * 4, Endian.little),
    );
  }
}
