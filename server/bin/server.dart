import 'dart:async';
import 'dart:io';

import 'package:args/args.dart';
import 'package:server/config_loader.dart';
import 'package:server/queue_engine.dart';
import 'package:server/server_app.dart';
import 'package:server/storage.dart';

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
      help: 'Path file konfigurasi JSON.',
    )
    ..addOption(
      'data',
      abbr: 'd',
      defaultsTo: 'data',
      help: 'Folder penyimpanan data antrean.',
    )
    ..addFlag(
      'demo',
      negatable: false,
      help: 'Jalankan dengan data contoh (disimpan di data/demo.json).',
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
  final demoMode = results['demo'] as bool;

  final config = ConfigLoader.loadFromFile(configPath);
  final storage = QueueStorage(
    dataDir: dataDir,
    fileName: demoMode ? 'demo.json' : 'antrean.json',
  );
  final engine = QueueEngine.initialize(
    config: config,
    storage: storage,
    demoMode: demoMode,
  );

  final server = SimAntreServer(
    engine: engine,
    webDirPath: webPath,
  );

  final boundPort = await server.start(host: '0.0.0.0', port: port);
  final lanIps = await SimAntreServer.listLanIpv4Addresses();

  stdout.writeln('============================================================');
  stdout.writeln(' SIM-ANTRE Server - ${config.clinicName}');
  stdout.writeln('============================================================');
  stdout.writeln(' Mode       : ${demoMode ? 'DEMO (data/demo.json)' : 'PRODUKSI (data/antrean.json)'}');
  stdout.writeln(' Tanggal WIB: ${engine.currentDate}');
  stdout.writeln(' Port       : $boundPort (bind 0.0.0.0)');
  stdout.writeln(' Health     : http://localhost:$boundPort/health');
  stdout.writeln(' WebSocket  : ws://localhost:$boundPort/ws');

  if (!server.hasWebBuild) {
    stdout.writeln('');
    stdout.writeln(' [PERHATIAN] Build web belum ditemukan di:');
    stdout.writeln('   ${Directory(webPath).absolute.path}');
    stdout.writeln('   Server tetap berjalan untuk API/WebSocket.');
    stdout.writeln('   Jalankan di folder app/:');
    stdout.writeln('   flutter build web --release --no-web-resources-cdn');
  } else {
    stdout.writeln(' Web Build  : ${Directory(webPath).absolute.path}');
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
  stdout.writeln('Server berhenti dengan aman.');
}
