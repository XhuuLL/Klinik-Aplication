# SIM-ANTRE: Sistem Antrean Klinik Real-Time

Aplikasi antrean real-time untuk klinik, puskesmas, atau kasir berbasis Flutter Web/Desktop dan server Dart WebSocket. Petugas memanggil antrean dari satu laptop, sementara Monitor TV, Kiosk Tiket, Halaman Riwayat, dan halaman status tiket di ponsel tersinkron otomatis melalui WebSocket tanpa me-refresh halaman.

## 1. Gambaran Arsitektur

```
 Kiosk (browser) ───┐
 Petugas (browser) ─┼── Wi-Fi / LAN ── Laptop SERVER (Dart, port 8080)
 Riwayat (browser) ─┤                     ├─ GET /health -> {"status":"ok"}
 Monitor TV ────────┘                     ├─ WS  /ws
 Ponsel QR (/tiket) ┘                     ├─ Web statis (app/build/web)
                                          └─ data/antrean.json (atau demo.json)
```

- Hanya **laptop server** yang memerlukan Flutter/Dart SDK (untuk mem-build web sekali dan menjalankan server).
- Perangkat lain (Monitor TV, Kiosk, laptop petugas, ponsel pasien) cukup membuka browser (Chrome/Edge) atau memindai QR Code.
- Berjalan lokal/offline tanpa cloud atau database eksternal (kecuali bila memilih suara TTS online bawaan Chrome).

## 2. Struktur Folder

```
Klinik/
├── desain/                    acuan desain antarmuka (PNG)
├── shared/                    package Dart bersama: model, enum, protokol WS, utility waktu WIB & TTS
├── server/                    server Dart (Shelf HTTP + WebSocket, QueueEngine, config.json, data/)
├── app/                       aplikasi Flutter (Web utama, Windows opsional) + aset font lokal & bel WAV
├── PROGRES.md                 catatan progres tiap tahap
├── PROMPT_ANTIGRAVITY.md      spesifikasi pengembangan
├── README.md                  dokumentasi teknis & instalasi
└── PANDUAN_PENGGUNAAN.md      panduan operator harian
```

## 3. Kebutuhan Sistem (Laptop Server, Windows 10/11 64-bit)

- **Git** (`git --version`)
- **Flutter SDK** (`flutter --version`, meliputi **Dart SDK** & dukungan target **Chrome / Web**)
- **Google Chrome** atau **Microsoft Edge** (untuk browser client)
- Opsional untuk build desktop Windows (`.exe`): Visual Studio **Desktop development with C++** dan Windows **Developer Mode** aktif.

Periksa kesiapan:
```powershell
git --version
flutter --version
flutter doctor
```

## 4. Menjalankan Aplikasi (Mode Pakai)

Semua perintah dimulai dari folder `Klinik`. Hasil build web release (`app/build/web`) sudah dibuat tanpa ketergantungan CDN eksternal (`--no-web-resources-cdn`).

**Langkah A: build tampilan web** (sudah tersedia; ulangi setiap kali mengubah kode di `app/` atau `shared/`)
```powershell
cd app
flutter pub get
flutter build web --release --no-web-resources-cdn
cd ..
```

**Langkah B: jalankan server**
```powershell
cd server
dart pub get
dart run bin/server.dart
```
Biarkan terminal tetap terbuka. Hentikan server dengan `Ctrl + C`.

**Langkah C: verifikasi cepat**
Buka <http://localhost:8080/health>. Hasilnya harus `{"status":"ok"}`, dan <http://localhost:8080/> menampilkan halaman pilih peran SIM-ANTRE.

**Pemakaian berikutnya** cukup menjalankan Langkah B (`dart run bin/server.dart`).

## 5. Menghubungkan Perangkat Lain di Wi-Fi / LAN

1. Hubungkan laptop server dan perangkat lain ke Wi-Fi / LAN yang sama.
2. Saat `dart run bin/server.dart` dijalankan, server otomatis menampilkan seluruh alamat IP LAN (mis. `192.168.1.10`) beserta daftar URL siap buka.
3. Pastikan profil jaringan Wi-Fi di Windows diatur ke **Private**.
4. Jika perangkat lain belum bisa terhubung, izinkan port `8080` pada Windows Firewall (PowerShell **Run as administrator**, cukup sekali):
```powershell
New-NetFirewallRule -DisplayName "SIM-ANTRE 8080" -Direction Inbound -Protocol TCP -LocalPort 8080 -Action Allow -Profile Private
```
5. Buka alamat berikut di browser perangkat lain (ganti `192.168.1.10` dengan IP server):

