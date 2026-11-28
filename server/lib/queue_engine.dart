import 'package:shared/shared.dart';
import 'package:uuid/uuid.dart';

import 'storage.dart';

/// Exception bisnis pada aturan antrean.
class QueueException implements Exception {
  final String code;
  final String message;

  const QueueException(this.code, this.message);

  @override
  String toString() => 'QueueException($code: $message)';
}

/// Hasil pemanggilan tiket pada suatu loket.
class CallResult {
  final Ticket ticket;
  final Counter counter;
  final Service service;

  const CallResult({
    required this.ticket,
    required this.counter,
    required this.service,
  });
}

/// Mesin aturan antrean sinkron (single source of truth).
///
/// Seluruh pembacaan dan perubahan state di setiap method dijalankan secara
/// sinkron tanpa `await` di tengahnya untuk mencegah race condition antar loket.
class QueueEngine {
  AppConfig _config;
  final QueueStorage? storage;
  final DateTime Function() _now;
  final String Function() _idGenerator;

  int _version = 1;
  String _date;
  final List<Ticket> _tickets = [];
  final Map<int, String?> _activeTicketByCounter = {};
  final Map<String, int> _lastNumberByService = {};

  AppConfig get config => _config;

  QueueEngine._({
    required AppConfig config,
    this.storage,
    required DateTime Function() nowProvider,
    required String Function() idGenerator,
    required String initialDate,
  })  : _config = config,
        _now = nowProvider,
        _idGenerator = idGenerator,
        _date = initialDate {
    _resetMaps();
  }

  /// Inisialisasi engine dan muat state dari [storage] bila tersedia.
  factory QueueEngine.initialize({
    required AppConfig config,
    QueueStorage? storage,
    DateTime Function()? nowProvider,
    String Function()? idGenerator,
    bool demoMode = false,
  }) {
    final nowFn = nowProvider ?? DateTime.now;
    final idFn = idGenerator ?? const Uuid().v4;
    final todayWib = WibTime.dateKey(nowFn());

    final engine = QueueEngine._(
      config: config,
      storage: storage,
      nowProvider: nowFn,
      idGenerator: idFn,
      initialDate: todayWib,
    );

    if (storage != null) {
      final loaded = storage.loadSync();
      if (loaded != null) {
        if (loaded.date != todayWib) {
          if (loaded.tickets.isNotEmpty) {
            storage.archiveDaySync(loaded);
          }
          engine._version = loaded.version + 1;
          if (demoMode) {
            engine.seedDemoData();
          } else {
            storage.saveAtomicSync(engine._toPersistedData());
          }
        } else {
          engine._restore(loaded);
        }
        return engine;
      }
    }

    if (demoMode) {
      engine.seedDemoData();
    } else if (storage != null) {
      storage.saveAtomicSync(engine._toPersistedData());
    }

    return engine;
  }

  /// Inisialisasi engine dengan data yang sudah dimuat secara asinkron
  /// (misalnya dari MySQL). Tidak memanggil loadSync.
  factory QueueEngine.initializeWithData({
    required AppConfig config,
    QueueStorage? storage,
    PersistedQueueData? loadedData,
    DateTime Function()? nowProvider,
    String Function()? idGenerator,
    bool demoMode = false,
  }) {
    final nowFn = nowProvider ?? DateTime.now;
    final idFn = idGenerator ?? const Uuid().v4;
    final todayWib = WibTime.dateKey(nowFn());

    final engine = QueueEngine._(
      config: config,
      storage: storage,
      nowProvider: nowFn,
      idGenerator: idFn,
      initialDate: todayWib,
    );

    if (loadedData != null) {
      if (loadedData.date != todayWib) {
        // Data dari hari lain; arsipkan dan mulai baru.
        if (loadedData.tickets.isNotEmpty && storage != null) {
          storage.archiveDaySync(loadedData);
        }
        engine._version = loadedData.version + 1;
        if (demoMode) {
          engine.seedDemoData();
        } else {
          storage?.saveAtomicSync(engine._toPersistedData());
        }
      } else {
        engine._restore(loadedData);
      }
    } else if (demoMode) {
      engine.seedDemoData();
    }

    return engine;
  }

  void _resetMaps() {
    _activeTicketByCounter.clear();
    for (final c in config.counters) {
      _activeTicketByCounter[c.number] = null;
    }
    _lastNumberByService.clear();
    for (final s in config.services) {
      _lastNumberByService[s.code] = 0;
    }
  }

