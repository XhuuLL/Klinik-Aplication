import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mysql1/mysql1.dart';
import 'package:shared/shared.dart';

import 'storage.dart';

/// Konfigurasi koneksi database MySQL, dimuat dari variabel lingkungan / `.env`.
class DbConfig {
  final String host;
  final int port;
  final String user;
  final String password;
  final String database;

  const DbConfig({
    required this.host,
    required this.port,
    required this.user,
    required this.password,
    required this.database,
  });

  /// Muat dari variabel lingkungan sistem atau file `.env`.
  factory DbConfig.fromEnv([
    String envPath = '.env',
    Map<String, String>? environmentOverride,
  ]) {
    final env = <String, String>{};

    var file = File(envPath);
    if (!file.existsSync() && envPath == '.env') {
      final fallbackFile = File('server/.env');
      if (fallbackFile.existsSync()) {
        file = fallbackFile;
      }
    }

    if (file.existsSync()) {
      for (final line in file.readAsLinesSync()) {
        final trimmed = line.trim();
        if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
        final eqIdx = trimmed.indexOf('=');
        if (eqIdx < 1) continue;
        final key = trimmed.substring(0, eqIdx).trim();
        var val = trimmed.substring(eqIdx + 1).trim();
        if ((val.startsWith('"') && val.endsWith('"')) ||
            (val.startsWith("'") && val.endsWith("'"))) {
          if (val.length >= 2) {
            val = val.substring(1, val.length - 1);
          }
        }
        env[key] = val;
      }
    }

    final sysEnv = environmentOverride ?? Platform.environment;
    String get(String key, [String fallback = '']) =>
        sysEnv[key] ?? env[key] ?? fallback;

    final parsedPort = int.tryParse(get('DB_PORT', '3306'));
    final validPort =
        (parsedPort != null && parsedPort >= 1 && parsedPort <= 65535)
            ? parsedPort
            : 3306;

    return DbConfig(
      host: get('DB_HOST', '127.0.0.1'),
      port: validPort,
      user: get('DB_USER', 'root'),
      password: get('DB_PASSWORD', ''),
      database: get('DB_NAME', 'sim_antre'),
    );
  }

  ConnectionSettings toConnectionSettings() => ConnectionSettings(
        host: host,
        port: port,
        user: user,
        password: password.isEmpty ? null : password,
        db: database,
        timeout: const Duration(seconds: 5),
      );
}

class _TransactionConflictException implements Exception {
  final String message;
  const _TransactionConflictException(this.message);

  @override
  String toString() => message;
}

/// Penyimpanan MySQL untuk SIM-ANTRE.
///
/// Memakai query berparameter (`conn.query(sql, [params])`), transaksi SQL +
/// row locking (`SELECT ... FOR UPDATE`) saat pemanggilan antrean, serta
/// penanganan putus koneksi yang aman dengan penyambungan ulang otomatis.
class MysqlStorage extends QueueStorage {
  final DbConfig dbConfig;
  final Duration reconnectInterval;
  final Duration healthCheckInterval;
  final Future<void> Function()? onReconnected;
  final void Function(String message)? onDisconnected;
  final PersistedQueueData Function()? pendingSnapshotProvider;
  final void Function(String message, {bool isError})? _log;

  MySqlConnection? _conn;
  bool _connected = false;
  bool _disposed = false;
  bool _reconnecting = false;
  bool _needsFullSync = false;
  bool _loggedDisconnectNotice = false;
  PersistedQueueData? _pendingFullSync;
  Timer? _reconnectTimer;
  Timer? _healthCheckTimer;
  Future<void> _writeQueue = Future.value();

  MysqlStorage({
    required this.dbConfig,
    this.reconnectInterval = const Duration(seconds: 5),
    this.healthCheckInterval = const Duration(seconds: 15),
    this.onReconnected,
    this.onDisconnected,
    this.pendingSnapshotProvider,
    void Function(String message, {bool isError})? log,
  })  : _log = log,
        super(dataDir: 'data', fileName: 'antrean.json');

