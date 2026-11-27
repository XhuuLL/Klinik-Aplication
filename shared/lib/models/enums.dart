/// Status tiket antrean.
enum TicketStatus {
  waiting,
  called,
  done,
  skipped;

  /// Label tampilan bahasa Indonesia.
  String get label => switch (this) {
        waiting => 'Menunggu',
        called => 'Dipanggil',
        done => 'Selesai',
        skipped => 'Dilewati',
      };
}

/// Kategori pasien.
enum PatientCategory {
  umum,
  bpjs,
  lansia;

  /// Label tampilan bahasa Indonesia.
  String get label => switch (this) {
        umum => 'Umum',
        bpjs => 'BPJS',
        lansia => 'Lansia/Disabilitas',
      };

  /// Apakah kategori ini mendapat prioritas.
  bool get isPriority => this == lansia;
}

/// Role koneksi WebSocket.
enum ClientRole {
  monitor,
  kiosk,
  counter,
  ticket,
  history;
}
