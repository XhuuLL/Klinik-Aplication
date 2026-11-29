import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared/shared.dart';
import 'package:sim_antre/pages/role_selector_page.dart';
import 'package:sim_antre/providers/queue_provider.dart';
import 'package:sim_antre/services/ws_client.dart';
import 'package:sim_antre/theme/app_theme.dart';
import 'package:sim_antre/widgets/announcement_footer.dart';
import 'package:sim_antre/widgets/app_headers.dart';
import 'package:sim_antre/widgets/status_badge.dart';

class _TestQueueNotifier extends QueueNotifier {
  _TestQueueNotifier({String? customClinicName})
      : super(
          client: WsClient(url: 'ws://localhost:8080/ws'),
          autoConnect: false,
        ) {
    if (customClinicName != null) {
      state = AppQueueState(
        connectionStatus: ConnectionStatus.connected,
        wsUrl: 'ws://localhost:8080/ws',
        queueState: QueueState(
          version: 1,
          serverTime: DateTime.utc(2026, 11, 29, 5, 0),
          date: '2026-11-29',
          config: AppConfig(
            clinicName: customClinicName,
            pin: '',
            services: const [Service(code: 'A', name: 'Poli Umum')],
            counters: const [
              Counter(
                number: 1,
                name: 'Poli Umum',
                officer: 'dr. Budi',
                serviceCode: 'A',
              ),
            ],
          ),
          tickets: const [],
          activeTicketByCounter: const {1: null},
        ),
      );
    }
  }
}

Widget _buildTestApp(Widget child, {String? customClinicName}) {
  return ProviderScope(
    overrides: [
      queueProvider.overrideWith(
        (ref) => _TestQueueNotifier(customClinicName: customClinicName),
      ),
      serverClockTickProvider.overrideWith(
        (ref) => Stream.value(DateTime.utc(2026, 11, 27, 5, 22, 20)),
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.build(),
      home: child,
    ),
  );
}

void main() {
  testWidgets('RoleSelectorPage tampil bersih tanpa overflow di 3 ukuran layar', (
    WidgetTester tester,
  ) async {
    for (final size in const [
      Size(1920, 1080),
      Size(1366, 768),
      Size(390, 844),
    ]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(_buildTestApp(const RoleSelectorPage()));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('Klinik Paquito Subianto'), findsOneWidget);
      expect(find.text('Layar Monitor TV'), findsOneWidget);
      expect(find.text('Kiosk Ambil Tiket'), findsOneWidget);
      expect(find.text('Panel Petugas Loket'), findsOneWidget);
      expect(find.text('Riwayat & Laporan'), findsOneWidget);
      expect(find.textContaining('WIB'), findsOneWidget);
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('Header mengambil nama klinik secara dinamis dari pengaturan server', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(
      _buildTestApp(
        const Scaffold(
          body: Column(
            children: [
              MobileModeTopHeader(activeTab: MobileTopTab.kiosk),
            ],
          ),
        ),
        customClinicName: 'Klinik Dinamis Server',
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('KLINIK DINAMIS SERVER'), findsOneWidget);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('Komponen QueueStatusBadge dan AnnouncementFooter merender dengan benar', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(),
        home: const Scaffold(
          body: Column(
            children: [
              QueueStatusBadge(kind: QueueBadgeKind.newlyCalled),
              QueueStatusBadge(kind: QueueBadgeKind.serving),
              QueueStatusBadge(kind: QueueBadgeKind.skipped),
              AnnouncementFooter(
                text: 'Harap siapkan KTP dan kartu BPJS Kesehatan.',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Baru Dipanggil'), findsOneWidget);
    expect(find.text('Sedang Dilayani'), findsOneWidget);
    expect(find.text('Dilewati / Menunggu'), findsOneWidget);
    expect(find.text('PENGUMUMAN :'), findsOneWidget);
  });
}