  bool get isConnected => _connected;
  bool get hasPendingSync => _needsFullSync;

  void _emitLog(String message, {bool isError = false}) {
    if (_log != null) {
      _log(message, isError: isError);
      return;
    }
    if (isError) {
      stderr.writeln(message);
    } else {
      stdout.writeln(message);
    }
  }

  /// Buka koneksi ke MySQL dan verifikasi dengan `SELECT 1`.
  Future<void> connect() async {
    if (_disposed) return;

    await _closeConnOnly();
    try {
      final conn = await MySqlConnection.connect(
        dbConfig.toConnectionSettings(),
      );
      if (_disposed) {
        await _safeCloseConn(conn);
        return;
      }

      // Verifikasi koneksi
      await conn.query('SELECT 1');

      _conn = conn;
      final wasDisconnected = _loggedDisconnectNotice;
      _connected = true;
      _loggedDisconnectNotice = false;
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      _startHealthCheckTimer();

      if (wasDisconnected) {
        _emitLog(
          '[MySQL] Berhasil tersambung kembali ke '
          '${dbConfig.database}@${dbConfig.host}:${dbConfig.port}.',
        );
      } else {
        _emitLog(
          '[MySQL] Terhubung ke ${dbConfig.database}@'
          '${dbConfig.host}:${dbConfig.port}.',
        );
      }
    } catch (e) {
      _handleConnectionLoss(e, duringConnect: true);
      rethrow;
    }
  }

  void _startHealthCheckTimer() {
    _healthCheckTimer?.cancel();
    if (_disposed || healthCheckInterval <= Duration.zero) return;

    _healthCheckTimer = Timer.periodic(healthCheckInterval, (_) async {
      if (_disposed || !_connected || _conn == null) return;
      try {
        await _conn!.query('SELECT 1');
      } catch (e) {
        _needsFullSync = true;
        _pendingFullSync ??= pendingSnapshotProvider?.call();
        _handleConnectionLoss(e);
      }
    });
  }

  void _scheduleReconnect() {
    if (_disposed ||
        _reconnectTimer != null ||
        reconnectInterval <= Duration.zero) {
      return;
    }

    _reconnectTimer = Timer.periodic(reconnectInterval, (_) async {
      if (_disposed || _reconnecting || _connected) return;
      _reconnecting = true;
      try {
        await connect();
        if (_disposed || !_connected) return;

        final latest = pendingSnapshotProvider?.call() ?? _pendingFullSync;
        if (_needsFullSync && latest != null) {
          await _enqueueSyncSnapshot(latest);
        }
        await onReconnected?.call();
      } catch (_) {
        // Pesan kegagalan sudah dicatat oleh connect(); tunggu siklus berikutnya.
      } finally {
        _reconnecting = false;
      }
    });
  }

  void _handleConnectionLoss(Object error, {bool duringConnect = false}) {
    final wasConnected = _connected;
    _connected = false;
    _healthCheckTimer?.cancel();
    _healthCheckTimer = null;

    if (!_loggedDisconnectNotice || wasConnected) {
      _loggedDisconnectNotice = true;
      final prefix = duringConnect
          ? '[MySQL] Gagal terhubung ke ${dbConfig.host}:${dbConfig.port} '
              '(database: ${dbConfig.database}).'
          : '[MySQL] Koneksi database terputus pada '
              '${dbConfig.host}:${dbConfig.port} (database: ${dbConfig.database}).';
      final msg =
          '$prefix Pastikan layanan MySQL (Laragon) aktif. Server tetap berjalan '
          'dan akan mencoba sambung ulang setiap ${reconnectInterval.inSeconds} detik. '
          'Detail: ${formatErrorMessage(error)}';
      _emitLog(msg, isError: true);
      onDisconnected?.call(msg);
    }

    unawaited(_closeConnOnly());
    _scheduleReconnect();
  }

