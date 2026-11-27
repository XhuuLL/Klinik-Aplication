import 'package:flutter_test/flutter_test.dart';
import 'package:shared/shared.dart';
import 'package:sim_antre/services/report_service.dart';
import 'package:sim_antre/services/sound_service.dart';

class _FakeSoundBackend implements SoundBackend {
  final List<String> events = [];
  int concurrentOps = 0;
  int maxConcurrentOps = 0;

  @override
  Future<void> unlock() async {
    events.add('unlock');
  }

  @override
  Future<void> playBell({required double volume}) async {
    concurrentOps++;
    if (concurrentOps > maxConcurrentOps) maxConcurrentOps = concurrentOps;
    events.add('bell_start');
    await Future<void>.delayed(const Duration(milliseconds: 25));
    events.add('bell_end');
    concurrentOps--;
  }

  @override
  Future<void> speak({
    required String text,
    required double volume,
    required double speechRate,
    required String voiceId,
  }) async {
    concurrentOps++;
    if (concurrentOps > maxConcurrentOps) maxConcurrentOps = concurrentOps;
    events.add('speak_start:$text');
    await Future<void>.delayed(const Duration(milliseconds: 30));
    events.add('speak_end:$text');
    concurrentOps--;
  }

  @override
  Future<List<TtsVoiceOption>> listVoices() async => const [
        TtsVoiceOption.defaultIndonesian,
        TtsVoiceOption(
          id: 'Google Indonesia::id-ID',
          name: 'Google Indonesia',
          locale: 'id-ID',
          displayLabel: 'Google Indonesia (id-ID)',
        ),
      ];

  @override
  Future<void> stop() async {
    events.add('stop');
  }

  @override
  Future<void> dispose() async {
    events.add('dispose');
  }
}

QueueState _sampleExportState() {
  final base = DateTime.utc(2026, 11, 27, 2, 0, 0); // 09:00:00 WIB
  return QueueState(
    version: 5,
    serverTime: base.add(const Duration(minutes: 30)),
    date: '2026-11-27',
    config: const AppConfig(
      clinicName: 'Klinik Pratama Sehat & Terpadu',
      clinicSubtitle: 'Fasilitas Tingkat Pertama',
      pin: '',
      services: [
        Service(code: 'A', name: 'Poli Umum, Rawat Jalan'),
      ],
      counters: [
        Counter(
          number: 2,
          name: 'Poli Umum',
          officer: 'dr. Hendra Gunawan',
          serviceCode: 'A',
        ),
      ],
    ),
    tickets: [
      Ticket(
        id: 't-1',
        serviceCode: 'A',
        number: 1,
        category: PatientCategory.bpjs,
        patientName: 'Sdr. "Bambang" H.',
        status: TicketStatus.done,
        createdAt: base,
        calledAt: base.add(const Duration(minutes: 2)),
        completedAt: base.add(const Duration(minutes: 6, seconds: 12)),
        counterNumber: 2,
      ),
    ],
    activeTicketByCounter: const {2: null},
  );
}

void main() {
  group('SoundService antrean suara FIFO & deduplikasi', () {
    test('memutar bel lalu TTS berurutan tanpa bertumpuk dan menolak callId duplikat', () async {
      final backend = _FakeSoundBackend();
      final service = SoundService(
        backend: backend,
        gapBetweenAnnouncements: Duration.zero,
      );

      final f1 = service.enqueueAnnouncement(
        callId: 'call-1',
        displayNumber: 'A-014',
        counterNumber: 2,
        volume: 1.0,
        speechRate: 0.9,
        voiceId: 'id-ID',
      );
      final f2 = service.enqueueAnnouncement(
        callId: 'call-2',
        displayNumber: 'B-008',
        counterNumber: 1,
        volume: 1.0,
        speechRate: 0.9,
        voiceId: 'id-ID',
      );
      // callId duplikat -> tidak boleh masuk antrean lagi
      final fDup = service.enqueueAnnouncement(
        callId: 'call-1',
        displayNumber: 'A-014',
        counterNumber: 2,
        volume: 1.0,
        speechRate: 0.9,
        voiceId: 'id-ID',
      );

      await Future.wait([f1, f2, fDup]);

      expect(backend.maxConcurrentOps, 1);
      expect(backend.events, [
        'bell_start',
        'bell_end',
        'speak_start:Nomor antrean A, kosong, satu, empat, silakan menuju loket dua.',
        'speak_end:Nomor antrean A, kosong, satu, empat, silakan menuju loket dua.',
        'bell_start',
        'bell_end',
        'speak_start:Nomor antrean B, kosong, kosong, delapan, silakan menuju loket satu.',
        'speak_end:Nomor antrean B, kosong, kosong, delapan, silakan menuju loket satu.',
      ]);

      await service.dispose();
    });
  });

  group('ReportService CSV dan PDF', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('buildTicketsCsv menghasilkan UTF-8 BOM dan escape CSV valid', () {
      final state = _sampleExportState();
      final csv = ReportService.buildTicketsCsv(
        state: state,
        tickets: state.tickets,
      );

      expect(csv.startsWith('\uFEFFNo. Tiket,Kode Layanan,'), isTrue);
      expect(csv, contains('A-001'));
      expect(csv, contains('"Poli Umum, Rawat Jalan"'));
      expect(csv, contains('"Sdr. ""Bambang"" H."'));
      expect(csv, contains('09:00:00'));
      expect(csv, contains('04:12'));
    });

    test('generateReceiptPdfBytes membuat PDF 80mm dan 58mm dengan font lokal', () async {
      final state = _sampleExportState();

      final bytes80 = await ReportService.generateReceiptPdfBytes(
        ticket: state.tickets.first,
        service: state.config.services.first,
        config: state.config,
        ticketUrl: 'http://192.168.1.10:8080/#/tiket/t-1',
        paperSize: ReceiptPaperSize.mm80,
      );
      final bytes58 = await ReportService.generateReceiptPdfBytes(
        ticket: state.tickets.first,
        service: state.config.services.first,
        config: state.config,
        ticketUrl: 'http://192.168.1.10:8080/#/tiket/t-1',
        paperSize: ReceiptPaperSize.mm58,
      );

      expect(bytes80.length, greaterThan(500));
      expect(String.fromCharCodes(bytes80.take(5)), '%PDF-');
      expect(bytes58.length, greaterThan(500));
      expect(String.fromCharCodes(bytes58.take(5)), '%PDF-');
    });

    test('generateCounterReportPdfBytes menghasilkan laporan A4 valid', () async {
      final state = _sampleExportState();

      final bytes = await ReportService.generateCounterReportPdfBytes(
        state: state,
        counter: state.config.counters.first,
        counterTickets: state.tickets,
        generatedAtUtc: state.serverTime,
      );

      expect(bytes.length, greaterThan(800));
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });
  });
}
