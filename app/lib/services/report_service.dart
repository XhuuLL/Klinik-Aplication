import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared/shared.dart';

import 'export_saver.dart';

/// Ukuran kertas struk termal untuk Kiosk.
enum ReceiptPaperSize {
  mm80(label: '80 mm', pageFormat: PdfPageFormat.roll80),
  mm58(label: '58 mm', pageFormat: PdfPageFormat.roll57);

  final String label;
  final PdfPageFormat pageFormat;

  const ReceiptPaperSize({
    required this.label,
    required this.pageFormat,
  });
}

class _PdfFontSet {
  final pw.Font regular;
  final pw.Font bold;
  final pw.Font monoBold;

  const _PdfFontSet({
    required this.regular,
    required this.bold,
    required this.monoBold,
  });

  pw.ThemeData toTheme() => pw.ThemeData.withFont(
        base: regular,
        bold: bold,
        fontFallback: [monoBold],
      );
}

/// Layanan cetak struk PDF, laporan harian PDF, dan ekspor CSV (100% offline dengan font lokal).
class ReportService {
  static _PdfFontSet? _cachedFonts;

  static Future<_PdfFontSet> _loadFonts() async {
    if (_cachedFonts != null) return _cachedFonts!;
    try {
      final interRegData = await rootBundle.load('assets/fonts/Inter-Regular.ttf');
      final interBoldData = await rootBundle.load('assets/fonts/Inter-Bold.ttf');
      final monoBoldData =
          await rootBundle.load('assets/fonts/JetBrainsMono-Bold.ttf');
      _cachedFonts = _PdfFontSet(
        regular: pw.Font.ttf(interRegData),
        bold: pw.Font.ttf(interBoldData),
        monoBold: pw.Font.ttf(monoBoldData),
      );
      return _cachedFonts!;
    } catch (_) {
      // Fallback aman pada unit test tanpa AssetBundle penuh.
      return _PdfFontSet(
        regular: pw.Font.helvetica(),
        bold: pw.Font.helveticaBold(),
        monoBold: pw.Font.courierBold(),
      );
    }
  }

  /// Bangun string CSV (dengan UTF-8 BOM agar terbuka rapi di Excel Windows).
  static String buildTicketsCsv({
    required QueueState state,
    required List<Ticket> tickets,
  }) {
    final buf = StringBuffer('\uFEFF');
    buf.writeln(
      'No. Tiket,Kode Layanan,Nama Layanan,Kategori,Nama Pasien,Status,Loket,Petugas,Waktu Ambil (WIB),Waktu Panggil (WIB),Waktu Selesai (WIB),Durasi (MM:SS)',
    );

    for (final t in tickets) {
      final service = state.config.serviceByCode(t.serviceCode);
      final counter = t.counterNumber != null
          ? state.config.counterByNumber(t.counterNumber!)
          : null;
      final durationStr = (t.calledAt != null && t.completedAt != null)
          ? WibTime.formatDurationMmSs(t.completedAt!.difference(t.calledAt!))
          : '-';

      final row = [
        t.displayNumber,
        t.serviceCode,
        service?.name ?? t.serviceCode,
        t.category.label,
        t.patientName ?? '-',
        t.status.label,
        counter != null ? 'Loket ${counter.number}' : '-',
        counter?.officer ?? '-',
        WibTime.formatHms(t.createdAt),
        t.calledAt != null ? WibTime.formatHms(t.calledAt!) : '-',
        t.completedAt != null ? WibTime.formatHms(t.completedAt!) : '-',
        durationStr,
      ].map(_csvCell).join(',');
      buf.writeln(row);
    }

    return buf.toString();
  }

  static String _csvCell(String raw) {
    final normalized = raw.replaceAll('\r\n', ' ').replaceAll('\n', ' ');
    final escaped = normalized.replaceAll('"', '""');
    if (escaped.contains(',') || escaped.contains('"')) {
      return '"$escaped"';
    }
    return escaped;
  }

  /// Simpan atau unduh CSV daftar tiket.
  static Future<String> exportTicketsCsv({
    required QueueState state,
    required List<Ticket> tickets,
    required String filenamePrefix,
  }) {
    final csv = buildTicketsCsv(state: state, tickets: tickets);
    final filename = '${filenamePrefix}_${state.date}.csv';
    return ExportSaver.saveTextFile(
      filename: filename,
      content: csv,
    );
  }

