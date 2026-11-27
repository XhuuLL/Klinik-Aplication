import 'dart:convert';

/// Tipe pesan dari Client ke Server.
enum ClientMessageType {
  hello,
  ticketCreate,
  counterCallNext,
  counterRecall,
  counterSkip,
  counterComplete,
  counterCallSpecific,
  ping;

  String get value => switch (this) {
        hello => 'hello',
        ticketCreate => 'ticket.create',
        counterCallNext => 'counter.callNext',
        counterRecall => 'counter.recall',
        counterSkip => 'counter.skip',
        counterComplete => 'counter.complete',
        counterCallSpecific => 'counter.callSpecific',
        ping => 'ping',
      };

  static ClientMessageType fromValue(String value) {
    return ClientMessageType.values.firstWhere(
      (t) => t.value == value,
      orElse: () => throw ArgumentError('Unknown message type: $value'),
    );
  }
}

/// Tipe pesan dari Server ke Client.
enum ServerMessageType {
  stateSnapshot,
  callAnnounce,
  ack,
  error,
  pong;

  String get value => switch (this) {
        stateSnapshot => 'state.snapshot',
        callAnnounce => 'call.announce',
        ack => 'ack',
        error => 'error',
        pong => 'pong',
      };
}

/// Pesan WebSocket generik.
class WsMessage {
  final String type;
  final String? requestId;
  final Map<String, dynamic> payload;

  const WsMessage({
    required this.type,
    this.requestId,
    this.payload = const {},
  });

  factory WsMessage.fromJson(String raw) {
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return WsMessage(
      type: json['type'] as String,
      requestId: json['requestId'] as String?,
      payload: (json['payload'] as Map<String, dynamic>?) ?? {},
    );
  }

  String toJson() => jsonEncode({
        'type': type,
        if (requestId != null) 'requestId': requestId,
        'payload': payload,
      });

  @override
  String toString() => 'WsMessage($type, requestId=$requestId)';
}

/// Helpers untuk membangun pesan client.
class ClientMessages {
  static WsMessage hello({
    required String role,
    String? pin,
    String? requestId,
  }) =>
      WsMessage(
        type: ClientMessageType.hello.value,
        requestId: requestId,
        payload: {
          'role': role,
          if (pin != null) 'pin': pin,
        },
      );

  static WsMessage ticketCreate({
    required String serviceCode,
    required String category,
    String? patientName,
    String? requestId,
  }) =>
      WsMessage(
        type: ClientMessageType.ticketCreate.value,
        requestId: requestId,
        payload: {
          'serviceCode': serviceCode,
          'category': category,
          if (patientName != null) 'patientName': patientName,
        },
      );

  static WsMessage counterCallNext({
    required int counterNumber,
    bool announce = true,
    String? requestId,
  }) =>
      WsMessage(
        type: ClientMessageType.counterCallNext.value,
        requestId: requestId,
        payload: {
          'counterNumber': counterNumber,
          'announce': announce,
        },
      );

  static WsMessage counterRecall({
    required int counterNumber,
    bool announce = true,
    String? requestId,
  }) =>
      WsMessage(
        type: ClientMessageType.counterRecall.value,
        requestId: requestId,
        payload: {
          'counterNumber': counterNumber,
          'announce': announce,
        },
      );

  static WsMessage counterSkip({
    required int counterNumber,
    String? requestId,
  }) =>
      WsMessage(
        type: ClientMessageType.counterSkip.value,
        requestId: requestId,
        payload: {'counterNumber': counterNumber},
      );

  static WsMessage counterComplete({
    required int counterNumber,
    String? requestId,
  }) =>
      WsMessage(
        type: ClientMessageType.counterComplete.value,
        requestId: requestId,
        payload: {'counterNumber': counterNumber},
      );

  static WsMessage counterCallSpecific({
    required int counterNumber,
    required String ticketId,
    bool announce = true,
    String? requestId,
  }) =>
      WsMessage(
        type: ClientMessageType.counterCallSpecific.value,
        requestId: requestId,
        payload: {
          'counterNumber': counterNumber,
          'ticketId': ticketId,
          'announce': announce,
        },
      );

  static WsMessage ping({String? requestId}) =>
      WsMessage(type: ClientMessageType.ping.value, requestId: requestId);
}

/// Helpers untuk membangun pesan server.
class ServerMessages {
  static WsMessage stateSnapshot({
    required Map<String, dynamic> state,
  }) =>
      WsMessage(
        type: ServerMessageType.stateSnapshot.value,
        payload: state,
      );

  static WsMessage callAnnounce({
    required String callId,
    required String ticketDisplayNumber,
    required int counterNumber,
    required String counterName,
    required String serviceName,
    required String officer,
  }) =>
      WsMessage(
        type: ServerMessageType.callAnnounce.value,
        payload: {
          'callId': callId,
          'ticketDisplayNumber': ticketDisplayNumber,
          'counterNumber': counterNumber,
          'counterName': counterName,
          'serviceName': serviceName,
          'officer': officer,
        },
      );

  static WsMessage ack({
    required String requestId,
    Map<String, dynamic> data = const {},
  }) =>
      WsMessage(
        type: ServerMessageType.ack.value,
        requestId: requestId,
        payload: data,
      );

  static WsMessage error({
    required String code,
    required String message,
    String? requestId,
  }) =>
      WsMessage(
        type: ServerMessageType.error.value,
        requestId: requestId,
        payload: {'code': code, 'message': message},
      );

  static WsMessage pong({String? requestId, DateTime? serverTime}) => WsMessage(
        type: ServerMessageType.pong.value,
        requestId: requestId,
        payload: {
          if (serverTime != null)
            'serverTime': serverTime.toUtc().toIso8601String(),
        },
      );
}
