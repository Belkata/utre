import '../src/rust/api/tasks.dart';
import 'task_sort.dart';

/// The deepest indent shown (the core allows three levels of subtasks).
const maxTreeDepth = 3;

/// One task as shown in the list: how deep it sits and whether it has subtasks in
/// this list (and whether they are folded away).
class TreeItem {
  const TreeItem(this.row, this.depth, this.children, this.folded);

  final TaskRow row;

  /// 0 for a top-level row, then one per level, up to [maxTreeDepth].
  final int depth;

  /// How many subtasks this list holds under the row (all levels).
  final int children;
  final bool folded;

  bool get hasChildren => children > 0;
}

/// The rows as a forest: a task whose parent is also in [rows] hangs under it, any
/// other task is a root. Roots and siblings keep the order of [rows] (the view's sort).
class TaskForest {
  TaskForest(List<TaskRow> rows) {
    final ids = {for (final r in rows) r.id};
    for (final r in rows) {
      final p = r.parentId;
      if (p != null && p != r.id && ids.contains(p)) {
        (_kids[p] ??= []).add(r);
      } else {
        roots.add(r);
      }
    }
    // A cycle never has a root, so its tasks would vanish: show them as roots.
    final reached = <String>{};
    void walk(TaskRow r) {
      if (!reached.add(r.id)) return;
      for (final k in _kids[r.id] ?? const <TaskRow>[]) {
        walk(k);
      }
    }

    roots.forEach(walk);
    for (final r in rows) {
      if (!reached.contains(r.id)) {
        roots.add(r);
        walk(r);
      }
    }
  }

  final List<TaskRow> roots = [];
  final Map<String, List<TaskRow>> _kids = {};

  /// Every task under [r], all levels.
  int count(TaskRow r, [Set<String>? seen]) {
    seen ??= {r.id};
    var n = 0;
    for (final k in _kids[r.id] ?? const <TaskRow>[]) {
      if (!seen.add(k.id)) continue;
      n += 1 + count(k, seen);
    }
    return n;
  }

  /// [root] and what is visible under it, parents first. Rows in [collapsed] hide
  /// their subtasks.
  List<TreeItem> flatten(TaskRow root, Set<String> collapsed) {
    final out = <TreeItem>[];
    final seen = <String>{};
    void add(TaskRow r, int depth) {
      if (!seen.add(r.id)) return;
      final folded = collapsed.contains(r.id);
      final n = count(r);
      out.add(
        TreeItem(r, depth > maxTreeDepth ? maxTreeDepth : depth, n, folded),
      );
      if (folded) return;
      for (final k in _kids[r.id] ?? const <TaskRow>[]) {
        add(k, depth + 1);
      }
    }

    add(root, 0);
    return out;
  }
}

/// The visible rows of a plain list, in tree order.
List<TreeItem> treeItems(List<TaskRow> rows, Set<String> collapsed) {
  final f = TaskForest(rows);
  return [for (final r in f.roots) ...f.flatten(r, collapsed)];
}

/// A due-date group: its header's task count (folded subtasks included) and what shows.
typedef TreeGroup = (DueGroup, int, List<TreeItem>);

/// Due-date groups of whole trees: a task sits in its top-level parent's group.
List<TreeGroup> treeGroups(
  List<TaskRow> rows,
  DateTime now,
  Set<String> collapsed,
) {
  final f = TaskForest(rows);
  final by = {for (final g in DueGroup.values) g: <TaskRow>[]};
  for (final r in f.roots) {
    by[dueGroupOf(r, now)]!.add(r);
  }
  return [
    for (final g in DueGroup.values)
      if (by[g]!.isNotEmpty)
        (
          g,
          by[g]!.fold(0, (n, r) => n + 1 + f.count(r)),
          [for (final r in by[g]!) ...f.flatten(r, collapsed)],
        ),
  ];
}

/// The rows in the order the list shows them (for the arrow keys).
List<TaskRow> shownRows({
  required List<TaskRow> rows,
  required Set<String> collapsed,
  required bool grouped,
  required DateTime now,
}) => grouped
    ? [
        for (final g in treeGroups(rows, now, collapsed))
          for (final i in g.$3) i.row,
      ]
    : [for (final i in treeItems(rows, collapsed)) i.row];
