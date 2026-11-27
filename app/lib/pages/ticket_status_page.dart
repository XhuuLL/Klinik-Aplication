import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared/shared.dart';

import '../providers/queue_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/app_headers.dart';
import '../widgets/connection_badge.dart';
import '../widgets/state_feedback.dart';
import '../widgets/status_badge.dart';

/// Halaman status tiket di ponsel (`/#/tiket/:id`, tanpa menampilkan nama pasien).
class TicketStatusPage extends ConsumerStatefulWidget {
  final String ticketId;

  const TicketStatusPage({
    super.key,
    required this.ticketId,
  });

  @override
  ConsumerState<TicketStatusPage> createState() => _TicketStatusPageState();
}

class _TicketStatusPageState extends ConsumerState<TicketStatusPage> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(queueProvider.notifier).setRole(ClientRole.ticket);
    });
  }

  @override
  Widget build(BuildContext context) {
    final queueState = ref.watch(queueProvider).queueState;
    final ticket = queueState?.ticketById(widget.ticketId);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: const BoxDecoration(
                color: AppColors.surface,
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  Text(
                    queueState?.config.clinicName ?? 'SIM-ANTRE',
                    style: AppTextStyles.cardTitle,
                  ),
                  const Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ConnectionBadge(compact: true),
                      WibClockChip(compact: true),
                    ],
                  ),
                ],
              ),
            ),
            const DisconnectedBanner(),
            Expanded(
              child: queueState == null
                  ? const LoadingStateView()
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: ticket == null
                          ? const EmptyStateCard(
                              icon: Icons.confirmation_number_outlined,
                              title: 'Tiket Tidak Ditemukan',
                              subtitle:
                                  'Nomor tiket mungkin sudah diarsipkan dari hari sebelumnya.',
                            )
                          : _buildTicketCard(queueState, ticket),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTicketCard(QueueState state, Ticket ticket) {
    final service = state.config.serviceByCode(ticket.serviceCode);
    final position = state.waitingPositionOf(ticket.id);
    final estWait = position != null
        ? state.estimatedWaitMinutes(ticket.serviceCode, position)
        : 0;
    final counter = ticket.counterNumber != null
        ? state.config.counterByNumber(ticket.counterNumber!)
        : null;

    final badgeKind = switch (ticket.status) {
      TicketStatus.waiting => QueueBadgeKind.waiting,
      TicketStatus.called => QueueBadgeKind.newlyCalled,
      TicketStatus.done => QueueBadgeKind.done,
      TicketStatus.skipped => QueueBadgeKind.skipped,
    };

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: ticket.status == TicketStatus.called
                  ? AppColors.primaryBorder
                  : AppColors.border,
              width: ticket.status == TicketStatus.called ? 1.8 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'NOMOR ANTREAN ANDA',
                style: AppTextStyles.eyebrow,
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 16),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  ticket.displayNumber,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.displayLarge.copyWith(
                    color: ticket.status == TicketStatus.called
                        ? AppColors.primary
                        : AppColors.navy,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                service?.name ?? ticket.serviceCode,
                textAlign: TextAlign.center,
                style: AppTextStyles.cardTitle,
              ),
              const SizedBox(height: 10),
              QueueStatusBadge(kind: badgeKind),
              const SizedBox(height: 18),
              if (ticket.status == TicketStatus.waiting && position != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          children: [
                            const Text('URUTAN ANDA', style: AppTextStyles.label),
                            const SizedBox(height: 4),
                            Text(
                              'Ke-$position',
                              style: AppTextStyles.monoMedium,
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 36,
                        color: AppColors.border,
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            const Text('ESTIMASI TUNGGU',
                                style: AppTextStyles.label),
                            const SizedBox(height: 4),
                            Text(
                              '~$estWait mnt',
                              style: AppTextStyles.monoMedium.copyWith(
                                color: AppColors.brown,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ] else if (ticket.status == TicketStatus.called && counter != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'SILAKAN MENUJU LOKET ${counter.number}\n(${counter.name})',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: AppTextStyles.sansFont,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ] else if (ticket.status == TicketStatus.skipped) ...[
                const Text(
                  'Nomor Anda sempat dilewati. Silakan melapor ke petugas loket atau meja informasi.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.body,
                ),
              ] else if (ticket.status == TicketStatus.done) ...[
                const Text(
                  'Pelayanan telah selesai. Terima kasih atas kunjungan Anda.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.body,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
