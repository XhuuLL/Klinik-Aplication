import 'enums.dart';
import 'ticket.dart';
import 'config.dart';

/// State snapshot antrean yang dikirim server ke client.
class QueueState {
  static const double defaultDurationMinutes = 5.0;

  final int version;
  final DateTime serverTime;
  final String date;
  final AppConfig config;
  final List<Ticket> tickets;
  final Map<int, String?> activeTicketByCounter;

  const QueueState({
    required this.version,
    required this.serverTime,
    required this.date,
    required this.config,
    required this.tickets,
    required this.activeTicketByCounter,
  });

  factory QueueState.fromJson(Map<String, dynamic> json) {
    final config = AppConfig.fromJson(json['config'] as Map<String, dynamic>);
    return QueueState(
      version: json['version'] as int,
      serverTime: DateTime.parse(json['serverTime'] as String),
      date: json['date'] as String,
      config: config,
      tickets: (json['tickets'] as List)
          .map((t) => Ticket.fromJson(t as Map<String, dynamic>))
          .toList(),
      activeTicketByCounter:
          (json['activeTicketByCounter'] as Map<String, dynamic>).map(
        (k, v) => MapEntry(int.parse(k), v as String?),
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'version': version,
        'serverTime': serverTime.toIso8601String(),
        'date': date,
        'config': config.toJson(),
        'tickets': tickets.map((t) => t.toJson()).toList(),
        'activeTicketByCounter': activeTicketByCounter.map(
          (k, v) => MapEntry(k.toString(), v),
        ),
      };

  /// Versi untuk dikirim ke client (selalu tanpa PIN; nama pasien opsional).
  Map<String, dynamic> toClientJson({required bool includePatientNames}) => {
        'version': version,
        'serverTime': serverTime.toIso8601String(),
        'date': date,
        'config': config.toClientJson(),
        'tickets': tickets
            .map((t) => includePatientNames ? t.toJson() : t.toPublicJson())
            .toList(),
        'activeTicketByCounter': activeTicketByCounter.map(
          (k, v) => MapEntry(k.toString(), v),
        ),
      };

  /// Versi publik (tanpa nama pasien dan tanpa PIN).
  Map<String, dynamic> toPublicJson() =>
      toClientJson(includePatientNames: false);

  /// Cari tiket berdasarkan ID.
  Ticket? ticketById(String id) {
    for (final t in tickets) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// Tiket aktif yang sedang dipanggil/dilayani pada loket tertentu.
  Ticket? activeTicketForCounter(int counterNumber) {
    final activeId = activeTicketByCounter[counterNumber];
    if (activeId == null) return null;
    return ticketById(activeId);
  }

  /// Daftar tiket menunggu untuk layanan tertentu, terurut prioritas lalu waktu ambil.
  List<Ticket> waitingTicketsForService(String serviceCode) {
    final list = tickets
        .where(
          (t) =>
              t.serviceCode == serviceCode && t.status == TicketStatus.waiting,
        )
        .toList();
    list.sort(compareWaitingTickets);
    return list;
  }

  /// Daftar tiket yang dilewati untuk layanan tertentu.
  List<Ticket> skippedTicketsForService(String serviceCode) {
    final list = tickets
        .where(
          (t) =>
              t.serviceCode == serviceCode && t.status == TicketStatus.skipped,
        )
        .toList();
    list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  /// Tiket berikutnya yang akan dipanggil untuk layanan tertentu.
  Ticket? nextTicketForService(String serviceCode) {
    final waiting = waitingTicketsForService(serviceCode);
    return waiting.isEmpty ? null : waiting.first;
  }

  /// Posisi antrean (1-based) tiket menunggu pada layanannya, atau null jika bukan waiting.
  int? waitingPositionOf(String ticketId) {
    final ticket = ticketById(ticketId);
    if (ticket == null || ticket.status != TicketStatus.waiting) return null;
    final waiting = waitingTicketsForService(ticket.serviceCode);
    final idx = waiting.indexWhere((t) => t.id == ticketId);
    return idx == -1 ? null : idx + 1;
  }

  /// Daftar tiket selesai hari ini (bisa difilter per loket atau layanan).
  List<Ticket> doneTickets({int? counterNumber, String? serviceCode}) {
    return tickets.where((t) {
      if (t.status != TicketStatus.done) return false;
      if (counterNumber != null && t.counterNumber != counterNumber) {
        return false;
      }
      if (serviceCode != null && t.serviceCode != serviceCode) return false;
      return true;
    }).toList();
  }

  /// Rata-rata durasi pelayanan (menit) dari tiket `done` hari ini.
  /// Default 5 menit jika belum ada data durasi valid.
  double averageDurationMinutes({int? counterNumber, String? serviceCode}) {
    final completed = doneTickets(
      counterNumber: counterNumber,
      serviceCode: serviceCode,
    );
    var totalMs = 0;
    var count = 0;
    for (final t in completed) {
      if (t.calledAt != null && t.completedAt != null) {
        final diffMs = t.completedAt!.difference(t.calledAt!).inMilliseconds;
        if (diffMs >= 0) {
          totalMs += diffMs;
          count++;
        }
      }
    }
    if (count == 0) return defaultDurationMinutes;
    return totalMs / count / 60000.0;
  }

  /// Estimasi waktu tunggu dalam menit:
  /// ceil(posisi / jumlah loket layanan itu) * rata-rata durasi hari ini (default 5 menit).
  int estimatedWaitMinutes(String serviceCode, int position) {
    if (position <= 0) return 0;
    final counterCount = config.countersForService(serviceCode).length;
    final effectiveCounters = counterCount > 0 ? counterCount : 1;
    final batches = (position / effectiveCounters).ceil();
    final avgMin = averageDurationMinutes(serviceCode: serviceCode);
    final estimated = (batches * avgMin).round();
    return estimated < 1 ? 1 : estimated;
  }

  /// Pembanding urutan antrean menunggu: Lansia/Disabilitas dahulu, lalu waktu ambil.
  static int compareWaitingTickets(Ticket a, Ticket b) {
    if (a.category.isPriority != b.category.isPriority) {
      return a.category.isPriority ? -1 : 1;
    }
    final timeCmp = a.createdAt.compareTo(b.createdAt);
    if (timeCmp != 0) return timeCmp;
    return a.number.compareTo(b.number);
  }
}
