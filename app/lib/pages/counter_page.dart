import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared/shared.dart';

import '../providers/queue_provider.dart';
import '../providers/sound_provider.dart';
import '../services/report_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_headers.dart';
import '../widgets/pin_gate_card.dart';
import '../widgets/state_feedback.dart';

/// Panel Petugas Loket (`/#/loket`) yang dilindungi PIN, sesuai `panel-petugas.png`.
class CounterPage extends ConsumerStatefulWidget {
  const CounterPage({super.key});

  @override
  ConsumerState<CounterPage> createState() => _CounterPageState();
}

class _CounterPageState extends ConsumerState<CounterPage> {
  int _activeQueueTab = 0; // 0 = Daftar Tunggu, 1 = Dilewati
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(queueProvider.notifier).setRole(ClientRole.counter);
    });
  }

  List<Ticket> _counterTickets(QueueState state, Counter counter) {
    final list = state.tickets
        .where((t) => t.counterNumber == counter.number)
        .toList();
    list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  Future<void> _exportCounterCsv(QueueState state, Counter counter) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      final tickets = _counterTickets(state, counter);
      final msg = await ReportService.exportTicketsCsv(
        state: state,
        tickets: tickets,
        filenamePrefix: 'laporan_loket_${counter.number}',
      );
      _showFeedback('CSV Loket ${counter.number} (${tickets.length} tiket): $msg');
    } catch (e) {
      _showFeedback('Gagal mengekspor CSV: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _exportCounterPdf(
    QueueState state,
    Counter counter,
    DateTime nowUtc,
  ) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      final tickets = _counterTickets(state, counter);
      final printed = await ReportService.printCounterReport(
        state: state,
        counter: counter,
        counterTickets: tickets,
        generatedAtUtc: nowUtc,
      );
      _showFeedback(
        printed
            ? 'Laporan PDF Loket ${counter.number} selesai dibuat.'
            : 'Pembuatan laporan PDF dibatalkan.',
      );
    } catch (e) {
      _showFeedback('Gagal membuat laporan PDF: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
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

  Future<void> _runCounterAction(Future<bool> Function() action) async {
    final ok = await action();
    if (!ok) {
      final err = ref.read(queueProvider).lastError;
      if (err != null && err.isNotEmpty) {
        _showFeedback(err, isError: true);
      }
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
            const MobileModeTopHeader(activeTab: MobileTopTab.loket),
            const DisconnectedBanner(),
            Expanded(
              child: queueState == null
                  ? const LoadingStateView()
                  : !appState.isPinAuthenticated
                      ? const PinGateCard(
                          title: 'Masuk Panel Petugas',
                          subtitle:
                              'Masukkan PIN petugas untuk membuka kendali panggilan loket dan melihat nama pasien.',
                          targetRole: ClientRole.counter,
                        )
                      : _buildPanelBody(
                          appState,
                          queueState,
                          nowUtc,
                          isWidescreen,
                        ),
            ),
          ],
        ),
      ),
      bottomNavigationBar:
          isWidescreen ? null : const MobileBottomNav(currentIndex: 1),
    );
  }

  Widget _buildPanelBody(
    AppQueueState appState,
    QueueState queueState,
    DateTime nowUtc,
    bool isWidescreen,
  ) {
    final counter = queueState.config.counterByNumber(
          appState.selectedCounterNumber,
        ) ??
        queueState.config.counters.first;
    final activeTicket = queueState.activeTicketForCounter(counter.number);

    final selectorAndActive = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildCounterSelectorCard(appState, queueState, counter),
        const SizedBox(height: 16),
        _buildActiveTicketCard(
          appState,
          counter,
          activeTicket,
          nowUtc,
        ),
      ],
    );

    final summaryAndLists = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildDailySummaryCard(queueState, counter, nowUtc),
        const SizedBox(height: 16),
        _buildQueueListsCard(appState, queueState, counter),
      ],
    );

    if (isWidescreen) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 10, child: selectorAndActive),
                const SizedBox(width: 20),
                Expanded(flex: 11, child: summaryAndLists),
              ],
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              selectorAndActive,
              const SizedBox(height: 16),
              summaryAndLists,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCounterSelectorCard(
    AppQueueState appState,
    QueueState queueState,
    Counter counter,
  ) {
    final latencyText =
        appState.latencyMs != null ? ' (${appState.latencyMs}ms)' : '';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<int>(
            initialValue: counter.number,
            isExpanded: true,
            decoration: const InputDecoration(
              fillColor: AppColors.surface,
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
            items: queueState.config.counters.map((c) {
              return DropdownMenuItem<int>(
                value: c.number,
                child: Row(
                  children: [
                    const Icon(
                      Icons.circle,
                      size: 10,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Loket ${c.number} - ${c.name} (Aktif)',
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.cardTitle.copyWith(fontSize: 14),
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
            onChanged: (val) {
              if (val != null) {
                ref.read(queueProvider.notifier).selectCounter(val);
              }
            },
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.surfaceTint,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.sensors_rounded,
                  size: 16,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${appState.wsUrl}$latencyText',
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.monoSmall.copyWith(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => ref.read(queueProvider.notifier).logoutPin(),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    'Kunci PIN',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.medical_services_outlined,
                    size: 18,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        counter.officer,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.cardTitle.copyWith(fontSize: 13.5),
                      ),
                      Text(
                        'Loket ${counter.number} • Layanan ${counter.serviceCode}',
                        style: AppTextStyles.label.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.mint,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'ON-DUTY',
                    style: TextStyle(
                      fontFamily: AppTextStyles.sansFont,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.mintText,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveTicketCard(
    AppQueueState appState,
    Counter counter,
    Ticket? activeTicket,
    DateTime nowUtc,
  ) {
    final notifier = ref.read(queueProvider.notifier);
    final busy = appState.isCommandBusy;
    final hasActive = activeTicket != null;

    final elapsedDuration = (activeTicket?.calledAt != null)
        ? nowUtc.difference(activeTicket!.calledAt!)
        : Duration.zero;
    final timerText = WibTime.formatDurationMmSs(elapsedDuration);

    final sampleSpeech = activeTicket != null
        ? TtsText.buildAnnouncement(activeTicket.displayNumber, counter.number)
        : TtsText.buildAnnouncement('A-001', counter.number);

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
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceTint,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'NOMOR AKTIF DILAYANI',
                  style: TextStyle(
                    fontFamily: AppTextStyles.sansFont,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: AppColors.navy,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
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
                    const SizedBox(width: 5),
                    Text(
                      timerText,
                      style: AppTextStyles.monoSmall.copyWith(
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            activeTicket?.displayNumber ?? '---',
            textAlign: TextAlign.center,
            style: AppTextStyles.displayLarge.copyWith(
              color: hasActive ? AppColors.navy : AppColors.textMuted,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.surfaceTint,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.person_outline_rounded,
                      size: 17,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        hasActive
                            ? (activeTicket.patientName ?? 'Pasien Tanpa Nama')
                            : 'Belum ada pasien aktif',
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.cardTitle.copyWith(fontSize: 15),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  hasActive
                      ? 'Kategori: ${activeTicket.category.label}'
                      : 'Tekan "Panggil Berikutnya" untuk memulai layanan',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.body.copyWith(fontSize: 12.5),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // 1. Panggil Berikutnya
          SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              onPressed: busy
                  ? null
                  : () => _runCounterAction(notifier.callNext),
              icon: const Icon(Icons.play_arrow_outlined),
              label: const Text('Panggil Berikutnya'),
            ),
          ),
          const SizedBox(height: 10),
          // 2 & 3. Panggil Ulang & Lewati / Skip
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: ElevatedButton.icon(
                    onPressed:
                        (!hasActive || busy) ? null : () => _runCounterAction(notifier.recall),
                    icon: const Icon(Icons.volume_up_outlined, size: 18),
                    label: const Text('Panggil Ulang'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.surfaceTint,
                      foregroundColor: AppColors.primary,
                      disabledBackgroundColor: AppColors.surfaceMuted,
                      disabledForegroundColor: AppColors.textMuted,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: ElevatedButton.icon(
                    onPressed:
                        (!hasActive || busy) ? null : () => _runCounterAction(notifier.skip),
                    icon: const Icon(Icons.playlist_remove_rounded, size: 18),
                    label: const Text('Lewati / Skip'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.peach,
                      foregroundColor: AppColors.brown,
                      disabledBackgroundColor: AppColors.surfaceMuted,
                      disabledForegroundColor: AppColors.textMuted,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // 4. Selesaikan Pemeriksaan
          SizedBox(
            height: 46,
            child: ElevatedButton.icon(
              onPressed: (!hasActive || busy)
                  ? null
                  : () => _runCounterAction(notifier.complete),
              icon: const Icon(Icons.check_circle_outline_rounded, size: 19),
              label: const Text('Selesaikan Pemeriksaan'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.mint,
                foregroundColor: AppColors.mintText,
                disabledBackgroundColor: AppColors.surfaceMuted,
                disabledForegroundColor: AppColors.textMuted,
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Divider(height: 1),
          ),
          // Sakelar Notifikasi Suara Otomatis & Tes Audio TTS
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Icon(
                  Icons.record_voice_over_outlined,
                  size: 20,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Notifikasi Suara Otomatis (TTS)',
                            style: TextStyle(
                              fontFamily: AppTextStyles.sansFont,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: () => notifier
                              .setAutoSpeak(!appState.autoSpeakEnabled),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: appState.autoSpeakEnabled
                                  ? AppColors.mint
                                  : AppColors.surfaceTint,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              appState.autoSpeakEnabled
                                  ? 'Aktif (Auto-Speak)'
                                  : 'Nonaktif',
                              style: TextStyle(
                                fontFamily: AppTextStyles.sansFont,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: appState.autoSpeakEnabled
                                    ? AppColors.mintText
                                    : AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Pengumuman otomatis ke ruang tunggu saat klik Panggil Berikutnya / Panggil Ulang',
                      style: TextStyle(
                        fontFamily: AppTextStyles.sansFont,
                        fontSize: 12,
                        color: AppColors.textSecondary,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () {
                        ref
                            .read(soundSettingsProvider.notifier)
                            .playTestSound(sampleSpeech);
                        _showFeedback('Memutar Tes Audio TTS: "$sampleSpeech"');
                      },
                      icon: const Icon(Icons.volume_up_outlined, size: 16),
                      label: const Text('Tes Audio TTS'),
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

  Widget _buildDailySummaryCard(
    QueueState queueState,
    Counter counter,
    DateTime nowUtc,
  ) {
    final totalServed =
        queueState.doneTickets(counterNumber: counter.number).length;
    final avgMin =
        queueState.averageDurationMinutes(counterNumber: counter.number);
    final avgDuration = Duration(seconds: (avgMin * 60).round());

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
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.bar_chart_rounded,
                    size: 18,
                    color: AppColors.primary,
                  ),
                  SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'RINGKASAN HARIAN LOKET',
                      style: TextStyle(
                        fontFamily: AppTextStyles.sansFont,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        color: AppColors.navy,
                      ),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _isExporting
                        ? null
                        : () => _exportCounterCsv(queueState, counter),
                    icon: const Icon(Icons.description_outlined, size: 15),
                    label: const Text('CSV'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: _isExporting
                        ? null
                        : () => _exportCounterPdf(queueState, counter, nowUtc),
                    icon: const Icon(Icons.download_rounded, size: 15),
                    label: const Text('Ekspor Laporan'),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'TOTAL DILAYANI HARI INI',
                      style: TextStyle(
                        fontFamily: AppTextStyles.sansFont,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            '$totalServed',
                            style:
                                AppTextStyles.monoMedium.copyWith(fontSize: 28),
                          ),
                          const SizedBox(width: 6),
                          const Text('Pasien', style: AppTextStyles.body),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 1,
                height: 46,
                margin: const EdgeInsets.symmetric(horizontal: 14),
                color: AppColors.divider,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'RATA-RATA DURASI',
                      style: TextStyle(
                        fontFamily: AppTextStyles.sansFont,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            WibTime.formatDurationMmSs(avgDuration),
                            style:
                                AppTextStyles.monoMedium.copyWith(fontSize: 28),
                          ),
                          const SizedBox(width: 6),
                          const Text('mnt', style: AppTextStyles.body),
                        ],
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

  Widget _buildQueueListsCard(
    AppQueueState appState,
    QueueState queueState,
    Counter counter,
  ) {
    final waitingList =
        queueState.waitingTicketsForService(counter.serviceCode);
    final skippedList =
        queueState.skippedTicketsForService(counter.serviceCode);
    final activeList = _activeQueueTab == 0 ? waitingList : skippedList;
    final notifier = ref.read(queueProvider.notifier);

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // Header Tab: Daftar Tunggu | Dilewati
          Row(
            children: [
              _QueueTabHeader(
                icon: Icons.format_list_numbered_rounded,
                label: 'Daftar Tunggu',
                count: waitingList.length,
                countBg: AppColors.mint,
                countText: AppColors.mintText,
                selected: _activeQueueTab == 0,
                onTap: () => setState(() => _activeQueueTab = 0),
              ),
              _QueueTabHeader(
                icon: Icons.history_toggle_off_rounded,
                label: 'Dilewati',
                count: skippedList.length,
                countBg: AppColors.peach,
                countText: AppColors.brown,
                selected: _activeQueueTab == 1,
                onTap: () => setState(() => _activeQueueTab = 1),
              ),
            ],
          ),
          // Header Tabel
          Container(
            color: AppColors.surfaceMuted,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                const Expanded(
                  flex: 3,
                  child: Text('NO. TIKET', style: AppTextStyles.label),
                ),
                const Expanded(
                  flex: 2,
                  child: Text('AMBIL', style: AppTextStyles.label),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    _activeQueueTab == 0 ? 'ESTIMASI' : 'STATUS',
                    style: AppTextStyles.label,
                  ),
                ),
                const SizedBox(
                  width: 82,
                  child: Text(
                    'AKSI',
                    textAlign: TextAlign.right,
                    style: AppTextStyles.label,
                  ),
                ),
              ],
            ),
          ),
          if (activeList.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                _activeQueueTab == 0
                    ? 'Tidak ada pasien menunggu pada layanan ${counter.serviceCode}.'
                    : 'Tidak ada pasien yang dilewati.',
                textAlign: TextAlign.center,
                style: AppTextStyles.body,
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: activeList.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, idx) {
                final ticket = activeList[idx];
                final estMin = queueState.estimatedWaitMinutes(
                  counter.serviceCode,
                  idx + 1,
                );
                final isFirstWaiting = _activeQueueTab == 0 && idx == 0;

                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ticket.displayNumber,
                              style: AppTextStyles.monoMedium
                                  .copyWith(fontSize: 15.5),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              ticket.category.label,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: AppTextStyles.sansFont,
                                fontSize: 12,
                                fontWeight: ticket.category.isPriority
                                    ? FontWeight.w700
                                    : FontWeight.w400,
                                color: ticket.category.isPriority
                                    ? AppColors.brown
                                    : AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          WibTime.formatHm(ticket.createdAt),
                          style: AppTextStyles.monoSmall.copyWith(
                            fontWeight: FontWeight.w400,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _activeQueueTab == 0
                                  ? AppColors.surfaceTint
                                  : AppColors.peach,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              _activeQueueTab == 0 ? '~$estMin mnt' : 'Dilewati',
                              style: TextStyle(
                                fontFamily: AppTextStyles.monoFont,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: _activeQueueTab == 0
                                    ? AppColors.navy
                                    : AppColors.brown,
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 82,
                        child: isFirstWaiting
                            ? ElevatedButton(
                                onPressed: appState.isCommandBusy
                                    ? null
                                    : () => _runCounterAction(
                                          () => notifier.callSpecific(ticket.id),
                                        ),
                                style: ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                ),
                                child: const Text('Panggil'),
                              )
                            : OutlinedButton(
                                onPressed: appState.isCommandBusy
                                    ? null
                                    : () => _runCounterAction(
                                          () => notifier.callSpecific(ticket.id),
                                        ),
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: AppColors.primarySoft,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                ),
                                child: const Text('Panggil'),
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

class _QueueTabHeader extends StatelessWidget {
  final IconData icon;
  final String label;
  final int count;
  final Color countBg;
  final Color countText;
  final bool selected;
  final VoidCallback onTap;

  const _QueueTabHeader({
    required this.icon,
    required this.label,
    required this.count,
    required this.countBg,
    required this.countText,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected ? AppColors.primary : AppColors.border,
                width: selected ? 2.5 : 1,
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? AppColors.primary : AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTextStyles.sansFont,
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? AppColors.primary : AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: countBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontFamily: AppTextStyles.monoFont,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: countText,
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