  /// Hasilkan byte PDF struk tiket Kiosk (58mm atau 80mm) lengkap dengan kode QR.
  static Future<Uint8List> generateReceiptPdfBytes({
    required Ticket ticket,
    required Service service,
    required AppConfig config,
    required String ticketUrl,
    ReceiptPaperSize paperSize = ReceiptPaperSize.mm80,
    pw.ThemeData? themeOverride,
  }) async {
    final fonts = await _loadFonts();
    final doc = pw.Document(
      theme: themeOverride ?? fonts.toTheme(),
      title: 'Struk Antrean ${ticket.displayNumber}',
      author: config.clinicName,
    );

    final isNarrow = paperSize == ReceiptPaperSize.mm58;
    final numberFontSize = isNarrow ? 30.0 : 38.0;
    final qrSize = isNarrow ? 76.0 : 96.0;
    final format = paperSize.pageFormat;

    doc.addPage(
      pw.Page(
        pageFormat: format,
        margin: pw.EdgeInsets.symmetric(
          horizontal: isNarrow ? 8 : 12,
          vertical: 12,
        ),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            mainAxisSize: pw.MainAxisSize.min,
            children: [
              pw.Text(
                config.clinicName,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                  fontSize: isNarrow ? 10 : 12,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                config.clinicSubtitle,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(fontSize: isNarrow ? 7.5 : 8.5),
              ),
              pw.SizedBox(height: 6),
              pw.Divider(thickness: 0.7),
              pw.SizedBox(height: 6),
              pw.Text(
                'NOMOR ANTREAN',
                style: pw.TextStyle(
                  fontSize: isNarrow ? 8 : 9,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                ticket.displayNumber,
                style: pw.TextStyle(
                  font: fonts.monoBold,
                  fontSize: numberFontSize,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                service.name,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                  fontSize: isNarrow ? 9 : 10,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 3),
              pw.Text(
                'Kategori: ${ticket.category.label}',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(fontSize: isNarrow ? 8 : 9),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                '${WibTime.formatDateId(ticket.createdAt)} • ${WibTime.formatHms(ticket.createdAt)} WIB',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(fontSize: isNarrow ? 7.5 : 8.5),
              ),
              pw.SizedBox(height: 8),
              pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(),
                data: ticketUrl,
                width: qrSize,
                height: qrSize,
                drawText: false,
              ),
              pw.SizedBox(height: 6),
              pw.Text(
                'Pindai QR untuk pantau antrean dari ponsel.',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(fontSize: isNarrow ? 7 : 8),
              ),
              pw.SizedBox(height: 4),
              pw.Divider(thickness: 0.7),
              pw.Text(
                'Terima kasih — Harap menunggu panggilan.',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(fontSize: isNarrow ? 7 : 7.5),
              ),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  /// Buka dialog cetak struk Kiosk via `printing`. Mengembalikan false bila user membatalkan cetak.
  static Future<bool> printReceipt({
    required Ticket ticket,
    required Service service,
    required AppConfig config,
    required String ticketUrl,
    ReceiptPaperSize paperSize = ReceiptPaperSize.mm80,
  }) async {
    final bytes = await generateReceiptPdfBytes(
      ticket: ticket,
      service: service,
      config: config,
      ticketUrl: ticketUrl,
      paperSize: paperSize,
    );
    return Printing.layoutPdf(
      name: 'Struk_${ticket.displayNumber}',
      format: paperSize.pageFormat,
      onLayout: (_) async => bytes,
    );
  }

  /// Hasilkan byte PDF Laporan Harian Loket (A4).
  static Future<Uint8List> generateCounterReportPdfBytes({
    required QueueState state,
    required Counter counter,
    required List<Ticket> counterTickets,
    required DateTime generatedAtUtc,
    pw.ThemeData? themeOverride,
  }) async {
    final fonts = await _loadFonts();
    final doc = pw.Document(
      theme: themeOverride ?? fonts.toTheme(),
      title: 'Laporan Loket ${counter.number} (${state.date})',
      author: state.config.clinicName,
    );

    final doneCount = state.doneTickets(counterNumber: counter.number).length;
    final avgMin = state.averageDurationMinutes(counterNumber: counter.number);
    final avgFormatted =
        WibTime.formatDurationMmSs(Duration(seconds: (avgMin * 60).round()));
    final waitingCount =
        state.waitingTicketsForService(counter.serviceCode).length;
    final skippedCount =
        state.skippedTicketsForService(counter.serviceCode).length;
    final serviceName =
        state.config.serviceByCode(counter.serviceCode)?.name ?? counter.name;

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    state.config.clinicName,
                    style: pw.TextStyle(
                      fontSize: 16,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    state.config.clinicSubtitle,
                    style: const pw.TextStyle(fontSize: 10),
                  ),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    'LAPORAN HARIAN LOKET',
                    style: pw.TextStyle(
                      fontSize: 12,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    'Tanggal: ${WibTime.formatDateId(generatedAtUtc)}',
                    style: const pw.TextStyle(fontSize: 9.5),
                  ),
                  pw.Text(
                    'Dicetak: ${WibTime.formatHms(generatedAtUtc)} WIB',
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: PdfColor.fromHex('#F5F6FC'),
              borderRadius: pw.BorderRadius.circular(6),
              border: pw.Border.all(color: PdfColor.fromHex('#E1E4F0')),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Loket ${counter.number} — ${counter.name} ($serviceName)',
                  style: pw.TextStyle(
                    fontSize: 10.5,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.Text(
                  'Petugas: ${counter.officer}',
                  style: const pw.TextStyle(fontSize: 10),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 12),
          pw.Row(
            children: [
              _summaryPdfBox('Total Dilayani', '$doneCount Pasien'),
              pw.SizedBox(width: 8),
              _summaryPdfBox('Rata-Rata Durasi', '$avgFormatted mnt'),
              pw.SizedBox(width: 8),
              _summaryPdfBox('Sisa Menunggu', '$waitingCount Pasien'),
              pw.SizedBox(width: 8),
              _summaryPdfBox('Dilewati', '$skippedCount Pasien'),
            ],
          ),
          pw.SizedBox(height: 16),
          pw.Text(
            'Daftar Antrean Terkait (${counterTickets.length} Tiket)',
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          if (counterTickets.isEmpty)
            pw.Text(
              'Belum ada tiket tercatat untuk layanan loket ini hari ini.',
              style: const pw.TextStyle(fontSize: 10),
            )
          else
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#00594C'),
              ),
              cellStyle: const pw.TextStyle(fontSize: 8.5),
              cellAlignment: pw.Alignment.centerLeft,
              headers: const [
                'No. Tiket',
                'Kategori',
                'Nama Pasien',
                'Status',
                'Ambil',
                'Panggil',
                'Selesai',
                'Durasi',
              ],
              data: counterTickets.map((t) {
                final dur = (t.calledAt != null && t.completedAt != null)
                    ? WibTime.formatDurationMmSs(
                        t.completedAt!.difference(t.calledAt!),
                      )
                    : '-';
                return [
                  t.displayNumber,
                  t.category.label,
                  t.patientName ?? '-',
                  t.status.label,
                  WibTime.formatHm(t.createdAt),
                  t.calledAt != null ? WibTime.formatHm(t.calledAt!) : '-',
                  t.completedAt != null ? WibTime.formatHm(t.completedAt!) : '-',
                  dur,
                ];
              }).toList(),
            ),
        ],
      ),
    );

    return doc.save();
  }

  static pw.Widget _summaryPdfBox(String label, String value) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(
          borderRadius: pw.BorderRadius.circular(6),
          border: pw.Border.all(color: PdfColor.fromHex('#E1E4F0')),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(label, style: const pw.TextStyle(fontSize: 8)),
            pw.SizedBox(height: 3),
            pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: 11,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Cetak / simpan Laporan Harian Loket sebagai PDF A4.
  static Future<bool> printCounterReport({
    required QueueState state,
    required Counter counter,
    required List<Ticket> counterTickets,
    required DateTime generatedAtUtc,
  }) async {
    final bytes = await generateCounterReportPdfBytes(
      state: state,
      counter: counter,
      counterTickets: counterTickets,
      generatedAtUtc: generatedAtUtc,
    );
    return Printing.layoutPdf(
      name: 'Laporan_Loket_${counter.number}_${state.date}',
      format: PdfPageFormat.a4,
      onLayout: (_) async => bytes,
    );
  }
}
