import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:server/queue_engine.dart';
import 'package:server/server_app.dart';
import 'package:server/storage.dart';
import 'package:shared/shared.dart';
import 'package:test/test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

AppConfig _integrationConfig() => const AppConfig(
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

class _TestWsClient {
  final WebSocketChannel channel;
  final StreamController<WsMessage> _messages =
      StreamController<WsMessage>.broadcast();
  late final StreamSubscription<dynamic> _sub;

  _TestWsClient._(this.channel) {
    _sub = channel.stream.listen((raw) {
      if (raw is String) {
        _messages.add(WsMessage.fromJson(raw));
      }
    });
  }

  static Future<_TestWsClient> connect(Uri uri) async {
    final ch = WebSocketChannel.connect(uri);
    await ch.ready;
    return _TestWsClient._(ch);
  }

  void send(WsMessage msg) => channel.sink.add(msg.toJson());

  void sendRaw(String raw) => channel.sink.add(raw);

  Future<WsMessage> nextWhere(bool Function(WsMessage) test) {
    return _messages.stream.firstWhere(test).timeout(
          const Duration(seconds: 5),
        );
  }

  Future<void> close() async {
    await _sub.cancel();
    await channel.sink.close();
    await _messages.close();
  }
}

void main() {
  late Directory tempDir;
  late SimAntreServer server;
  late int port;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('sim_antre_ws_test_');
    final storage = QueueStorage(dataDir: tempDir.path);
    final engine = QueueEngine.initialize(
      config: _integrationConfig(),
      storage: storage,
    );
    server = SimAntreServer(
      engine: engine,
      webDirPath: '${tempDir.path}${Platform.pathSeparator}nonexistent_web',
    );
    port = await server.start(host: '127.0.0.1', port: 0);
  });

  tearDown(() async {
    await server.stop();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('endpoint /health mengembalikan status ok dan / mengembalikan 503 bila web belum ada', () async {
    final httpClient = HttpClient();
    try {
      final healthReq = await httpClient.get('127.0.0.1', port, '/health');
      final healthRes = await healthReq.close();
      final healthBody = await utf8.decoder.bind(healthRes).join();
      expect(healthRes.statusCode, 200);
      expect(jsonDecode(healthBody), {'status': 'ok'});

      final rootReq = await httpClient.get('127.0.0.1', port, '/');
      final rootRes = await rootReq.close();
      expect(rootRes.statusCode, 503);
    } finally {
      httpClient.close();
    }
  });

  test('PIN salah dan perintah counter tanpa PIN ditolak', () async {
    final wsUri = Uri.parse('ws://127.0.0.1:$port/ws');
    final client = await _TestWsClient.connect(wsUri);

    try {
      // Perintah counter sebelum hello dengan PIN -> UNAUTHORIZED
      final unauthFuture = client.nextWhere(
        (m) => m.type == 'error' && m.requestId == 'r-unauth',
      );
      client.send(
        ClientMessages.counterCallNext(counterNumber: 2, requestId: 'r-unauth'),
      );
      final unauthErr = await unauthFuture;
      expect(unauthErr.payload['code'], 'UNAUTHORIZED');

      // Hello dengan PIN salah -> INVALID_PIN
      final badPinFuture = client.nextWhere(
        (m) => m.type == 'error' && m.requestId == 'r-badpin',
      );
      client.send(
        ClientMessages.hello(
          role: 'counter',
          pin: '9999',
          requestId: 'r-badpin',
        ),
      );
      final badPinErr = await badPinFuture;
      expect(badPinErr.payload['code'], 'INVALID_PIN');

      // Perintah counter setelah PIN salah tetap ditolak
      final stillUnauthFuture = client.nextWhere(
        (m) => m.type == 'error' && m.requestId == 'r-still',
      );
      client.send(
        ClientMessages.counterCallNext(counterNumber: 2, requestId: 'r-still'),
      );
      final stillErr = await stillUnauthFuture;
      expect(stillErr.payload['code'], 'UNAUTHORIZED');
    } finally {
      await client.close();
    }
  });

  test('dua client WebSocket: panggilan dari petugas diterima monitor (tanpa nama pasien)', () async {
    final wsUri = Uri.parse('ws://127.0.0.1:$port/ws');
    final monitor = await _TestWsClient.connect(wsUri);
    final counter = await _TestWsClient.connect(wsUri);
    final kiosk = await _TestWsClient.connect(wsUri);

    try {
      // Hello masing-masing role
      final monitorAck = monitor.nextWhere(
        (m) => m.type == 'ack' && m.requestId == 'm-hello',
      );
      monitor.send(ClientMessages.hello(role: 'monitor', requestId: 'm-hello'));
      await monitorAck;

      final counterAck = counter.nextWhere(
        (m) => m.type == 'ack' && m.requestId == 'c-hello',
      );
      counter.send(
        ClientMessages.hello(
          role: 'counter',
          pin: '1234',
          requestId: 'c-hello',
        ),
      );
      await counterAck;

      final kioskAck = kiosk.nextWhere(
        (m) => m.type == 'ack' && m.requestId == 'k-hello',
      );
      kiosk.send(ClientMessages.hello(role: 'kiosk', requestId: 'k-hello'));
      await kioskAck;

      // Kiosk ambil tiket dengan nama pasien
      final ticketAckFuture = kiosk.nextWhere(
        (m) => m.type == 'ack' && m.requestId == 't-create-1',
      );
      kiosk.send(
        ClientMessages.ticketCreate(
          serviceCode: 'A',
          category: 'bpjs',
          patientName: 'Sdr. Bambang H.',
          requestId: 't-create-1',
        ),
      );
      final ticketAck = await ticketAckFuture;
      final createdTicket = Ticket.fromJson(
        ticketAck.payload['ticket'] as Map<String, dynamic>,
      );
      expect(createdTicket.displayNumber, 'A-001');
      expect(createdTicket.patientName, isNull);

      // Siapkan listener di monitor untuk menerima state.snapshot dan call.announce
      final monitorSnapshotFuture = monitor.nextWhere((m) {
        if (m.type != 'state.snapshot') return false;
        final active =
            m.payload['activeTicketByCounter'] as Map<String, dynamic>;
        return active['2'] != null;
      });
      final monitorAnnounceFuture = monitor.nextWhere(
        (m) => m.type == 'call.announce',
      );

      // Petugas menekan Panggil Berikutnya pada loket 2
      final callAckFuture = counter.nextWhere(
        (m) => m.type == 'ack' && m.requestId == 'c-call-1',
      );
      counter.send(
        ClientMessages.counterCallNext(counterNumber: 2, requestId: 'c-call-1'),
      );

      final callAck = await callAckFuture;
      expect((callAck.payload['ticket'] as Map)['patientName'], 'Sdr. Bambang H.');

      final monitorSnapshot = await monitorSnapshotFuture;
      final monitorTickets = monitorSnapshot.payload['tickets'] as List;
      final monitorTicketMap = monitorTickets.first as Map<String, dynamic>;
      // Monitor TIDAK boleh menerima nama pasien ataupun PIN
      expect(monitorTicketMap.containsKey('patientName'), isFalse);
      expect(
        (monitorSnapshot.payload['config'] as Map).containsKey('pin'),
        isFalse,
      );

      final announce = await monitorAnnounceFuture;
      expect(announce.payload['ticketDisplayNumber'], 'A-001');
      expect(announce.payload['counterNumber'], 2);
      expect(announce.payload['callId'], isNotEmpty);

      // Deduplikasi requestId: kirim requestId yang sama tidak membuat tiket ganda
      final dupAckFuture = kiosk.nextWhere(
        (m) => m.type == 'ack' && m.requestId == 't-create-1',
      );
      kiosk.send(
        ClientMessages.ticketCreate(
          serviceCode: 'A',
          category: 'bpjs',
          patientName: 'Sdr. Bambang H.',
          requestId: 't-create-1',
        ),
      );
      await dupAckFuture;
      expect(server.engine.snapshot().tickets.length, 1);

      // Pesan rusak tidak membuat server crash
      final badJsonFuture = kiosk.nextWhere(
        (m) => m.type == 'error' && m.payload['code'] == 'INVALID_JSON',
      );
      kiosk.sendRaw('{not-valid-json');
      await badJsonFuture;

      // Server masih responsif untuk ping setelah menerima pesan rusak
      final pongFuture = kiosk.nextWhere(
        (m) => m.type == 'pong' && m.requestId == 'ping-after-bad',
      );
      kiosk.send(ClientMessages.ping(requestId: 'ping-after-bad'));
      final pong = await pongFuture;
      expect(pong.payload['serverTime'], isNotNull);
    } finally {
      await monitor.close();
      await counter.close();
      await kiosk.close();
    }
  });
}
