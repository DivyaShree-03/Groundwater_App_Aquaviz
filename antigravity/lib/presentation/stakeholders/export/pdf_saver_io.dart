import 'dart:io';
import 'dart:typed_data';

Future<String> savePdfBytes(Uint8List bytes, String fileName) async {
  Directory targetDir = Directory.systemTemp;
  final home =
      Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
  if (home != null && home.trim().isNotEmpty) {
    final downloads = Directory('$home${Platform.pathSeparator}Downloads');
    if (await downloads.exists()) {
      targetDir = downloads;
    }
  }
  final file = File('${targetDir.path}${Platform.pathSeparator}$fileName');
  await file.writeAsBytes(bytes, flush: true);
  return 'Saved PDF to ${file.path}';
}