  /// Format pesan kesalahan agar ringkas dan jelas untuk operator.
  static String formatErrorMessage(Object error) {
    if (error is SocketException) {
      return 'Tidak dapat menjangkau server MySQL (${error.message}).';
    }
    if (error is TimeoutException) {
      return 'Waktu tunggu koneksi MySQL habis.';
    }
    return error.toString();
  }

  /// Muat [AppConfig] dari tabel `pengaturan`, `layanan`, `ruangan`, dan `petugas`.
  Future<AppConfig> loadConfig() async {
    _ensureConnected();
    final conn = _conn!;

    final settingsResult = await conn.query(
      'SELECT kunci, nilai FROM pengaturan',
    );
    final settings = <String, String>{};
    for (final row in settingsResult) {
      final key = row['kunci']?.toString();
      final value = row['nilai']?.toString();
      if (key != null && value != null) {
        settings[key] = value;
      }
    }

    final svcResult = await conn.query(
      'SELECT id, kode, nama FROM layanan WHERE aktif = ? ORDER BY id',
      [1],
    );
    final services = <Service>[];
    final svcIdToCode = <int, String>{};
    for (final row in svcResult) {
      final id = row['id'] as int;
      final code = row['kode'].toString();
      final name = row['nama'].toString();
      svcIdToCode[id] = code;
      services.add(Service(code: code, name: name));
    }

    final roomResult = await conn.query(
      'SELECT r.nomor_loket, r.nama, r.layanan_id, '
      "CASE WHEN p.aktif = 1 THEN COALESCE(p.nama, '') ELSE '' END AS petugas_nama "
      'FROM ruangan r LEFT JOIN petugas p ON p.id = r.petugas_id '
      'WHERE r.aktif = ? ORDER BY r.nomor_loket',
      [1],
    );
    final counters = <Counter>[];
    for (final row in roomResult) {
      final layananId = row['layanan_id'] as int;
      final serviceCode = svcIdToCode[layananId];
      if (serviceCode == null) continue;
      counters.add(
        Counter(
          number: row['nomor_loket'] as int,
          name: row['nama'].toString(),
          officer: row['petugas_nama']?.toString() ?? '',
          serviceCode: serviceCode,
        ),
      );
    }

    final pinHash = settings['pin_hash'] ??
        sha256.convert(utf8.encode('1234')).toString();

    return AppConfig(
      clinicName: settings['nama_klinik'] ?? 'Klinik Paquito Subianto',
      clinicSubtitle:
          settings['subjudul_klinik'] ?? 'Fasilitas Tingkat Pertama',
      pin: pinHash,
      services: services,
      counters: counters,
      announcement: settings['pengumuman'] ?? '',
      operatingHoursStart: settings['jam_buka'] ?? '08:00',
      operatingHoursEnd: settings['jam_tutup'] ?? '16:00',
    );
  }

  /// Tidak dipakai pada mode MySQL; gunakan [loadAsync].
  @override
  PersistedQueueData? loadSync() => null;

