// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:utre/desk/desk_prefs.dart';
import 'package:utre/desk/shell.dart';
import 'package:utre/desk/task_sort.dart';
import 'package:utre/desk/task_tree.dart';
import 'package:utre/src/rust/api/tasks.dart';

import 'golden/fake_db.dart';
import 'golden/golden_utils.dart';

/// A parent with two subtasks (one with its own subtask), an orphan subtask (its
/// parent is done, so not in the Inbox) and a plain task.
List<TaskRow> nested([DateTime? base, bool withDone = false]) {
  final now = base ?? DateTime.now();
  return [
    row('p', 'Change my ID card', subtasks: 2),
    row('c1', 'Book an appointment', parent: 'p', subtasks: 1),
    row('g1', 'Pick a time slot', parent: 'c1'),
    row('c2', 'Take photos', parent: 'p', due: now, dueToday: true),
    row('o', 'Orphan subtask', parent: 'gone'),
    row('x', 'Plain task'),
    if (withDone) row('gone', 'Done parent', done: true),
  ];
}

Future<void> settle(WidgetTester t) async {
  await t.pump(const Duration(milliseconds: 250));
  await t.pump(const Duration(milliseconds: 250));
}

Future<void> pumpShell(
  WidgetTester t,
  List<TaskRow> tasks, [
  Size size = const Size(1280, 780),
]) async {
  setSurface(t, size);
  await t.pumpWidget(
    themed(DeskShell(db: FakeDb(tasks: tasks)), Brightness.light),
  );
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await settle(t);
}

double left(WidgetTester t, String id) =>
    t.getTopLeft(find.byKey(Key('title-$id'))).dx;

void main() {
  group('forest', () {
    test('children follow their parent, orphans stay top level', () {
      final items = treeItems(nested(), {});
      expect(
        [for (final i in items) '${i.depth}:${i.row.id}'],
        ['0:p', '1:c1', '2:g1', '1:c2', '0:o', '0:x'],
      );
      expect(items.first.children, 3);
    });

    test('a folded parent hides its whole subtree', () {
      final items = treeItems(nested(), {'c1'});
      expect(
        [for (final i in items) i.row.id],
        [
          'p', 'c1', 'c2', 'o', 'x', //
        ],
      );
      expect(items[1].folded, isTrue);
    });

    test('depth is capped and cycles do not lose tasks', () {
      final deep = [
        row('a', 'a'),
        row('b', 'b', parent: 'a'),
        row('c', 'c', parent: 'b'),
        row('d', 'd', parent: 'c'),
        row('e', 'e', parent: 'd'),
      ];
      expect(treeItems(deep, {}).last.depth, maxTreeDepth);
      final loop = [row('a', 'a', parent: 'b'), row('b', 'b', parent: 'a')];
      expect(treeItems(loop, {}).length, 2);
    });

    test('due groups place a subtask with its top-level parent', () {
      final now = DateTime.now();
      final groups = treeGroups(nested(now), now, {});
      final none = groups.firstWhere((g) => g.$1 == DueGroup.none);
      final ids = [for (final i in none.$3) i.row.id];
      // c2 is due today, but it sits under p (no date), not under Today.
      expect(ids, containsAllInOrder(['p', 'c1', 'g1', 'c2']));
      expect(groups.any((g) => g.$1 == DueGroup.today), isFalse);
      expect(none.$2, 6);
    });
  });

  test('desk prefs keep folded tasks', () {
    final p = DeskPrefs()..collapsedTasks.add('p');
    final back = DeskPrefs.fromJson(p.toJson());
    expect(back.collapsedTasks, {'p'});
    expect(DeskPrefs.fromJson({}).collapsedTasks, isEmpty);
  });

  group('list', () {
    testWidgets('subtasks sit under the parent, indented', (t) async {
      await pumpShell(t, nested(null, true));
      final ys = [
        for (final id in ['p', 'c1', 'g1', 'c2', 'o', 'x'])
          t.getTopLeft(find.byKey(Key('title-$id'))).dy,
      ];
      expect(ys, [...ys]..sort());
      expect(left(t, 'c1'), greaterThan(left(t, 'p') + 20));
      expect(left(t, 'g1'), greaterThan(left(t, 'c1') + 20));
      expect(left(t, 'o'), left(t, 'p'));
      expect(find.byKey(const Key('fold-p')), findsOneWidget);
      expect(find.byKey(const Key('fold-x')), findsNothing);
    });

    testWidgets('the chevron folds and unfolds without opening', (t) async {
      await pumpShell(t, nested(null, true));
      await t.tap(find.byKey(const Key('fold-p')));
      await settle(t);
      expect(find.byKey(const Key('title-c1')), findsNothing);
      expect(find.byKey(const Key('title-g1')), findsNothing);
      expect(find.byKey(const Key('title-x')), findsOneWidget);
      expect(find.byTooltip('Show subtasks'), findsOneWidget);
      expect(find.byTooltip('Hide subtasks'), findsNothing);
      // The tap folded only: the parent was not selected.
      expect(find.byKey(const Key('detail-parent')), findsNothing);
      await t.tap(find.byKey(const Key('fold-p')));
      await settle(t);
      expect(find.byKey(const Key('title-g1')), findsOneWidget);
      expect(find.byTooltip('Hide subtasks'), findsNWidgets(2)); // p and c1
      expect(find.byTooltip('Show subtasks'), findsNothing);
    });

    testWidgets('manual order keeps the tree', (t) async {
      final tasks = nested(null, true);
      setSurface(t, const Size(1280, 780));
      final db = FakeDb(tasks: tasks);
      await t.pumpWidget(themed(DeskShell(db: db), Brightness.light));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await settle(t);
      await t.tap(find.byKey(const Key('sort-menu')));
      await settle(t);
      await t.tap(find.byKey(const Key('sort-manual')));
      await settle(t);
      expect(left(t, 'c1'), greaterThan(left(t, 'p') + 20));
      expect(find.byKey(const Key('fold-p')), findsOneWidget);
    });
  });
}
