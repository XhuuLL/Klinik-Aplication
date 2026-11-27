import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared/shared.dart';

import '../providers/queue_provider.dart';
import '../services/report_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_headers.dart';
import '../widgets/pin_gate_card.dart';
import '../widgets/state_feedback.dart';
import '../widgets/status_badge.dart';

/// Halaman Riwayat Antrean (`/#/riwayat`, dilindungi PIN petugas).
class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  String? _selectedServiceCode; // null = Semua Layanan
  TicketStatus? _selectedStatus; // null = Semua Status
  final TextEditingController _searchController = TextEditingController();
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(queueProvider.notifier).setRole(ClientRole.history);
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _showFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          backgroundColor: isError ? AppColors.errorText : AppColors.primary,
        ),
      );
  }

  List<Ticket> _filterTickets(QueueState state) {
    final query = _searchController.text.trim().toLowerCase();
    final filtered = state.tickets.where((t) {
      if (_selectedServiceCode != null && t.serviceCode != _selectedServiceCode) {
        return false;
      }
      if (_selectedStatus != null && t.status != _selectedStatus) {
        return false;
      }
      if (query.isNotEmpty) {
        final matchNumber = t.displayNumber.toLowerCase().contains(query);
        final matchName =
            (t.patientName ?? '').toLowerCase().contains(query);
        if (!matchNumber && !matchName) return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return filtered;
  }

  Future<void> _exportFilteredCsv(
    QueueState state,
    List<Ticket> filtered,
  ) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      final msg = await ReportService.exportTicketsCsv(
        state: state,
        tickets: filtered,
        filenamePrefix: 'riwayat_antrean',
      );
      _showFeedback('Ekspor CSV (${filtered.length} tiket): $msg');
    } catch (e) {
      _showFeedback('Gagal mengekspor CSV: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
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
            const MobileModeTopHeader(),
            const DisconnectedBanner(),
            Expanded(
              child: queueState == null
                  ? const LoadingStateView()
                  : !appState.isPinAuthenticated
                      ? const PinGateCard(
                          title: 'Masuk Riwayat Antrean',
                          subtitle:
                              'Masukkan PIN petugas untuk melihat seluruh riwayat tiket hari ini dan mengunduh CSV.',
                          targetRole: ClientRole.history,
                        )
                      : _buildHistoryBody(
                          queueState,
                          nowUtc,
                          isWidescreen,
                        ),
            ),
          ],
        ),
      ),
      bottomNavigationBar:
          isWidescreen ? null : const MobileBottomNav(currentIndex: 3),
    );
  }

  Widget _buildHistoryBody(
    QueueState state,
    DateTime nowUtc,
    bool isWidescreen,
  ) {
    final filtered = _filterTickets(state);
    final allTickets = state.tickets;
    final countWaiting =
        allTickets.where((t) => t.status == TicketStatus.waiting).length;
    final countCalled =
        allTickets.where((t) => t.status == TicketStatus.called).length;
    final countDone =
        allTickets.where((t) => t.status == TicketStatus.done).length;
    final countSkipped =
        allTickets.where((t) => t.status == TicketStatus.skipped).length;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        isWidescreen ? 20 : 16,
        16,
        isWidescreen ? 20 : 16,
        24,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: isWidescreen ? 1180 : 540),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header ringkasan + tombol Ekspor CSV & Kunci PIN
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'RIWAYAT & REKAP HARIAN',
                              style: AppTextStyles.eyebrow,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Daftar Tiket Antrean — ${WibTime.formatDateId(nowUtc)}',
                              style: AppTextStyles.sectionTitle,
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () =>
                                  ref.read(queueProvider.notifier).logoutPin(),
                              icon: const Icon(Icons.lock_outline_rounded, size: 16),
                              label: const Text('Kunci PIN'),
                            ),
                            ElevatedButton.icon(
                              onPressed: _isExporting
                                  ? null
                                  : () => _exportFilteredCsv(state, filtered),
                              icon: const Icon(Icons.download_rounded, size: 16),
                              label: Text('Ekspor CSV (${filtered.length})'),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _StatPill(
                          label: 'Total Hari Ini',
                          value: '${allTickets.length}',
                          bg: AppColors.surfaceTint,
                          fg: AppColors.navy,
                        ),
                        _StatPill(
                          label: 'Menunggu',
                          value: '$countWaiting',
                          bg: AppColors.surfaceTint,
                          fg: AppColors.navy,
                        ),
                        _StatPill(
                          label: 'Dipanggil',
                          value: '$countCalled',
                          bg: AppColors.activeBadgeBg,
                          fg: AppColors.primary,
                        ),
                        _StatPill(
                          label: 'Selesai',
                          value: '$countDone',
                          bg: AppColors.mint.withValues(alpha: 0.45),
                          fg: AppColors.mintText,
                        ),
                        _StatPill(
                          label: 'Dilewati',
                          value: '$countSkipped',
                          bg: AppColors.peach,
                          fg: AppColors.brown,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Kartu Filter Layanan, Status, & Pencarian
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (isWidescreen)
                      Row(
                        children: [
                          Expanded(flex: 3, child: _buildServiceFilter(state)),
                          const SizedBox(width: 12),
                          Expanded(flex: 3, child: _buildStatusFilter()),
                          const SizedBox(width: 12),
                          Expanded(flex: 4, child: _buildSearchField()),
                        ],
                      )
                    else ...[
                      _buildServiceFilter(state),
                      const SizedBox(height: 10),
                      _buildStatusFilter(),
                      const SizedBox(height: 10),
                      _buildSearchField(),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Daftar Tiket
              if (filtered.isEmpty)
                const EmptyStateCard(
                  icon: Icons.inbox_outlined,
                  title: 'Tidak Ada Tiket yang Cocok',
                  subtitle:
                      'Ubah filter layanan, status, atau kata kunci pencarian untuk melihat tiket lain.',
                )
              else if (isWidescreen)
                _buildDesktopTable(state, filtered)
              else
                Column(
                  children: [
                    for (var i = 0; i < filtered.length; i++) ...[
                      _MobileHistoryTicketCard(
                        state: state,
                        ticket: filtered[i],
                      ),
                      if (i < filtered.length - 1) const SizedBox(height: 10),
                    ],
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildServiceFilter(QueueState state) {
    return DropdownButtonFormField<String?>(
      initialValue: _selectedServiceCode,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Filter Layanan',
        prefixIcon: Icon(Icons.medical_services_outlined, size: 18),
      ),
      items: [
        const DropdownMenuItem<String?>(
          value: null,
          child: Text('Semua Layanan'),
        ),
        for (final s in state.config.services)
          DropdownMenuItem<String?>(
            value: s.code,
            child: Text(
              '${s.code} — ${s.name}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (val) => setState(() => _selectedServiceCode = val),
    );
  }

  Widget _buildStatusFilter() {
    return DropdownButtonFormField<TicketStatus?>(
      initialValue: _selectedStatus,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Filter Status',
        prefixIcon: Icon(Icons.filter_list_rounded, size: 18),
      ),
      items: [
        const DropdownMenuItem<TicketStatus?>(
          value: null,
          child: Text('Semua Status'),
        ),
        for (final st in TicketStatus.values)
          DropdownMenuItem<TicketStatus?>(
            value: st,
            child: Text(st.label),
          ),
      ],
      onChanged: (val) => setState(() => _selectedStatus = val),
    );
  }

  Widget _buildSearchField() {
    return TextField(
      controller: _searchController,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: 'Cari Nomor / Nama Pasien',
        hintText: 'Mis. A-014 atau Bambang',
        prefixIcon: const Icon(Icons.search_rounded, size: 18),
        suffixIcon: _searchController.text.isNotEmpty
            ? IconButton(
                onPressed: () {
                  _searchController.clear();
                  setState(() {});
                },
                icon: const Icon(Icons.clear_rounded, size: 18),
              )
            : null,
      ),
    );
  }

  Widget _buildDesktopTable(QueueState state, List<Ticket> tickets) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            color: AppColors.surfaceMuted,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: const Row(
              children: [
                Expanded(flex: 2, child: Text('NO. TIKET', style: AppTextStyles.label)),
                Expanded(flex: 3, child: Text('LAYANAN', style: AppTextStyles.label)),
                Expanded(
                  flex: 3,
                  child: Text('PASIEN & KATEGORI', style: AppTextStyles.label),
                ),
                Expanded(
                  flex: 3,
                  child: Text('LOKET & PETUGAS', style: AppTextStyles.label),
                ),
                Expanded(flex: 2, child: Text('AMBIL', style: AppTextStyles.label)),
                Expanded(flex: 2, child: Text('DURASI', style: AppTextStyles.label)),
                Expanded(flex: 3, child: Text('STATUS', style: AppTextStyles.label)),
              ],
            ),
          ),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: tickets.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, idx) {
              final t = tickets[idx];
              final service = state.config.serviceByCode(t.serviceCode);
              final counter = t.counterNumber != null
                  ? state.config.counterByNumber(t.counterNumber!)
                  : null;
              final durationStr = (t.calledAt != null && t.completedAt != null)
                  ? WibTime.formatDurationMmSs(
                      t.completedAt!.difference(t.calledAt!),
                    )
                  : '-';

              return Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Text(
                        t.displayNumber,
                        style: AppTextStyles.monoMedium.copyWith(fontSize: 15.5),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(
                        service?.name ?? t.serviceCode,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.patientName ?? '-',
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.body.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            t.category.label,
                            style: TextStyle(
                              fontFamily: AppTextStyles.sansFont,
                              fontSize: 12,
                              color: t.category.isPriority
                                  ? AppColors.brown
                                  : AppColors.textSecondary,
                              fontWeight: t.category.isPriority
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: counter == null
                          ? const Text('-', style: AppTextStyles.body)
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Loket ${counter.number}',
                                  style: AppTextStyles.label.copyWith(
                                    color: AppColors.navy,
                                  ),
                                ),
                                Text(
                                  counter.officer,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.body.copyWith(fontSize: 12),
                                ),
                              ],
                            ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        '${WibTime.formatHm(t.createdAt)} WIB',
                        style: AppTextStyles.monoSmall.copyWith(
                          fontWeight: FontWeight.w400,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        durationStr,
                        style: AppTextStyles.monoSmall,
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: QueueStatusBadge(kind: _badgeKindFor(t.status)),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

QueueBadgeKind _badgeKindFor(TicketStatus status) => switch (status) {
      TicketStatus.waiting => QueueBadgeKind.waiting,
      TicketStatus.called => QueueBadgeKind.serving,
      TicketStatus.done => QueueBadgeKind.done,
      TicketStatus.skipped => QueueBadgeKind.skipped,
    };

class _StatPill extends StatelessWidget {
  final String label;
  final String value;
  final Color bg;
  final Color fg;

  const _StatPill({
    required this.label,
    required this.value,
    required this.bg,
    required this.fg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: AppTextStyles.sansFont,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            value,
            style: TextStyle(
              fontFamily: AppTextStyles.monoFont,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

class _MobileHistoryTicketCard extends StatelessWidget {
  final QueueState state;
  final Ticket ticket;

  const _MobileHistoryTicketCard({
    required this.state,
    required this.ticket,
  });

  @override
  Widget build(BuildContext context) {
    final service = state.config.serviceByCode(ticket.serviceCode);
    final counter = ticket.counterNumber != null
        ? state.config.counterByNumber(ticket.counterNumber!)
        : null;
    final durationStr =
        (ticket.calledAt != null && ticket.completedAt != null)
            ? WibTime.formatDurationMmSs(
                ticket.completedAt!.difference(ticket.calledAt!),
              )
            : null;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    ticket.displayNumber,
                    style: AppTextStyles.monoMedium.copyWith(fontSize: 18),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: ticket.category.isPriority
                          ? AppColors.peach
                          : AppColors.surfaceTint,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      ticket.category.label,
                      style: TextStyle(
                        fontFamily: AppTextStyles.sansFont,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: ticket.category.isPriority
                            ? AppColors.brown
                            : AppColors.navy,
                      ),
                    ),
                  ),
                ],
              ),
              QueueStatusBadge(kind: _badgeKindFor(ticket.status)),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            service?.name ?? ticket.serviceCode,
            style: AppTextStyles.cardTitle.copyWith(fontSize: 14),
          ),
          if (ticket.patientName != null && ticket.patientName!.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              'Pasien: ${ticket.patientName}',
              style: AppTextStyles.body.copyWith(color: AppColors.textPrimary),
            ),
          ],
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                'Ambil: ${WibTime.formatHm(ticket.createdAt)} WIB',
                style: AppTextStyles.label,
              ),
              if (counter != null)
                Text(
                  'Loket ${counter.number} (${counter.officer})',
                  style: AppTextStyles.label,
                ),
              if (durationStr != null)
                Text(
                  'Durasi: $durationStr',
                  style: AppTextStyles.label.copyWith(color: AppColors.primary),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
