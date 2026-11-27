/// Utility untuk menghasilkan teks TTS bahasa Indonesia.
class TtsText {
  static const Map<String, String> _digitWords = {
    '0': 'kosong',
    '1': 'satu',
    '2': 'dua',
    '3': 'tiga',
    '4': 'empat',
    '5': 'lima',
    '6': 'enam',
    '7': 'tujuh',
    '8': 'delapan',
    '9': 'sembilan',
  };

  static const Map<String, String> _serviceLetterWords = {
    'A': 'A',
    'B': 'B',
    'C': 'C',
    'D': 'D',
    'E': 'E',
  };

  /// Ubah nomor tampilan (mis. "A-014") menjadi teks TTS.
  ///
  /// Contoh:
  /// - "A-014" -> "A, kosong, satu, empat"
  /// - "B-008" -> "B, kosong, kosong, delapan"
  /// - "C-105" -> "C, satu, kosong, lima"
  static String numberToSpeech(String displayNumber) {
    final parts = displayNumber.split('-');
    if (parts.length != 2) return displayNumber;

    final letter = parts[0].toUpperCase();
    final digits = parts[1];

    final letterWord = _serviceLetterWords[letter] ?? letter;
    final digitWords = digits.split('').map((d) => _digitWords[d] ?? d);

    return '$letterWord, ${digitWords.join(', ')}';
  }

  /// Bangun kalimat pengumuman lengkap.
  ///
  /// Contoh: "Nomor antrean A, kosong, satu, empat, silakan menuju loket dua."
  static String buildAnnouncement(String displayNumber, int counterNumber) {
    final numberSpeech = numberToSpeech(displayNumber);
    final counterWord = _digitWords[counterNumber.toString()] ??
        counterNumber.toString();
    return 'Nomor antrean $numberSpeech, silakan menuju loket $counterWord.';
  }
}
