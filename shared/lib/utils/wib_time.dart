/// Utilitas waktu zona Waktu Indonesia Barat (WIB / UTC+7).
class WibTime {
  static const Duration wibOffset = Duration(hours: 7);

  static const List<String> _dayNames = [
    'Senin',
    'Selasa',
    'Rabu',
    'Kamis',
    'Jumat',
    'Sabtu',
    'Minggu',
  ];

  static const List<String> _monthNames = [
    'Januari',
    'Februari',
    'Maret',
    'April',
    'Mei',
    'Juni',
    'Juli',
    'Agustus',
    'September',
    'Oktober',
    'November',
    'Desember',
  ];

  /// Konversi DateTime apa pun ke representasi tanggal/jam WIB (UTC+7).
  static DateTime fromDateTime(DateTime dt) {
    return dt.toUtc().add(wibOffset);
  }

  /// Tanggal hari WIB dalam format `YYYY-MM-DD`.
  static String dateKey(DateTime dt) {
    final wib = fromDateTime(dt);
    final y = wib.year.toString().padLeft(4, '0');
    final m = wib.month.toString().padLeft(2, '0');
    final d = wib.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Jam WIB dalam format `HH:mm:ss`.
  static String formatHms(DateTime dt) {
    final wib = fromDateTime(dt);
    final h = wib.hour.toString().padLeft(2, '0');
    final m = wib.minute.toString().padLeft(2, '0');
    final s = wib.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  /// Jam WIB dalam format `HH:mm`.
  static String formatHm(DateTime dt) {
    final wib = fromDateTime(dt);
    final h = wib.hour.toString().padLeft(2, '0');
    final m = wib.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  /// Tanggal Indonesia lengkap, mis. "Senin, 27 November 2026".
  static String formatDateId(DateTime dt) {
    final wib = fromDateTime(dt);
    final dayName = _dayNames[wib.weekday - 1];
    final monthName = _monthNames[wib.month - 1];
    return '$dayName, ${wib.day} $monthName ${wib.year}';
  }

  /// Format durasi `MM:SS` (mis. `04:12`).
  static String formatDurationMmSs(Duration duration) {
    final totalSeconds = duration.inSeconds < 0 ? 0 : duration.inSeconds;
    final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}
