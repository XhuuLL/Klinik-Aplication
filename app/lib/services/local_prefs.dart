import 'local_prefs_stub.dart'
    if (dart.library.js_interop) 'local_prefs_web.dart'
    if (dart.library.io) 'local_prefs_io.dart' as impl;

/// Penyimpanan pengaturan ringan di perangkat lokal (browser localStorage / file Windows).
class LocalPrefs {
  static const String wsUrlKey = 'sim_antre_ws_url';
  static const String selectedCounterKey = 'sim_antre_selected_counter';
  static const String autoSpeakKey = 'sim_antre_auto_speak';
  static const String callSoundModeKey = 'sim_antre_call_sound_mode';

  static String? getString(String key) => impl.readLocalPref(key);

  static void setString(String key, String? value) =>
      impl.writeLocalPref(key, value);
}
