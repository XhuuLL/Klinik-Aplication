import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../providers/queue_provider.dart';
import '../services/ws_client.dart';
import '../theme/app_theme.dart';
import 'connection_badge.dart';

/// Header layar lebar (>= 1000px) untuk Monitor TV sesuai `tv-widescreen.png`.
class ClinicWidescreenHeader extends ConsumerWidget {
  final String clinicName;
  final String clinicSubtitle;
  final VoidCallback? onClinicTap;

  const ClinicWidescreenHeader({
    super.key,
    required this.clinicName,
    required this.clinicSubtitle,
    this.onClinicTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: onClinicTap ?? () => context.go('/'),
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: AppColors.primary.withValues(alpha: 0.35),
                          ),
                        ),
                        child: const Icon(
                          Icons.add_rounded,
                          size: 14,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        clinicSubtitle.toUpperCase(),
                        style: AppTextStyles.eyebrow,
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    clinicName,
                    style: AppTextStyles.clinicTitle,
                  ),
                ],
              ),
            ),
          ),
          const Spacer(),
          const ConnectionBadge(),
          const SizedBox(width: 14),
          const WibClockChip(),
        ],
      ),
    );
  }
}

/// Tab aktif pada header kompak mobile/panel/kiosk.
enum MobileTopTab { monitor, loket, kiosk }

/// Header atas kompak + switcher 3 mode sesuai `tv-mobile.png`, `kiosk.png`, `panel-petugas.png`.
class MobileModeTopHeader extends ConsumerWidget {
  final MobileTopTab? activeTab;

  const MobileModeTopHeader({
    super.key,
    this.activeTab,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clinicName = ref.watch(
      queueProvider.select((s) => s.queueState?.config.clinicName),
    );
    final headerEyebrow = (clinicName != null && clinicName.trim().isNotEmpty)
        ? clinicName.trim().toUpperCase()
        : 'KLINIK PAQUITO SUBIANTO';

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => context.go('/'),
                  borderRadius: BorderRadius.circular(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        headerEyebrow,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: AppTextStyles.sansFont,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const Text(
                        'SIM-ANTRE',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTextStyles.sansFont,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const Flexible(
                flex: 0,
                child: ConnectionBadge(compact: true),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: 'Pilih Peran / Pengaturan',
                child: InkWell(
                  onTap: () => context.go('/'),
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: const BoxDecoration(
                      color: AppColors.primary,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.person_outline_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: AppColors.surfaceTint,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                _SegmentButton(
                  icon: Icons.tv_rounded,
                  label: 'Layar Monitor',
                  selected: activeTab == MobileTopTab.monitor,
                  onTap: () => context.go('/monitor'),
                ),
                _SegmentButton(
                  icon: Icons.desktop_windows_outlined,
                  label: 'Panel Loket',
                  selected: activeTab == MobileTopTab.loket,
                  onTap: () => context.go('/loket'),
                ),
                _SegmentButton(
                  icon: Icons.confirmation_number_outlined,
                  label: 'Kiosk Tiket',
                  selected: activeTab == MobileTopTab.kiosk,
                  onTap: () => context.go('/kiosk'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SegmentButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? AppColors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            boxShadow: selected
                ? const [
                    BoxShadow(
                      color: Color(0x0F000000),
                      blurRadius: 4,
                      offset: Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: selected ? AppColors.primary : AppColors.textSecondary,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTextStyles.sansFont,
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? AppColors.primary : AppColors.textSecondary,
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

/// Navigasi bawah mobile (Monitor, Loket, Kiosk, Riwayat).
class MobileBottomNav extends StatelessWidget {
  final int currentIndex;

  const MobileBottomNav({
    super.key,
    required this.currentIndex,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Row(
            children: [
              _BottomNavItem(
                icon: Icons.tv_rounded,
                label: 'Monitor',
                selected: currentIndex == 0,
                onTap: () => context.go('/monitor'),
              ),
              _BottomNavItem(
                icon: Icons.support_agent_rounded,
                label: 'Loket',
                selected: currentIndex == 1,
                onTap: () => context.go('/loket'),
              ),
              _BottomNavItem(
                icon: Icons.print_outlined,
                label: 'Kiosk',
                selected: currentIndex == 2,
                onTap: () => context.go('/kiosk'),
              ),
              _BottomNavItem(
                icon: Icons.history_rounded,
                label: 'Riwayat',
                selected: currentIndex == 3,
                onTap: () => context.go('/riwayat'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomNavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _BottomNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.primary : AppColors.textSecondary;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontFamily: AppTextStyles.sansFont,
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Banner peringatan saat koneksi WebSocket terputus atau menyambung ulang.
class DisconnectedBanner extends ConsumerWidget {
  const DisconnectedBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(queueProvider.select((s) => s.connectionStatus));
    final wsUrl = ref.watch(queueProvider.select((s) => s.wsUrl));
    if (status == ConnectionStatus.connected) {
      return const SizedBox.shrink();
    }

    final isConnecting = status == ConnectionStatus.connecting;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: isConnecting ? AppColors.peach : AppColors.errorBg,
      child: Row(
        children: [
          Icon(
            isConnecting ? Icons.sync_rounded : Icons.wifi_off_rounded,
            size: 18,
            color: isConnecting ? AppColors.brown : AppColors.errorText,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isConnecting
                  ? 'Menyambungkan ke server ($wsUrl)...'
                  : 'Koneksi ke server terputus ($wsUrl). Menyambung ulang otomatis...',
              style: TextStyle(
                fontFamily: AppTextStyles.sansFont,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: isConnecting ? AppColors.brown : AppColors.errorText,
              ),
            ),
          ),
          TextButton(
            onPressed: () => showServerUrlDialog(context, ref),
            child: const Text('Ubah Alamat'),
          ),
        ],
      ),
    );
  }
}
