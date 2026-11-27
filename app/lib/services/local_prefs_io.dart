import 'dart:convert';
import 'dart:io';

File _prefsFile() {
  final dir = Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path;
  final sep = Platform.pathSeparator;
  return File('$dir${sep}sim_antre${sep}prefs.json');
}

String? readLocalPref(String key) {
  try {
    final file = _prefsFile();
    if (!file.existsSync()) return null;
    final raw = jsonDecode(file.readAsStringSync());
    if (raw is Map<String, dynamic>) {
      final val = raw[key];
      return val is String ? val : null;
    }
  } catch (_) {}
  return null;
}

void writeLocalPref(String key, String? value) {
  try {
    final file = _prefsFile();
    file.parent.createSync(recursive: true);
    final Map<String, dynamic> data = {};
    if (file.existsSync()) {
      final existing = jsonDecode(file.readAsStringSync());
      if (existing is Map<String, dynamic>) {
        data.addAll(existing);
      }
    }
    if (value == null || value.isEmpty) {
      data.remove(key);
    } else {
      data[key] = value;
    }
    file.writeAsStringSync(jsonEncode(data), flush: true);
  } catch (_) {}
}
