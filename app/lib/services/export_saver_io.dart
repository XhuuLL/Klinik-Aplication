import 'dart:io';

Future<String> saveTextFileImpl({
  required String filename,
  required String content,
  required String mimeType,
}) async {
  final sep = Platform.pathSeparator;
  final userProfile = Platform.environment['USERPROFILE'];
  final homeDir = userProfile ?? Platform.environment['HOME'];

  Directory targetDir;
  if (homeDir != null && Directory('$homeDir${sep}Downloads').existsSync()) {
    targetDir = Directory('$homeDir${sep}Downloads');
  } else {
    final base = Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path;
    targetDir = Directory('$base${sep}sim_antre${sep}exports');
  }
  await targetDir.create(recursive: true);

  final file = File('${targetDir.path}$sep$filename');
  await file.writeAsString(content, flush: true);
  return 'Tersimpan di ${file.path}';
}
