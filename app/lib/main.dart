import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'router.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(
    const ProviderScope(
      child: SimAntreApp(),
    ),
  );
}

class SimAntreApp extends StatefulWidget {
  const SimAntreApp({super.key});

  @override
  State<SimAntreApp> createState() => _SimAntreAppState();
}

class _SimAntreAppState extends State<SimAntreApp> {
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
    return MaterialApp.router(
      title: 'SIM-ANTRE — Klinik Pratama Sehat & Terpadu',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(),
      routerConfig: _router,
    );
  }
}
