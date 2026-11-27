import 'package:flutter/foundation.dart';

import 'local_prefs.dart';

/// Penentu alamat WebSocket server sesuai urutan prioritas pada spesifikasi:
/// 1. Pengaturan tersimpan pengguna.
/// 2. `--dart-define=WS_URL=...`
/// 3. Web release: `ws://<host dan port halaman>/ws` (atau `wss://` bila https)
/// 4. `ws://localhost:8080/ws`
class WsUrlResolver {
  static const String envWsUrl = String.fromEnvironment('WS_URL');
  static const String fallbackWsUrl = 'ws://localhost:8080/ws';

  static String resolve({
    String? savedUrlOverride,
    String? dartDefineOverride,
    bool? isWebOverride,
    bool? isReleaseOverride,
    Uri? baseUriOverride,
  }) {
    final saved = (savedUrlOverride ?? LocalPrefs.getString(LocalPrefs.wsUrlKey))
        ?.trim();
    if (saved != null && saved.isNotEmpty) {
      return saved;
    }

    final defined = (dartDefineOverride ?? envWsUrl).trim();
    if (defined.isNotEmpty) {
      return defined;
    }

    final isWeb = isWebOverride ?? kIsWeb;
    final isRelease = isReleaseOverride ?? kReleaseMode;
    final baseUri = baseUriOverride ?? Uri.base;

    if (isWeb &&
        isRelease &&
        (baseUri.scheme == 'http' || baseUri.scheme == 'https') &&
        baseUri.host.isNotEmpty) {
      final wsScheme = baseUri.scheme == 'https' ? 'wss' : 'ws';
      final portPart = baseUri.hasPort ? ':${baseUri.port}' : '';
      return '$wsScheme://${baseUri.host}$portPart/ws';
    }

    return fallbackWsUrl;
  }

  /// Bangun URL halaman tiket publik untuk QR code pada Struk / Monitor.
  static String buildTicketUrl(String ticketId, {Uri? baseUriOverride}) {
    final base = baseUriOverride ?? Uri.base;
    if (base.scheme == 'http' || base.scheme == 'https') {
      final portPart = base.hasPort ? ':${base.port}' : '';
      return '${base.scheme}://${base.host}$portPart/#/tiket/$ticketId';
    }
    return 'http://localhost:8080/#/tiket/$ticketId';
  }
}
