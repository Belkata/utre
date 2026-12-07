// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:utre/desk/shell.dart';

import 'golden/fake_db.dart';
import 'golden/golden_utils.dart';

Future<void> settle(WidgetTester t) async {
  await t.pump(const Duration(milliseconds: 250));
  await t.pump(const Duration(milliseconds: 250));
}

Future<void> pumpShell(
  WidgetTester t, [
  Size size = const Size(1280, 780),
]) async {
  setSurface(t, size);
  await t.pumpWidget(
    themed(
      DeskShell(db: FakeDb(tasks: sampleTasks(DateTime.now()))),
      Brightness.light,
    ),
  );
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await settle(t);
}

void main() {
  testWidgets('typing shows matches, the x returns to the previous view', (
    t,
  ) async {
    await pumpShell(t);
    await t.tap(find.text('Completed'));
    await settle(t);
    expect(find.text('Buy groceries'), findsNothing);

    await t.enterText(find.byKey(const Key('search-field')), 'groc');
    await settle(t);
    expect(find.text('Search “groc”'), findsOneWidget);
    expect(find.text('Buy groceries'), findsOneWidget);
    expect(find.text('Water the plants'), findsNothing);

    await t.tap(find.byKey(const Key('search-clear')));
    await settle(t);
    expect(find.text('Search “groc”'), findsNothing);
    expect(find.text('Buy groceries'), findsNothing); // back in Completed
    expect(find.byKey(const Key('search-clear')), findsNothing);
  });

  testWidgets('no match shows the empty state', (t) async {
    await pumpShell(t);
    await t.enterText(find.byKey(const Key('search-field')), 'zzzz');
    await settle(t);
    expect(find.text('No tasks match'), findsOneWidget);
    expect(
      find.byKey(const Key('add-field')),
      findsNothing,
      reason: 'no quick add',
    );
  });

  testWidgets('Esc leaves the search; Ctrl+F focuses the field', (t) async {
    await pumpShell(t);
    await t.enterText(find.byKey(const Key('search-field')), 'plan');
    await settle(t);
    expect(find.text('Search “plan”'), findsOneWidget);

    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    expect(find.text('Search “plan”'), findsNothing);
    final field = t.widget<TextField>(find.byKey(const Key('search-field')));
    expect(field.controller!.text, isEmpty);

    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyF);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
    await t.pump();
    expect(field.focusNode!.hasFocus, isTrue);
  });

  group('narrow layout', () {
    const phone = Size(390, 780);

    testWidgets(
      'icon, type, results show with the drawer closed; back returns',
      (t) async {
        await pumpShell(t, phone);
        expect(find.byKey(const Key('search-field')), findsNothing);
        await t.tap(find.byKey(const Key('open-search')));
        await settle(t);
        expect(find.byKey(const Key('search-field')), findsOneWidget);
        expect(find.text('Search tasks'), findsWidgets); // the prompt

        await t.enterText(find.byKey(const Key('search-field')), 'groc');
        await settle(t);
        expect(find.text('Buy groceries'), findsOneWidget);
        expect(find.text('Water the plants'), findsNothing);
        expect(find.byType(Drawer), findsNothing);

        await t.tap(find.byKey(const Key('search-clear')));
        await settle(t);
        expect(find.byKey(const Key('search-field')), findsOneWidget);
        expect(find.text('Buy groceries'), findsNothing); // prompt, not Inbox

        await t.tap(find.byKey(const Key('search-back')));
        await settle(t);
        expect(find.byKey(const Key('search-field')), findsNothing);
        expect(find.byKey(const Key('open-search')), findsOneWidget);
      },
    );

    testWidgets('a result opens the detail; back keeps the results', (t) async {
      await pumpShell(t, phone);
      await t.tap(find.byKey(const Key('open-search')));
      await settle(t);
      await t.enterText(find.byKey(const Key('search-field')), 'groc');
      await settle(t);
      await t.tap(find.text('Buy groceries'));
      await settle(t);
      await t.pageBack();
      await settle(t);
      expect(find.byKey(const Key('search-field')), findsOneWidget);
      expect(find.text('Buy groceries'), findsOneWidget);
      expect(find.text('Water the plants'), findsNothing);
    });

    testWidgets('system back leaves the search', (t) async {
      await pumpShell(t, phone);
      await t.tap(find.byKey(const Key('open-search')));
      await settle(t);
      await t.enterText(find.byKey(const Key('search-field')), 'plan');
      await settle(t);
      await t.binding.handlePopRoute();
      await settle(t);
      expect(find.byKey(const Key('search-field')), findsNothing);
      expect(find.byKey(const Key('open-search')), findsOneWidget);
    });

    testWidgets('Ctrl+F enters the top-bar search, not the drawer', (t) async {
      await pumpShell(t, phone);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyF);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle(t);
      expect(find.byKey(const Key('search-field')), findsOneWidget);
      expect(find.byType(Drawer), findsNothing);
    });
  });
}
