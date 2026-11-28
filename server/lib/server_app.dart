import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_static/shelf_static.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';

import 'queue_engine.dart';
import 'ws_handler.dart';

/// Server HTTP + WebSocket SIM-ANTRE.
class SimAntreServer {
  final QueueEngine engine;
  final String webDirPath;
  late final WsSessionManager wsManager;
  HttpServer? _httpServer;

  SimAntreServer({
    required this.engine,
    required this.webDirPath,
  }) {
    wsManager = WsSessionManager(engine);
  }

  int? get port => _httpServer?.port;

  bool get hasWebBuild {
    final sep = Platform.pathSeparator;
    return Directory(webDirPath).existsSync() &&
        File('$webDirPath${sep}index.html').existsSync();
  }

  Handler buildHandler() {
    final router = Router();

    router.get('/health', (Request request) {
      return Response.ok(
        jsonEncode({'status': 'ok'}),
        headers: {
          'content-type': 'application/json; charset=utf-8',
          'access-control-allow-origin': '*',
        },
      );
    });

    router.get('/ws', webSocketHandler(
      (channel) => wsManager.handleConnection(channel),
      pingInterval: const Duration(seconds: 20),
    ));

    final Handler fallbackHandler;
    if (hasWebBuild) {
      final staticHandler = createStaticHandler(
        webDirPath,
        defaultDocument: 'index.html',
      );
      fallbackHandler = (Request request) async {
        final response = await staticHandler(request);
        if (response.statusCode == 404 && request.method == 'GET') {
          final sep = Platform.pathSeparator;
          final indexFile = File('$webDirPath${sep}index.html');
          if (indexFile.existsSync()) {
            return Response.ok(
              indexFile.readAsBytesSync(),
              headers: {'content-type': 'text/html; charset=utf-8'},
            );
          }
        }
        return response;
      };
    } else {
      fallbackHandler = (Request request) {
        return Response(
          503,
          headers: {'content-type': 'text/html; charset=utf-8'},
          body: '''<!DOCTYPE html>
<html lang="id">
<head><meta charset="utf-8"><title>SIM-ANTRE - Build Web Belum Ada</title></head>
<body style="font-family: sans-serif; max-width: 640px; margin: 48px auto; padding: 16px; line-height: 1.6;">
  <h2>SIM-ANTRE Server Aktif</h2>
  <p>Server backend dan WebSocket (<code>/ws</code>) sudah berjalan, namun build aplikasi web Flutter belum ditemukan di:</p>
  <pre style="background:#f3f2fa;padding:12px;border-radius:8px;">${htmlEscape.convert(Directory(webDirPath).absolute.path)}</pre>
  <p>Jalankan perintah berikut dari folder <code>app/</code>:</p>
  <pre style="background:#f3f2fa;padding:12px;border-radius:8px;">flutter build web --release --no-web-resources-cdn</pre>
  <p>Status server: <a href="/health">/health</a></p>
</body>
</html>''',
        );
      };
    }

    final cascade = Cascade().add(router.call).add(fallbackHandler);

    return const Pipeline()
        .addMiddleware(_corsHeadersMiddleware())
        .addHandler(cascade.handler);
  }

  /// Mulai server pada [host] dan [port].
  Future<int> start({String host = '0.0.0.0', int port = 8080}) async {
    if (_httpServer != null) {
      return _httpServer!.port;
    }
    _httpServer = await shelf_io.serve(buildHandler(), host, port);
    return _httpServer!.port;
  }

  /// Hentikan server dengan bersih dan tunggu penyimpanan selesai.
  Future<void> stop() async {
    await wsManager.dispose();
    await engine.storage?.dispose();
    await _httpServer?.close(force: true);
    _httpServer = null;
  }

  /// Daftar alamat IPv4 LAN yang tersedia pada mesin ini.
  static Future<List<String>> listLanIpv4Addresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final ips = <String>[];
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && !ips.contains(addr.address)) {
            ips.add(addr.address);
          }
        }
      }
      return ips;
    } catch (_) {
      return const [];
    }
  }

  static Middleware _corsHeadersMiddleware() {
    return (Handler innerHandler) {
      return (Request request) async {
        if (request.method == 'OPTIONS') {
          return Response.ok(
            '',
            headers: {
              'access-control-allow-origin': '*',
              'access-control-allow-methods': 'GET, POST, OPTIONS',
              'access-control-allow-headers': '*',
            },
          );
        }
        final response = await innerHandler(request);
        return response.change(
          headers: {'access-control-allow-origin': '*'},
        );
      };
    };
  }
}