  void _restore(PersistedQueueData data) {
    _date = data.date;
    _version = data.version;
    _tickets
      ..clear()
      ..addAll(data.tickets);

    _resetMaps();

    // Pulihkan nomor terakhir per layanan (ambil nilai maksimum yang aman).
    for (final entry in data.lastNumberByService.entries) {
      if (_lastNumberByService.containsKey(entry.key)) {
        _lastNumberByService[entry.key] = entry.value;
      }
    }
    for (final ticket in _tickets) {
      final prev = _lastNumberByService[ticket.serviceCode] ?? 0;
      if (ticket.number > prev) {
        _lastNumberByService[ticket.serviceCode] = ticket.number;
      }
    }

    // Pulihkan tiket aktif loket yang valid dan masih berstatus called.
    final ticketsById = {for (final t in _tickets) t.id: t};
    for (final entry in data.activeTicketByCounter.entries) {
      if (!_activeTicketByCounter.containsKey(entry.key)) continue;
      final ticketId = entry.value;
      if (ticketId == null) continue;
      final ticket = ticketsById[ticketId];
      if (ticket != null && ticket.status == TicketStatus.called) {
        _activeTicketByCounter[entry.key] = ticketId;
      }
    }
  }

  String get currentDate => _date;
  int get version => _version;

  /// Salinan data persisten saat ini (dipakai saat sinkronisasi ulang database).
  PersistedQueueData exportSnapshot() => _toPersistedData();

  /// Perbarui konfigurasi secara langsung di memori (misalnya dari Kelola Data / DB).
  void updateConfig(AppConfig newConfig) {
    _config = newConfig;
    for (final c in _config.counters) {
      _activeTicketByCounter.putIfAbsent(c.number, () => null);
    }
    for (final s in _config.services) {
      _lastNumberByService.putIfAbsent(s.code, () => 0);
    }
    _version++;
  }

  /// Sinkronkan konfigurasi dan (bila memori belum memiliki tiket) muat tiket DB.
  void syncFromDatabase(AppConfig dbConfig, PersistedQueueData? dbData) {
    final todayWib = WibTime.dateKey(_now());
    _config = dbConfig;
    if (_tickets.isEmpty && dbData != null && dbData.date == todayWib) {
      _restore(dbData);
      _version++;
    } else {
      updateConfig(dbConfig);
    }
  }

  /// Cek pergantian hari (WIB). Jika hari berganti, arsipkan data lama lalu reset.
  bool checkDayRollover() {
    final todayWib = WibTime.dateKey(_now());
    if (todayWib == _date) return false;

    if (_tickets.isNotEmpty && storage != null) {
      final oldData = _toPersistedData();
      storage!.archiveDay(oldData);
    }

    _date = todayWib;
    _tickets.clear();
    _resetMaps();
    _version++;
    _persistAsync();
    return true;
  }

  /// Ambil snapshot immutable saat ini.
  QueueState snapshot() {
    return QueueState(
      version: _version,
      serverTime: _now().toUtc(),
      date: _date,
      config: config,
      tickets: _tickets.map(_cloneTicket).toList(),
      activeTicketByCounter: Map<int, String?>.from(_activeTicketByCounter),
    );
  }

  /// Buat tiket baru di layanan tertentu.
  Ticket createTicket({
    required String serviceCode,
    required PatientCategory category,
    String? patientName,
  }) {
    checkDayRollover();

    final service = config.serviceByCode(serviceCode);
    if (service == null) {
      throw QueueException(
        'INVALID_SERVICE',
        'Kode layanan "$serviceCode" tidak ditemukan.',
      );
    }

    final normalizedName = _normalizeName(patientName);
    final nextNum = (_lastNumberByService[serviceCode] ?? 0) + 1;
    _lastNumberByService[serviceCode] = nextNum;

    final ticket = Ticket(
      id: _idGenerator(),
      serviceCode: serviceCode,
      number: nextNum,
      category: category,
      patientName: normalizedName,
      status: TicketStatus.waiting,
      createdAt: _now().toUtc(),
    );

    _tickets.add(ticket);
    _version++;
    storage?.saveTicketCreated(_toPersistedData(), _cloneTicket(ticket));
    return _cloneTicket(ticket);
  }

