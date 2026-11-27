import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared/shared.dart';

import '../providers/queue_provider.dart';
import '../services/report_service.dart';
import '../services/ws_url_resolver.dart';
import '../theme/app_theme.dart';
import '../widgets/app_headers.dart';
import '../widgets/state_feedback.dart';
import '../widgets/status_badge.dart';

/// Kiosk Ambil Tiket Antrean (`/#/kiosk`), sesuai `kiosk.png`.
class KioskPage extends ConsumerStatefulWidget {
  const KioskPage({super.key});

  @override
  ConsumerState<KioskPage> createState() => _KioskPageState();
}

class _KioskPageState extends ConsumerState<KioskPage> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(queueProvider.notifier).setRole(ClientRole.kiosk);
    });
  }

  Future<void> _openCreateTicketFlow(Service service) async {
    PatientCategory selectedCategory = PatientCategory.umum;
    final nameController = TextEditingController();

    final createdTicket = await showDialog<Ticket>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Consumer(
              builder: (context, ref, _) {
                final busy = ref.watch(
                  queueProvider.select((s) => s.isCommandBusy),
                );
                final err = ref.watch(
                  queueProvider.select((s) => s.lastError),
                );

                return AlertDialog(
                  title: Text('Ambil Tiket — Kode ${service.code}'),
                  content: SizedBox(
                    width: 420,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            service.name,
                            style: AppTextStyles.cardTitle,
                          ),
                          const SizedBox(height: 14),
                          if (err != null) ...[
                            ErrorBanner(
                              message: err,
                              onDismiss: () => ref
                                  .read(queueProvider.notifier)
                                  .clearError(),
                            ),
                            const SizedBox(height: 12),
                          ],
                          const Text(
                            'Pilih Kategori Pasien',
                            style: AppTextStyles.label,
                          ),
                          const SizedBox(height: 8),
                          for (final cat in PatientCategory.values) ...[
                            _CategoryOptionTile(
                              category: cat,
                              selected: selectedCategory == cat,
                              onTap: busy
                                  ? null
                                  : () => setModalState(
                                        () => selectedCategory = cat,
                                      ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          const SizedBox(height: 8),
                          TextField(
                            controller: nameController,
                            enabled: !busy,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'Nama Pasien (Opsional)',
                              hintText: 'Boleh dikosongkan',
                              prefixIcon: Icon(Icons.person_outline_rounded),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => Navigator.of(dialogContext).pop(),
                      child: const Text('Batal'),
                    ),
                    ElevatedButton.icon(
                      onPressed: busy
                          ? null
                          : () async {
                              final ticket = await ref
                                  .read(queueProvider.notifier)
                                  .createTicket(
                                    serviceCode: service.code,
                                    category: selectedCategory,
                                    patientName: nameController.text,
                                  );
                              if (ticket != null && dialogContext.mounted) {
                                Navigator.of(dialogContext).pop(ticket);
                              }
                            },
                      icon: busy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.confirmation_number_outlined),
                      label: const Text('Ambil Nomor Antrean'),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );

    nameController.dispose();

    if (createdTicket != null && mounted) {
      await _showTicketResultDialog(createdTicket, service);
    }
  }

  Future<void> _showTicketResultDialog(Ticket ticket, Service service) async {
    final ticketUrl = WsUrlResolver.buildTicketUrl(ticket.id);
    final config = ref.read(queueProvider).queueState?.config;
    final clinicName =
        config?.clinicName ?? 'Klinik Pratama Sehat & Terpadu';
    ReceiptPaperSize paperSize = ReceiptPaperSize.mm80;
    bool isPrinting = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              content: SizedBox(
                width: 380,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.activeBadgeBg,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Text(
                          'Tiket Antrean Berhasil Dibuat',
                          style: TextStyle(
                            fontFamily: AppTextStyles.sansFont,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        clinicName,
                        textAlign: TextAlign.center,
                        style: AppTextStyles.label,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        ticket.displayNumber,
                        style: AppTextStyles.displayLarge.copyWith(
                          color: ticket.serviceCode == 'C'
                              ? AppColors.brown
                              : AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        service.name,
                        textAlign: TextAlign.center,
                        style: AppTextStyles.cardTitle,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Kategori: ${ticket.category.label} • ${WibTime.formatHms(ticket.createdAt)} WIB',
                        textAlign: TextAlign.center,
                        style: AppTextStyles.body.copyWith(fontSize: 12.5),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: QrImageView(
                          data: ticketUrl,
                          version: QrVersions.auto,
                          size: 156,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SelectableText(
                        ticketUrl,
                        textAlign: TextAlign.center,
                        style: AppTextStyles.monoSmall.copyWith(
                          fontSize: 11,
                          fontWeight: FontWeight.w400,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Text(
                            'Ukuran Struk:',
                            style: AppTextStyles.label,
                          ),
                          for (final sizeOption in ReceiptPaperSize.values)
                            ChoiceChip(
                              label: Text(sizeOption.label),
                              selected: paperSize == sizeOption,
                              onSelected: isPrinting
                                  ? null
                                  : (_) => setModalState(
                                        () => paperSize = sizeOption,
                                      ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Pindai kode QR dengan ponsel untuk memantau antrean. Jika batal cetak, tiket tetap berlaku.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: AppTextStyles.sansFont,
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                OutlinedButton.icon(
                  onPressed: isPrinting
                      ? null
                      : () async {
                          setModalState(() => isPrinting = true);
                          try {
                            final printed = await ReportService.printReceipt(
                              ticket: ticket,
                              service: service,
                              config: config ??
                                  const AppConfig(
                                    clinicName:
                                        'Klinik Pratama Sehat & Terpadu',
                                    pin: '',
                                    services: [],
                                    counters: [],
                                  ),
                              ticketUrl: ticketUrl,
                              paperSize: paperSize,
                            );
                            if (mounted) {
                              ScaffoldMessenger.of(this.context)
                                ..hideCurrentSnackBar()
                                ..showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      printed
                                          ? 'Struk ${ticket.displayNumber} (${paperSize.label}) selesai dicetak.'
                                          : 'Cetak dibatalkan. Nomor ${ticket.displayNumber} tetap aktif dan berlaku.',
                                    ),
                                    behavior: SnackBarBehavior.floating,
                                    backgroundColor: printed
                                        ? AppColors.primary
                                        : AppColors.navy,
                                  ),
                                );
                            }
                          } catch (_) {
                            if (mounted) {
                              ScaffoldMessenger.of(this.context)
                                ..hideCurrentSnackBar()
                                ..showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Printer tidak tersedia. Catat nomor ${ticket.displayNumber}; tiket tetap berlaku.',
                                    ),
                                    behavior: SnackBarBehavior.floating,
                                    backgroundColor: AppColors.brown,
                                  ),
                                );
                            }
                          } finally {
                            if (context.mounted) {
                              setModalState(() => isPrinting = false);
                            }
                          }
                        },
                  icon: isPrinting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.print_outlined, size: 17),
                  label: Text(isPrinting ? 'Menyiapkan...' : 'Cetak Struk'),
                ),
                ElevatedButton(
                  onPressed:
                      isPrinting ? null : () => Navigator.of(dialogContext).pop(),
                  child: const Text('Selesai'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(queueProvider);
    final clockAsync = ref.watch(serverClockTickProvider);
    final nowUtc = clockAsync.valueOrNull ?? appState.currentServerUtc;
    final queueState = appState.queueState;
    final isWidescreen = MediaQuery.sizeOf(context).width >= 1000;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const MobileModeTopHeader(activeTab: MobileTopTab.kiosk),
            const DisconnectedBanner(),
            Expanded(
              child: queueState == null
                  ? const LoadingStateView()
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: isWidescreen ? 1140 : 540,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildHeroCard(queueState, nowUtc),
                              const SizedBox(height: 16),
                              if (isWidescreen)
                                IntrinsicHeight(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      for (var i = 0;
                                          i <
                                              queueState
                                                  .config.services.length;
                                          i++) ...[
                                        Expanded(
                                          child: _ServiceKioskCard(
                                            service:
                                                queueState.config.services[i],
                                            queueState: queueState,
                                            disabled: appState.isCommandBusy,
                                            onPrintTap: () =>
                                                _openCreateTicketFlow(
                                              queueState.config.services[i],
                                            ),
                                          ),
                                        ),
                                        if (i <
                                            queueState.config.services.length -
                                                1)
                                          const SizedBox(width: 16),
                                      ],
                                    ],
                                  ),
                                )
                              else
                                for (final service
                                    in queueState.config.services) ...[
                                  _ServiceKioskCard(
                                    service: service,
                                    queueState: queueState,
                                    disabled: appState.isCommandBusy,
                                    onPrintTap: () =>
                                        _openCreateTicketFlow(service),
                                  ),
                                  const SizedBox(height: 16),
                                ],
                              if (isWidescreen) const SizedBox(height: 16),
                              _buildHelpCard(),
                            ],
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
      bottomNavigationBar:
          isWidescreen ? null : const MobileBottomNav(currentIndex: 2),
    );
  }

  Widget _buildHeroCard(QueueState state, DateTime nowUtc) {
    final opStart = state.config.operatingHoursStart.replaceAll(':', '.');
    final opEnd = state.config.operatingHoursEnd.replaceAll(':', '.');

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
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.touch_app_outlined,
                  color: Colors.white,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                'MESIN CETAK MANDIRI',
                style: AppTextStyles.eyebrow,
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Ambil Tiket Antrean Layanan',
            style: TextStyle(
              fontFamily: AppTextStyles.sansFont,
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Silakan pilih salah satu poli/layanan di bawah ini untuk mencetak nomor antrean Anda hari ini',
            style: AppTextStyles.body,
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: AppColors.surfaceTint,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.calendar_today_outlined,
                      size: 14,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        WibTime.formatDateId(nowUtc),
                        style: AppTextStyles.label.copyWith(color: AppColors.navy),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: AppColors.surfaceTint,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.access_time_rounded,
                      size: 14,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Jam Operasional: $opStart - $opEnd WIB',
                        style: AppTextStyles.label.copyWith(color: AppColors.navy),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHelpCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceTint,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.support_agent_rounded,
              color: AppColors.primary,
              size: 26,
            ),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Perlu Bantuan Cetak Tiket?',
                  style: AppTextStyles.cardTitle,
                ),
                SizedBox(height: 3),
                Text(
                  'Petugas pemandu kami di dekat pintu masuk siap membantu pendaftaran mandiri & panduan kursi roda.',
                  style: AppTextStyles.body,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ServiceKioskCard extends StatelessWidget {
  final Service service;
  final QueueState queueState;
  final bool disabled;
  final VoidCallback onPrintTap;

  const _ServiceKioskCard({
    required this.service,
    required this.queueState,
    required this.disabled,
    required this.onPrintTap,
  });

  @override
  Widget build(BuildContext context) {
    final waiting = queueState.waitingTicketsForService(service.code);
    final nextTicket = queueState.nextTicketForService(service.code);
    final estMinutes = waiting.isEmpty
        ? 0
        : queueState.estimatedWaitMinutes(service.code, waiting.length);

    final isBrownAccent = service.code.toUpperCase() == 'C';
    final badgeColor = isBrownAccent ? AppColors.brown : AppColors.primary;
    final iconBg = isBrownAccent ? AppColors.peach : AppColors.surfaceTint;
    final buttonBg = isBrownAccent ? AppColors.brown : AppColors.primary;

    final iconData = switch (service.code.toUpperCase()) {
      'A' => Icons.medical_services_outlined,
      'B' => Icons.health_and_safety_outlined,
      _ => Icons.local_pharmacy_outlined,
    };

    final buttonLabel = switch (service.code.toUpperCase()) {
      'A' => 'Cetak Tiket Poli Umum',
      'B' => 'Cetak Tiket Poli Gigi & KIA',
      'C' => 'Cetak Tiket Kasir / Obat',
      _ => 'Cetak Tiket ${service.code}',
    };

    final fallbackDesc = switch (service.code.toUpperCase()) {
      'A' =>
        'Pemeriksaan kesehatan dasar, surat keterangan sehat, resep obat reguler',
      'B' =>
        'Pembersihan karang gigi, penambalan, imunisasi, dan pemeriksaan kehamilan',
      'C' =>
        'Pembayaran tunai/non-tunai, validasi BPJS Kesehatan, dan pengambilan resep obat',
      _ => 'Layanan pendaftaran antrean klinik',
    };

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: badgeColor,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'KODE ${service.code}',
                  style: const TextStyle(
                    fontFamily: AppTextStyles.monoFont,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const QueueStatusBadge(kind: QueueBadgeKind.open),
              const Spacer(),
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(iconData, color: badgeColor, size: 22),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            service.name,
            style: AppTextStyles.sectionTitle,
          ),
          const SizedBox(height: 6),
          Text(
            service.description.isNotEmpty ? service.description : fallbackDesc,
            style: AppTextStyles.body,
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Nomor Berikutnya:',
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.monoSmall.copyWith(
                          fontWeight: FontWeight.w400,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      nextTicket?.displayNumber ?? '-',
                      style: AppTextStyles.monoMedium.copyWith(
                        fontSize: 20,
                        color: badgeColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(
                      Icons.people_outline_rounded,
                      size: 15,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Sisa Antrean: ${waiting.length} Pasien',
                        style: AppTextStyles.label,
                      ),
                    ),
                    const Icon(
                      Icons.timer_outlined,
                      size: 14,
                      color: AppColors.brown,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '~$estMinutes mnt',
                      style: AppTextStyles.monoSmall.copyWith(
                        fontSize: 12,
                        color: AppColors.brown,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 46,
            child: ElevatedButton.icon(
              onPressed: disabled ? null : onPrintTap,
              icon: const Icon(Icons.print_outlined, size: 18),
              label: Text(buttonLabel),
              style: ElevatedButton.styleFrom(
                backgroundColor: buttonBg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryOptionTile extends StatelessWidget {
  final PatientCategory category;
  final bool selected;
  final VoidCallback? onTap;

  const _CategoryOptionTile({
    required this.category,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.primarySoft : AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              size: 20,
              color: selected ? AppColors.primary : AppColors.textSecondary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    category.label,
                    style: AppTextStyles.cardTitle.copyWith(fontSize: 14),
                  ),
                  if (category.isPriority)
                    const Text(
                      'Mendapat prioritas panggilan lebih dahulu',
                      style: TextStyle(
                        fontFamily: AppTextStyles.sansFont,
                        fontSize: 12,
                        color: AppColors.brown,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
