import 'dart:async';

import 'package:shared/shared.dart';
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Status koneksi ke server WebSocket.
enum ConnectionStatus {
  connecting,
  connected,
  disconnected;

  String get label => switch (this) {
        connecting => 'Menyambung...',
        connected => 'Server Terhubung',
        disconnected => 'Terputus',
      };
}

/// Event pengumuman panggilan suara dari server (`call.announce`).
class CallAnnouncement {
  final String callId;
  final String ticketDisplayNumber;
  final int counterNumber;
  final String counterName;
  final String serviceName;
  final String officer;

  const CallAnnouncement({
    required this.callId,
    required this.ticketDisplayNumber,
    required this.counterNumber,
    required this.counterName,
    required this.serviceName,
    required this.officer,
  });

  factory CallAnnouncement.fromPayload(Map<String, dynamic> payload) {
    return CallAnnouncement(
      callId: payload['callId'] as String,
      ticketDisplayNumber: payload['ticketDisplayNumber'] as String,
      counterNumber: (payload['counterNumber'] as num).toInt(),
      counterName: (payload['counterName'] as String?) ?? '',
      serviceName: (payload['serviceName'] as String?) ?? '',
      officer: (payload['officer'] as String?) ?? '',
    );
  }
}

/// Exception saat perintah ditolak server atau timeout.
class WsCommandException implements Exception {
  final String code;
  final String message;

  const WsCommandException(this.code, this.message);

  @override
  String toString() => message;
}

typedef WsChannelFactory = WebSocketChannel Function(Uri uri);

/// Layanan WebSocket client dengan reconnect otomatis (1, 2, 4, 8, lalu 10 detik).
class WsClient {
  static const List<int> reconnectBackoffSeconds = [1, 2, 4, 8, 10];
  static const Duration commandTimeout = Duration(seconds: 8);
  static const Duration pingInterval = Duration(seconds: 10);

  final WsChannelFactory _channelFactory;
  final Uuid _uuid = const Uuid();

  final _statusController = StreamController<ConnectionStatus>.broadcast();
  final _snapshotController = StreamController<QueueState>.broadcast();
  final _announceController = StreamController<CallAnnouncement>.broadcast();
  final _latencyController = StreamController<int?>.broadcast();
  final _clockOffsetController = StreamController<Duration>.broadcast();

  final Map<String, Completer<WsMessage>> _pendingRequests = {};
  final Map<String, DateTime> _pingSentAt = {};

  String _url;
  ClientRole _role;
  String? _pin;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _channelSub;
  Timer? _reconnectTimer;
  Timer? _pingTimer;
  int _reconnectAttempt = 0;
  bool _disposed = false;
  bool _hasConnectedOnce = false;
  ConnectionStatus _status = ConnectionStatus.disconnected;

  WsClient({
    required this._url,
    ClientRole initialRole = ClientRole.monitor,
    String? initialPin,
    WsChannelFactory? channelFactory,
  })  : _role = initialRole,
        _pin = initialPin,
        _channelFactory = channelFactory ?? WebSocketChannel.connect;

  String get url => _url;
  ClientRole get role => _role;
  ConnectionStatus get status => _status;
  int get currentReconnectDelaySeconds {
    final idx = _reconnectAttempt < reconnectBackoffSeconds.length
        ? _reconnectAttempt
        : reconnectBackoffSeconds.length - 1;
    return reconnectBackoffSeconds[idx];
  }

  Stream<ConnectionStatus> get statusStream => _statusController.stream;
  Stream<QueueState> get snapshotStream => _snapshotController.stream;
  Stream<CallAnnouncement> get announceStream => _announceController.stream;
  Stream<int?> get latencyStream => _latencyController.stream;
  Stream<Duration> get clockOffsetStream => _clockOffsetController.stream;

  void connect() {
    if (_disposed) return;
    _reconnectTimer?.cancel();
    _openSocket();
  }

  void updateUrl(String newUrl) {
    final trimmed = newUrl.trim();
    if (trimmed.isEmpty || trimmed == _url) return;
    _url = trimmed;
    _reconnectAttempt = 0;
    _closeCurrentSocket();
    connect();
  }

  /// Ubah role / PIN dan kirim ulang `hello` bila sudah terhubung.
  Future<WsMessage> setRole(ClientRole role, {String? pin}) async {
    _role = role;
    _pin = pin;
    if (_status == ConnectionStatus.connected && _channel != null) {
      return sendCommand(
        ClientMessages.hello(
          role: role.name,
          pin: pin,
          requestId: _uuid.v4(),
        ),
      );
    }
    return ServerMessages.ack(requestId: 'queued');
  }

  /// Kirim perintah ke server dan tunggu `ack` / `error`.
  Future<WsMessage> sendCommand(WsMessage message) async {
    if (_channel == null || _status != ConnectionStatus.connected) {
      throw const WsCommandException(
        'DISCONNECTED',
        'Tidak terhubung ke server. Menunggu koneksi ulang...',
      );
    }

    final reqId = message.requestId ?? _uuid.v4();
    final outbound = message.requestId == null
        ? WsMessage(
            type: message.type,
            requestId: reqId,
            payload: message.payload,
          )
        : message;

    final completer = Completer<WsMessage>();
    _pendingRequests[reqId] = completer;

    try {
      _channel!.sink.add(outbound.toJson());
    } catch (e) {
      _pendingRequests.remove(reqId);
      throw WsCommandException('SEND_FAILED', 'Gagal mengirim perintah: $e');
    }

    try {
      return await completer.future.timeout(
        commandTimeout,
        onTimeout: () {
          _pendingRequests.remove(reqId);
          throw const WsCommandException(
            'TIMEOUT',
            'Server tidak merespons tepat waktu.',
          );
        },
      );
    } finally {
      _pendingRequests.remove(reqId);
    }
  }

