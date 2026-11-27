import 'package:shared/shared.dart';
import 'package:test/test.dart';

void main() {
  group('TtsText', () {
    test('konversi nomor antrean A-014, B-008, C-105 ke teks TTS', () {
      expect(
        TtsText.numberToSpeech('A-014'),
        'A, kosong, satu, empat',
      );
      expect(
        TtsText.numberToSpeech('B-008'),
        'B, kosong, kosong, delapan',
      );
      expect(
        TtsText.numberToSpeech('C-105'),
        'C, satu, kosong, lima',
      );
    });

    test('kalimat pengumuman lengkap sesuai format', () {
      expect(
        TtsText.buildAnnouncement('A-014', 2),
        'Nomor antrean A, kosong, satu, empat, silakan menuju loket dua.',
      );
      expect(
        TtsText.buildAnnouncement('B-008', 1),
        'Nomor antrean B, kosong, kosong, delapan, silakan menuju loket satu.',
      );
      expect(
        TtsText.buildAnnouncement('C-105', 4),
        'Nomor antrean C, satu, kosong, lima, silakan menuju loket empat.',
      );
    });
  });

  group('WibTime', () {
    test('konversi batas tengah malam UTC ke WIB (UTC+7)', () {
      // 16:59 UTC = 23:59 WIB (tanggal sama)
      final beforeMidnightWib = DateTime.utc(2026, 11, 27, 16, 59, 0);
      expect(WibTime.dateKey(beforeMidnightWib), '2026-11-27');
      expect(WibTime.formatHms(beforeMidnightWib), '23:59:00');

      // 17:01 UTC = 00:01 WIB (sudah hari berikutnya)
      final afterMidnightWib = DateTime.utc(2026, 11, 27, 17, 1, 0);
      expect(WibTime.dateKey(afterMidnightWib), '2026-11-28');
      expect(WibTime.formatHms(afterMidnightWib), '00:01:00');
    });

    test('format tanggal Indonesia dan durasi MM:SS', () {
      final dt = DateTime.utc(2026, 11, 27, 5, 22, 20); // 12:22:20 WIB (Jumat)
      expect(WibTime.formatDateId(dt), 'Jumat, 27 November 2026');
      expect(
        WibTime.formatDurationMmSs(const Duration(minutes: 4, seconds: 12)),
        '04:12',
      );
    });
  });

  group('QueueState & Keamanan Snapshot', () {
    const config = AppConfig(
      clinicName: 'Klinik Pratama Sehat & Terpadu',
      pin: '1234',
      services: [
        Service(code: 'A', name: 'Poli Umum'),
        Service(code: 'C', name: 'Kasir & Apotek'),
      ],
      counters: [
        Counter(
          number: 2,
          name: 'Poli Umum',
          officer: 'dr. Hendra Gunawan',
          serviceCode: 'A',
        ),
        Counter(
          number: 3,
          name: 'Kasir',
          officer: 'Petugas Loket 3',
          serviceCode: 'C',
        ),
        Counter(
          number: 4,
          name: 'Apotek',
          officer: 'Apt. Dimas Prasetyo',
          serviceCode: 'C',
        ),
      ],
    );

    test('toPublicJson menghapus nama pasien dan PIN', () {
      final state = QueueState(
        version: 1,
        serverTime: DateTime.utc(2026, 11, 27, 2, 0),
        date: '2026-11-27',
        config: config,
        tickets: [
          Ticket(
            id: 't1',
            serviceCode: 'A',
            number: 1,
            category: PatientCategory.umum,
            patientName: 'Sdr. Bambang H.',
            createdAt: DateTime.utc(2026, 11, 27, 1, 0),
          ),
        ],
        activeTicketByCounter: const {2: null, 3: null, 4: null},
      );

      final publicJson = state.toPublicJson();
      final publicConfig = publicJson['config'] as Map<String, dynamic>;
      final publicTickets = publicJson['tickets'] as List;
      final firstTicket = publicTickets.first as Map<String, dynamic>;

      expect(publicConfig.containsKey('pin'), isFalse);
      expect(firstTicket.containsKey('patientName'), isFalse);

      final authJson = state.toClientJson(includePatientNames: true);
      final authConfig = authJson['config'] as Map<String, dynamic>;
      final authTickets = authJson['tickets'] as List;
      final authFirstTicket = authTickets.first as Map<String, dynamic>;

      expect(authConfig.containsKey('pin'), isFalse);
      expect(authFirstTicket['patientName'], 'Sdr. Bambang H.');
    });

    test('estimasi waktu tunggu memperhitungkan jumlah loket & durasi', () {
      final base = DateTime.utc(2026, 11, 27, 1, 0);
      final state = QueueState(
        version: 2,
        serverTime: base.add(const Duration(minutes: 20)),
        date: '2026-11-27',
        config: config,
        tickets: [
          // 1 tiket done di layanan C dengan durasi 4 menit
          Ticket(
            id: 'done-c',
            serviceCode: 'C',
            number: 1,
            category: PatientCategory.umum,
            status: TicketStatus.done,
            createdAt: base,
            calledAt: base.add(const Duration(minutes: 2)),
            completedAt: base.add(const Duration(minutes: 6)),
            counterNumber: 3,
          ),
          // 3 tiket waiting di layanan C (punya 2 loket: 3 & 4)
          Ticket(
            id: 'w-1',
            serviceCode: 'C',
            number: 2,
            category: PatientCategory.umum,
            createdAt: base.add(const Duration(minutes: 7)),
          ),
          Ticket(
            id: 'w-2',
            serviceCode: 'C',
            number: 3,
            category: PatientCategory.bpjs,
            createdAt: base.add(const Duration(minutes: 8)),
          ),
          Ticket(
            id: 'w-3',
            serviceCode: 'C',
            number: 4,
            category: PatientCategory.lansia,
            createdAt: base.add(const Duration(minutes: 9)),
          ),
        ],
        activeTicketByCounter: const {2: null, 3: null, 4: null},
      );

      // w-3 kategori lansia harus di posisi 1
      expect(state.nextTicketForService('C')?.id, 'w-3');
      expect(state.waitingPositionOf('w-3'), 1);
      expect(state.waitingPositionOf('w-1'), 2);
      expect(state.waitingPositionOf('w-2'), 3);

      // Rata-rata durasi layanan C = 4 menit; 2 loket:
      // posisi 1 -> ceil(1/2)*4 = 4 mnt
      // posisi 2 -> ceil(2/2)*4 = 4 mnt
      // posisi 3 -> ceil(3/2)*4 = 8 mnt
      expect(state.averageDurationMinutes(serviceCode: 'C'), 4.0);
      expect(state.estimatedWaitMinutes('C', 1), 4);
      expect(state.estimatedWaitMinutes('C', 2), 4);
      expect(state.estimatedWaitMinutes('C', 3), 8);

      // Layanan A belum punya tiket done -> default 5 menit, 1 loket
      expect(state.averageDurationMinutes(serviceCode: 'A'), 5.0);
      expect(state.estimatedWaitMinutes('A', 2), 10);
    });
  });

  group('WsMessage protocol', () {
    test('serialisasi dan deserialisasi roundtrip', () {
      final msg = ClientMessages.hello(
        role: 'counter',
        pin: '1234',
        requestId: 'req-1',
      );
      final raw = msg.toJson();
      final decoded = WsMessage.fromJson(raw);

      expect(decoded.type, 'hello');
      expect(decoded.requestId, 'req-1');
      expect(decoded.payload['role'], 'counter');
      expect(decoded.payload['pin'], '1234');
    });
  });
}