  /// Panggil tiket berikutnya untuk [counterNumber].
  ///
  /// Jika antrean menunggu kosong, tidak ada perubahan state sama sekali dan
  /// melempar [QueueException] dengan kode `EMPTY_QUEUE`.
  CallResult callNext({required int counterNumber}) {
    checkDayRollover();

    final counter = _requireCounter(counterNumber);
    final waiting = _waitingTicketsForService(counter.serviceCode);
    if (waiting.isEmpty) {
      throw const QueueException('EMPTY_QUEUE', 'Antrean kosong');
    }

    final nowUtc = _now().toUtc();
    final completedTicketId = _completeActiveIfPresent(counterNumber, nowUtc);

    final nextTicket = waiting.first;
    nextTicket.status = TicketStatus.called;
    nextTicket.calledAt = nowUtc;
    nextTicket.completedAt = null;
    nextTicket.counterNumber = counterNumber;
    _activeTicketByCounter[counterNumber] = nextTicket.id;

    _version++;
    final clonedNext = _cloneTicket(nextTicket);
    storage?.saveCallTransition(
      _toPersistedData(),
      counterNumber: counterNumber,
      calledTicket: clonedNext,
      completedTicketId: completedTicketId,
      completedAt: completedTicketId != null ? nowUtc : null,
    );

    final service = config.serviceByCode(counter.serviceCode)!;
    return CallResult(
      ticket: clonedNext,
      counter: counter,
      service: service,
    );
  }

  /// Panggil ulang tiket aktif pada [counterNumber].
  CallResult recall({required int counterNumber}) {
    checkDayRollover();

    final counter = _requireCounter(counterNumber);
    final active = _requireActiveTicket(counterNumber);

    active.calledAt = _now().toUtc();
    _version++;
    final cloned = _cloneTicket(active);
    storage?.saveTicketStatusChange(_toPersistedData(), cloned);

    final service = config.serviceByCode(counter.serviceCode)!;
    return CallResult(
      ticket: cloned,
      counter: counter,
      service: service,
    );
  }

  /// Lewati tiket aktif pada [counterNumber].
  Ticket skip({required int counterNumber}) {
    checkDayRollover();

    _requireCounter(counterNumber);
    final active = _requireActiveTicket(counterNumber);

    active.status = TicketStatus.skipped;
    _activeTicketByCounter[counterNumber] = null;

    _version++;
    final cloned = _cloneTicket(active);
    storage?.saveTicketStatusChange(_toPersistedData(), cloned);
    return cloned;
  }

  /// Selesaikan pemeriksaan tiket aktif pada [counterNumber].
  Ticket complete({required int counterNumber}) {
    checkDayRollover();

    _requireCounter(counterNumber);
    final active = _requireActiveTicket(counterNumber);

    active.status = TicketStatus.done;
    active.completedAt = _now().toUtc();
    _activeTicketByCounter[counterNumber] = null;

    _version++;
    final cloned = _cloneTicket(active);
    storage?.saveTicketStatusChange(_toPersistedData(), cloned);
    return cloned;
  }

  /// Panggil tiket spesifik (status `waiting` atau `skipped`) pada [counterNumber].
  CallResult callSpecific({
    required int counterNumber,
    required String ticketId,
  }) {
    checkDayRollover();

    final counter = _requireCounter(counterNumber);
    final target = _findTicketById(ticketId);
    if (target == null) {
      throw const QueueException(
        'TICKET_NOT_FOUND',
        'Tiket tidak ditemukan.',
      );
    }
    if (target.serviceCode != counter.serviceCode) {
      throw QueueException(
        'SERVICE_MISMATCH',
        'Tiket ${target.displayNumber} bukan untuk layanan loket $counterNumber.',
      );
    }
    if (target.status != TicketStatus.waiting &&
        target.status != TicketStatus.skipped) {
      throw QueueException(
        'TICKET_UNAVAILABLE',
        'Tiket ${target.displayNumber} tidak dapat dipanggil (${target.status.label}).',
      );
    }

    final nowUtc = _now().toUtc();
    final completedTicketId = _completeActiveIfPresent(counterNumber, nowUtc);

    target.status = TicketStatus.called;
    target.calledAt = nowUtc;
    target.completedAt = null;
    target.counterNumber = counterNumber;
    _activeTicketByCounter[counterNumber] = target.id;

    _version++;
    final clonedTarget = _cloneTicket(target);
    storage?.saveCallTransition(
      _toPersistedData(),
      counterNumber: counterNumber,
      calledTicket: clonedTarget,
      completedTicketId: completedTicketId,
      completedAt: completedTicketId != null ? nowUtc : null,
    );

    final service = config.serviceByCode(counter.serviceCode)!;
    return CallResult(
      ticket: clonedTarget,
      counter: counter,
      service: service,
    );
  }

