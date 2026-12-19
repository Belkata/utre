@Tags(['golden'])
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:utre/desk/shell.dart';
import 'package:utre/src/rust/api/tasks.dart';

import 'fake_db.dart';
import 'golden_utils.dart';

Future<void> pumpShell(
  WidgetTester t,
  Brightness b,
  Size size, {
  TargetPlatform platform = TargetPlatform.linux,
  String? select,
  List<TaskRow>? tasks,
}) async {
  setSurface(t, size);
  await t.pumpWidget(
    themed(
      DeskShell(db: FakeDb(tasks: tasks ?? sampleTasks(DateTime.now()))),
      b,
      platform: platform,
    ),
  );
  // The shell reads its saved window prefs through a platform channel (real event loop).
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  if (select != null) {
    await t.tap(find.text(select));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }
}

void main() {
  useTolerantComparator();

  goldenTheme('shell-desktop', (t, b, file) async {
    await pumpShell(
      t,
      b,
      const Size(1280, 780),
      select:
          'Prepare the quarterly review slides with the numbers from finance',
    );
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(file));
  });

  goldenTheme('shell-phone', (t, b, file) async {
    await pumpShell(
      t,
      b,
      const Size(390, 780),
      platform: TargetPlatform.android,
    );
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(file));
  });

  // A parent with nested subtasks, an orphan subtask and a plain task.
  List<TaskRow> nested() => [
    row('p', 'Change my ID card', subtasks: 2, list: 'Personal', priority: 2),
    row('c1', 'Book an appointment', parent: 'p', subtasks: 1),
    row('g1', 'Pick a time slot', parent: 'c1', dueLabel: 'Tomorrow'),
    row(
      'c2',
      'Take two passport photos',
      parent: 'p',
      checkDone: 1,
      checkTotal: 2,
    ),
    row('o', 'Orphan subtask (its parent is not here)', parent: 'gone'),
    row('x', 'Buy groceries'),
  ];

  goldenTheme('shell-subtasks', (t, b, file) async {
    await pumpShell(t, b, const Size(1280, 780), tasks: nested());
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(file));
  });

  goldenTheme('shell-subtasks-folded', (t, b, file) async {
    await pumpShell(t, b, const Size(1280, 780), tasks: nested());
    await t.tap(find.byKey(const Key('fold-c1')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(file));
  });

  goldenTheme('shell-subtasks-phone', (t, b, file) async {
    await pumpShell(
      t,
      b,
      const Size(390, 780),
      platform: TargetPlatform.android,
      tasks: nested(),
    );
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(file));
  });
}
