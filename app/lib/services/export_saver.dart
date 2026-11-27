import 'export_saver_stub.dart'
    if (dart.library.js_interop) 'export_saver_web.dart'
    if (dart.library.io) 'export_saver_io.dart' as impl;

/// Menyimpan/mengunduh file teks (CSV) di Web maupun Desktop.
class ExportSaver {
  /// Simpan [content] sebagai file [filename] (UTF-8).
  /// Mengembalikan keterangan lokasi file atau nama unduhan bila berhasil.
  static Future<String> saveTextFile({
    required String filename,
    required String content,
    String mimeType = 'text/csv;charset=utf-8',
  }) {
    return impl.saveTextFileImpl(
      filename: filename,
      content: content,
      mimeType: mimeType,
    );
  }
}
