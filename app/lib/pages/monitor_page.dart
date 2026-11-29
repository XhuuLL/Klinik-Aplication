import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared/shared.dart';

import '../providers/queue_provider.dart';
import '../providers/sound_provider.dart';
import '../services/sound_service.dart';
import '../services/ws_client.dart';
import '../theme/app_theme.dart';
import '../widgets/announcement_footer.dart';
import '../widgets/app_headers.dart';
import '../widgets/state_feedback.dart';
import '../widgets/status_badge.dart';

/// Layar Monitor Antrean TV (`/#/monitor`).
/// Widescreen (>= 1000 px) mengikuti `tv-widescreen.png`, selain itu mengikuti `tv-mobile.png`.
class MonitorPage extends ConsumerStatefulWidget {
  const MonitorPage({super.key});

  @override
  ConsumerState<MonitorPage> createState() => _MonitorPageState();
}

class _MonitorPageState extends ConsumerState<MonitorPage> {
  StreamSubscription<CallAnnouncement>? _announceSub;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      final notifier = ref.read(queueProvider.notifier);
      notifier.setRole(ClientRole.monitor);
      _announceSub = notifier.announcements.listen((event) {
        if (!mounted) return;
        ref.read(soundSettingsProvider.notifier).announceCall(
              callId: event.callId,
              ticketDisplayNumber: event.ticketDisplayNumber,
              counterNumber: event.counterNumber,
            );
      });
    });
  }

  @override
  void dispose() {
    _announceSub?.cancel();
    super.dispose();
  }

  /// Cari tiket aktif yang paling baru dipanggil untuk ditampilkan di panel utama.
  (Ticket?, Counter?, Service?) _findHeroCall(QueueState state) {
    Ticket? latestTicket;
    Counter? latestCounter;

    for (final counter in state.config.counters) {
      final active = state.activeTicketForCounter(counter.number);
      if (active == null) continue;
      if (latestTicket == null) {
        latestTicket = active;
        latestCounter = counter;
      } else {
        final activeTime = active.calledAt ?? active.createdAt;
        final latestTime = latestTicket.calledAt ?? latestTicket.createdAt;
        if (activeTime.isAfter(latestTime)) {
          latestTicket = active;
          latestCounter = counter;
        }
      }
    }

    if (latestTicket == null || latestCounter == null) {
      return (null, null, null);
    }
    return (
      latestTicket,
      latestCounter,
      state.config.serviceByCode(latestCounter.serviceCode),
    );
  }

  /// Cari tiket yang ditampilkan pada kartu status loket.
  (Ticket?, QueueBadgeKind) _counterDisplayTicket(
    QueueState state,
    Counter counter,
    DateTime nowUtc,
  ) {
    final active = state.activeTicketForCounter(counter.number);
    if (active != null) {
      final calledAt = active.calledAt ?? active.createdAt;
      final isNewlyCalled = nowUtc.difference(calledAt).inSeconds < 30;
      return (
        active,
        isNewlyCalled ? QueueBadgeKind.newlyCalled : QueueBadgeKind.serving,
      );
    }

    // Jika loket tidak punya tiket aktif, cek tiket terakhir yang pernah ditangani loket ini
    // (misalnya tiket yang baru saja dilewati seperti C-005 pada desain).
    Ticket? latestForCounter;
    for (final ticket in state.tickets) {
      if (ticket.counterNumber != counter.number) continue;
      if (latestForCounter == null) {
        latestForCounter = ticket;
      } else {
        final tTime = ticket.calledAt ?? ticket.createdAt;
        final prevTime = latestForCounter.calledAt ?? latestForCounter.createdAt;
        if (tTime.isAfter(prevTime)) {
          latestForCounter = ticket;
        }
      }
    }

    if (latestForCounter != null &&
        latestForCounter.status == TicketStatus.skipped) {
      return (latestForCounter, QueueBadgeKind.skipped);
    }
    if (latestForCounter != null &&
        latestForCounter.status == TicketStatus.done) {
      return (latestForCounter, QueueBadgeKind.done);
    }
    return (null, QueueBadgeKind.waiting);
  }

  void _handleTestSound(String speechText) {
    final notifier = ref.read(soundSettingsProvider.notifier);
    final mode = ref.read(soundSettingsProvider).callSoundMode;
    notifier.playTestSound(speechText);
    if (!mounted) return;
    final prefix = mode == CallSoundMode.wiwokDetok
        ? 'Memutar uji Wiwok Detok & TTS'
        : 'Memutar uji bel & TTS';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('$prefix: "$speechText"'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppColors.primary,
        ),
      );
  }

  Future<void> _showSoundSettingsDialog() async {
    Future.microtask(() {
      if (mounted) {
        ref.read(soundSettingsProvider.notifier).refreshVoices();
      }
    });

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Consumer(
          builder: (context, ref, _) {
            final sound = ref.watch(soundSettingsProvider);
            final notifier = ref.read(soundSettingsProvider.notifier);
            final voices = sound.availableVoices;
            final currentVoice = voices.any((v) => v.id == sound.preferredVoice)
                ? sound.preferredVoice
                : voices.first.id;

            return AlertDialog(
              title: const Text('Setelan Suara Panggilan'),
              content: SizedBox(
                width: 380,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Status Audio Browser',
                              style: AppTextStyles.label,
                            ),
                          ),
                          Switch(
                            value: sound.audioUnlocked,
                            activeTrackColor: AppColors.primary,
                            onChanged: (_) => notifier.toggleAudio(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Volume: ${(sound.volume * 100).round()}%',
                        style: AppTextStyles.label,
                      ),
                      Slider(
                        value: sound.volume,
                        min: 0.0,
                        max: 1.0,
                        activeColor: AppColors.primary,
                        onChanged: notifier.setVolume,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Kecepatan Bicara: ${sound.speechRate.toStringAsFixed(2)}',
                        style: AppTextStyles.label,
                      ),
                      Slider(
                        value: sound.speechRate,
                        min: 0.25,
                        max: 1.0,
                        activeColor: AppColors.primary,
                        onChanged: notifier.setSpeechRate,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Bahasa / Suara TTS',
                        style: AppTextStyles.label,
                      ),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<String>(
                        initialValue: currentVoice,
                        isExpanded: true,
                        items: voices
                            .map(
                              (voice) => DropdownMenuItem<String>(
                                value: voice.id,
                                child: Text(
                                  voice.displayLabel,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) notifier.setPreferredVoice(val);
                        },
                      ),
                      const SizedBox(height: 14),
                      const Text('Bunyi Panggilan', style: AppTextStyles.label),
                      const SizedBox(height: 6),
                      for (final mode in CallSoundMode.values) ...[
                        _CallSoundOptionTile(
                          mode: mode,
                          selected: sound.callSoundMode == mode,
                          onTap: () => notifier.setCallSoundMode(mode),
                        ),
                        if (mode != CallSoundMode.values.last)
                          const SizedBox(height: 8),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                ElevatedButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Tutup'),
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
    final sound = ref.watch(soundSettingsProvider);
    final clockAsync = ref.watch(serverClockTickProvider);
    final nowUtc = clockAsync.valueOrNull ?? appState.currentServerUtc;
    final queueState = appState.queueState;
    final isWidescreen = MediaQuery.sizeOf(context).width >= 1000;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            if (isWidescreen)
              ClinicWidescreenHeader(
                clinicName: queueState?.config.clinicName ??
                    'Klinik Paquito Subianto',
                clinicSubtitle: queueState?.config.clinicSubtitle ??
                    'Fasilitas Tingkat Pertama',
              )
            else
              const MobileModeTopHeader(activeTab: MobileTopTab.monitor),
            const DisconnectedBanner(),
            Expanded(
              child: queueState == null
                  ? const LoadingStateView()
                  : isWidescreen
                      ? _buildWidescreenBody(queueState, nowUtc, sound)
                      : _buildMobileBody(queueState, nowUtc, sound),
            ),
            AnnouncementFooter(
              text: queueState?.config.announcement ?? '',
            ),
          ],
        ),
      ),
      bottomNavigationBar:
          isWidescreen ? null : const MobileBottomNav(currentIndex: 0),
    );
  }

  Widget _buildWidescreenBody(
    QueueState state,
    DateTime nowUtc,
    SoundSettings sound,
  ) {
    final (heroTicket, heroCounter, heroService) = _findHeroCall(state);
    final speechText = heroTicket != null && heroCounter != null
        ? TtsText.buildAnnouncement(
            heroTicket.displayNumber,
            heroCounter.number,
          )
        : TtsText.buildAnnouncement('A-001', 1);

    final priorityLabel = heroTicket == null
        ? 'MENUNGGU PANGGILAN'
        : heroTicket.category.isPriority
            ? 'PRIORITAS UTAMA'
            : heroTicket.category == PatientCategory.bpjs
                ? 'LAYANAN BPJS'
                : 'ANTREAN REGULER';

    return LayoutBuilder(
      builder: (context, constraints) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Kolom Kiri: Kartu Panggilan Aktif (~64%)
              Expanded(
                flex: 18,
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      // Header hijau tua
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 14,
                        ),
                        color: AppColors.primary,
                        child: Row(
                          children: [
                            const Icon(
                              Icons.campaign_outlined,
                              color: Colors.white,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            const Text(
                              'PANGGILAN ANTREAN AKTIF',
                              style: TextStyle(
                                fontFamily: AppTextStyles.sansFont,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: Colors.white,
                              ),
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.28),
                                ),
                              ),
                              child: Text(
                                priorityLabel,
                                style: const TextStyle(
                                  fontFamily: AppTextStyles.sansFont,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.8,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Area tengah nomor antrean besar
                      Expanded(
                        child: Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 16,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text(
                                  'NOMOR ANTREAN SEDANG DIPANGGIL',
                                  style: TextStyle(
                                    fontFamily: AppTextStyles.sansFont,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.0,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Container(
                                  constraints:
                                      const BoxConstraints(minWidth: 280),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 42,
                                    vertical: 18,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceMuted,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: AppColors.border),
                                  ),
                                  child: Text(
                                    heroTicket?.displayNumber ?? '---',
                                    textAlign: TextAlign.center,
                                    style: AppTextStyles.displayHero.copyWith(
                                      fontSize: constraints.maxHeight < 620
                                          ? 60
                                          : 76,
                                      color: heroTicket == null
                                          ? AppColors.textMuted
                                          : AppColors.primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 18),
                                if (heroTicket != null && heroCounter != null) ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 18,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.surfaceTint,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.medical_services_outlined,
                                          size: 18,
                                          color: AppColors.primary,
                                        ),
                                        const SizedBox(width: 8),
                                        Flexible(
                                          child: Text.rich(
                                            TextSpan(
                                              children: [
                                                TextSpan(
                                                  text: heroService?.name ??
                                                      heroCounter.name,
                                                  style: const TextStyle(
                                                    fontFamily:
                                                        AppTextStyles.sansFont,
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.w700,
                                                    color: AppColors.navy,
                                                  ),
                                                ),
                                                TextSpan(
                                                  text:
                                                      ' (${heroCounter.officer})',
                                                  style: const TextStyle(
                                                    fontFamily:
                                                        AppTextStyles.sansFont,
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w400,
                                                    color: AppColors.textSecondary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 30,
                                      vertical: 13,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.primary,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.redo_rounded,
                                          color: Colors.white,
                                          size: 20,
                                        ),
                                        const SizedBox(width: 10),
                                        Text(
                                          'MENUJU LOKET ${heroCounter.number}',
                                          style: const TextStyle(
                                            fontFamily: AppTextStyles.sansFont,
                                            fontSize: 19,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.6,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ] else
                                  const Text(
                                    'Belum ada panggilan antrean aktif saat ini.',
                                    style: AppTextStyles.body,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      // Panel TTS di bagian bawah kartu kiri
                      Container(
                        margin: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceMuted,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: sound.audioUnlocked
                                        ? AppColors.activeBadgeBg
                                        : AppColors.peach,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.circle,
                                        size: 8,
                                        color: sound.audioUnlocked
                                            ? AppColors.primary
                                            : AppColors.brown,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        sound.audioUnlocked
                                            ? 'TTS Aktif (Bahasa Indonesia - ID)'
                                            : 'Suara Belum Diaktifkan (Klik Aktifkan)',
                                        style: TextStyle(
                                          fontFamily: AppTextStyles.sansFont,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: sound.audioUnlocked
                                              ? AppColors.primary
                                              : AppColors.brown,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Text(
                                  'Loudspeaker Stereo (Ruang Tunggu)',
                                  style: TextStyle(
                                    fontFamily: AppTextStyles.monoFont,
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              children: [
                                if (!sound.audioUnlocked)
                                  ElevatedButton.icon(
                                    onPressed: () {
                                      ref
                                          .read(soundSettingsProvider.notifier)
                                          .activateAudio();
                                    },
                                    icon: const Icon(
                                      Icons.volume_up_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('Aktifkan Suara'),
                                    style: ElevatedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 10,
                                      ),
                                    ),
                                  ),
                                OutlinedButton.icon(
                                  onPressed: _showSoundSettingsDialog,
                                  icon: const Icon(Icons.tune_rounded, size: 16),
                                  label: const Text('Setelan Suara'),
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: AppColors.surface,
                                    foregroundColor: AppColors.navy,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                  ),
                                ),
                                ElevatedButton.icon(
                                  onPressed: () => _handleTestSound(speechText),
                                  icon: const Icon(
                                    Icons.volume_up_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('Uji Suara'),
                                  style: ElevatedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 10,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.record_voice_over_outlined,
                                    size: 15,
                                    color: AppColors.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  const Text(
                                    'TEKS UCAPAN TTS: ',
                                    style: TextStyle(
                                      fontFamily: AppTextStyles.sansFont,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      '"$speechText"',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: AppTextStyles.sansFont,
                                        fontSize: 12.5,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    sound.audioUnlocked
                                        ? 'SUARA OTOMATIS SIAP'
                                        : 'KLIK AKTIFKAN SUARA',
                                    style: TextStyle(
                                      fontFamily: AppTextStyles.sansFont,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: sound.audioUnlocked
                                          ? AppColors.primary
                                          : AppColors.brown,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 20),
              // Kolom Kanan: Status Loket Lain (~36%)
              Expanded(
                flex: 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.grid_view_rounded,
                          size: 18,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Status Loket Lain',
                            style: AppTextStyles.sectionTitle,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceTint,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${state.config.counters.length} Loket Buka',
                            style: const TextStyle(
                              fontFamily: AppTextStyles.sansFont,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.navy,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: ListView.separated(
                        itemCount: state.config.counters.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, idx) {
                          final counter = state.config.counters[idx];
                          final (ticket, badgeKind) = _counterDisplayTicket(
                            state,
                            counter,
                            nowUtc,
                          );
                          final isHighlighted =
                              heroCounter?.number == counter.number &&
                                  ticket != null &&
                                  ticket.status == TicketStatus.called;

                          return _CounterStatusCard(
                            counter: counter,
                            ticket: ticket,
                            badgeKind: badgeKind,
                            highlighted: isHighlighted,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMobileBody(
    QueueState state,
    DateTime nowUtc,
    SoundSettings sound,
  ) {
    final (heroTicket, heroCounter, heroService) = _findHeroCall(state);
    final speechText = heroTicket != null && heroCounter != null
        ? TtsText.buildAnnouncement(
            heroTicket.displayNumber,
            heroCounter.number,
          )
        : TtsText.buildAnnouncement('A-001', 1);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Banner Klinik Mobile
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceTint,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.add, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        state.config.clinicSubtitle.toUpperCase(),
                        style: AppTextStyles.eyebrow,
                      ),
                      Text(
                        state.config.clinicName,
                        style: AppTextStyles.cardTitle.copyWith(fontSize: 14),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(
                Icons.access_time_rounded,
                size: 16,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Zona Waktu Barat (WIB)',
                  style: AppTextStyles.label,
                ),
              ),
              Text(
                '${WibTime.formatHms(nowUtc)} WIB',
                style: AppTextStyles.monoSmall.copyWith(fontSize: 14),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Kartu Panggilan Aktif Mobile
          Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  color: AppColors.primary,
                  child: Row(
                    children: [
                      const Icon(
                        Icons.campaign_outlined,
                        color: Colors.white,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'PANGGILAN ANTREAN AKTIF',
                          style: TextStyle(
                            fontFamily: AppTextStyles.sansFont,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      if (heroTicket != null && heroTicket.category.isPriority)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.3),
                            ),
                          ),
                          child: const Text(
                            'PRIORITAS',
                            style: TextStyle(
                              fontFamily: AppTextStyles.sansFont,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const Text(
                        'NOMOR ANTREAN SEDANG DIPANGGIL',
                        style: TextStyle(
                          fontFamily: AppTextStyles.sansFont,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceMuted,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          heroTicket?.displayNumber ?? '---',
                          textAlign: TextAlign.center,
                          style: AppTextStyles.displayLarge.copyWith(
                            color: heroTicket == null
                                ? AppColors.textMuted
                                : AppColors.navy,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (heroTicket != null && heroCounter != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceTint,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.medical_services_outlined,
                                size: 15,
                                color: AppColors.primary,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  heroService?.name ?? heroCounter.name,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.label.copyWith(
                                    color: AppColors.navy,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.redo_rounded,
                                  color: Colors.white,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'MENUJU LOKET ${heroCounter.number}',
                                  style: const TextStyle(
                                    fontFamily: AppTextStyles.sansFont,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ] else
                        const Text(
                          'Belum ada antrean yang dipanggil.',
                          style: AppTextStyles.body,
                        ),
                      const SizedBox(height: 14),
                      // Bar kontrol audio ruang tunggu (mobile)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceMuted,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.circle,
                                  size: 9,
                                  color: sound.audioUnlocked
                                      ? AppColors.primary
                                      : AppColors.brown,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    sound.audioUnlocked
                                        ? 'Audio Ruang Tunggu Aktif'
                                        : 'Suara Belum Diaktifkan',
                                    style: AppTextStyles.label.copyWith(
                                      color: AppColors.navy,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  onPressed: _showSoundSettingsDialog,
                                  tooltip: 'Setelan Suara',
                                  icon: const Icon(
                                    Icons.tune_rounded,
                                    size: 18,
                                    color: AppColors.navy,
                                  ),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                if (!sound.audioUnlocked)
                                  ElevatedButton.icon(
                                    onPressed: () {
                                      ref
                                          .read(soundSettingsProvider.notifier)
                                          .activateAudio();
                                    },
                                    icon: const Icon(
                                      Icons.volume_up_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('Aktifkan Suara'),
                                    style: ElevatedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                    ),
                                  ),
                                OutlinedButton.icon(
                                  onPressed: () => _handleTestSound(speechText),
                                  icon: const Icon(
                                    Icons.volume_up_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('Uji Suara'),
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: AppColors.surface,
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
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              const Icon(
                Icons.grid_view_rounded,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Status Panggilan Loket Lain',
                  style: AppTextStyles.sectionTitle,
                ),
              ),
              Text(
                '${state.config.counters.length} Loket Buka',
                style: AppTextStyles.label,
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final counter in state.config.counters) ...[
            Builder(
              builder: (context) {
                final (ticket, badgeKind) = _counterDisplayTicket(
                  state,
                  counter,
                  nowUtc,
                );
                final isHighlighted = heroCounter?.number == counter.number &&
                    ticket != null &&
                    ticket.status == TicketStatus.called;
                return _CounterStatusCard(
                  counter: counter,
                  ticket: ticket,
                  badgeKind: badgeKind,
                  highlighted: isHighlighted,
                );
              },
            ),
            const SizedBox(height: 10),
          ],
          // Kartu Info QR Monitor Ponsel
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.qr_code_2_rounded,
                    color: AppColors.primary,
                    size: 30,
                  ),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Cek Tiket di Ponsel Anda',
                        style: AppTextStyles.cardTitle,
                      ),
                      SizedBox(height: 3),
                      Text(
                        'Scan QR code pada kertas cetak antrean untuk memantau sisa giliran langsung dari ruang tunggu.',
                        style: AppTextStyles.body,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CounterStatusCard extends StatelessWidget {
  final Counter counter;
  final Ticket? ticket;
  final QueueBadgeKind badgeKind;
  final bool highlighted;

  const _CounterStatusCard({
    required this.counter,
    required this.ticket,
    required this.badgeKind,
    required this.highlighted,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: highlighted ? AppColors.primaryBorder : AppColors.border,
          width: highlighted ? 1.6 : 1,
        ),
        boxShadow: highlighted
            ? [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.08),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: Row(
        children: [
          // Badge LOKET 01..04
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: highlighted ? AppColors.primary : AppColors.surfaceTint,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'LOKET',
                  style: TextStyle(
                    fontFamily: AppTextStyles.sansFont,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                    color:
                        highlighted ? Colors.white70 : AppColors.textSecondary,
                  ),
                ),
                Text(
                  counter.number.toString().padLeft(2, '0'),
                  style: TextStyle(
                    fontFamily: AppTextStyles.monoFont,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: highlighted ? Colors.white : AppColors.primary,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // Nama loket dan petugas
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        counter.name,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.cardTitle.copyWith(fontSize: 14.5),
                      ),
                    ),
                    if (highlighted) ...[
                      const SizedBox(width: 6),
                      const Icon(
                        Icons.circle,
                        size: 7,
                        color: AppColors.primary,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  counter.officer,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body.copyWith(fontSize: 12.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          // Nomor tiket + badge status
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 165),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  ticket?.displayNumber ?? '-',
                  style: AppTextStyles.counterNumber.copyWith(
                    fontSize: 28,
                    color: ticket == null
                        ? AppColors.textMuted
                        : highlighted
                            ? AppColors.primary
                            : AppColors.navy,
                  ),
                ),
                const SizedBox(height: 4),
                QueueStatusBadge(
                  kind: ticket == null ? QueueBadgeKind.waiting : badgeKind,
                  labelOverride: ticket == null ? 'Siap Melayani' : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CallSoundOptionTile extends StatelessWidget {
  final CallSoundMode mode;
  final bool selected;
  final VoidCallback onTap;

  const _CallSoundOptionTile({
    required this.mode,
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
              size: 19,
              color: selected ? AppColors.primary : AppColors.textSecondary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mode.label,
                    style: AppTextStyles.cardTitle.copyWith(fontSize: 13.5),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    mode.description,
                    style: TextStyle(
                      fontFamily: AppTextStyles.sansFont,
                      fontSize: 11.5,
                      color: selected
                          ? AppColors.primary
                          : AppColors.textSecondary,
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
