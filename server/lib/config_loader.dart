import 'dart:convert';
import 'dart:io';

import 'package:shared/shared.dart';

/// Memuat dan memvalidasi konfigurasi dari `config.json`.
class ConfigLoader {
  static AppConfig loadFromFile(String path) {
    final file = File(path);
    if (!file.existsSync()) {
      throw StateError('File konfigurasi tidak ditemukan: $path');
    }

    final raw = file.readAsStringSync();
    final json = jsonDecode(raw);
    if (json is! Map<String, dynamic>) {
      throw const FormatException('Format config.json harus berupa objek JSON.');
    }

    final config = AppConfig.fromJson(json);
    validate(config);
    return config;
  }

  static void validate(AppConfig config) {
    if (config.clinicName.trim().isEmpty) {
      throw ArgumentError('clinicName tidak boleh kosong.');
    }
    if (config.pin.trim().isEmpty) {
      throw ArgumentError('pin tidak boleh kosong.');
    }
    if (config.services.isEmpty) {
      throw ArgumentError('Daftar services tidak boleh kosong.');
    }
    if (config.counters.isEmpty) {
      throw ArgumentError('Daftar counters tidak boleh kosong.');
    }

    final serviceCodes = config.services.map((s) => s.code).toSet();
    for (final counter in config.counters) {
      if (!serviceCodes.contains(counter.serviceCode)) {
        throw ArgumentError(
          'Loket ${counter.number} merujuk kode layanan tidak dikenal: ${counter.serviceCode}',
        );
      }
    }
  }
}