  /// Muat data antrean hari ini (WIB) secara asinkron dengan query berparameter.
  Future<PersistedQueueData?> loadAsync() async {
    _ensureConnected();
    final conn = _conn!;
    final todayWib = WibTime.dateKey(DateTime.now());

    final svcResult = await conn.query('SELECT id, kode FROM layanan');
    final svcIdToCode = <int, String>{};
    for (final row in svcResult) {
      svcIdToCode[row['id'] as int] = row['kode'].toString();
    }

    final roomResult = await conn.query('SELECT id, nomor_loket FROM ruangan');
    final roomIdToLoket = <int, int>{};
    for (final row in roomResult) {
      roomIdToLoket[row['id'] as int] = row['nomor_loket'] as int;
    }

    final ticketResult = await conn.query(
      'SELECT id, layanan_id, urutan, nama_pasien, kategori, status, '
      'ruangan_id, diambil_pada, dipanggil_pada, selesai_pada '
      'FROM antrean WHERE tanggal = ? ORDER BY urutan ASC',
      [todayWib],
    );

    if (ticketResult.isEmpty) return null;

    final tickets = <Ticket>[];
    final activeByCounter = <int, String?>{};
    final lastNumByService = <String, int>{};

    for (final row in ticketResult) {
      final layananId = row['layanan_id'] as int;
      final serviceCode = svcIdToCode[layananId] ?? 'X';
      final urutan = row['urutan'] as int;
      final statusStr = row['status'].toString();
      final ruanganIdRaw = row['ruangan_id'];
      final counterNumber = ruanganIdRaw != null
          ? roomIdToLoket[ruanganIdRaw as int]
          : null;

      final rawName = row['nama_pasien']?.toString().trim();
      final patientName =
          (rawName == null || rawName.isEmpty) ? null : rawName;

      final createdAt = _parseDatetime(row['diambil_pada']);
      if (createdAt == null) continue;

      final status = TicketStatus.values.byName(statusStr);
      final ticket = Ticket(
        id: row['id'].toString(),
        serviceCode: serviceCode,
        number: urutan,
        category: categoryFromDb(row['kategori']?.toString()),
        patientName: patientName,
        status: status,
        createdAt: createdAt,
        calledAt: _parseDatetime(row['dipanggil_pada']),
        completedAt: _parseDatetime(row['selesai_pada']),
        counterNumber: counterNumber,
      );

      tickets.add(ticket);

      if (status == TicketStatus.called && counterNumber != null) {
        activeByCounter[counterNumber] = ticket.id;
      }

      final prev = lastNumByService[serviceCode] ?? 0;
      if (urutan > prev) lastNumByService[serviceCode] = urutan;
    }

    return PersistedQueueData(
      date: todayWib,
      version: 1,
      tickets: tickets,
      activeTicketByCounter: activeByCounter,
      lastNumberByService: lastNumByService,
    );
  }

  /// Simpan pembuatan tiket baru dalam transaksi SQL berparameter.
  @override
  Future<void> saveTicketCreated(PersistedQueueData snapshot, Ticket ticket) {
    return _enqueueTransaction(snapshot, (conn) async {
      final layananId = await _findLayananIdTx(conn, ticket.serviceCode);
      if (layananId == null) return;
      await _upsertTicketTx(
        conn,
        date: snapshot.date,
        layananId: layananId,
        ruanganId: null,
        petugasId: null,
        ticket: ticket,
      );
    });
  }

