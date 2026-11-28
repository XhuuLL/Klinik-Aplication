import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared/shared.dart';
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'queue_engine.dart';

class _ClientSession {
  final WebSocketChannel channel;
  ClientRole? role;
  bool isAuthenticated = false;

  _ClientSession(this.channel);

  void send(WsMessage message) {
    try {
      channel.sink.add(message.toJson());
    } catch (_) {
      // Koneksi mungkin sudah tertutup saat broadcast.
    }
  }
}

/// Pengelola koneksi WebSocket dan routing pesan protokol SIM-ANTRE.
class WsSessionManager {
  static const int maxDedupEntries = 2000;

  final QueueEngine engine;
  final Uuid _uuid = const Uuid();
  final Set<_ClientSession> _clients = {};
  final LinkedHashMap<String, WsMessage> _processedRequests = LinkedHashMap();
  Timer? _rolloverTimer;

  WsSessionManager(this.engine) {
    _rolloverTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) {
        if (engine.checkDayRollover()) {
          broadcastState();
        }
      },
    );
  }

  int get connectedCount => _clients.length;

  /// Tangani koneksi WebSocket baru.
  void handleConnection(WebSocketChannel channel) {
    final session = _ClientSession(channel);
    _clients.add(session);

    // Kirim snapshot awal (mode publik) segera setelah terhubung.
    session.send(
      ServerMessages.stateSnapshot(
        state: engine.snapshot().toPublicJson(),
      ),
    );

    channel.stream.listen(
      (rawData) => _onMessage(session, rawData),
      onDone: () => _clients.remove(session),
      onError: (_) => _clients.remove(session),
      cancelOnError: false,
    );
  }

  /// Kirim `state.snapshot` terbaru ke semua client sesuai otorisasi masing-masing.
  void broadcastState() {
    final state = engine.snapshot();
    final publicMsg = ServerMessages.stateSnapshot(
      state: state.toPublicJson(),
    );
    WsMessage? authMsg;

    for (final client in List<_ClientSession>.from(_clients)) {
      if (client.isAuthenticated) {
        authMsg ??= ServerMessages.stateSnapshot(
          state: state.toClientJson(includePatientNames: true),
        );
        client.send(authMsg);
      } else {
        client.send(publicMsg);
      }
    }
  }

  /// Kirim `call.announce` ke layar monitor yang terhubung.
  void broadcastAnnouncement(CallResult result) {
    final msg = ServerMessages.callAnnounce(
      callId: _uuid.v4(),
      ticketDisplayNumber: result.ticket.displayNumber,
      counterNumber: result.counter.number,
      counterName: result.counter.name,
      serviceName: result.service.name,
      officer: result.counter.officer,
    );

    for (final client in List<_ClientSession>.from(_clients)) {
      if (client.role == ClientRole.monitor || client.role == null) {
        client.send(msg);
      }
    }
  }

  /// Verifikasi PIN: mendukung perbandingan langsung (config.json)
  /// dan SHA-256 hash (database MySQL).
  static bool _verifyPin(String inputPin, String storedPin) {
    // Jika storedPin adalah hex SHA-256 (64 karakter), bandingkan hash.
    if (storedPin.length == 64 &&
        RegExp(r'^[0-9a-f]{64}$', caseSensitive: false).hasMatch(storedPin)) {
      final inputHash = sha256.convert(utf8.encode(inputPin)).toString();
      return inputHash == storedPin.toLowerCase();
    }
    // Perbandingan langsung (config.json tradisional).
    return inputPin == storedPin;
  }

  Future<void> dispose() async {
    _rolloverTimer?.cancel();
    _rolloverTimer = null;
    for (final client in List<_ClientSession>.from(_clients)) {
      try {
        await client.channel.sink.close();
      } catch (_) {}
    }
    _clients.clear();
  }

  void _onMessage(_ClientSession session, dynamic rawData) {
    if (rawData is! String) {
      session.send(
        ServerMessages.error(
          code: 'INVALID_FRAME',
          message: 'Pesan WebSocket harus berupa teks JSON.',
        ),
      );
      return;
    }

    final WsMessage msg;
    try {
      final decoded = jsonDecode(rawData);
      if (decoded is! Map<String, dynamic>) {
        session.send(
          ServerMessages.error(
            code: 'INVALID_MESSAGE',
            message: 'Format pesan harus berupa objek JSON.',
          ),
        );
        return;
      }
      final type = decoded['type'];
      if (type is! String || type.isEmpty) {
        session.send(
          ServerMessages.error(
            code: 'INVALID_MESSAGE',
            message: 'Field "type" wajib berupa string.',
            requestId: decoded['requestId'] is String
                ? decoded['requestId'] as String
                : null,
          ),
        );
        return;
      }
      final requestId = decoded['requestId'];
      if (requestId != null && requestId is! String) {
        session.send(
          ServerMessages.error(
            code: 'INVALID_MESSAGE',
            message: 'Field "requestId" harus berupa string.',
          ),
        );
        return;
      }
      final payload = decoded['payload'];
      if (payload != null && payload is! Map<String, dynamic>) {
        session.send(
          ServerMessages.error(
            code: 'INVALID_MESSAGE',
            message: 'Field "payload" harus berupa objek JSON.',
            requestId: requestId as String?,
          ),
        );
        return;
      }

      msg = WsMessage(
        type: type,
        requestId: requestId as String?,
        payload: (payload as Map<String, dynamic>?) ?? const {},
      );
    } catch (_) {
      session.send(
        ServerMessages.error(
          code: 'INVALID_JSON',
          message: 'Pesan bukan JSON yang valid.',
        ),
      );
      return;
    }

    try {
      _dispatchMessage(session, msg);
    } catch (e) {
      session.send(
        ServerMessages.error(
          code: 'INTERNAL_ERROR',
          message: 'Terjadi kesalahan saat memproses pesan.',
          requestId: msg.requestId,
        ),
      );
    }
  }

  void _dispatchMessage(_ClientSession session, WsMessage msg) {
    final ClientMessageType messageType;
    try {
      messageType = ClientMessageType.fromValue(msg.type);
    } on ArgumentError {
      session.send(
        ServerMessages.error(
          code: 'UNKNOWN_TYPE',
          message: 'Tipe pesan "${msg.type}" tidak dikenal.',
          requestId: msg.requestId,
        ),
      );
      return;
    }

    switch (messageType) {
      case ClientMessageType.hello:
        _handleHello(session, msg);
      case ClientMessageType.ping:
        session.send(
          ServerMessages.pong(
            requestId: msg.requestId,
            serverTime: DateTime.now().toUtc(),
          ),
        );
      case ClientMessageType.ticketCreate:
        _handleWithDedup(session, msg, () => _handleTicketCreate(session, msg));
      case ClientMessageType.counterCallNext:
      case ClientMessageType.counterRecall:
      case ClientMessageType.counterSkip:
      case ClientMessageType.counterComplete:
      case ClientMessageType.counterCallSpecific:
        if (!session.isAuthenticated) {
          session.send(
            ServerMessages.error(
              code: 'UNAUTHORIZED',
              message: 'Akses ditolak. Autentikasi PIN petugas diperlukan.',
              requestId: msg.requestId,
            ),
          );
          return;
        }
        _handleWithDedup(
          session,
          msg,
          () => _handleCounterCommand(session, messageType, msg),
        );
    }
  }

  void _handleHello(_ClientSession session, WsMessage msg) {
    final roleRaw = msg.payload['role'];
    if (roleRaw is! String || roleRaw.isEmpty) {
      session.send(
        ServerMessages.error(
          code: 'INVALID_PAYLOAD',
          message: 'Field "role" wajib diisi.',
          requestId: msg.requestId,
        ),
      );
      return;
    }

    ClientRole? parsedRole;
    for (final r in ClientRole.values) {
      if (r.name == roleRaw) {
        parsedRole = r;
        break;
      }
    }
    if (parsedRole == null) {
      session.send(
        ServerMessages.error(
          code: 'INVALID_ROLE',
          message: 'Role "$roleRaw" tidak dikenal.',
          requestId: msg.requestId,
        ),
      );
      return;
    }

    final needsPin =
        parsedRole == ClientRole.counter || parsedRole == ClientRole.history;
    if (needsPin) {
      final pin = msg.payload['pin'];
      if (pin is! String || !_verifyPin(pin, engine.config.pin)) {
        session.isAuthenticated = false;
        session.role = parsedRole;
        session.send(
          ServerMessages.error(
            code: 'INVALID_PIN',
            message: 'PIN petugas salah.',
            requestId: msg.requestId,
          ),
        );
        return;
      }
      session.isAuthenticated = true;
    } else {
      session.isAuthenticated = false;
    }

    session.role = parsedRole;
    session.send(
      ServerMessages.ack(
        requestId: msg.requestId ?? '',
        data: {
          'role': parsedRole.name,
          'authenticated': session.isAuthenticated,
        },
      ),
    );
    session.send(
      ServerMessages.stateSnapshot(
        state: engine.snapshot().toClientJson(
              includePatientNames: session.isAuthenticated,
            ),
      ),
    );
  }

  void _handleWithDedup(
    _ClientSession session,
    WsMessage msg,
    WsMessage Function() executor,
  ) {
    final reqId = msg.requestId;
    if (reqId != null && reqId.isNotEmpty) {
      final cached = _processedRequests[reqId];
      if (cached != null) {
        session.send(cached);
        return;
      }
    }

    final response = executor();

    if (reqId != null && reqId.isNotEmpty) {
      _processedRequests[reqId] = response;
      if (_processedRequests.length > maxDedupEntries) {
        _processedRequests.remove(_processedRequests.keys.first);
      }
    }

    session.send(response);
  }

  WsMessage _handleTicketCreate(_ClientSession session, WsMessage msg) {
    final serviceCode = msg.payload['serviceCode'];
    final categoryRaw = msg.payload['category'];
    final patientName = msg.payload['patientName'];

    if (serviceCode is! String || serviceCode.trim().isEmpty) {
      return ServerMessages.error(
        code: 'INVALID_PAYLOAD',
        message: 'Field "serviceCode" wajib diisi.',
        requestId: msg.requestId,
      );
    }
    if (categoryRaw is! String) {
      return ServerMessages.error(
        code: 'INVALID_PAYLOAD',
        message: 'Field "category" wajib diisi.',
        requestId: msg.requestId,
      );
    }
    if (patientName != null && patientName is! String) {
      return ServerMessages.error(
        code: 'INVALID_PAYLOAD',
        message: 'Field "patientName" harus berupa string.',
        requestId: msg.requestId,
      );
    }

    PatientCategory? category;
    for (final c in PatientCategory.values) {
      if (c.name == categoryRaw) {
        category = c;
        break;
      }
    }
    if (category == null) {
      return ServerMessages.error(
        code: 'INVALID_CATEGORY',
        message: 'Kategori pasien "$categoryRaw" tidak dikenal.',
        requestId: msg.requestId,
      );
    }

    try {
      final ticket = engine.createTicket(
        serviceCode: serviceCode.trim().toUpperCase(),
        category: category,
        patientName: patientName as String?,
      );
      broadcastState();
      return ServerMessages.ack(
        requestId: msg.requestId ?? '',
        data: {
          'ticket': session.isAuthenticated
              ? ticket.toJson()
              : ticket.toPublicJson(),
        },
      );
    } on QueueException catch (e) {
      return ServerMessages.error(
        code: e.code,
        message: e.message,
        requestId: msg.requestId,
      );
    }
  }

  WsMessage _handleCounterCommand(
    _ClientSession session,
    ClientMessageType type,
    WsMessage msg,
  ) {
    final counterRaw = msg.payload['counterNumber'];
    if (counterRaw is! int) {
      return ServerMessages.error(
        code: 'INVALID_PAYLOAD',
        message: 'Field "counterNumber" wajib berupa angka bulat.',
        requestId: msg.requestId,
      );
    }

    final announceRaw = msg.payload['announce'];
    if (announceRaw != null && announceRaw is! bool) {
      return ServerMessages.error(
        code: 'INVALID_PAYLOAD',
        message: 'Field "announce" harus berupa boolean.',
        requestId: msg.requestId,
      );
    }
    final shouldAnnounce = (announceRaw as bool?) ?? true;

    try {
      switch (type) {
        case ClientMessageType.counterCallNext:
          final result = engine.callNext(counterNumber: counterRaw);
          broadcastState();
          if (shouldAnnounce) broadcastAnnouncement(result);
          return ServerMessages.ack(
            requestId: msg.requestId ?? '',
            data: {'ticket': result.ticket.toJson()},
          );
        case ClientMessageType.counterRecall:
          final result = engine.recall(counterNumber: counterRaw);
          broadcastState();
          if (shouldAnnounce) broadcastAnnouncement(result);
          return ServerMessages.ack(
            requestId: msg.requestId ?? '',
            data: {'ticket': result.ticket.toJson()},
          );
        case ClientMessageType.counterSkip:
          final ticket = engine.skip(counterNumber: counterRaw);
          broadcastState();
          return ServerMessages.ack(
            requestId: msg.requestId ?? '',
            data: {'ticket': ticket.toJson()},
          );
        case ClientMessageType.counterComplete:
          final ticket = engine.complete(counterNumber: counterRaw);
          broadcastState();
          return ServerMessages.ack(
            requestId: msg.requestId ?? '',
            data: {'ticket': ticket.toJson()},
          );
        case ClientMessageType.counterCallSpecific:
          final ticketId = msg.payload['ticketId'];
          if (ticketId is! String || ticketId.isEmpty) {
            return ServerMessages.error(
              code: 'INVALID_PAYLOAD',
              message: 'Field "ticketId" wajib diisi.',
              requestId: msg.requestId,
            );
          }
          final result = engine.callSpecific(
            counterNumber: counterRaw,
            ticketId: ticketId,
          );
          broadcastState();
          if (shouldAnnounce) broadcastAnnouncement(result);
          return ServerMessages.ack(
            requestId: msg.requestId ?? '',
            data: {'ticket': result.ticket.toJson()},
          );
        case ClientMessageType.hello:
        case ClientMessageType.ticketCreate:
        case ClientMessageType.ping:
          return ServerMessages.error(
            code: 'UNSUPPORTED',
            message: 'Perintah tidak didukung di handler loket.',
            requestId: msg.requestId,
          );
      }
    } on QueueException catch (e) {
      return ServerMessages.error(
        code: e.code,
        message: e.message,
        requestId: msg.requestId,
      );
    }
  }
}