| Peran / Halaman | Alamat URL |
|---|---|
| Pilih Peran | `http://192.168.1.10:8080/` |
| Layar Monitor TV | `http://192.168.1.10:8080/#/monitor` |
| Kiosk Ambil Tiket | `http://192.168.1.10:8080/#/kiosk` |
| Panel Petugas Loket (PIN) | `http://192.168.1.10:8080/#/loket` |
| Riwayat & Laporan (PIN) | `http://192.168.1.10:8080/#/riwayat` |
| Status Tiket Ponsel (QR) | `http://192.168.1.10:8080/#/tiket/<id>` |

> Catatan Kiosk QR: buka `/#/kiosk` menggunakan alamat IP LAN server (bukan `localhost`), agar URL QR yang tercetak di struk otomatis mengarah ke IP server dan bisa dibuka dari ponsel.

## 6. Mode Pengembangan

Terminal 1 (server):
```powershell
cd server
dart run bin/server.dart
```

Terminal 2 (Flutter web debug dengan hot reload):
```powershell
cd app
flutter run -d chrome --dart-define=WS_URL=ws://localhost:8080/ws
```

## 7. Mode Demo (Untuk Presentasi / Uji Tampilan)

```powershell
cd server
dart run bin/server.dart --demo
```
Server akan mengisi data contoh realistis sesuai desain (seperti `A-014`, `B-008`, `C-004`, `C-005`) dan menyimpannya ke file terpisah `server/data/demo.json` tanpa mengganggu `server/data/antrean.json`.

## 8. Konfigurasi (`server/config.json`)

Edit `server/config.json` untuk mengatur nama klinik, subjudul, PIN petugas (default `1234`, segera ganti sebelum dipakai), daftar layanan (`A`, `B`, `C`), daftar loket beserta petugas, teks pengumuman berjalan, dan jam operasional. Restart server setelah mengubah file ini.

Opsi CLI server lainnya:
```powershell
dart run bin/server.dart --port 9090
dart run bin/server.dart --help
```

Urutan penentuan URL WebSocket otomatis di aplikasi Flutter:
1. Pengaturan URL tersimpan di browser (`localStorage`) / perangkat melalui tombol **Atur Server** atau klik badge koneksi.
2. Flag `--dart-define=WS_URL=...` saat build/run.
3. Pada web release: otomatis mengikuti host & port halaman (`ws://<host>:<port>/ws` atau `wss://`).
4. Fallback `ws://localhost:8080/ws`.

## 9. Opsional: Build Aplikasi Windows (`.exe`)

