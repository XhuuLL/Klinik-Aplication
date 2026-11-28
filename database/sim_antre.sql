-- SIM-ANTRE: skema database MySQL 8 (Laragon)
-- Aman dijalankan ulang: tidak menghapus data. Data contoh yang sudah
-- Anda ganti namanya bisa muncul lagi, jadi cukup jalankan sekali.

CREATE DATABASE IF NOT EXISTS sim_antre
  CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE sim_antre;

CREATE TABLE IF NOT EXISTS pengaturan (
  kunci VARCHAR(50) NOT NULL PRIMARY KEY,
  nilai TEXT NOT NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS layanan (
  id    INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  kode  VARCHAR(3)   NOT NULL UNIQUE,
  nama  VARCHAR(100) NOT NULL,
  aktif TINYINT(1)   NOT NULL DEFAULT 1
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS petugas (
  id      INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  nama    VARCHAR(100) NOT NULL UNIQUE,
  jabatan VARCHAR(50)  NOT NULL DEFAULT 'Dokter',
  aktif   TINYINT(1)   NOT NULL DEFAULT 1
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS ruangan (
  id          INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  nomor_loket INT UNSIGNED NOT NULL UNIQUE,
  nama        VARCHAR(100) NOT NULL,
  layanan_id  INT UNSIGNED NOT NULL,
  petugas_id  INT UNSIGNED NULL,
  aktif       TINYINT(1)   NOT NULL DEFAULT 1,
  FOREIGN KEY (layanan_id) REFERENCES layanan(id),
  FOREIGN KEY (petugas_id) REFERENCES petugas(id) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS antrean (
  id             VARCHAR(36)  NOT NULL PRIMARY KEY,
  tanggal        DATE         NOT NULL,
  layanan_id     INT UNSIGNED NOT NULL,
  urutan         INT UNSIGNED NOT NULL,
  nomor          VARCHAR(10)  NOT NULL,
  nama_pasien    VARCHAR(100) NULL,
  kategori       ENUM('umum','bpjs','prioritas') NOT NULL DEFAULT 'umum',
  status         ENUM('waiting','called','done','skipped') NOT NULL DEFAULT 'waiting',
  ruangan_id     INT UNSIGNED NULL,
  petugas_id     INT UNSIGNED NULL,
  diambil_pada   DATETIME     NOT NULL,
  dipanggil_pada DATETIME     NULL,
  selesai_pada   DATETIME     NULL,
  UNIQUE KEY uq_nomor_harian (tanggal, nomor),
  UNIQUE KEY uq_urutan_harian (tanggal, layanan_id, urutan),
  KEY idx_tunggu (tanggal, status, layanan_id),
  FOREIGN KEY (layanan_id) REFERENCES layanan(id),
  FOREIGN KEY (ruangan_id) REFERENCES ruangan(id) ON DELETE SET NULL,
  FOREIGN KEY (petugas_id) REFERENCES petugas(id) ON DELETE SET NULL
) ENGINE=InnoDB;

-- Data awal
INSERT IGNORE INTO pengaturan (kunci, nilai) VALUES
  ('nama_klinik', 'Klinik Pratama Sehat & Terpadu'),
  ('pengumuman', 'Harap siapkan KTP / Kartu BPJS Kesehatan dan struk antrean. Pasien lansia dan disabilitas mendapat prioritas.'),
  ('jam_buka', '08:00'),
  ('jam_tutup', '16:00'),
  ('pin_hash', SHA2('1234', 256));

INSERT IGNORE INTO layanan (kode, nama) VALUES
  ('A', 'Poli Umum & Dokter Keluarga'),
  ('B', 'Poli Gigi & KIA'),
  ('C', 'Kasir, Administrasi & Apotek Farmasi');

INSERT IGNORE INTO petugas (nama, jabatan) VALUES
  ('drg. Anisa Rahma', 'Dokter Gigi'),
  ('dr. Hendra Gunawan', 'Dokter Umum'),
  ('Petugas Loket 3', 'Kasir'),
  ('Apt. Dimas Prasetyo', 'Apoteker');

INSERT IGNORE INTO ruangan (nomor_loket, nama, layanan_id, petugas_id)
SELECT 1, 'Poli Gigi & KIA', l.id, p.id FROM layanan l, petugas p
WHERE l.kode = 'B' AND p.nama = 'drg. Anisa Rahma';

INSERT IGNORE INTO ruangan (nomor_loket, nama, layanan_id, petugas_id)
SELECT 2, 'Poli Umum', l.id, p.id FROM layanan l, petugas p
WHERE l.kode = 'A' AND p.nama = 'dr. Hendra Gunawan';

INSERT IGNORE INTO ruangan (nomor_loket, nama, layanan_id, petugas_id)
SELECT 3, 'Kasir & Pendaftaran BPJS', l.id, p.id FROM layanan l, petugas p
WHERE l.kode = 'C' AND p.nama = 'Petugas Loket 3';

INSERT IGNORE INTO ruangan (nomor_loket, nama, layanan_id, petugas_id)
SELECT 4, 'Farmasi & Apotek', l.id, p.id FROM layanan l, petugas p
WHERE l.kode = 'C' AND p.nama = 'Apt. Dimas Prasetyo';

-- Cek hasil: harus muncul 4 baris
SELECT r.nomor_loket, r.nama AS ruangan, l.kode, p.nama AS petugas
FROM ruangan r
JOIN layanan l ON l.id = r.layanan_id
LEFT JOIN petugas p ON p.id = r.petugas_id
ORDER BY r.nomor_loket;
