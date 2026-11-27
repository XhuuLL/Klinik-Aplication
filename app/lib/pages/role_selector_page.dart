import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../providers/queue_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/app_headers.dart';
import '../widgets/connection_badge.dart';

/// Halaman pilih peran (`/#/`) untuk membuka Monitor, Kiosk, Panel Petugas, atau Riwayat.
class RoleSelectorPage extends ConsumerWidget {
  const RoleSelectorPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(queueProvider);
    final clinicName =
        appState.queueState?.config.clinicName ?? 'Klinik Pratama Sehat & Terpadu';
    final clinicSubtitle =
        appState.queueState?.config.clinicSubtitle ?? 'Fasilitas Tingkat Pertama';

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= 760) {
                  return ClinicWidescreenHeader(
                    clinicName: clinicName,
                    clinicSubtitle: clinicSubtitle,
                    onClinicTap: () {},
                  );
                }
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: const BoxDecoration(
                    color: AppColors.surface,
                    border: Border(bottom: BorderSide(color: AppColors.border)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(clinicSubtitle.toUpperCase(), style: AppTextStyles.eyebrow),
                      const SizedBox(height: 2),
                      Text(clinicName, style: AppTextStyles.cardTitle),
                      const SizedBox(height: 10),
                      const Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ConnectionBadge(compact: true),
                          WibClockChip(compact: true),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
            const DisconnectedBanner(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(22),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  color: AppColors.primary,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: const Icon(
                                  Icons.local_hospital_rounded,
                                  color: Colors.white,
                                  size: 28,
                                ),
                              ),
                              const SizedBox(width: 16),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'SIM-ANTRE',
                                      style: AppTextStyles.eyebrow,
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      'Pilih Peran Perangkat',
                                      style: AppTextStyles.clinicTitle,
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      'Tentukan fungsi layar ini pada jaringan klinik. Perubahan antrean tersinkron otomatis ke seluruh perangkat.',
                                      style: AppTextStyles.body,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final crossAxisCount =
                                constraints.maxWidth >= 700 ? 2 : 1;
                            final cards = [
                              _RoleCard(
                                icon: Icons.tv_rounded,
                                accentBg: AppColors.primarySoft,
                                accentColor: AppColors.primary,
                                title: 'Layar Monitor TV',
                                badgeText: 'Ruang Tunggu',
                                description:
                                    'Menampilkan nomor antrean aktif, status seluruh loket, pengumuman berjalan, dan panggilan suara.',
                                buttonLabel: 'Buka Layar Monitor',
                                onTap: () => context.go('/monitor'),
                              ),
                              _RoleCard(
                                icon: Icons.print_outlined,
                                accentBg: AppColors.peach,
                                accentColor: AppColors.brown,
                                title: 'Kiosk Ambil Tiket',
                                badgeText: 'Mandiri',
                                description:
                                    'Mesin cetak tiket antrean layanan Poli Umum, Poli Gigi & KIA, dan Kasir / Apotek dengan kode QR.',
                                buttonLabel: 'Buka Kiosk Tiket',
                                onTap: () => context.go('/kiosk'),
                              ),
                              _RoleCard(
                                icon: Icons.support_agent_rounded,
                                accentBg: AppColors.mint.withValues(alpha: 0.45),
                                accentColor: AppColors.mintText,
                                title: 'Panel Petugas Loket',
                                badgeText: 'Perlu PIN',
                                description:
                                    'Memanggil pasien berikutnya, mengulang panggilan, melewati, menyelesaikan pemeriksaan, dan ekspor harian.',
                                buttonLabel: 'Buka Panel Loket',
                                onTap: () => context.go('/loket'),
                              ),
                              _RoleCard(
                                icon: Icons.history_rounded,
                                accentBg: AppColors.surfaceTint,
                                accentColor: AppColors.navy,
                                title: 'Riwayat & Laporan',
                                badgeText: 'Perlu PIN',
                                description:
                                    'Melihat daftar seluruh tiket hari ini, filter per layanan atau status, dan mengunduh data CSV.',
                                buttonLabel: 'Buka Riwayat',
                                onTap: () => context.go('/riwayat'),
                              ),
                            ];

                            if (crossAxisCount == 1) {
                              return Column(
                                children: [
                                  for (var i = 0; i < cards.length; i++) ...[
                                    cards[i],
                                    if (i < cards.length - 1)
                                      const SizedBox(height: 14),
                                  ],
                                ],
                              );
                            }

                            return Column(
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(child: cards[0]),
                                    const SizedBox(width: 16),
                                    Expanded(child: cards[1]),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(child: cards[2]),
                                    const SizedBox(width: 16),
                                    Expanded(child: cards[3]),
                                  ],
                                ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 20),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 12,
                            runSpacing: 8,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.dns_outlined,
                                    size: 18,
                                    color: AppColors.textSecondary,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      'Server: ${appState.wsUrl}',
                                      style: AppTextStyles.monoSmall,
                                    ),
                                  ),
                                ],
                              ),
                              OutlinedButton.icon(
                                onPressed: () => showServerUrlDialog(context, ref),
                                icon: const Icon(Icons.settings_outlined, size: 16),
                                label: const Text('Atur Server'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  final IconData icon;
  final Color accentBg;
  final Color accentColor;
  final String title;
  final String badgeText;
  final String description;
  final String buttonLabel;
  final VoidCallback onTap;

  const _RoleCard({
    required this.icon,
    required this.accentBg,
    required this.accentColor,
    required this.title,
    required this.badgeText,
    required this.description,
    required this.buttonLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accentBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accentColor, size: 24),
              ),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.surfaceTint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  badgeText,
                  style: const TextStyle(
                    fontFamily: AppTextStyles.sansFont,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(title, style: AppTextStyles.sectionTitle),
          const SizedBox(height: 6),
          Text(description, style: AppTextStyles.body),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: onTap,
              child: Text(buttonLabel),
            ),
          ),
        ],
      ),
    );
  }
}