Memerlukan Visual Studio dengan workload **Desktop development with C++** dan **Developer Mode** Windows aktif:
```powershell
cd app
flutter build windows --release --dart-define=WS_URL=ws://192.168.1.10:8080/ws
```
Salin seluruh isi folder `app\build\windows\x64\runner\Release\`.

## 10. Pengujian & Verifikasi

Menjalankan seluruh unit test, widget test, dan integrasi:
```powershell
cd shared; dart analyze; dart test; cd ..
cd server; dart analyze; dart test; cd ..
cd app; flutter analyze; flutter test; cd ..
```

Cakupan yang sudah diuji otomatis:
- **`shared/` (7 test)**: konversi TTS bahasa Indonesia (`A-014`, `B-008`, `C-105`), konversi batas tengah malam WIB (UTC+7), format tanggal & durasi, sanitasi `toPublicJson` (menghapus PIN dan `patientName`), estimasi tunggu per loket & prioritas Lansia/Disabilitas, roundtrip protokol WebSocket.
- **`server/` (9 test)**: penomoran per layanan dan reset harian WIB + arsip `archive/`, prioritas lansia, dua loket layanan `C` memanggil bersamaan tanpa tiket ganda, lewati & panggil spesifik, penolakan PIN salah / akses tanpa autentikasi, persistensi atomik JSON setelah restart, mode `--demo` (`demo.json`), serta uji integrasi `/health` dan 2+ client WebSocket (petugas -> monitor + deduplikasi `requestId` + pesan JSON rusak).
- **`app/` (14 test)**: render bebas overflow pada `1920x1080`, `1366x768`, dan `390x844` untuk `RoleSelectorPage`, `MonitorPage` (widescreen & mobile), `KioskPage`, `CounterPage` (PIN gate & panel penuh), `TicketStatusPage`, dan `HistoryPage` (PIN gate, daftar riwayat, pencarian), `WsUrlResolver` + `WsClient` auto-reconnect, antrean bel+TTS FIFO tanpa tumpang tindih + deduplikasi `callId`, ekspor CSV (UTF-8 BOM), PDF struk 58mm/80mm + QR, dan laporan PDF A4.
- **Uji server & web build langsung**: `flutter build web --release --no-web-resources-cdn` + verifikasi `/health`, aset font/audio lokal tanpa CDN, alur penuh `ticket.create -> callNext -> skip -> callSpecific -> complete`, persistensi restart server, dan `--demo`.

Yang belum diuji secara otomatis (perlu uji manual pada perangkat target):
- Pemutaran audio bel `bell.wav` dan suara TTS Bahasa Indonesia secara fisik di speaker Chrome/Edge pada Windows target.
- Dialog cetak browser/printer termal 58mm/80mm dan unduhan file CSV di browser fisik.
- Koneksi antar-perangkat melalui jaringan Wi-Fi/LAN lokal sebenarnya (dipengaruhi aturan Windows Firewall & isolasi klien router).

Keterbatasan saat ini:
- Komunikasi memakai `http`/`ws` tanpa TLS sehingga hanya ditujukan untuk **jaringan LAN klinik tepercaya**.
- Ketersediaan suara TTS `id-ID` alami bergantung pada paket suara browser Chrome/Edge atau Windows Speech (`Time & language > Speech`); Chrome memblokir suara otomatis sebelum pengguna mengklik **Aktifkan Suara** di halaman Monitor.
- `flutter_tts` 4.2.5 memiliki peringatan kompatibilitas Wasm pada dry-run WebAssembly, sehingga build web standar JS (`flutter build web --release --no-web-resources-cdn`) menjadi target utama (berjalan normal dan tanpa CDN).

## 11. Cadangan dan Reset Data

- **Cadangkan**: salin folder `server/data/`.
- **Reset harian**: nomor antrean otomatis kembali ke `001` tiap pergantian hari WIB (00:00 WIB), dan data hari sebelumnya diarsipkan ke `server/data/archive/`.
- **Reset manual**: hentikan server, pindahkan `server/data/antrean.json` ke folder cadangan, lalu jalankan server kembali.

## 12. Pemecahan Masalah

| Masalah | Solusi |
|---|---|
| `flutter` / `dart` tidak dikenali | Periksa Environment Variable `Path`, lalu buka ulang terminal dan IDE |
| Port `8080` sudah dipakai | Tutup instance server lain atau jalankan `--port 9090` |
| Halaman menampilkan pesan "Build web belum ada" (503) | Jalankan `flutter build web --release --no-web-resources-cdn` di folder `app/`, lalu restart server |
| Laptop lain tidak bisa membuka halaman | Pastikan Wi-Fi sama, alamat IP benar, profil jaringan **Private**, dan port 8080 dibuka di Windows Firewall |
| Tetap terblokir di Wi-Fi publik/kampus | Router kemungkinan mengaktifkan AP/Client Isolation; gunakan router lokal khusus atau hotspot |
| Status tampil **Terputus** | Pastikan server aktif dan laptop server tidak masuk mode Sleep |
| Tidak ada suara panggilan di Monitor | Klik tombol **Aktifkan Suara**, cek slider **Volume** di **Setelan Suara**, dan pastikan suara Bahasa Indonesia terpasang |
| QR Code gagal dibuka di ponsel | Buka Kiosk memakai alamat IP LAN server (`http://192.168.x.x:8080/#/kiosk`), bukan `localhost`, dan pastikan ponsel di Wi-Fi yang sama |

## 13. Keamanan

Aplikasi ini dirancang untuk **jaringan lokal tepercaya**. Jangan membuka port server ke internet publik. Gunakan PIN yang kuat pada `server/config.json` (ganti default `1234`), dan gunakan tombol **Kunci PIN** pada Panel Petugas atau Riwayat saat meninggalkan laptop tanpa pengawasan.
