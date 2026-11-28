import 'dart:async';
import 'dart:io';

import 'package:args/args.dart';
import 'package:server/config_loader.dart';
import 'package:server/mysql_storage.dart';
import 'package:server/queue_engine.dart';
import 'package:server/server_app.dart';
import 'package:server/storage.dart';
import 'package:shared/shared.dart';

Future<void> main(List<String> args) async {
  final parser = ArgParser()
    ..addOption(
      'port',
      abbr: 'p',
      defaultsTo: '8080',
      help: 'Port HTTP dan WebSocket server.',
    )
    ..addOption(
      'web',
      abbr: 'w',
      defaultsTo: '../app/build/web',
      help: 'Folder hasil build Flutter web.',
    )
    ..addOption(
      'config',
      abbr: 'c',
      defaultsTo: 'config.json',
      help: 'Path file konfigurasi JSON (cadangan/mode non-MySQL).',
    )
    ..addOption(
      'data',
      abbr: 'd',
      defaultsTo: 'data',
      help: 'Folder penyimpanan file JSON (--demo / --no-mysql).',
    )
    ..addOption(
      'env',
      defaultsTo: '.env',
      help: 'Path file .env untuk koneksi database MySQL.',
    )
    ..addFlag(
      'demo',
      negatable: false,
      help: 'Jalankan dengan data contoh terpisah (data/demo.json, tanpa menyentuh MySQL).',
    )
    ..addFlag(
      'no-mysql',
      negatable: false,
      help: 'Paksa mode file JSON (data/antrean.json) tanpa MySQL.',
    )
    ..addFlag(
      'help',
      abbr: 'h',
      negatable: false,
      help: 'Tampilkan bantuan perintah.',
    );

  late final ArgResults results;
  try {
    results = parser.parse(args);
  } on FormatException catch (e) {
    stderr.writeln('Argumen tidak valid: ${e.message}');
    stderr.writeln(parser.usage);
    exit(64);
  }

  if (results['help'] as bool) {
    stdout.writeln('SIM-ANTRE Server');
    stdout.writeln(parser.usage);
    exit(0);
  }

  final portStr = results['port'] as String;
  final port = int.tryParse(portStr);
  if (port == null || port < 1 || port > 65535) {
    stderr.writeln('Port tidak valid: $portStr');
    exit(64);
  }

  final configPath = results['config'] as String;
  final webPath = results['web'] as String;
  final dataDir = results['data'] as String;
  final envPath = results['env'] as String;
  final demoMode = results['demo'] as bool;
  final noMysql = results['no-mysql'] as bool;

  late final QueueEngine engine;
  late final SimAntreServer server;
  MysqlStorage? mysqlStorage;
  final String storageLabel;

  if (demoMode || noMysql) {
    final config = ConfigLoader.loadFromFile(configPath);
    final storage = QueueStorage(
      dataDir: dataDir,
      fileName: demoMode ? 'demo.json' : 'antrean.json',
    );
    engine = QueueEngine.initialize(
      config: config,
      storage: storage,
      demoMode: demoMode,
    );
    server = SimAntreServer(engine: engine, webDirPath: webPath);
    storageLabel =
        demoMode ? 'DEMO (data/demo.json)' : 'JSON (data/antrean.json)';
  } else {
    final dbConfig = DbConfig.fromEnv(envPath);
    var mysqlInitiallyConnected = false;

    late final MysqlStorage storage;
    storage = MysqlStorage(
      dbConfig: dbConfig,
      pendingSnapshotProvider: () => engine.exportSnapshot(),
      onReconnected: () async {
        if (!storage.isConnected) return;
        try {
          final dbAppConfig = await storage.loadConfig();
          final dbQueueData = await storage.loadAsync();
          engine.syncFromDatabase(dbAppConfig, dbQueueData);
          server.wsManager.broadcastState();
        } catch (e) {
          stderr.writeln('[MySQL] Gagal sinkronisasi ulang setelah koneksi pulih: $e');
        }
      },
    );
    mysqlStorage = storage;

    AppConfig initialConfig;
    PersistedQueueData? loadedData;
    try {
      await storage.connect();
      initialConfig = await storage.loadConfig();
      loadedData = await storage.loadAsync();
      mysqlInitiallyConnected = true;
    } catch (_) {
      // Pesan error yang jelas sudah dicatat oleh MysqlStorage.connect().
      // Gunakan config awal agar server tetap hidup sambil menunggu MySQL aktif kembali.
      initialConfig = File(configPath).existsSync()
          ? ConfigLoader.loadFromFile(configPath)
          : const AppConfig(
              clinicName: 'Klinik Pratama Sehat & Terpadu',
              pin: '1234',
              services: [
                Service(code: 'A', name: 'Poli Umum & Dokter Keluarga'),
                Service(code: 'B', name: 'Poli Gigi & KIA'),
                Service(code: 'C', name: 'Kasir, Administrasi & Apotek Farmasi'),
              ],
              counters: [
                Counter(
                  number: 1,
                  name: 'Poli Gigi & KIA',
                  officer: 'drg. Anisa Rahma',
                  serviceCode: 'B',
                ),
                Counter(
                  number: 2,
                  name: 'Poli Umum',
                  officer: 'dr. Hendra Gunawan',
                  serviceCode: 'A',
                ),
                Counter(
                  number: 3,
                  name: 'Kasir & Pendaftaran BPJS',
                  officer: 'Petugas Loket 3',
                  serviceCode: 'C',
                ),
                Counter(
                  number: 4,
                  name: 'Farmasi & Apotek',
                  officer: 'Apt. Dimas Prasetyo',
                  serviceCode: 'C',
                ),
              ],
            );
    }

    engine = QueueEngine.initializeWithData(
      config: initialConfig,
      storage: storage,
      loadedData: loadedData,
      demoMode: false,
    );
    server = SimAntreServer(engine: engine, webDirPath: webPath);
    storageLabel = mysqlInitiallyConnected
        ? 'MySQL (${dbConfig.database}@${dbConfig.host}:${dbConfig.port})'
        : 'MySQL MENUNGGU KONEKSI (${dbConfig.database}@${dbConfig.host}:${dbConfig.port})';
  }

  final boundPort = await server.start(host: '0.0.0.0', port: port);
  final lanIps = await SimAntreServer.listLanIpv4Addresses();

  stdout.writeln('============================================================');
  stdout.writeln(' SIM-ANTRE Server - ${engine.config.clinicName}');
  stdout.writeln('============================================================');
  stdout.writeln(' Penyimpanan : $storageLabel');
  stdout.writeln(' Tanggal WIB : ${engine.currentDate}');
  stdout.writeln(' Port        : $boundPort (bind 0.0.0.0)');
  stdout.writeln(' Health      : http://localhost:$boundPort/health');
  stdout.writeln(' WebSocket   : ws://localhost:$boundPort/ws');

  if (!server.hasWebBuild) {
    stdout.writeln('');
    stdout.writeln(' [PERHATIAN] Build web belum ditemukan di:');
    stdout.writeln('   ${Directory(webPath).absolute.path}');
    stdout.writeln('   Server tetap berjalan untuk API/WebSocket.');
    stdout.writeln('   Jalankan di folder app/:');
    stdout.writeln('   flutter build web --release --no-web-resources-cdn');
  } else {
    stdout.writeln(' Web Build   : ${Directory(webPath).absolute.path}');
  }

  stdout.writeln('');
  stdout.writeln(' URL Lokal:');
  stdout.writeln('   http://localhost:$boundPort/');

  if (lanIps.isNotEmpty) {
    stdout.writeln('');
    stdout.writeln(' URL Jaringan LAN / Wi-Fi:');
    for (final ip in lanIps) {
      stdout.writeln('   Utama   : http://$ip:$boundPort/');
      stdout.writeln('   Monitor : http://$ip:$boundPort/#/monitor');
      stdout.writeln('   Kiosk   : http://$ip:$boundPort/#/kiosk');
      stdout.writeln('   Petugas : http://$ip:$boundPort/#/loket');
      stdout.writeln('   Riwayat : http://$ip:$boundPort/#/riwayat');
    }
  } else {
    stdout.writeln('');
    stdout.writeln(' Tidak ditemukan alamat IPv4 LAN aktif.');
  }
  stdout.writeln('============================================================');
  stdout.writeln(' Tekan Ctrl + C untuk menghentikan server.');

  final completer = Completer<void>();
  void handleSignal(ProcessSignal _) {
    if (!completer.isCompleted) {
      completer.complete();
    }
  }

  ProcessSignal.sigint.watch().listen(handleSignal);
  if (!Platform.isWindows) {
    ProcessSignal.sigterm.watch().listen(handleSignal);
  }

  await completer.future;
  stdout.writeln('\nMenghentikan server SIM-ANTRE...');
  await server.stop();
  if (mysqlStorage != null) {
    await mysqlStorage.close();
  }
  stdout.writeln('Server berhenti dengan aman.');
}
