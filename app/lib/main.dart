import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'providers/queue_provider.dart';
import 'router.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(
    const ProviderScope(
      child: SimAntreApp(),
    ),
  );
}

class SimAntreApp extends ConsumerStatefulWidget {
  const SimAntreApp({super.key});

  @override
  ConsumerState<SimAntreApp> createState() => _SimAntreAppState();
}

class _SimAntreAppState extends ConsumerState<SimAntreApp> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _router = createAppRouter();
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final clinicName = ref.watch(
      queueProvider.select((s) => s.queueState?.config.clinicName),
    );
    final effectiveClinicName = (clinicName != null && clinicName.isNotEmpty)
        ? clinicName
        : 'Klinik Paquito Subianto';

    return MaterialApp.router(
      title: 'SIM-ANTRE — $effectiveClinicName',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(),
      routerConfig: _router,
    );
  }
}