  /// Isi data contoh untuk mode `--demo` sesuai desain acuan.
  void seedDemoData() {
    final nowUtc = _now().toUtc();
    _date = WibTime.dateKey(nowUtc);
    _tickets.clear();
    _resetMaps();

    DateTime ago(int minutes, [int seconds = 0]) =>
        nowUtc.subtract(Duration(minutes: minutes, seconds: seconds));

    // Tiket selesai (done) agar ringkasan harian & rata-rata durasi realistis.
    for (var i = 1; i <= 13; i++) {
      _tickets.add(
        Ticket(
          id: 'demo-a-$i',
          serviceCode: 'A',
          number: i,
          category: i % 3 == 0 ? PatientCategory.bpjs : PatientCategory.umum,
          patientName: 'Pasien Umum $i',
          status: TicketStatus.done,
          createdAt: ago(180 - i * 10),
          calledAt: ago(170 - i * 10),
          completedAt: ago(166 - i * 10),
          counterNumber: 2,
        ),
      );
    }
    for (var i = 1; i <= 7; i++) {
      _tickets.add(
        Ticket(
          id: 'demo-b-$i',
          serviceCode: 'B',
          number: i,
          category: PatientCategory.umum,
          patientName: 'Pasien Gigi $i',
          status: TicketStatus.done,
          createdAt: ago(140 - i * 12),
          calledAt: ago(130 - i * 12),
          completedAt: ago(124 - i * 12),
          counterNumber: 1,
        ),
      );
    }
    for (var i = 1; i <= 3; i++) {
      _tickets.add(
        Ticket(
          id: 'demo-c-$i',
          serviceCode: 'C',
          number: i,
          category: PatientCategory.bpjs,
          patientName: 'Pasien Kasir $i',
          status: TicketStatus.done,
          createdAt: ago(90 - i * 15),
          calledAt: ago(80 - i * 15),
          completedAt: ago(76 - i * 15),
          counterNumber: i.isOdd ? 3 : 4,
        ),
      );
    }

    // Tiket aktif tiap loket.
    final activeB = Ticket(
      id: 'demo-b-8',
      serviceCode: 'B',
      number: 8,
      category: PatientCategory.umum,
      patientName: 'Ibu Sari W.',
      status: TicketStatus.called,
      createdAt: ago(15),
      calledAt: ago(2),
      counterNumber: 1,
    );
    final activeA = Ticket(
      id: 'demo-a-14',
      serviceCode: 'A',
      number: 14,
      category: PatientCategory.bpjs,
      patientName: 'Sdr. Bambang H.',
      status: TicketStatus.called,
      createdAt: ago(18),
      calledAt: ago(0, 5),
      counterNumber: 2,
    );
    final activeC1 = Ticket(
      id: 'demo-c-4',
      serviceCode: 'C',
      number: 4,
      category: PatientCategory.bpjs,
      patientName: 'Tn. Agus P.',
      status: TicketStatus.called,
      createdAt: ago(14),
      calledAt: ago(1, 30),
      counterNumber: 3,
    );
    final skippedC = Ticket(
      id: 'demo-c-5',
      serviceCode: 'C',
      number: 5,
      category: PatientCategory.umum,
      patientName: 'Nn. Rina M.',
      status: TicketStatus.skipped,
      createdAt: ago(12),
      calledAt: ago(3),
      counterNumber: 4,
    );
    final skippedA = Ticket(
      id: 'demo-a-12',
      serviceCode: 'A',
      number: 12,
      category: PatientCategory.umum,
      patientName: 'Tn. Budi S.',
      status: TicketStatus.skipped,
      createdAt: ago(45),
      calledAt: ago(25),
      counterNumber: 2,
    );

    _tickets.addAll([activeB, activeA, activeC1, skippedC, skippedA]);
    _activeTicketByCounter[1] = activeB.id;
    _activeTicketByCounter[2] = activeA.id;
    _activeTicketByCounter[3] = activeC1.id;
    _activeTicketByCounter[4] = null;

    // Antrean menunggu Layanan A (A-015..A-018)
    _tickets.addAll([
      Ticket(
        id: 'demo-a-15',
        serviceCode: 'A',
        number: 15,
        category: PatientCategory.umum,
        patientName: 'Sdr. Andi K.',
        status: TicketStatus.waiting,
        createdAt: ago(10),
      ),
      Ticket(
        id: 'demo-a-16',
        serviceCode: 'A',
        number: 16,
        category: PatientCategory.bpjs,
        patientName: 'Ibu Dewi L.',
        status: TicketStatus.waiting,
        createdAt: ago(7),
      ),
      Ticket(
        id: 'demo-a-17',
        serviceCode: 'A',
        number: 17,
        category: PatientCategory.umum,
        patientName: 'Tn. Eko W.',
        status: TicketStatus.waiting,
        createdAt: ago(5),
      ),
      Ticket(
        id: 'demo-a-18',
        serviceCode: 'A',
        number: 18,
        category: PatientCategory.lansia,
        patientName: 'Ny. Siti R.',
        status: TicketStatus.waiting,
        createdAt: ago(3),
      ),
    ]);

    // Antrean menunggu Layanan B (B-009..B-011)
    for (var i = 9; i <= 11; i++) {
      _tickets.add(
        Ticket(
          id: 'demo-b-$i',
          serviceCode: 'B',
          number: i,
          category: PatientCategory.umum,
          status: TicketStatus.waiting,
          createdAt: ago(20 - i),
        ),
      );
    }

    // Antrean menunggu Layanan C (C-006..C-010)
    for (var i = 6; i <= 10; i++) {
      _tickets.add(
        Ticket(
          id: 'demo-c-$i',
          serviceCode: 'C',
          number: i,
          category: i == 8 ? PatientCategory.lansia : PatientCategory.bpjs,
          status: TicketStatus.waiting,
          createdAt: ago(16 - i),
        ),
      );
    }

    _lastNumberByService['A'] = 18;
    _lastNumberByService['B'] = 11;
    _lastNumberByService['C'] = 10;
    _version++;
    storage?.saveAtomicSync(_toPersistedData());
  }

