import 'dart:io';

import 'package:server/queue_engine.dart';
import 'package:server/storage.dart';
import 'package:shared/shared.dart';
import 'package:test/test.dart';

AppConfig _testConfig() => const AppConfig(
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

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('sim_antre_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('penomoran per layanan dan reset harian WIB serta arsip', () async {
    var fakeNow = DateTime.utc(2026, 11, 27, 2, 0); // 09:00 WIB 27 Nov
    final storage = QueueStorage(dataDir: tempDir.path);
    final engine = QueueEngine.initialize(
      config: _testConfig(),
      storage: storage,
      nowProvider: () => fakeNow,
    );

    final a1 = engine.createTicket(
      serviceCode: 'A',
      category: PatientCategory.umum,
    );
    final a2 = engine.createTicket(
      serviceCode: 'A',
      category: PatientCategory.bpjs,
    );
    final b1 = engine.createTicket(
      serviceCode: 'B',
      category: PatientCategory.umum,
    );

    expect(a1.displayNumber, 'A-001');
    expect(a2.displayNumber, 'A-002');
    expect(b1.displayNumber, 'B-001');
    expect(engine.currentDate, '2026-11-27');

    // Maju ke 17:05 UTC = 00:05 WIB hari berikutnya (28 Nov)
    fakeNow = DateTime.utc(2026, 11, 27, 17, 5);
    final aReset = engine.createTicket(
      serviceCode: 'A',
      category: PatientCategory.umum,
    );
    await storage.flush();

    expect(engine.currentDate, '2026-11-28');
    expect(aReset.displayNumber, 'A-001');
    expect(engine.snapshot().tickets.length, 1);

    // Pastikan arsip hari lama terbuat
    final archiveFile = File(
      '${storage.archiveDir.path}${Platform.pathSeparator}antrean-2026-11-27.json',
    );
    expect(archiveFile.existsSync(), isTrue);
  });

  test('prioritas lansia didahulukan di atas umum/BPJS', () {
    var fakeNow = DateTime.utc(2026, 11, 27, 1, 0);
    final engine = QueueEngine.initialize(
      config: _testConfig(),
      nowProvider: () => fakeNow,
    );

    engine.createTicket(serviceCode: 'A', category: PatientCategory.umum);
    fakeNow = fakeNow.add(const Duration(minutes: 1));
    engine.createTicket(serviceCode: 'A', category: PatientCategory.bpjs);
    fakeNow = fakeNow.add(const Duration(minutes: 1));
    final lansia1 = engine.createTicket(
      serviceCode: 'A',
      category: PatientCategory.lansia,
      patientName: 'Ny. Siti',
    );
    fakeNow = fakeNow.add(const Duration(minutes: 1));
    final lansia2 = engine.createTicket(
      serviceCode: 'A',
      category: PatientCategory.lansia,
      patientName: 'Tn. Hasan',
    );

    final call1 = engine.callNext(counterNumber: 2);
    final call2 = engine.callNext(counterNumber: 2);
    final call3 = engine.callNext(counterNumber: 2);
    final call4 = engine.callNext(counterNumber: 2);

    expect(call1.ticket.id, lansia1.id);
    expect(call2.ticket.id, lansia2.id);
    expect(call3.ticket.displayNumber, 'A-001');
    expect(call4.ticket.displayNumber, 'A-002');
  });

  test('dua loket layanan C memanggil bersamaan mendapat tiket berbeda', () {
    var fakeNow = DateTime.utc(2026, 11, 27, 1, 0);
    final engine = QueueEngine.initialize(
      config: _testConfig(),
      nowProvider: () => fakeNow,
    );

    final c1 = engine.createTicket(
      serviceCode: 'C',
      category: PatientCategory.umum,
    );
    fakeNow = fakeNow.add(const Duration(seconds: 10));
    final c2 = engine.createTicket(
      serviceCode: 'C',
      category: PatientCategory.bpjs,
    );

    // Loket 3 dan Loket 4 sama-sama melayani kode C
    final resLoket3 = engine.callNext(counterNumber: 3);
    final resLoket4 = engine.callNext(counterNumber: 4);

    expect(resLoket3.ticket.id, c1.id);
    expect(resLoket4.ticket.id, c2.id);
    expect(resLoket3.ticket.id, isNot(resLoket4.ticket.id));
    expect(resLoket3.ticket.counterNumber, 3);
    expect(resLoket4.ticket.counterNumber, 4);

    // Pemanggilan berikutnya harus gagal dengan EMPTY_QUEUE
    // tanpa mengubah tiket aktif yang sedang dilayani di loket 3 maupun 4.
    expect(
      () => engine.callNext(counterNumber: 3),
      throwsA(
        isA<QueueException>().having((e) => e.code, 'code', 'EMPTY_QUEUE'),
      ),
    );
    expect(engine.snapshot().activeTicketForCounter(3)?.id, c1.id);
    expect(engine.snapshot().activeTicketForCounter(4)?.id, c2.id);
  });

  test('lewati lalu panggil ulang dari daftar dilewati', () {
    var fakeNow = DateTime.utc(2026, 11, 27, 1, 0);
    final engine = QueueEngine.initialize(
      config: _testConfig(),
      nowProvider: () => fakeNow,
    );

    final t1 = engine.createTicket(
      serviceCode: 'A',
      category: PatientCategory.umum,
    );
    final t2 = engine.createTicket(
      serviceCode: 'A',
      category: PatientCategory.umum,
    );

    // Panggil t1 lalu lewati
    engine.callNext(counterNumber: 2);
    final skipped = engine.skip(counterNumber: 2);
    expect(skipped.status, TicketStatus.skipped);
    expect(engine.snapshot().activeTicketForCounter(2), isNull);
    expect(engine.snapshot().skippedTicketsForService('A').length, 1);

    // Panggil t2 (berikutnya)
    engine.callNext(counterNumber: 2);
    expect(engine.snapshot().activeTicketForCounter(2)?.id, t2.id);

    // Pasien t1 datang lagi -> panggil spesifik -> t2 otomatis done, t1 called
    fakeNow = fakeNow.add(const Duration(minutes: 2));
    final recalled = engine.callSpecific(counterNumber: 2, ticketId: t1.id);
    expect(recalled.ticket.id, t1.id);
    expect(recalled.ticket.status, TicketStatus.called);

    final snap = engine.snapshot();
    expect(snap.activeTicketForCounter(2)?.id, t1.id);
    expect(snap.ticketById(t2.id)?.status, TicketStatus.done);
    expect(snap.skippedTicketsForService('A'), isEmpty);
  });

  test('data tetap ada setelah server restart (penyimpanan atomik)', () async {
    var fakeNow = DateTime.utc(2026, 11, 27, 3, 0);
    final storage1 = QueueStorage(dataDir: tempDir.path);
    final engine1 = QueueEngine.initialize(
      config: _testConfig(),
      storage: storage1,
      nowProvider: () => fakeNow,
    );

    final t1 = engine1.createTicket(
      serviceCode: 'A',
      category: PatientCategory.bpjs,
      patientName: 'Sdr. Bambang H.',
    );
    final t2 = engine1.createTicket(
      serviceCode: 'A',
      category: PatientCategory.umum,
    );
    engine1.callNext(counterNumber: 2);
    await storage1.flush();

    // Restart: muat ulang dengan instance Storage & QueueEngine baru
    final storage2 = QueueStorage(dataDir: tempDir.path);
    final engine2 = QueueEngine.initialize(
      config: _testConfig(),
      storage: storage2,
      nowProvider: () => fakeNow.add(const Duration(minutes: 5)),
    );

    final snap = engine2.snapshot();
    expect(snap.tickets.length, 2);
    expect(snap.activeTicketForCounter(2)?.id, t1.id);
    expect(snap.ticketById(t1.id)?.patientName, 'Sdr. Bambang H.');
    expect(snap.ticketById(t2.id)?.status, TicketStatus.waiting);

    // Tiket baru setelah restart harus melanjutkan nomor A-003 (bukan A-001)
    final t3 = engine2.createTicket(
      serviceCode: 'A',
      category: PatientCategory.umum,
    );
    expect(t3.displayNumber, 'A-003');
    await storage2.flush();
  });

  test('mode demo menyimpan ke file terpisah demo.json dan mengisi data contoh', () async {
    final fakeNow = DateTime.utc(2026, 11, 27, 5, 22, 20);
    final demoStorage = QueueStorage(
      dataDir: tempDir.path,
      fileName: 'demo.json',
    );
    final engine = QueueEngine.initialize(
      config: _testConfig(),
      storage: demoStorage,
      nowProvider: () => fakeNow,
      demoMode: true,
    );
    await demoStorage.flush();

    expect(demoStorage.dataFile.existsSync(), isTrue);
    expect(
      File('${tempDir.path}${Platform.pathSeparator}antrean.json').existsSync(),
      isFalse,
    );
    final snap = engine.snapshot();
    expect(snap.activeTicketForCounter(2)?.displayNumber, 'A-014');
    expect(snap.activeTicketForCounter(1)?.displayNumber, 'B-008');
    expect(snap.waitingTicketsForService('A'), isNotEmpty);
  });
}