  /// Simpan pemanggilan tiket (`callNext` / `callSpecific`) dengan transaksi +
  /// `SELECT ... FOR UPDATE` agar satu nomor tidak pernah dipanggil dua loket.
  @override
  Future<void> saveCallTransition(
    PersistedQueueData snapshot, {
    required int counterNumber,
    required Ticket calledTicket,
    String? completedTicketId,
    DateTime? completedAt,
  }) {
    return _enqueueTransaction(snapshot, (conn) async {
      final roomRes = await conn.query(
        'SELECT r.id AS ruangan_id, r.petugas_id, r.layanan_id '
        'FROM ruangan r WHERE r.nomor_loket = ? LIMIT 1',
        [counterNumber],
      );
      if (roomRes.isEmpty) {
        await _syncSnapshotTx(conn, snapshot);
        return;
      }

      final roomRow = roomRes.first;
      final ruanganId = roomRow['ruangan_id'] as int;
      final petugasRaw = roomRow['petugas_id'];
      final petugasId = petugasRaw != null ? petugasRaw as int : null;
      final layananId = roomRow['layanan_id'] as int;

      // Kunci baris aktif & menunggu untuk layanan dan tanggal hari ini (row lock).
      final lockedRes = await conn.query(
        'SELECT id, status, ruangan_id FROM antrean '
        "WHERE tanggal = ? AND layanan_id = ? AND status IN ('waiting', 'called', 'skipped') "
        'FOR UPDATE',
        [snapshot.date, layananId],
      );

      final lockedRows = <String, ({String status, int? ruanganId})>{};
      for (final row in lockedRes) {
        final rIdRaw = row['ruangan_id'];
        lockedRows[row['id'].toString()] = (
          status: row['status'].toString(),
          ruanganId: rIdRaw != null ? rIdRaw as int : null,
        );
      }

      final closeTimeStr = formatMysqlDatetime(
        completedAt ?? calledTicket.calledAt ?? DateTime.now().toUtc(),
      );

      // Selesaikan tiket aktif sebelumnya pada loket ini.
      if (completedTicketId != null) {
        await conn.query(
          "UPDATE antrean SET status = 'done', selesai_pada = ? "
          "WHERE id = ? AND status = 'called'",
          [closeTimeStr, completedTicketId],
        );
      }

      // Pastikan tidak ada tiket 'called' lain yang tertinggal di loket yang sama.
      await conn.query(
        "UPDATE antrean SET status = 'done', selesai_pada = COALESCE(selesai_pada, ?) "
        "WHERE tanggal = ? AND ruangan_id = ? AND status = 'called' AND id <> ?",
        [closeTimeStr, snapshot.date, ruanganId, calledTicket.id],
      );

      final existing = lockedRows[calledTicket.id];
      if (existing != null) {
        if (existing.status == 'called' &&
            existing.ruanganId != null &&
            existing.ruanganId != ruanganId) {
          throw _TransactionConflictException(
            'Tiket ${calledTicket.displayNumber} sudah dipanggil oleh loket lain.',
          );
        }

        final upd = await conn.query(
          "UPDATE antrean SET status = 'called', dipanggil_pada = ?, "
          'selesai_pada = NULL, ruangan_id = ?, petugas_id = ? '
          "WHERE id = ? AND status IN ('waiting', 'skipped', 'called')",
          [
            formatMysqlDatetime(calledTicket.calledAt),
            ruanganId,
            petugasId,
            calledTicket.id,
          ],
        );
        if (upd.affectedRows == 0) {
          throw _TransactionConflictException(
            'Tiket ${calledTicket.displayNumber} tidak lagi tersedia untuk dipanggil.',
          );
        }
      } else {
        // Jika tiket sempat dibuat saat MySQL terputus, sisipkan langsung dalam transaksi ini.
        await _upsertTicketTx(
          conn,
          date: snapshot.date,
          layananId: layananId,
          ruanganId: ruanganId,
          petugasId: petugasId,
          ticket: calledTicket,
        );
      }
    });
  }

  /// Simpan perubahan status/waktu tiket (`recall`, `skip`, `complete`) dalam transaksi.
  @override
  Future<void> saveTicketStatusChange(
    PersistedQueueData snapshot,
    Ticket ticket,
  ) {
    return _enqueueTransaction(snapshot, (conn) async {
      final checkRes = await conn.query(
        'SELECT id FROM antrean WHERE id = ? FOR UPDATE',
        [ticket.id],
      );
      if (checkRes.isEmpty) {
        await _syncSnapshotTx(conn, snapshot);
        return;
      }

      await conn.query(
        'UPDATE antrean SET status = ?, dipanggil_pada = ?, selesai_pada = ? '
        'WHERE id = ?',
        [
          ticket.status.name,
          formatMysqlDatetime(ticket.calledAt),
          formatMysqlDatetime(ticket.completedAt),
          ticket.id,
        ],
      );
    });
  }

  /// Sinkronisasi penuh snapshot dalam satu transaksi SQL.
  @override
  Future<void> saveAtomic(PersistedQueueData data) {
    return _enqueueSyncSnapshot(data);
  }

  @override
  void saveAtomicSync(PersistedQueueData data) {
    unawaited(saveAtomic(data));
  }

