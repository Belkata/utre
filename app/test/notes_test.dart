// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:utre/desk/detail.dart';
import 'package:utre/desk/markdown.dart';
import 'package:utre/desk/theme.dart';

Widget host(Widget child, {TargetPlatform? platform}) => MaterialApp(
  theme: softTheme(Brightness.light).copyWith(platform: platform),
  home: Scaffold(
    body: SizedBox(width: 400, child: SingleChildScrollView(child: child)),
  ),
);

List<String> linkMatches(String text) {
  final taps = <GestureRecognizer>[];
  final s = softTheme(Brightness.light).extension<SoftColors>()!;
  final out = <String>[];
  inlineSpans(
    text,
    const TextStyle(),
    s,
    taps,
    onLink: (_) {},
    onMenu: (_, _) {},
  );
  for (final t in taps) {
    out.add((t as dynamic).url as String);
    t.dispose();
  }
  return out;
}

void main() {
  late List<String> opened;
  late Future<bool> Function(String) saved;
  setUp(() {
    opened = [];
    saved = MdLinks.open;
    MdLinks.open = (u) async {
      opened.add(u);
      return true;
    };
  });
  tearDown(() => MdLinks.open = saved);

  test('bare links leave trailing punctuation out and www is a link', () {
    expect(linkMatches('see https://a.com/x.'), ['https://a.com/x']);
    expect(linkMatches('(https://a.com/x), and'), ['https://a.com/x']);
    expect(linkMatches('"https://a.com/x?q=1"!'), ['https://a.com/x?q=1']);
    expect(linkMatches('https://en.wikipedia.org/wiki/A_(b)'), [
      'https://en.wikipedia.org/wiki/A_(b)',
    ]);
    expect(linkMatches('go www.example.com/a; ok'), ['www.example.com/a']);
    expect(linkMatches('[t](https://a.com)'), ['https://a.com']);
    expect(linkMatches('foo.www.com'), isEmpty);
    expect(linkUri('www.example.com')?.toString(), 'https://www.example.com');
    expect(linkUri('javascript:alert(1)'), isNull);
  });

  testWidgets('tapping a link opens it and does not start editing', (t) async {
    await t.pumpWidget(
      host(
        NotesBox(
          value: 'read https://example.com/page. now',
          onSave: (_) async {},
        ),
      ),
    );
    await t.tapOnText(find.textRange.ofSubstring('example.com'));
    await t.pump();
    expect(opened, ['https://example.com/page']);
    expect(find.byKey(const Key('notes-field')), findsNothing);
    // Tapping plain text still edits.
    await t.tapOnText(find.textRange.ofSubstring('read '));
    await t.pump();
    expect(find.byKey(const Key('notes-field')), findsOneWidget);
  });

  testWidgets('a failed open says so', (t) async {
    MdLinks.open = (_) async => false;
    await t.pumpWidget(
      host(NotesBox(value: 'https://example.com', onSave: (_) async {})),
    );
    await t.tapOnText(find.textRange.ofSubstring('example.com'));
    await t.pump();
    expect(find.text("Couldn't open link"), findsOneWidget);
  });

  testWidgets('right click offers Copy link', (t) async {
    await t.pumpWidget(
      host(NotesBox(value: 'https://example.com', onSave: (_) async {})),
    );
    final at = t.getCenter(find.byType(RichText).first);
    final g = await t.startGesture(at, buttons: kSecondaryMouseButton);
    await g.up();
    await t.pumpAndSettle();
    expect(find.text('Copy link'), findsOneWidget);
    expect(opened, isEmpty);
  });

  testWidgets('ticking a checkbox saves without editing', (t) async {
    String? got;
    await t.pumpWidget(
      host(
        NotesBox(value: '- [ ] one\n- [ ] two', onSave: (v) async => got = v),
      ),
    );
    await t.tap(find.byType(PriorityCheck).first);
    await t.pump();
    expect(got, '- [x] one\n- [ ] two');
    expect(find.byKey(const Key('notes-field')), findsNothing);
  });

  testWidgets('the toolbar scrolls instead of overflowing on a phone', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: softTheme(Brightness.light)
            .copyWith(platform: TargetPlatform.android),
        home: Scaffold(
          body: NotesBox(value: 'x', onSave: (_) async {}),
        ),
      ),
    );
    await t.tap(find.byKey(const Key('notes-read')));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.byKey(const Key('notes-done')), findsOneWidget);
    expect(find.byKey(const Key('notes-toolbar')), findsOneWidget);
    expect(t.getSize(find.byTooltip('Bold')).height, 48);
  });
}