  Counter _requireCounter(int counterNumber) {
    final counter = config.counterByNumber(counterNumber);
    if (counter == null) {
      throw QueueException(
        'INVALID_COUNTER',
        'Loket $counterNumber tidak ditemukan.',
      );
    }
    return counter;
  }

  Ticket _requireActiveTicket(int counterNumber) {
    final activeId = _activeTicketByCounter[counterNumber];
    if (activeId == null) {
      throw QueueException(
        'NO_ACTIVE_TICKET',
        'Tidak ada tiket aktif pada loket $counterNumber.',
      );
    }
    final ticket = _findTicketById(activeId);
    if (ticket == null || ticket.status != TicketStatus.called) {
      _activeTicketByCounter[counterNumber] = null;
      throw QueueException(
        'NO_ACTIVE_TICKET',
        'Tidak ada tiket aktif pada loket $counterNumber.',
      );
    }
    return ticket;
  }

  String? _completeActiveIfPresent(int counterNumber, DateTime nowUtc) {
    final activeId = _activeTicketByCounter[counterNumber];
    if (activeId == null) return null;
    String? completedId;
    final active = _findTicketById(activeId);
    if (active != null && active.status == TicketStatus.called) {
      active.status = TicketStatus.done;
      active.completedAt = nowUtc;
      completedId = active.id;
    }
    _activeTicketByCounter[counterNumber] = null;
    return completedId;
  }

  List<Ticket> _waitingTicketsForService(String serviceCode) {
    final list = _tickets
        .where(
          (t) =>
              t.serviceCode == serviceCode && t.status == TicketStatus.waiting,
        )
        .toList();
    list.sort(QueueState.compareWaitingTickets);
    return list;
  }

  Ticket? _findTicketById(String id) {
    for (final t in _tickets) {
      if (t.id == id) return t;
    }
    return null;
  }

  String? _normalizeName(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    return trimmed.length > 100 ? trimmed.substring(0, 100) : trimmed;
  }

  Ticket _cloneTicket(Ticket t) => Ticket(
        id: t.id,
        serviceCode: t.serviceCode,
        number: t.number,
        category: t.category,
        patientName: t.patientName,
        status: t.status,
        createdAt: t.createdAt,
        calledAt: t.calledAt,
        completedAt: t.completedAt,
        counterNumber: t.counterNumber,
      );

  PersistedQueueData _toPersistedData() => PersistedQueueData(
        date: _date,
        version: _version,
        tickets: _tickets.map(_cloneTicket).toList(),
        activeTicketByCounter: Map<int, String?>.from(_activeTicketByCounter),
        lastNumberByService: Map<String, int>.from(_lastNumberByService),
      );

  void _persistAsync() {
    storage?.saveAtomic(_toPersistedData());
  }
}
