import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared/shared.dart';
import 'package:sim_antre/services/ws_client.dart';
import 'package:sim_antre/services/ws_url_resolver.dart';

void main() {
  group('WsUrlResolver', () {
    test('mengikuti urutan prioritas 1 -> 2 -> 3 -> 4', () {
      // 1. Pengaturan tersimpan pengguna mengalahkan semuanya
      expect(
        WsUrlResolver.resolve(
          savedUrlOverride: 'ws://192.168.1.99:8080/ws',
          dartDefineOverride: 'ws://10.0.0.1:8080/ws',
          isWebOverride: true,
          isReleaseOverride: true,
          baseUriOverride: Uri.parse('http://192.168.1.10:8080/#/monitor'),
        ),
        'ws://192.168.1.99:8080/ws',
      );

      // 2. --dart-define=WS_URL mengalahkan web release dan fallback
      expect(
        WsUrlResolver.resolve(
          savedUrlOverride: '',
          dartDefineOverride: 'ws://10.0.0.1:9090/ws',
          isWebOverride: true,
          isReleaseOverride: true,
          baseUriOverride: Uri.parse('http://192.168.1.10:8080/#/monitor'),
        ),
        'ws://10.0.0.1:9090/ws',
      );

      // 3. Web release memakai host dan port halaman
      expect(
        WsUrlResolver.resolve(
          savedUrlOverride: '',
          dartDefineOverride: '',
          isWebOverride: true,
          isReleaseOverride: true,
          baseUriOverride: Uri.parse('http://192.168.1.10:8080/#/monitor'),
        ),
        'ws://192.168.1.10:8080/ws',
      );

      // HTTPS pada web release memakai wss://
      expect(
        WsUrlResolver.resolve(
          savedUrlOverride: '',
          dartDefineOverride: '',
          isWebOverride: true,
          isReleaseOverride: true,
          baseUriOverride: Uri.parse('https://klinik.local/#/kiosk'),
        ),
        'wss://klinik.local/ws',
      );

      // 4. Fallback ke localhost:8080
      expect(
        WsUrlResolver.resolve(
          savedUrlOverride: '',
          dartDefineOverride: '',
          isWebOverride: false,
          isReleaseOverride: false,
          baseUriOverride: Uri.parse('file:///app'),
        ),
        'ws://localhost:8080/ws',
      );
    });

    test('buildTicketUrl menghasilkan link halaman tiket dengan host halaman', () {
      expect(
        WsUrlResolver.buildTicketUrl(
          'abc-123',
          baseUriOverride: Uri.parse('http://192.168.1.10:8080/#/kiosk'),
        ),
        'http://192.168.1.10:8080/#/tiket/abc-123',
      );
    });
  });

  group('WsClient', () {
    test('terhubung, mengirim hello, menerima snapshot, dan auto-reconnect', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      final helloCount = Completer<int>();
      var connectionNum = 0;
      WebSocket? firstSocket;

      final sub = server.listen((HttpRequest req) async {
        if (req.uri.path == '/ws' && WebSocketTransformer.isUpgradeRequest(req)) {
          connectionNum++;
          final currentConn = connectionNum;
          final ws = await WebSocketTransformer.upgrade(req);
          if (currentConn == 1) {
            firstSocket = ws;
          }

          ws.listen((raw) {
            if (raw is String) {
              final msg = WsMessage.fromJson(raw);
              if (msg.type == 'hello') {
                // Kirim snapshot dan ack
                ws.add(
                  ServerMessages.stateSnapshot(
                    state: QueueState(
                      version: currentConn,
                      serverTime: DateTime.utc(2026, 11, 27, 5, 0),
                      date: '2026-11-27',
                      config: const AppConfig(
                        clinicName: 'Klinik Uji',
                        pin: '',
                        services: [Service(code: 'A', name: 'Poli Umum')],
                        counters: [
                          Counter(
                            number: 2,
                            name: 'Poli Umum',
                            officer: 'dr. Uji',
                            serviceCode: 'A',
                          ),
                        ],
                      ),
                      tickets: const [],
                      activeTicketByCounter: const {2: null},
                    ).toPublicJson(),
                  ).toJson(),
                );
                if (msg.requestId != null) {
                  ws.add(ServerMessages.ack(requestId: msg.requestId!).toJson());
                }
                if (currentConn == 2 && !helloCount.isCompleted) {
                  helloCount.complete(currentConn);
                }
              } else if (msg.type == 'ticket.create') {
                ws.add(
                  ServerMessages.ack(
                    requestId: msg.requestId!,
                    data: {'ok': true},
                  ).toJson(),
                );
              }
            }
          });
        }
      });
      addTearDown(sub.cancel);

      final client = WsClient(
        url: 'ws://127.0.0.1:${server.port}/ws',
        initialRole: ClientRole.kiosk,
      );
      addTearDown(client.dispose);

      final firstSnapshotFuture = client.snapshotStream.first;
      client.connect();

      final snap1 = await firstSnapshotFuture.timeout(const Duration(seconds: 5));
      expect(snap1.version, 1);
      expect(client.status, ConnectionStatus.connected);

      // Kirim perintah dan tunggu ack
      final ack = await client.sendCommand(
        ClientMessages.ticketCreate(
          serviceCode: 'A',
          category: 'umum',
          requestId: 'cmd-1',
        ),
      );
      expect(ack.payload['ok'], isTrue);

      // Putus koneksi pertama -> client harus reconnect otomatis (backoff 1 detik)
      final secondSnapshotFuture = client.snapshotStream.firstWhere(
        (s) => s.version == 2,
      );
      await firstSocket?.close();

      final conn2 = await helloCount.future.timeout(const Duration(seconds: 5));
      final snap2 = await secondSnapshotFuture.timeout(const Duration(seconds: 5));
      expect(conn2, 2);
      expect(snap2.version, 2);
    });
  });
}
