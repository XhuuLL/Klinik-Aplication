import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared/shared.dart';
import 'package:uuid/uuid.dart';

import '../services/local_prefs.dart';
import '../services/ws_client.dart';
import '../services/ws_url_resolver.dart';

/// State lengkap aplikasi di sisi client.
class AppQueueState {
  final ConnectionStatus connectionStatus;
  final String wsUrl;
  final int? latencyMs;
  final Duration serverClockOffset;
  final QueueState? queueState;
  final ClientRole role;
  final String? verifiedPin;
  final int selectedCounterNumber;
  final bool autoSpeakEnabled;
  final bool isCommandBusy;
  final String? lastError;

  const AppQueueState({
    required this.connectionStatus,
    required this.wsUrl,
    this.latencyMs,
    this.serverClockOffset = Duration.zero,
    this.queueState,
    this.role = ClientRole.monitor,
    this.verifiedPin,
    this.selectedCounterNumber = 2,
    this.autoSpeakEnabled = true,
    this.isCommandBusy = false,
    this.lastError,
  });

  bool get isPinAuthenticated => verifiedPin != null && verifiedPin!.isNotEmpty;

  DateTime get currentServerUtc =>
      DateTime.now().toUtc().add(serverClockOffset);

  AppQueueState copyWith({
    ConnectionStatus? connectionStatus,
    String? wsUrl,
    int? latencyMs,
    bool clearLatency = false,
    Duration? serverClockOffset,
    QueueState? queueState,
    ClientRole? role,
    String? verifiedPin,
    bool clearPin = false,
    int? selectedCounterNumber,
    bool? autoSpeakEnabled,
    bool? isCommandBusy,
    String? lastError,
    bool clearError = false,
  }) {
    return AppQueueState(
      connectionStatus: connectionStatus ?? this.connectionStatus,
      wsUrl: wsUrl ?? this.wsUrl,
      latencyMs: clearLatency ? null : (latencyMs ?? this.latencyMs),
      serverClockOffset: serverClockOffset ?? this.serverClockOffset,
      queueState: queueState ?? this.queueState,
      role: role ?? this.role,
      verifiedPin: clearPin ? null : (verifiedPin ?? this.verifiedPin),
      selectedCounterNumber:
          selectedCounterNumber ?? this.selectedCounterNumber,
      autoSpeakEnabled: autoSpeakEnabled ?? this.autoSpeakEnabled,
      isCommandBusy: isCommandBusy ?? this.isCommandBusy,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

/// Pengelola state antrean dan komunikasi WebSocket via Riverpod.
class QueueNotifier extends StateNotifier<AppQueueState> {
  final WsClient _client;
  final Uuid _uuid = const Uuid();
  final List<StreamSubscription<dynamic>> _subs = [];

  QueueNotifier({
    WsClient? client,
    bool autoConnect = true,
  })  : _client = client ??
            WsClient(
              url: WsUrlResolver.resolve(),
              initialRole: ClientRole.monitor,
            ),
        super(
          AppQueueState(
            connectionStatus: ConnectionStatus.disconnected,
            wsUrl: client?.url ?? WsUrlResolver.resolve(),
            selectedCounterNumber: _loadInitialCounter(),
            autoSpeakEnabled: _loadInitialAutoSpeak(),
          ),
        ) {
    _subs.addAll([
      _client.statusStream.listen((status) {
        state = state.copyWith(
          connectionStatus: status,
          clearLatency: status != ConnectionStatus.connected,
        );
      }),
      _client.snapshotStream.listen((snapshot) {
        var nextCounter = state.selectedCounterNumber;
        if (snapshot.config.counterByNumber(nextCounter) == null &&
            snapshot.config.counters.isNotEmpty) {
          nextCounter = snapshot.config.counters.first.number;
        }
        state = state.copyWith(
          queueState: snapshot,
          selectedCounterNumber: nextCounter,
          clearError: true,
        );
      }),
      _client.latencyStream.listen((ms) {
        state = state.copyWith(
          latencyMs: ms,
          clearLatency: ms == null,
        );
      }),
      _client.clockOffsetStream.listen((offset) {
        state = state.copyWith(serverClockOffset: offset);
      }),
    ]);

    if (autoConnect) {
      _client.connect();
    }
  }

  Stream<CallAnnouncement> get announcements => _client.announceStream;

  static int _loadInitialCounter() {
    final saved = LocalPrefs.getString(LocalPrefs.selectedCounterKey);
    return int.tryParse(saved ?? '') ?? 2;
  }

  static bool _loadInitialAutoSpeak() {
    final saved = LocalPrefs.getString(LocalPrefs.autoSpeakKey);
    if (saved == 'false') return false;
    return true;
  }

  /// Ubah peran client (monitor / kiosk / counter / ticket / history).
  Future<void> setRole(ClientRole role) async {
    if (state.role == role &&
        (role != ClientRole.counter && role != ClientRole.history ||
            state.isPinAuthenticated)) {
      return;
    }
    state = state.copyWith(role: role);
    try {
      await _client.setRole(role, pin: state.verifiedPin);
    } catch (_) {
      // Saat terputus, role tetap tersimpan untuk re-hello saat reconnect.
    }
  }

  /// Autentikasi PIN petugas / riwayat melalui server.
  Future<bool> authenticatePin(String pin, {ClientRole role = ClientRole.counter}) async {
    final trimmed = pin.trim();
    if (trimmed.isEmpty) {
      state = state.copyWith(lastError: 'PIN wajib diisi.');
      return false;
    }

    state = state.copyWith(isCommandBusy: true, clearError: true);
    try {
      await _client.setRole(role, pin: trimmed);
      state = state.copyWith(
        role: role,
        verifiedPin: trimmed,
        isCommandBusy: false,
      );
      return true;
    } on WsCommandException catch (e) {
      state = state.copyWith(
        isCommandBusy: false,
        lastError: e.message,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        isCommandBusy: false,
        lastError: e.toString(),
      );
      return false;
    }
  }

  void logoutPin() {
    state = state.copyWith(clearPin: true);
    _client.setRole(ClientRole.monitor);
  }

  void selectCounter(int counterNumber) {
    LocalPrefs.setString(
      LocalPrefs.selectedCounterKey,
      counterNumber.toString(),
    );
    state = state.copyWith(selectedCounterNumber: counterNumber);
  }

  void setAutoSpeak(bool enabled) {
    LocalPrefs.setString(
      LocalPrefs.autoSpeakKey,
      enabled.toString(),
    );
    state = state.copyWith(autoSpeakEnabled: enabled);
  }

  void updateWsUrl(String? customUrl) {
    final trimmed = customUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      LocalPrefs.setString(LocalPrefs.wsUrlKey, null);
    } else {
      LocalPrefs.setString(LocalPrefs.wsUrlKey, trimmed);
    }
    final resolved = WsUrlResolver.resolve();
    state = state.copyWith(wsUrl: resolved, clearError: true);
    _client.updateUrl(resolved);
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  /// Ambil tiket baru dari Kiosk.
  Future<Ticket?> createTicket({
    required String serviceCode,
    required PatientCategory category,
    String? patientName,
  }) async {
    final ack = await _runCommand(
      ClientMessages.ticketCreate(
        serviceCode: serviceCode,
        category: category.name,
        patientName: patientName,
        requestId: _uuid.v4(),
      ),
    );
    if (ack == null) return null;
    final rawTicket = ack.payload['ticket'];
    if (rawTicket is Map<String, dynamic>) {
      return Ticket.fromJson(rawTicket);
    }
    return null;
  }

  Future<bool> callNext() async {
    final ack = await _runCommand(
      ClientMessages.counterCallNext(
        counterNumber: state.selectedCounterNumber,
        announce: state.autoSpeakEnabled,
        requestId: _uuid.v4(),
      ),
    );
    return ack != null;
  }

  Future<bool> recall() async {
    final ack = await _runCommand(
      ClientMessages.counterRecall(
        counterNumber: state.selectedCounterNumber,
        announce: state.autoSpeakEnabled,
        requestId: _uuid.v4(),
      ),
    );
    return ack != null;
  }

  Future<bool> skip() async {
    final ack = await _runCommand(
      ClientMessages.counterSkip(
        counterNumber: state.selectedCounterNumber,
        requestId: _uuid.v4(),
      ),
    );
    return ack != null;
  }

  Future<bool> complete() async {
    final ack = await _runCommand(
      ClientMessages.counterComplete(
        counterNumber: state.selectedCounterNumber,
        requestId: _uuid.v4(),
      ),
    );
    return ack != null;
  }

  Future<bool> callSpecific(String ticketId) async {
    final ack = await _runCommand(
      ClientMessages.counterCallSpecific(
        counterNumber: state.selectedCounterNumber,
        ticketId: ticketId,
        announce: state.autoSpeakEnabled,
        requestId: _uuid.v4(),
      ),
    );
    return ack != null;
  }

  Future<WsMessage?> _runCommand(WsMessage msg) async {
    if (state.isCommandBusy) return null;
    state = state.copyWith(isCommandBusy: true, clearError: true);
    try {
      final ack = await _client.sendCommand(msg);
      state = state.copyWith(isCommandBusy: false);
      return ack;
    } on WsCommandException catch (e) {
      state = state.copyWith(
        isCommandBusy: false,
        lastError: e.message,
      );
      return null;
    } catch (e) {
      state = state.copyWith(
        isCommandBusy: false,
        lastError: e.toString(),
      );
      return null;
    }
  }

  @override
  void dispose() {
    for (final sub in _subs) {
      sub.cancel();
    }
    _client.dispose();
    super.dispose();
  }
}

final queueProvider =
    StateNotifierProvider<QueueNotifier, AppQueueState>((ref) {
  return QueueNotifier();
});

/// Stream waktu UTC saat ini yang disesuaikan dengan offset jam server (update tiap detik).
final serverClockTickProvider = StreamProvider<DateTime>((ref) async* {
  final offset = ref.watch(
    queueProvider.select((s) => s.serverClockOffset),
  );
  yield DateTime.now().toUtc().add(offset);
  await for (final _ in Stream<void>.periodic(const Duration(seconds: 1))) {
    yield DateTime.now().toUtc().add(offset);
  }
});
