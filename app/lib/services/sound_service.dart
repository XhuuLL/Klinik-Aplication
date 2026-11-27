import 'dart:async';
import 'dart:collection';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared/shared.dart';

/// Pilihan suara TTS yang tersedia.
class TtsVoiceOption {
  final String id;
  final String name;
  final String locale;
  final String displayLabel;

  const TtsVoiceOption({
    required this.id,
    required this.name,
    required this.locale,
    required this.displayLabel,
  });

  static const TtsVoiceOption defaultIndonesian = TtsVoiceOption(
    id: 'id-ID',
    name: '',
    locale: 'id-ID',
    displayLabel: 'Bahasa Indonesia (Bawaan id-ID)',
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TtsVoiceOption && other.id == id && other.locale == locale;

  @override
  int get hashCode => Object.hash(id, locale);
}

/// Kontrak backend pemutar bel & Text-to-Speech agar mudah diuji dan terisolasi.
abstract class SoundBackend {
  Future<void> unlock();
  Future<void> playBell({required double volume});
  Future<void> speak({
    required String text,
    required double volume,
    required double speechRate,
    required String voiceId,
  });
  Future<List<TtsVoiceOption>> listVoices();
  Future<void> stop();
  Future<void> dispose();
}

/// Implementasi nyata berbasis `audioplayers` dan `flutter_tts`.
class PlatformSoundBackend implements SoundBackend {
  static const String bellAssetPath = 'sounds/bell.wav';

  AudioPlayer? _player;
  FlutterTts? _tts;
  bool _ttsInitialized = false;
  bool _disposed = false;

  Future<void> _ensureTts() async {
    if (_ttsInitialized || _disposed) return;
    _ttsInitialized = true;
    try {
      final tts = FlutterTts();
      _tts = tts;
      await tts.awaitSpeakCompletion(true);
      await tts.setLanguage('id-ID');
      await tts.setPitch(1.0);
    } on MissingPluginException {
      _tts = null;
    } catch (_) {
      // Abaikan kegagalan inisialisasi awal agar UI tetap responsif.
    }
  }

  AudioPlayer? _ensurePlayer() {
    if (_disposed) return null;
    return _player ??= AudioPlayer();
  }

  @override
  Future<void> unlock() async {
    try {
      final player = _ensurePlayer();
      if (player != null) {
        await player.setVolume(0.01);
        await player.play(AssetSource(bellAssetPath));
        await Future<void>.delayed(const Duration(milliseconds: 60));
        await player.stop();
      }
    } catch (_) {}
    await _ensureTts();
  }

  @override
  Future<void> playBell({required double volume}) async {
    if (_disposed || volume <= 0) return;
    try {
      final player = _ensurePlayer();
      if (player == null) return;
      await player.stop();
      await player.setVolume(volume.clamp(0.0, 1.0));
      final done = player.onPlayerComplete.first;
      await player.play(AssetSource(bellAssetPath));
      await done.timeout(
        const Duration(seconds: 3),
        onTimeout: () {},
      );
    } on MissingPluginException {
      // Aman di lingkungan headless/test tanpa plugin audio.
    } catch (_) {
      // Jangan sampai autoplay block menghentikan panggilan TTS berikutnya.
    }
  }

  @override
  Future<void> speak({
    required String text,
    required double volume,
    required double speechRate,
    required String voiceId,
  }) async {
    if (_disposed || text.trim().isEmpty || volume <= 0) return;
    await _ensureTts();
    final tts = _tts;
    if (tts == null) return;

    try {
      await tts.stop();
      await tts.setVolume(volume.clamp(0.0, 1.0));
      await tts.setSpeechRate(speechRate.clamp(0.2, 1.0));

      final sepIndex = voiceId.indexOf('::');
      if (sepIndex > 0) {
        final name = voiceId.substring(0, sepIndex);
        final locale = voiceId.substring(sepIndex + 2);
        await tts.setLanguage(locale.isEmpty ? 'id-ID' : locale);
        await tts.setVoice({'name': name, 'locale': locale});
      } else {
        await tts.setLanguage(voiceId.isEmpty ? 'id-ID' : voiceId);
      }

      await tts.speak(text).timeout(
            const Duration(seconds: 10),
            onTimeout: () => null,
          );
    } on MissingPluginException {
      // Abaikan pada unit/widget test.
    } catch (_) {
      // Pastikan error browser speech synthesis tidak memblokir antrean audio.
    }
  }

