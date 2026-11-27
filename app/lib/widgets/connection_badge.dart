import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared/shared.dart';

import '../providers/queue_provider.dart';
import '../services/ws_client.dart';
import '../services/ws_url_resolver.dart';
import '../theme/app_theme.dart';

/// Badge status koneksi WebSocket ("Server Terhubung" / "Terputus" / "Menyambung...").
class ConnectionBadge extends ConsumerWidget {
  final bool compact;
  final VoidCallback? onTap;

  const ConnectionBadge({
    super.key,
    this.compact = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(queueProvider.select((s) => s.connectionStatus));

    final (bgColor, dotColor, textColor) = switch (status) {
      ConnectionStatus.connected => (
          AppColors.surfaceTint,
          AppColors.primary,
          AppColors.primary,
        ),
      ConnectionStatus.connecting => (
          AppColors.peach,
          AppColors.brown,
          AppColors.brown,
        ),
      ConnectionStatus.disconnected => (
          AppColors.errorBg,
          AppColors.errorText,
          AppColors.errorText,
        ),
    };

    return Tooltip(
      message: 'Klik untuk atur alamat WebSocket server',
      child: InkWell(
        onTap: onTap ?? () => showServerUrlDialog(context, ref),
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 14,
            vertical: compact ? 6 : 8,
          ),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: status == ConnectionStatus.disconnected
                  ? AppColors.errorText.withValues(alpha: 0.25)
                  : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  status.label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTextStyles.sansFont,
                    fontSize: compact ? 11.5 : 12.5,
                    fontWeight: FontWeight.w700,
                    color: textColor,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pill jam WIB (UTC+7) mengikuti waktu server.
class WibClockChip extends ConsumerWidget {
  final bool compact;

  const WibClockChip({super.key, this.compact = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clockAsync = ref.watch(serverClockTickProvider);
    final nowUtc = clockAsync.valueOrNull ??
        ref.read(queueProvider).currentServerUtc;
    final formattedTime = WibTime.formatHms(nowUtc);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 14,
        vertical: compact ? 6 : 8,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceTint,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.access_time_rounded,
            size: compact ? 15 : 17,
            color: AppColors.navy,
          ),
          const SizedBox(width: 6),
          Text(
            formattedTime,
            style: TextStyle(
              fontFamily: AppTextStyles.monoFont,
              fontSize: compact ? 14 : 18,
              fontWeight: FontWeight.w700,
              color: AppColors.navy,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            'WIB',
            style: TextStyle(
              fontFamily: AppTextStyles.sansFont,
              fontSize: compact ? 10 : 11.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Dialog pengaturan alamat WebSocket server (prioritas #1).
Future<void> showServerUrlDialog(BuildContext context, WidgetRef ref) async {
  final currentUrl = ref.read(queueProvider).wsUrl;
  final controller = TextEditingController(text: currentUrl);

  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: const Text('Alamat Server WebSocket'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Masukkan URL WebSocket server klinik (mis. ws://192.168.1.10:8080/ws). Kosongkan untuk deteksi otomatis.',
                style: AppTextStyles.body,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                decoration: InputDecoration(
                  labelText: 'WebSocket URL',
                  hintText: WsUrlResolver.fallbackWsUrl,
                ),
                style: AppTextStyles.monoSmall,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              ref.read(queueProvider.notifier).updateWsUrl(null);
              Navigator.of(dialogContext).pop();
            },
            child: const Text('Reset Otomatis'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () {
              ref.read(queueProvider.notifier).updateWsUrl(controller.text);
              Navigator.of(dialogContext).pop();
            },
            child: const Text('Simpan & Sambung'),
          ),
        ],
      );
    },
  );
  controller.dispose();
}