  @override
  Future<void> archiveDay(PersistedQueueData oldData) async {
    // Di MySQL, data hari sebelumnya tetap tersimpan rapi di tabel `antrean`
    // dengan kolom `tanggal` masing-masing.
  }

  @override
  void archiveDaySync(PersistedQueueData oldData) {}

  @override
  Future<void> flush() => _writeQueue;

  @override
  Future<void> dispose() => close();

  Future<void> close() async {
    _disposed = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _healthCheckTimer?.cancel();
    _healthCheckTimer = null;
    try {
      await _writeQueue;
    } catch (_) {}
    await _closeConnOnly();
    _connected = false;
  }

  Future<void> _enqueueSyncSnapshot(PersistedQueueData data) {
    return _enqueueTransaction(data, (conn) => _syncSnapshotTx(conn, data));
  }

  Future<void> _enqueueTransaction(
    PersistedQueueData snapshot,
    Future<void> Function(MySqlConnection conn) action,
  ) {
    _writeQueue = _writeQueue.then((_) async {
      if (_disposed) return;
      if (!_connected || _conn == null) {
        _needsFullSync = true;
        _pendingFullSync = snapshot;
        _scheduleReconnect();
        return;
      }

      try {
        final conn = _conn!;
        await conn.query('START TRANSACTION');
        try {
          await action(conn);
          await conn.query('COMMIT');
        } catch (e) {
          try {
            await conn.query('ROLLBACK');
          } catch (_) {}
          rethrow;
        }
      } on _TransactionConflictException catch (e) {
        _emitLog(
          '[MySQL] Transaksi dibatalkan (ROLLBACK): ${e.message}',
          isError: true,
        );
      } catch (e) {
        _needsFullSync = true;
        _pendingFullSync = snapshot;
        _handleConnectionLoss(e);
      }
    });
    return _writeQueue;
  }

  Future<void> _syncSnapshotTx(
    MySqlConnection conn,
    PersistedQueueData data,
  ) async {
    final svcRes = await conn.query('SELECT id, kode FROM layanan');
    final codeToSvcId = <String, int>{};
    for (final row in svcRes) {
      codeToSvcId[row['kode'].toString()] = row['id'] as int;
    }

    final roomRes = await conn.query(
      'SELECT id, nomor_loket, petugas_id FROM ruangan',
    );
    final loketToRoomId = <int, int>{};
    final loketToPetugasId = <int, int?>{};
    for (final row in roomRes) {
      final loket = row['nomor_loket'] as int;
      loketToRoomId[loket] = row['id'] as int;
      final pRaw = row['petugas_id'];
      loketToPetugasId[loket] = pRaw != null ? pRaw as int : null;
    }

    for (final ticket in data.tickets) {
      final layananId = codeToSvcId[ticket.serviceCode];
      if (layananId == null) continue;
      final ruanganId = ticket.counterNumber != null
          ? loketToRoomId[ticket.counterNumber!]
          : null;
      final petugasId = ticket.counterNumber != null
          ? loketToPetugasId[ticket.counterNumber!]
          : null;
      await _upsertTicketTx(
        conn,
        date: data.date,
        layananId: layananId,
        ruanganId: ruanganId,
        petugasId: petugasId,
        ticket: ticket,
      );
    }

    _needsFullSync = false;
    _pendingFullSync = null;
  }

  Future<int?> _findLayananIdTx(MySqlConnection conn, String code) async {
    final res = await conn.query(
      'SELECT id FROM layanan WHERE kode = ? LIMIT 1',
      [code],
    );
    if (res.isEmpty) return null;
    return res.first['id'] as int;
  }

