import 'package:flutter_test/flutter_test.dart';
import 'package:shared/shared.dart';
import 'package:sim_antre/providers/sound_provider.dart';
import 'package:sim_antre/services/local_prefs.dart';
import 'package:sim_antre/services/report_service.dart';
import 'package:sim_antre/services/sound_service.dart';

class _FakeSoundBackend implements SoundBackend {
  final List<String> events = [];
  int concurrentOps = 0;
  int maxConcurrentOps = 0;
  bool customShouldReturnFalse = false;
  bool customShouldThrow = false;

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
  Future<bool> playCustomSound({
    required String assetPath,
    required double volume,
  }) async {
    concurrentOps++;
    if (concurrentOps > maxConcurrentOps) maxConcurrentOps = concurrentOps;
    events.add('custom_start:$assetPath');
    try {
      if (customShouldThrow) {
        throw StateError('Simulated MP3 playback failure');
      }
      await Future<void>.delayed(const Duration(milliseconds: 35));
      if (customShouldReturnFalse) {
        events.add('custom_failed:$assetPath');
        return false;
      }
      events.add('custom_end:$assetPath');
      return true;
    } finally {
      concurrentOps--;
    }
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
      clinicName: 'Klinik Paquito Subianto',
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
  group('SoundService antrean suara FIFO, Wiwok Detok, & fallback', () {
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

    test('mode Wiwok Detok memutar MP3 sampai selesai lalu TTS secara bergiliran tanpa bertumpuk', () async {
      final backend = _FakeSoundBackend();
      final service = SoundService(
        backend: backend,
        gapBetweenAnnouncements: Duration.zero,
      );

      final f1 = service.enqueueAnnouncement(
        callId: 'call-w1',
        displayNumber: 'A-001',
        counterNumber: 2,
        volume: 1.0,
        speechRate: 0.9,
        voiceId: 'id-ID',
        callSoundMode: CallSoundMode.wiwokDetok,
      );
      final f2 = service.enqueueTestSpeech(
        text: 'Nomor antrean A, kosong, kosong, satu, silakan menuju loket dua.',
        volume: 1.0,
        speechRate: 0.9,
        voiceId: 'id-ID',
        callSoundMode: CallSoundMode.wiwokDetok,
      );

      await Future.wait([f1, f2]);

      expect(backend.maxConcurrentOps, 1);
      expect(backend.events, [
        'custom_start:sounds/wiwok-detok.mp3',
        'custom_end:sounds/wiwok-detok.mp3',
        'speak_start:Nomor antrean A, kosong, kosong, satu, silakan menuju loket dua.',
        'speak_end:Nomor antrean A, kosong, kosong, satu, silakan menuju loket dua.',
        'custom_start:sounds/wiwok-detok.mp3',
        'custom_end:sounds/wiwok-detok.mp3',
        'speak_start:Nomor antrean A, kosong, kosong, satu, silakan menuju loket dua.',
        'speak_end:Nomor antrean A, kosong, kosong, satu, silakan menuju loket dua.',
      ]);

      await service.dispose();
    });

    test('jika MP3 Wiwok Detok gagal diputar (error atau false), otomatis beralih ke bel biasa', () async {
      final backend = _FakeSoundBackend()..customShouldThrow = true;
      final service = SoundService(
        backend: backend,
        gapBetweenAnnouncements: Duration.zero,
      );

      await service.enqueueAnnouncement(
        callId: 'call-fallback-throw',
        displayNumber: 'C-003',
        counterNumber: 3,
        volume: 0.8,
        speechRate: 0.9,
        voiceId: 'id-ID',
        callSoundMode: CallSoundMode.wiwokDetok,
      );

      expect(backend.events, [
        'custom_start:sounds/wiwok-detok.mp3',
        'bell_start',
        'bell_end',
        'speak_start:Nomor antrean C, kosong, kosong, tiga, silakan menuju loket tiga.',
        'speak_end:Nomor antrean C, kosong, kosong, tiga, silakan menuju loket tiga.',
      ]);

      backend.events.clear();
      backend.customShouldThrow = false;
      backend.customShouldReturnFalse = true;

      await service.enqueueTestSpeech(
        text: 'Uji suara gagal MP3.',
        volume: 0.8,
        speechRate: 0.9,
        voiceId: 'id-ID',
        callSoundMode: CallSoundMode.wiwokDetok,
      );

      expect(backend.events, [
        'custom_start:sounds/wiwok-detok.mp3',
        'custom_failed:sounds/wiwok-detok.mp3',
        'bell_start',
        'bell_end',
        'speak_start:Uji suara gagal MP3.',
        'speak_end:Uji suara gagal MP3.',
      ]);

      await service.dispose();
    });

    test('SoundSettingsNotifier menyimpan dan memulihkan Bunyi Panggilan untuk Panggil, Panggil Ulang, dan Uji Suara', () async {
      final prefs = <String, String>{};
      final backend1 = _FakeSoundBackend();
      final notifier1 = SoundSettingsNotifier(
        soundService: SoundService(
          backend: backend1,
          gapBetweenAnnouncements: Duration.zero,
        ),
        readPref: (k) => prefs[k],
        writePref: (k, v) {
          if (v == null) {
            prefs.remove(k);
          } else {
            prefs[k] = v;
          }
        },
      );

      expect(notifier1.state.callSoundMode, CallSoundMode.standardBell);
      notifier1.setCallSoundMode(CallSoundMode.wiwokDetok);
      expect(prefs[LocalPrefs.callSoundModeKey], CallSoundMode.wiwokDetok.id);
      notifier1.dispose();

      // Simulasi halaman di-refresh -> buat instance baru membaca dari prefs yang sama
      final backend2 = _FakeSoundBackend();
      final notifier2 = SoundSettingsNotifier(
        soundService: SoundService(
          backend: backend2,
          gapBetweenAnnouncements: Duration.zero,
        ),
        readPref: (k) => prefs[k],
        writePref: (k, v) {
          if (v == null) {
            prefs.remove(k);
          } else {
            prefs[k] = v;
          }
        },
      );

      expect(notifier2.state.callSoundMode, CallSoundMode.wiwokDetok);
      await notifier2.activateAudio();

      // Panggil Berikutnya
      await notifier2.announceCall(
        callId: 'c-next',
        ticketDisplayNumber: 'A-002',
        counterNumber: 2,
      );
      // Panggil Ulang (callId baru dari server)
      await notifier2.announceCall(
        callId: 'c-recall',
        ticketDisplayNumber: 'A-002',
        counterNumber: 2,
      );
      // Uji Suara
      await notifier2.playTestSound('Uji Suara Monitor');

      expect(
        backend2.events
            .where((e) => e == 'custom_start:sounds/wiwok-detok.mp3')
            .length,
        3,
      );
      expect(backend2.events.where((e) => e == 'bell_start'), isEmpty);

      notifier2.dispose();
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
