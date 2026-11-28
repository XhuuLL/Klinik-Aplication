import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:server/mysql_storage.dart';
import 'package:server/queue_engine.dart';
import 'package:server/server_app.dart';
import 'package:shared/shared.dart';
import 'package:test/test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

void main() {
  test('DbConfig.fromEnv memuat nilai .env dan override environment', () {
    final tempDir = Directory.systemTemp.createTempSync('sim_antre_env_');
    try {
      final envFile = File('${tempDir.path}${Platform.pathSeparator}.env')
        ..writeAsStringSync('''
# Komentar konfigurasi
DB_HOST=192.168.1.50
DB_PORT=3307
DB_USER=klinik_user
DB_PASSWORD='rahasia'
DB_NAME=sim_antre_prod
''');

      final cfg = DbConfig.fromEnv(envFile.path, {});
      expect(cfg.host, '192.168.1.50');
      expect(cfg.port, 3307);
      expect(cfg.user, 'klinik_user');
      expect(cfg.password, 'rahasia');
      expect(cfg.database, 'sim_antre_prod');

      final overridden = DbConfig.fromEnv(envFile.path, {'DB_PORT': '3308'});
      expect(overridden.port, 3308);
      expect(overridden.host, '192.168.1.50');
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('formatMysqlDatetime dan parseMysqlDatetime round-trip UTC <-> WIB tepat', () {
    // 2026-11-27 17:05:00 UTC == 2026-11-28 00:05:00 WIB
    final utc = DateTime.utc(2026, 11, 27, 17, 5, 12);
    final formatted = MysqlStorage.formatMysqlDatetime(utc);
    expect(formatted, '2026-11-28 00:05:12');

    final parsed = MysqlStorage.parseMysqlDatetime(formatted);
    expect(parsed, utc);
    expect(parsed!.isUtc, isTrue);

    expect(MysqlStorage.formatMysqlDatetime(null), isNull);
    expect(MysqlStorage.parseMysqlDatetime(null), isNull);
    expect(MysqlStorage.parseMysqlDatetime('  '), isNull);
  });

  test('categoryToDb dan categoryFromDb memetakan prioritas <-> lansia', () {
    expect(MysqlStorage.categoryToDb(PatientCategory.umum), 'umum');
    expect(MysqlStorage.categoryToDb(PatientCategory.bpjs), 'bpjs');
    expect(MysqlStorage.categoryToDb(PatientCategory.lansia), 'prioritas');

    expect(MysqlStorage.categoryFromDb('umum'), PatientCategory.umum);
    expect(MysqlStorage.categoryFromDb('bpjs'), PatientCategory.bpjs);
    expect(MysqlStorage.categoryFromDb('prioritas'), PatientCategory.lansia);
  });

  test('WsSessionManager memverifikasi PIN SHA-256 (skema MySQL)', () async {
    final pinHash = sha256.convert(utf8.encode('1234')).toString();
    final engine = QueueEngine.initialize(
      config: AppConfig(
        clinicName: 'Klinik Test',
        pin: pinHash,
        services: const [Service(code: 'A', name: 'Poli Umum')],
        counters: const [
          Counter(number: 1, name: 'Poli 1', officer: 'dr. Budi', serviceCode: 'A'),
        ],
      ),
    );
    final tempDir = Directory.systemTemp.createTempSync('sim_antre_pin_');
    final server = SimAntreServer(
      engine: engine,
      webDirPath: '${tempDir.path}${Platform.pathSeparator}no_web',
    );
    final port = await server.start(host: '127.0.0.1', port: 0);
    final channel = WebSocketChannel.connect(Uri.parse('ws://127.0.0.1:$port/ws'));

    try {
      await channel.ready;
      final msgs = channel.stream
          .where((e) => e is String)
          .map((e) => WsMessage.fromJson(e as String))
          .asBroadcastStream();

      final badPinFuture = msgs.firstWhere(
        (m) => m.type == 'error' && m.requestId == 'bad',
      );
      channel.sink.add(
        ClientMessages.hello(role: 'counter', pin: '0000', requestId: 'bad')
            .toJson(),
      );
      final badPinErr = await badPinFuture.timeout(const Duration(seconds: 5));
      expect(badPinErr.payload['code'], 'INVALID_PIN');

      final okPinFuture = msgs.firstWhere(
        (m) => m.type == 'ack' && m.requestId == 'ok',
      );
      channel.sink.add(
        ClientMessages.hello(role: 'counter', pin: '1234', requestId: 'ok')
            .toJson(),
      );
      final okAck = await okPinFuture.timeout(const Duration(seconds: 5));
      expect(okAck.payload['authenticated'], isTrue);
    } finally {
      await channel.sink.close();
      await server.stop();
      tempDir.deleteSync(recursive: true);
    }
  });

  test('MysqlStorage saat MySQL mati: tampilkan pesan jelas, tidak crash, dan antrekan sync', () async {
    // Cari port lokal yang tidak terpakai untuk mensimulasikan MySQL mati
    // tanpa menyentuh database sim_antre asli.
    final probeSocket = await ServerSocket.bind('127.0.0.1', 0);
    final closedPort = probeSocket.port;
    await probeSocket.close();

    final logs = <String>[];
    String? disconnectNotice;
    late QueueEngine engine;

    final storage = MysqlStorage(
      dbConfig: DbConfig(
        host: '127.0.0.1',
        port: closedPort,
        user: 'root',
        password: '',
        database: 'sim_antre_offline_test',
      ),
      reconnectInterval: const Duration(milliseconds: 150),
      healthCheckInterval: Duration.zero,
      pendingSnapshotProvider: () => engine.exportSnapshot(),
      onDisconnected: (msg) => disconnectNotice = msg,
      log: (msg, {bool isError = false}) => logs.add(msg),
    );

    await expectLater(storage.connect(), throwsA(anything));
    expect(storage.isConnected, isFalse);
    expect(disconnectNotice, isNotNull);
    expect(disconnectNotice, contains('127.0.0.1:$closedPort'));
    expect(disconnectNotice, contains('Laragon'));

    engine = QueueEngine.initializeWithData(
      config: const AppConfig(
        clinicName: 'Klinik Test',
        pin: '1234',
        services: [Service(code: 'A', name: 'Poli Umum')],
        counters: [
          Counter(number: 1, name: 'Poli 1', officer: 'dr. Budi', serviceCode: 'A'),
        ],
      ),
      storage: storage,
      loadedData: null,
    );

    // Mutasi antrean tetap berjalan di memori saat MySQL mati tanpa crash
    final ticket = engine.createTicket(
      serviceCode: 'A',
      category: PatientCategory.umum,
    );
    final call = engine.callNext(counterNumber: 1);
    expect(call.ticket.id, ticket.id);

    // Biarkan beberapa siklus timer sambung ulang berjalan, lalu hentikan bersih
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await storage.flush();
    expect(storage.hasPendingSync, isTrue);

    await storage.close();
  });
}
