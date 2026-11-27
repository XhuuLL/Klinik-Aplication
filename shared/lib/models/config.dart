import 'service.dart';
import 'counter.dart';

/// Konfigurasi aplikasi SIM-ANTRE.
class AppConfig {
  final String clinicName;
  final String clinicSubtitle;
  final String pin;
  final List<Service> services;
  final List<Counter> counters;
  final String announcement;
  final String operatingHoursStart;
  final String operatingHoursEnd;

  const AppConfig({
    required this.clinicName,
    this.clinicSubtitle = 'Fasilitas Tingkat Pertama',
    required this.pin,
    required this.services,
    required this.counters,
    this.announcement = '',
    this.operatingHoursStart = '08:00',
    this.operatingHoursEnd = '16:00',
  });

  factory AppConfig.fromJson(Map<String, dynamic> json) => AppConfig(
        clinicName: json['clinicName'] as String,
        clinicSubtitle:
            (json['clinicSubtitle'] as String?) ?? 'Fasilitas Tingkat Pertama',
        pin: (json['pin'] as String?) ?? '',
        services: (json['services'] as List)
            .map((s) => Service.fromJson(s as Map<String, dynamic>))
            .toList(),
        counters: (json['counters'] as List)
            .map((c) => Counter.fromJson(c as Map<String, dynamic>))
            .toList(),
        announcement: (json['announcement'] as String?) ?? '',
        operatingHoursStart:
            (json['operatingHoursStart'] as String?) ?? '08:00',
        operatingHoursEnd: (json['operatingHoursEnd'] as String?) ?? '16:00',
      );

  Map<String, dynamic> toJson() => {
        'clinicName': clinicName,
        'clinicSubtitle': clinicSubtitle,
        'pin': pin,
        'services': services.map((s) => s.toJson()).toList(),
        'counters': counters.map((c) => c.toJson()).toList(),
        'announcement': announcement,
        'operatingHoursStart': operatingHoursStart,
        'operatingHoursEnd': operatingHoursEnd,
      };

  /// Versi untuk dikirim ke client (tanpa PIN).
  Map<String, dynamic> toClientJson() => {
        'clinicName': clinicName,
        'clinicSubtitle': clinicSubtitle,
        'services': services.map((s) => s.toJson()).toList(),
        'counters': counters.map((c) => c.toJson()).toList(),
        'announcement': announcement,
        'operatingHoursStart': operatingHoursStart,
        'operatingHoursEnd': operatingHoursEnd,
      };

  /// Dapatkan layanan berdasarkan kode.
  Service? serviceByCode(String code) {
    for (final s in services) {
      if (s.code == code) return s;
    }
    return null;
  }

  /// Dapatkan loket berdasarkan nomor.
  Counter? counterByNumber(int number) {
    for (final c in counters) {
      if (c.number == number) return c;
    }
    return null;
  }

  /// Dapatkan semua loket untuk layanan tertentu.
  List<Counter> countersForService(String serviceCode) {
    return counters.where((c) => c.serviceCode == serviceCode).toList();
  }
}
