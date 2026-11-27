import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared/shared.dart';

import '../services/sound_service.dart';

/// Pengaturan audio bel dan Text-to-Speech (TTS) untuk layar Monitor & tes petugas.
class SoundSettings {
  final bool audioUnlocked;
  final double volume;
  final double speechRate;
  final String preferredVoice;
  final List<TtsVoiceOption> availableVoices;
  final String? lastTestMessage;

  const SoundSettings({
    this.audioUnlocked = false,
    this.volume = 1.0,
    this.speechRate = kIsWeb ? 0.9 : 0.5,
    this.preferredVoice = 'id-ID',
    this.availableVoices = const [TtsVoiceOption.defaultIndonesian],
    this.lastTestMessage,
  });

  SoundSettings copyWith({
    bool? audioUnlocked,
    double? volume,
    double? speechRate,
    String? preferredVoice,
    List<TtsVoiceOption>? availableVoices,
    String? lastTestMessage,
  }) {
    return SoundSettings(
      audioUnlocked: audioUnlocked ?? this.audioUnlocked,
      volume: volume ?? this.volume,
      speechRate: speechRate ?? this.speechRate,
      preferredVoice: preferredVoice ?? this.preferredVoice,
      availableVoices: availableVoices ?? this.availableVoices,
      lastTestMessage: lastTestMessage ?? this.lastTestMessage,
    );
  }
}

class SoundSettingsNotifier extends StateNotifier<SoundSettings> {
  final SoundService _soundService;

  SoundSettingsNotifier({SoundService? soundService})
      : _soundService = soundService ?? SoundService(),
        super(const SoundSettings());

  Future<void> activateAudio() async {
    state = state.copyWith(audioUnlocked: true);
    await _soundService.unlockAudio();
    await refreshVoices();
  }

  Future<void> toggleAudio() async {
    final next = !state.audioUnlocked;
    state = state.copyWith(audioUnlocked: next);
    if (next) {
      await _soundService.unlockAudio();
      await refreshVoices();
    } else {
      await _soundService.stopAll();
    }
  }

  Future<void> refreshVoices() async {
    final voices = await _soundService.loadIndonesianVoices();
    if (!mounted) return;
    final hasCurrent = voices.any((v) => v.id == state.preferredVoice);
    state = state.copyWith(
      availableVoices: voices,
      preferredVoice: hasCurrent ? state.preferredVoice : voices.first.id,
    );
  }

  void setVolume(double value) {
    state = state.copyWith(volume: value.clamp(0.0, 1.0));
  }

  void setSpeechRate(double value) {
    state = state.copyWith(speechRate: value.clamp(0.2, 1.0));
  }

  void setPreferredVoice(String voice) {
    state = state.copyWith(preferredVoice: voice);
  }

  void setLastTestMessage(String msg) {
    state = state.copyWith(lastTestMessage: msg);
  }

  /// Putar tes suara (bel + TTS `id-ID`) saat pengguna menekan Uji Suara / Tes Audio TTS.
  Future<void> playTestSound(String speechText) async {
    if (!state.audioUnlocked) {
      state = state.copyWith(audioUnlocked: true);
      await _soundService.unlockAudio();
    }
    state = state.copyWith(lastTestMessage: speechText);
    await _soundService.enqueueTestSpeech(
      text: speechText,
      volume: state.volume,
      speechRate: state.speechRate,
      voiceId: state.preferredVoice,
    );
  }

  /// Umumkan panggilan antrean baru di layar Monitor secara berurutan (tidak bertumpuk).
  Future<void> announceCall({
    required String callId,
    required String ticketDisplayNumber,
    required int counterNumber,
  }) async {
    if (!state.audioUnlocked) return;
    final text = TtsText.buildAnnouncement(ticketDisplayNumber, counterNumber);
    state = state.copyWith(lastTestMessage: text);
    await _soundService.enqueueAnnouncement(
      callId: callId,
      displayNumber: ticketDisplayNumber,
      counterNumber: counterNumber,
      volume: state.volume,
      speechRate: state.speechRate,
      voiceId: state.preferredVoice,
    );
  }

  @override
  void dispose() {
    _soundService.dispose();
    super.dispose();
  }
}

final soundSettingsProvider =
    StateNotifierProvider<SoundSettingsNotifier, SoundSettings>((ref) {
  return SoundSettingsNotifier();
});