  void _openSocket() {
    if (_disposed) return;
    _closeCurrentSocket();
    _setStatus(ConnectionStatus.connecting);

    final Uri uri;
    try {
      uri = Uri.parse(_url);
    } catch (_) {
      _setStatus(ConnectionStatus.disconnected);
      _scheduleReconnect();
      return;
    }

    try {
      final channel = _channelFactory(uri);
      _channel = channel;

      _channelSub = channel.stream.listen(
        _onRawMessage,
        onDone: _onDisconnected,
        onError: (_) => _onDisconnected(),
        cancelOnError: false,
      );

      channel.ready.then((_) {
        if (_disposed || _channel != channel) return;
        _reconnectAttempt = 0;
        _hasConnectedOnce = true;
        _setStatus(ConnectionStatus.connected);
        _sendHelloSilently();
        _startPingLoop();
        _sendPing();
      }).catchError((_) {
        if (_channel == channel) {
          _onDisconnected();
        }
      });
    } catch (_) {
      _onDisconnected();
    }
  }

  void _sendHelloSilently() {
    if (_channel == null) return;
    try {
      _channel!.sink.add(
        ClientMessages.hello(
          role: _role.name,
          pin: _pin,
          requestId: _uuid.v4(),
        ).toJson(),
      );
    } catch (_) {}
  }

  void _startPingLoop() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(pingInterval, (_) => _sendPing());
  }

  void _sendPing() {
    if (_channel == null || _status != ConnectionStatus.connected) return;
    final reqId = 'ping-${_uuid.v4()}';
    _pingSentAt[reqId] = DateTime.now().toUtc();
    try {
      _channel!.sink.add(ClientMessages.ping(requestId: reqId).toJson());
    } catch (_) {
      _pingSentAt.remove(reqId);
    }
  }

  void _onRawMessage(dynamic raw) {
    if (raw is! String) return;

    // Bila pesan masuk lebih dulu sebelum channel.ready selesai, anggap terhubung.
    if (_status != ConnectionStatus.connected) {
      _reconnectAttempt = 0;
      _hasConnectedOnce = true;
      _setStatus(ConnectionStatus.connected);
      _startPingLoop();
    }

    final WsMessage msg;
    try {
      msg = WsMessage.fromJson(raw);
    } catch (_) {
      return;
    }

    switch (msg.type) {
      case 'state.snapshot':
        try {
          final state = QueueState.fromJson(msg.payload);
          final offset = state.serverTime.toUtc().difference(
                DateTime.now().toUtc(),
              );
          _clockOffsetController.add(offset);
          _snapshotController.add(state);
        } catch (_) {}

      case 'call.announce':
        try {
          _announceController.add(CallAnnouncement.fromPayload(msg.payload));
        } catch (_) {}

      case 'ack':
        final reqId = msg.requestId;
        if (reqId != null) {
          final completer = _pendingRequests.remove(reqId);
          if (completer != null && !completer.isCompleted) {
            completer.complete(msg);
          }
        }

      case 'error':
        final reqId = msg.requestId;
        final code = (msg.payload['code'] as String?) ?? 'ERROR';
        final message = (msg.payload['message'] as String?) ?? 'Terjadi error.';
        if (reqId != null) {
          final completer = _pendingRequests.remove(reqId);
          if (completer != null && !completer.isCompleted) {
            completer.completeError(WsCommandException(code, message));
          }
        }

      case 'pong':
        final reqId = msg.requestId;
        if (reqId != null) {
          final sentAt = _pingSentAt.remove(reqId);
          if (sentAt != null) {
            final rtt = DateTime.now().toUtc().difference(sentAt).inMilliseconds;
            _latencyController.add(rtt < 0 ? 0 : rtt);
          }
        }
        final serverTimeStr = msg.payload['serverTime'];
        if (serverTimeStr is String) {
          final serverDt = DateTime.tryParse(serverTimeStr);
          if (serverDt != null) {
            _clockOffsetController.add(
              serverDt.toUtc().difference(DateTime.now().toUtc()),
            );
          }
        }
    }
  }

  void _onDisconnected() {
    if (_disposed) return;
    _closeCurrentSocket();
    _setStatus(ConnectionStatus.disconnected);
    _latencyController.add(null);
    _failPendingRequests();
    _scheduleReconnect();
  }

  void _failPendingRequests() {
    final pending = Map<String, Completer<WsMessage>>.from(_pendingRequests);
    _pendingRequests.clear();
    for (final completer in pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(
          const WsCommandException(
            'DISCONNECTED',
            'Koneksi terputus saat menunggu balasan server.',
          ),
        );
      }
    }
  }

  void _scheduleReconnect() {
    if (_disposed) return;
    _reconnectTimer?.cancel();
    final delaySec = currentReconnectDelaySeconds;
    if (_reconnectAttempt < reconnectBackoffSeconds.length - 1) {
      _reconnectAttempt++;
    }
    _reconnectTimer = Timer(
      Duration(seconds: delaySec),
      _openSocket,
    );
  }

  void _closeCurrentSocket() {
    _pingTimer?.cancel();
    _pingTimer = null;
    _pingSentAt.clear();
    _channelSub?.cancel();
    _channelSub = null;
    try {
      _channel?.sink.close();
    } catch (_) {}
    _channel = null;
  }

  void _setStatus(ConnectionStatus next) {
    if (_status == next && _hasConnectedOnce) return;
    _status = next;
    if (!_statusController.isClosed) {
      _statusController.add(next);
    }
  }

  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _failPendingRequests();
    _closeCurrentSocket();
    _statusController.close();
    _snapshotController.close();
    _announceController.close();
    _latencyController.close();
    _clockOffsetController.close();
  }
}