  Future<void> _upsertTicketTx(
    MySqlConnection conn, {
    required String date,
    required int layananId,
    required int? ruanganId,
    required int? petugasId,
    required Ticket ticket,
  }) async {
    await conn.query(
      'INSERT INTO antrean '
      '(id, tanggal, layanan_id, urutan, nomor, nama_pasien, kategori, '
      'status, ruangan_id, petugas_id, diambil_pada, dipanggil_pada, selesai_pada) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) '
      'ON DUPLICATE KEY UPDATE '
      'status = VALUES(status), ruangan_id = VALUES(ruangan_id), '
      'petugas_id = VALUES(petugas_id), dipanggil_pada = VALUES(dipanggil_pada), '
      'selesai_pada = VALUES(selesai_pada), nama_pasien = VALUES(nama_pasien)',
      [
        ticket.id,
        date,
        layananId,
        ticket.number,
        ticket.displayNumber,
        ticket.patientName,
        categoryToDb(ticket.category),
        ticket.status.name,
        ruanganId,
        petugasId,
        formatMysqlDatetime(ticket.createdAt),
        formatMysqlDatetime(ticket.calledAt),
        formatMysqlDatetime(ticket.completedAt),
      ],
    );
  }

  Future<void> _closeConnOnly() async {
    final conn = _conn;
    _conn = null;
    if (conn != null) {
      await _safeCloseConn(conn);
    }
  }

  static Future<void> _safeCloseConn(MySqlConnection conn) async {
    try {
      await conn.close();
    } catch (_) {}
  }

  void _ensureConnected() {
    if (!_connected || _conn == null) {
      throw StateError(
        '[MySQL] Belum terhubung ke database ${dbConfig.database} di '
        '${dbConfig.host}:${dbConfig.port}. Pastikan layanan MySQL (Laragon) aktif.',
      );
    }
  }

  /// Parse DateTime dari MySQL result row (mysql1 returns DateTime directly).
  static DateTime? _parseDatetime(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) {
      // mysql1 mengembalikan DateTime lokal; konversi ke UTC dengan offset WIB
      return value.subtract(WibTime.wibOffset).toUtc();
    }
    return parseMysqlDatetime(value.toString());
  }

  /// Konversi `DateTime` UTC ke string `YYYY-MM-DD HH:MM:SS` dalam zona WIB (UTC+7)
  /// agar tanggal/jam di tabel `antrean` cocok dengan kolom `tanggal` (WIB).
  static String? formatMysqlDatetime(DateTime? dt) {
    if (dt == null) return null;
    final wib = WibTime.fromDateTime(dt);
    final y = wib.year.toString().padLeft(4, '0');
    final m = wib.month.toString().padLeft(2, '0');
    final d = wib.day.toString().padLeft(2, '0');
    final h = wib.hour.toString().padLeft(2, '0');
    final min = wib.minute.toString().padLeft(2, '0');
    final s = wib.second.toString().padLeft(2, '0');
    return '$y-$m-$d $h:$min:$s';
  }

  /// Konversi string DATETIME WIB dari MySQL kembali menjadi `DateTime` UTC.
  static DateTime? parseMysqlDatetime(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.endsWith('Z')) {
      return DateTime.parse(trimmed).toUtc();
    }
    final iso =
        trimmed.contains('T') ? trimmed : trimmed.replaceFirst(' ', 'T');
    final asUtcWithWibClock = DateTime.parse('${iso}Z');
    return asUtcWithWibClock.subtract(WibTime.wibOffset).toUtc();
  }

  /// Pemetaan [PatientCategory] ke nilai ENUM kolom `antrean.kategori`.
  static String categoryToDb(PatientCategory cat) => switch (cat) {
        PatientCategory.umum => 'umum',
        PatientCategory.bpjs => 'bpjs',
        PatientCategory.lansia => 'prioritas',
      };

  /// Pemetaan nilai ENUM kolom `antrean.kategori` ke [PatientCategory].
  static PatientCategory categoryFromDb(String? dbVal) => switch (dbVal) {
        'umum' => PatientCategory.umum,
        'bpjs' => PatientCategory.bpjs,
        'prioritas' => PatientCategory.lansia,
        _ => PatientCategory.umum,
      };
}
