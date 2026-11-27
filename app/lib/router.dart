import 'package:go_router/go_router.dart';

import 'pages/counter_page.dart';
import 'pages/history_page.dart';
import 'pages/kiosk_page.dart';
import 'pages/monitor_page.dart';
import 'pages/role_selector_page.dart';
import 'pages/ticket_status_page.dart';

/// Konfigurasi rute hash URL (`/#/`, `/#/monitor`, `/#/kiosk`, `/#/loket`, `/#/riwayat`, `/#/tiket/:id`).
GoRouter createAppRouter() {
  return GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const RoleSelectorPage(),
      ),
      GoRoute(
        path: '/monitor',
        builder: (context, state) => const MonitorPage(),
      ),
      GoRoute(
        path: '/kiosk',
        builder: (context, state) => const KioskPage(),
      ),
      GoRoute(
        path: '/loket',
        builder: (context, state) => const CounterPage(),
      ),
      GoRoute(
        path: '/riwayat',
        builder: (context, state) => const HistoryPage(),
      ),
      GoRoute(
        path: '/tiket/:id',
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return TicketStatusPage(ticketId: id);
        },
      ),
    ],
  );
}