  @override
  Future<List<TtsVoiceOption>> listVoices() async {
    await _ensureTts();
    final tts = _tts;
    if (tts == null) return const [TtsVoiceOption.defaultIndonesian];

    try {
      final raw = await tts.getVoices;
      if (raw is! List) return const [TtsVoiceOption.defaultIndonesian];

      final options = <TtsVoiceOption>[TtsVoiceOption.defaultIndonesian];
      final seenIds = <String>{TtsVoiceOption.defaultIndonesian.id};

      for (final item in raw) {
        if (item is Map) {
          final name = (item['name'] ?? '').toString().trim();
          final locale = (item['locale'] ?? '').toString().trim();
          if (name.isEmpty) continue;
          final lowerLocale = locale.toLowerCase();
          final lowerName = name.toLowerCase();
          if (lowerLocale.startsWith('id') ||
              lowerName.contains('indonesia') ||
              lowerLocale == 'in-id') {
            final id = '$name::$locale';
            if (seenIds.add(id)) {
              options.add(
                TtsVoiceOption(
                  id: id,
                  name: name,
                  locale: locale.isEmpty ? 'id-ID' : locale,
                  displayLabel: '$name ($locale)',
                ),
              );
            }
          }
        }
      }
      return options;
    } on MissingPluginException {
      return const [TtsVoiceOption.defaultIndonesian];
    } catch (_) {
      return const [TtsVoiceOption.defaultIndonesian];
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _player?.stop();
    } catch (_) {}
    try {
      await _tts?.stop();
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await stop();
    try {
      await _player?.dispose();
    } catch (_) {}
    _player = null;
    _tts = null;
  }
}

class _QueuedAudioItem {
  final String text;
  final double volume;
  final double speechRate;
  final String voiceId;

  const _QueuedAudioItem({
    required this.text,
    required this.volume,
    required this.speechRate,
    required this.voiceId,
  });
}

/// Koordinator antrean pemutaran bel + TTS agar panggilan berurutan (FIFO) dan tidak bertumpuk.
class SoundService {
  static const int maxSeenCallIds = 250;

  final SoundBackend _backend;
  final Duration gapBetweenAnnouncements;
  final Queue<_QueuedAudioItem> _queue = Queue<_QueuedAudioItem>();
  final LinkedHashSet<String> _seenCallIds = LinkedHashSet<String>();

  bool _isProcessing = false;
  bool _disposed = false;
  Future<void>? _idleFuture;

  SoundService({
    SoundBackend? backend,
    this.gapBetweenAnnouncements = const Duration(milliseconds: 200),
  }) : _backend = backend ?? PlatformSoundBackend();

  @visibleForTesting
  int get pendingCount => _queue.length;

  @visibleForTesting
  bool get isPlaying => _isProcessing;

  Future<void> unlockAudio() => _backend.unlock();

  Future<List<TtsVoiceOption>> loadIndonesianVoices() => _backend.listVoices();

  /// Masukkan panggilan real-time ke antrean FIFO.
  /// Panggilan dengan [callId] yang sudah pernah diputar tidak akan diulang.
  Future<void> enqueueAnnouncement({
    required String callId,
    required String displayNumber,
    required int counterNumber,
    required double volume,
    required double speechRate,
    required String voiceId,
  }) async {
    if (_disposed) return;
    if (callId.isNotEmpty) {
      if (_seenCallIds.contains(callId)) return;
      _seenCallIds.add(callId);
      while (_seenCallIds.length > maxSeenCallIds) {
        _seenCallIds.remove(_seenCallIds.first);
      }
    }

    final speechText = TtsText.buildAnnouncement(displayNumber, counterNumber);
    await _enqueueRaw(
      text: speechText,
      volume: volume,
      speechRate: speechRate,
      voiceId: voiceId,
    );
  }

  /// Putar uji suara bel + teks ucapan secara bergiliran (tanpa deduplikasi callId).
  Future<void> enqueueTestSpeech({
    required String text,
    required double volume,
    required double speechRate,
    required String voiceId,
  }) {
    return _enqueueRaw(
      text: text,
      volume: volume,
      speechRate: speechRate,
      voiceId: voiceId,
    );
  }

  Future<void> _enqueueRaw({
    required String text,
    required double volume,
    required double speechRate,
    required String voiceId,
  }) {
    if (_disposed) return Future.value();
    _queue.add(
      _QueuedAudioItem(
        text: text,
        volume: volume,
        speechRate: speechRate,
        voiceId: voiceId,
      ),
    );
    _idleFuture ??= _drainQueue();
    return _idleFuture!;
  }

  Future<void> _drainQueue() async {
    _isProcessing = true;
    try {
      while (_queue.isNotEmpty && !_disposed) {
        final item = _queue.removeFirst();
        await _backend.playBell(volume: item.volume);
        if (_disposed) break;
        await _backend.speak(
          text: item.text,
          volume: item.volume,
          speechRate: item.speechRate,
          voiceId: item.voiceId,
        );
        if (_queue.isNotEmpty &&
            !_disposed &&
            gapBetweenAnnouncements > Duration.zero) {
          await Future<void>.delayed(gapBetweenAnnouncements);
        }
      }
    } finally {
      _isProcessing = false;
      _idleFuture = null;
    }
  }

  Future<void> stopAll() async {
    _queue.clear();
    await _backend.stop();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _queue.clear();
    await _backend.dispose();
  }
}
