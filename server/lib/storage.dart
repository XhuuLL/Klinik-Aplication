import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared/shared.dart';

/// Data antrean yang disimpan ke file JSON.
class PersistedQueueData {
  final String date;
  final int version;
  final List<Ticket> tickets;
  final Map<int, String?> activeTicketByCounter;
  final Map<String, int> lastNumberByService;

  const PersistedQueueData({
    required this.date,
    required this.version,
    required this.tickets,
    required this.activeTicketByCounter,
    required this.lastNumberByService,
  });

  factory PersistedQueueData.fromJson(Map<String, dynamic> json) {
    final tickets = (json['tickets'] as List? ?? const [])
        .map((t) => Ticket.fromJson(t as Map<String, dynamic>))
        .toList();

    final activeRaw =
        (json['activeTicketByCounter'] as Map<String, dynamic>?) ?? const {};
    final activeMap = activeRaw.map(
      (k, v) => MapEntry(int.parse(k), v as String?),
    );

    final lastNumRaw =
        (json['lastNumberByService'] as Map<String, dynamic>?) ?? const {};
    final lastNumMap = lastNumRaw.map(
      (k, v) => MapEntry(k, (v as num).toInt()),
    );

    return PersistedQueueData(
      date: json['date'] as String,
      version: (json['version'] as num?)?.toInt() ?? 1,
      tickets: tickets,
      activeTicketByCounter: activeMap,
      lastNumberByService: lastNumMap,
    );
  }

  Map<String, dynamic> toJson() => {
        'date': date,
        'version': version,
        'tickets': tickets.map((t) => t.toJson()).toList(),
        'activeTicketByCounter': activeTicketByCounter.map(
          (k, v) => MapEntry(k.toString(), v),
        ),
        'lastNumberByService': lastNumberByService,
      };
}

/// Penyimpanan atomik JSON (tulis file sementara lalu rename) dan arsip harian.
class QueueStorage {
  final String dataDir;
  final String fileName;

  int _tmpCounter = 0;
  Future<void> _writeQueue = Future.value();

  QueueStorage({
    required this.dataDir,
    this.fileName = 'antrean.json',
  });

  String get _sep => Platform.pathSeparator;

  File get dataFile => File('$dataDir$_sep$fileName');

  Directory get archiveDir => Directory('$dataDir${_sep}archive');

  /// Muat data tersimpan secara sinkron saat startup.
  /// Mengembalikan null jika file belum ada.
  PersistedQueueData? loadSync() {
    if (!dataFile.existsSync()) return null;
    final raw = dataFile.readAsStringSync().trim();
    if (raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Isi file antrean bukan objek JSON.');
    }
    return PersistedQueueData.fromJson(decoded);
  }

  /// Simpan data secara sinkron dan atomik (temp file -> flush -> rename).
  void saveAtomicSync(PersistedQueueData data) {
    _writeAtomicFileSync(dataFile, data.toJson());
  }

  /// Antrekan penyimpanan asinkron secara berurutan agar tidak saling menimpa.
  Future<void> saveAtomic(PersistedQueueData data) {
    final encoded = _encodePretty(data.toJson());
    _writeQueue = _writeQueue.then((_) async {
      await _writeAtomicString(dataFile, encoded);
    });
    return _writeQueue;
  }

  /// Arsipkan data hari sebelumnya secara sinkron.
  void archiveDaySync(PersistedQueueData oldData) {
    final target = _nextArchiveFile(oldData.date);
    _writeAtomicFileSync(target, oldData.toJson());
  }

  /// Arsipkan data hari sebelumnya ke antrean penulisan asinkron.
  Future<void> archiveDay(PersistedQueueData oldData) {
    final encoded = _encodePretty(oldData.toJson());
    _writeQueue = _writeQueue.then((_) async {
      final target = _nextArchiveFile(oldData.date);
      await _writeAtomicString(target, encoded);
    });
    return _writeQueue;
  }

  /// Tunggu semua penulisan tertunda selesai (berguna saat shutdown / test).
  Future<void> flush() => _writeQueue;

  /// Bersihkan resource penyimpanan saat server berhenti.
  Future<void> dispose() => flush();

  /// Hook penyimpanan ketika tiket baru dibuat (default: simpan snapshot penuh).
  Future<void> saveTicketCreated(PersistedQueueData snapshot, Ticket ticket) =>
      saveAtomic(snapshot);

  /// Hook penyimpanan ketika tiket dipanggil (`callNext` / `callSpecific`).
  /// Subclass database menjalankan transaksi SQL + row locking di sini.
  Future<void> saveCallTransition(
    PersistedQueueData snapshot, {
    required int counterNumber,
    required Ticket calledTicket,
    String? completedTicketId,
    DateTime? completedAt,
  }) =>
      saveAtomic(snapshot);

  /// Hook penyimpanan ketika status/waktu tiket diperbarui (`recall`, `skip`, `complete`).
  Future<void> saveTicketStatusChange(
    PersistedQueueData snapshot,
    Ticket ticket,
  ) =>
      saveAtomic(snapshot);

  File _nextArchiveFile(String date) {
    final baseName = fileName.endsWith('.json')
        ? fileName.substring(0, fileName.length - 5)
        : fileName;
    var candidate = File('${archiveDir.path}$_sep$baseName-$date.json');
    var suffix = 1;
    while (candidate.existsSync()) {
      candidate = File('${archiveDir.path}$_sep$baseName-$date-$suffix.json');
      suffix++;
    }
    return candidate;
  }

  String _encodePretty(Map<String, dynamic> json) {
    return const JsonEncoder.withIndent('  ').convert(json);
  }

  void _writeAtomicFileSync(File target, Map<String, dynamic> json) {
    final encoded = _encodePretty(json);
    target.parent.createSync(recursive: true);
    final tmp = File('${target.path}.tmp.$pid.${_tmpCounter++}');
    try {
      tmp.writeAsStringSync(encoded, flush: true);
      tmp.renameSync(target.path);
    } catch (e) {
      if (tmp.existsSync()) {
        try {
          tmp.deleteSync();
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<void> _writeAtomicString(File target, String encoded) async {
    await target.parent.create(recursive: true);
    final tmp = File('${target.path}.tmp.$pid.${_tmpCounter++}');
    try {
      await tmp.writeAsString(encoded, flush: true);
      await tmp.rename(target.path);
    } catch (e) {
      if (await tmp.exists()) {
        try {
          await tmp.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }
}
