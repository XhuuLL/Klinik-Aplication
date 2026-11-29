import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared/shared.dart';
import 'package:sim_antre/pages/counter_page.dart';
import 'package:sim_antre/pages/history_page.dart';
import 'package:sim_antre/pages/kiosk_page.dart';
import 'package:sim_antre/pages/monitor_page.dart';
import 'package:sim_antre/pages/ticket_status_page.dart';
import 'package:sim_antre/providers/queue_provider.dart';
import 'package:sim_antre/providers/sound_provider.dart';
import 'package:sim_antre/services/local_prefs.dart';
import 'package:sim_antre/services/sound_service.dart';
import 'package:sim_antre/services/ws_client.dart';
import 'package:sim_antre/theme/app_theme.dart';

QueueState _sampleQueueState() {
  final now = DateTime.utc(2026, 11, 27, 5, 22, 20);
  return QueueState(
    version: 10,
    serverTime: now,
    date: '2026-11-27',
    config: const AppConfig(
      clinicName: 'Klinik Paquito Subianto',
      clinicSubtitle: 'Fasilitas Tingkat Pertama',
      pin: '',
      services: [
        Service(
          code: 'A',
          name: 'Poli Umum & Dokter Keluarga',
          description:
              'Pemeriksaan kesehatan dasar, surat keterangan sehat, resep obat reguler',
        ),
        Service(
          code: 'B',
          name: 'Poli Gigi & KIA',
          description:
              'Pembersihan karang gigi, penambalan, imunisasi, dan pemeriksaan kehamilan',
        ),
        Service(
          code: 'C',
          name: 'Kasir, Administrasi & Apotek Farmasi',
          description:
              'Pembayaran tunai/non-tunai, validasi BPJS Kesehatan, dan pengambilan resep obat',
        ),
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
      announcement:
          'Harap siapkan KTP / Kartu BPJS Kesehatan dan struk antrean sebelum memasuki ruang loket.',
      operatingHoursStart: '08:00',
      operatingHoursEnd: '16:00',
    ),
    tickets: [
      Ticket(
        id: 't-b8',
        serviceCode: 'B',
        number: 8,
        category: PatientCategory.umum,
        status: TicketStatus.called,
        createdAt: now.subtract(const Duration(minutes: 15)),
        calledAt: now.subtract(const Duration(minutes: 2)),
        counterNumber: 1,
      ),
      Ticket(
        id: 't-a14',
        serviceCode: 'A',
        number: 14,
        category: PatientCategory.bpjs,
        patientName: 'Sdr. Bambang H.',
        status: TicketStatus.called,
        createdAt: now.subtract(const Duration(minutes: 18)),
        calledAt: now.subtract(const Duration(seconds: 5)),
        counterNumber: 2,
      ),
      Ticket(
        id: 't-c4',
        serviceCode: 'C',
        number: 4,
        category: PatientCategory.bpjs,
        status: TicketStatus.called,
        createdAt: now.subtract(const Duration(minutes: 14)),
        calledAt: now.subtract(const Duration(minutes: 1)),
        counterNumber: 3,
      ),
      Ticket(
        id: 't-c5',
        serviceCode: 'C',
        number: 5,
        category: PatientCategory.umum,
        status: TicketStatus.skipped,
        createdAt: now.subtract(const Duration(minutes: 12)),
        calledAt: now.subtract(const Duration(minutes: 3)),
        counterNumber: 4,
      ),
      Ticket(
        id: 't-a15',
        serviceCode: 'A',
        number: 15,
        category: PatientCategory.umum,
        status: TicketStatus.waiting,
        createdAt: now.subtract(const Duration(minutes: 8)),
      ),
      Ticket(
        id: 't-a16',
        serviceCode: 'A',
        number: 16,
        category: PatientCategory.lansia,
        status: TicketStatus.waiting,
        createdAt: now.subtract(const Duration(minutes: 4)),
      ),
      Ticket(
        id: 't-a12',
        serviceCode: 'A',
        number: 12,
        category: PatientCategory.umum,
        status: TicketStatus.skipped,
        createdAt: now.subtract(const Duration(minutes: 30)),
        calledAt: now.subtract(const Duration(minutes: 20)),
        counterNumber: 2,
      ),
      Ticket(
        id: 't-a1',
        serviceCode: 'A',
        number: 1,
        category: PatientCategory.umum,
        status: TicketStatus.done,
        createdAt: now.subtract(const Duration(minutes: 60)),
        calledAt: now.subtract(const Duration(minutes: 55)),
        completedAt: now.subtract(const Duration(minutes: 51)),
        counterNumber: 2,
      ),
    ],
    activeTicketByCounter: const {
      1: 't-b8',
      2: 't-a14',
      3: 't-c4',
      4: null,
    },
  );
}

class _FakeQueueNotifier extends QueueNotifier {
  _FakeQueueNotifier({bool pinAuthenticated = false})
      : super(
          client: WsClient(url: 'ws://sim-antre.lan:8080/ws'),
          autoConnect: false,
        ) {
    state = AppQueueState(
      connectionStatus: ConnectionStatus.connected,
      wsUrl: 'ws://sim-antre.lan:8080/ws',
      latencyMs: 14,
      queueState: _sampleQueueState(),
      verifiedPin: pinAuthenticated ? '1234' : null,
      selectedCounterNumber: 2,
      autoSpeakEnabled: true,
    );
  }

  @override
  Future<void> setRole(ClientRole role) async {
    state = state.copyWith(role: role);
  }
}

Widget _wrapPage(Widget page, {bool pinAuthenticated = false}) {
  return ProviderScope(
    key: UniqueKey(),
    overrides: [
      queueProvider.overrideWith(
        (ref) => _FakeQueueNotifier(pinAuthenticated: pinAuthenticated),
      ),
      serverClockTickProvider.overrideWith(
        (ref) => Stream.value(DateTime.utc(2026, 11, 27, 5, 22, 20)),
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.build(),
      home: page,
    ),
  );
}

void main() {
  const sizes = [
    Size(1920, 1080),
    Size(1366, 768),
    Size(390, 844),
  ];

  testWidgets('MonitorPage tampil sesuai desain tanpa overflow pada 3 ukuran layar', (
    WidgetTester tester,
  ) async {
    for (final size in sizes) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(_wrapPage(const MonitorPage()));
      await tester.pump();

      expect(tester.takeException(), isNull, reason: 'Overflow pada $size');
      expect(find.text('PANGGILAN ANTREAN AKTIF'), findsOneWidget);
      expect(find.text('A-014'), findsWidgets);
      expect(find.text('MENUJU LOKET 2'), findsOneWidget);
      expect(find.text('PENGUMUMAN :'), findsOneWidget);
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('KioskPage tampil 3 kartu layanan tanpa overflow pada 3 ukuran layar', (
    WidgetTester tester,
  ) async {
    for (final size in sizes) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(_wrapPage(const KioskPage()));
      await tester.pump();

      expect(tester.takeException(), isNull, reason: 'Overflow pada $size');
      expect(find.text('Ambil Tiket Antrean Layanan'), findsOneWidget);
      expect(find.text('KODE A'), findsOneWidget);
      expect(find.text('KODE B'), findsOneWidget);
      expect(find.text('KODE C'), findsOneWidget);
      expect(find.text('Cetak Tiket Poli Umum'), findsOneWidget);
      expect(find.text('Perlu Bantuan Cetak Tiket?'), findsOneWidget);
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('CounterPage (PIN gate dan Panel Petugas) tampil bersih tanpa overflow', (
    WidgetTester tester,
  ) async {
    // 1. Sebelum PIN dimasukkan -> gerbang PIN
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(_wrapPage(const CounterPage(), pinAuthenticated: false));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Masuk Panel Petugas'), findsOneWidget);

    // 2. Setelah terautentikasi PIN -> seluruh kontrol panel loket
    for (final size in sizes) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        _wrapPage(const CounterPage(), pinAuthenticated: true),
      );
      await tester.pump();

      expect(tester.takeException(), isNull, reason: 'Overflow pada $size');
      expect(find.text('A-014'), findsOneWidget);
      expect(find.text('Sdr. Bambang H.'), findsOneWidget);
      expect(find.text('Panggil Berikutnya'), findsOneWidget);
      expect(find.text('Panggil Ulang'), findsOneWidget);
      expect(find.text('Lewati / Skip'), findsOneWidget);
      expect(find.text('Selesaikan Pemeriksaan'), findsOneWidget);
      expect(find.text('Daftar Tunggu'), findsOneWidget);
      expect(find.text('Dilewati'), findsWidgets);
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('TicketStatusPage menampilkan urutan tunggu dan estimasi waktu', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(
      _wrapPage(const TicketStatusPage(ticketId: 't-a16')),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('A-016'), findsOneWidget);
    expect(find.text('Ke-1'), findsOneWidget); // t-a16 adalah lansia -> urutan ke-1!
    expect(find.text('~4 mnt'), findsOneWidget);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('HistoryPage (PIN gate dan daftar riwayat berfilter) bebas overflow', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(_wrapPage(const HistoryPage(), pinAuthenticated: false));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Masuk Riwayat Antrean'), findsOneWidget);

    for (final size in sizes) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        _wrapPage(const HistoryPage(), pinAuthenticated: true),
      );
      await tester.pump();

      expect(tester.takeException(), isNull, reason: 'Overflow pada $size');
      expect(find.text('RIWAYAT & REKAP HARIAN'), findsOneWidget);
      expect(find.textContaining('Sdr. Bambang H.'), findsOneWidget);
      expect(find.textContaining('Ekspor CSV'), findsOneWidget);
    }

    // Uji pencarian nomor tiket menyaring baris yang tampil
    await tester.enterText(find.byType(TextField).last, 'A-016');
    await tester.pump();
    expect(find.text('Ekspor CSV (1)'), findsOneWidget);
    expect(find.text('A-014'), findsNothing);

    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('MonitorPage Setelan Suara menampilkan Bunyi Panggilan dan menyimpannya', (
    WidgetTester tester,
  ) async {
    final memPrefs = <String, String>{};
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          queueProvider.overrideWith((ref) => _FakeQueueNotifier()),
          soundSettingsProvider.overrideWith(
            (ref) => SoundSettingsNotifier(
              readPref: (k) => memPrefs[k],
              writePref: (k, v) {
                if (v == null) {
                  memPrefs.remove(k);
                } else {
                  memPrefs[k] = v;
                }
              },
            ),
          ),
          serverClockTickProvider.overrideWith(
            (ref) => Stream.value(DateTime.utc(2026, 11, 27, 5, 22, 20)),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.build(),
          home: const MonitorPage(),
        ),
      ),
    );
    await tester.pump();

    // Buka Setelan Suara dari tombol ikon di Monitor mobile
    final settingsBtn = find.byTooltip('Setelan Suara');
    await tester.ensureVisible(settingsBtn);
    await tester.tap(settingsBtn);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Bunyi Panggilan'), findsOneWidget);
    expect(find.text('Suara Biasa'), findsOneWidget);
    expect(find.text('Wiwok Detok'), findsOneWidget);

    // Pilih Wiwok Detok -> tersimpan di prefs
    final wiwokItem = find.text('Wiwok Detok');
    await tester.ensureVisible(wiwokItem);
    await tester.tap(wiwokItem);
    await tester.pump();
    expect(memPrefs[LocalPrefs.callSoundModeKey], CallSoundMode.wiwokDetok.id);

    // Tutup dialog dan tekan Uji Suara -> pesan memakai Wiwok Detok
    await tester.tap(find.text('Tutup'));
    await tester.pumpAndSettle();

    final testSoundBtn = find.text('Uji Suara');
    await tester.ensureVisible(testSoundBtn);
    await tester.tap(testSoundBtn);
    await tester.pump();
    expect(find.textContaining('Wiwok Detok & TTS'), findsOneWidget);

    await tester.binding.setSurfaceSize(null);
  });
}
