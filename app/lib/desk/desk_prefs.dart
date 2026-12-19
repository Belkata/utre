import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Per-device window choices, kept in `desk.json` next to the app's support files
/// (like `CalendarPrefs`), so they never sync: the detail pane's width and which parent
/// tags are folded in the sidebar and which parent tasks in the list.
class DeskPrefs {
  DeskPrefs({
    this.detailWidth,
    Set<String>? collapsedTags,
    Set<String>? collapsedTasks,
  }) : collapsedTags = collapsedTags ?? {},
       collapsedTasks = collapsedTasks ?? {};

  /// The task detail pane's width on wide windows; null for the default.
  double? detailWidth;

  /// Parent tags folded in the sidebar (ids).
  Set<String> collapsedTags;

  /// Parent tasks whose subtasks are folded in the task list (ids).
  Set<String> collapsedTasks;

  static Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/desk.json');
  }

  factory DeskPrefs.fromJson(Map<String, dynamic> m) => DeskPrefs(
    detailWidth: (m['detail_width'] as num?)?.toDouble(),
    collapsedTags: {...?(m['collapsed_tags'] as List?)?.whereType<String>()},
    collapsedTasks: {...?(m['collapsed_tasks'] as List?)?.whereType<String>()},
  );

  Map<String, dynamic> toJson() => {
    'detail_width': detailWidth,
    'collapsed_tags': collapsedTags.toList(),
    'collapsed_tasks': collapsedTasks.toList(),
  };

  static Future<DeskPrefs> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return DeskPrefs();
      return DeskPrefs.fromJson(
        jsonDecode(await f.readAsString()) as Map<String, dynamic>,
      );
    } catch (_) {
      return DeskPrefs();
    }
  }

  Future<void> save() async {
    try {
      final f = await _file();
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode(toJson()));
    } catch (_) {
      // A lost preference is harmless.
    }
  }
}
