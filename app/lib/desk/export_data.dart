import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../src/rust/api/tasks.dart';

/// Export is offered on the desktop apps only for now (the phone has no file picker yet).
bool get exportSupported => Platform.isLinux || Platform.isMacOS;

/// Saves everything as JSON in the Downloads folder (the home folder if there is none)
/// and returns the path. The file is private to the user (0600) and never replaces an
/// existing one: a taken name gets `-2`, `-3`, …
Future<String> exportData(TaskDb db, {DateTime? now, Directory? dir}) async {
  final json = await db.exportJson();
  final target =
      dir ??
      await getDownloadsDirectory() ??
      Directory(Platform.environment['HOME'] ?? Directory.current.path);
  final d = now ?? DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final stem = 'utre-export-${d.year}-${two(d.month)}-${two(d.day)}';
  var file = File('${target.path}/$stem.json');
  for (var n = 2; await file.exists(); n++) {
    file = File('${target.path}/$stem-$n.json');
  }
  await file.create(recursive: true);
  if (!Platform.isWindows) await Process.run('chmod', ['600', file.path]);
  await file.writeAsString(json);
  return file.path;
}
