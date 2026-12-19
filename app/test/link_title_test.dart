import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:utre/desk/detail.dart';
import 'package:utre/desk/link_title.dart';
import 'package:utre/desk/theme.dart';

void main() {
  test('parseTitle: og:title, title, entities, whitespace, charset', () {
    List<int> b(String s) => utf8.encode(s);
    expect(
      parseTitle(
        b(
          '<head><title>Plain</title><meta property="og:title" content="Og &amp; Co"></head>',
        ),
      ),
      'Og & Co',
    );
    expect(
      parseTitle(b('<TITLE>\n  A  &quot;b&quot;\n  c &#39;d&#x27; </TITLE>')),
      'A "b" c \'d\'',
    );
    expect(parseTitle(b('<p>none</p>')), isNull);
    expect(parseTitle(b('<title>${'x' * 200}</title>'))!.length, 80);
    expect(
      parseTitle(latin1.encode('<title>Café</title>'), charset: 'iso-8859-1'),
      'Café',
    );
    expect(
      parseTitle(
        latin1.encode('<meta charset="windows-1252"><title>Naïve</title>'),
      ),
      'Naïve',
    );
  });

  test('shortUrl', () {
    expect(
      shortUrl('https://github.com/Belkata/utre/issues/3'),
      'github.com › Belkata/utre…',
    );
    expect(shortUrl('https://www.example.com/'), 'example.com');
    expect(shortUrl('www.example.com/a'), 'example.com › a');
    expect(shortUrl('https://a.com/?q=1'), 'a.com › …');
  });

  test('linkify skips links and code, and only a still-bare url', () {
    const u = 'https://a.com/x';
    expect(linkify('see $u now', u, 'T'), 'see [T]($u) now');
    expect(linkify('[t]($u)', u, 'T'), isNull);
    expect(linkify('`$u`', u, 'T'), isNull);
    expect(linkify('```\n$u\n```', u, 'T'), isNull);
    expect(linkify('$u/more', u, 'T'), isNull);
    expect(linkify('a [x]($u)\nb $u', u, 'T'), 'a [x]($u)\nb [T]($u)');
    expect(linkify('$u.', u, 'A [b]'), '[A (b)]($u).');
  });

  test('fetchTitle reads a local server and skips non-html', () async {
    HttpOverrides.global = null;
    final server = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) {
      if (r.uri.path == '/json') {
        r.response.headers.contentType = ContentType.json;
        r.response.write('{"title":"x"}');
      } else if (r.uri.path == '/go') {
        r.response.redirect(Uri.parse('/page'));
        return;
      } else {
        r.response.headers.contentType = ContentType.html;
        r.response.write('<title>Hello there</title>');
      }
      r.response.close();
    });
    final base = 'http://127.0.0.1:${server.port}';
    expect(await fetchTitle('$base/go'), 'Hello there');
    expect(await fetchTitle('$base/json'), isNull);
    expect(await fetchTitle('ftp://x'), isNull);
  });

  testWidgets('finishing editing titles a bare link, unless it changed', (
    t,
  ) async {
    final fetched = <String>[];
    final saved = LinkTitles.fetch;
    addTearDown(() => LinkTitles.fetch = saved);
    LinkTitles.fetch = (u) async {
      fetched.add(u);
      return 'Example';
    };
    final saves = <String>[];
    await t.pumpWidget(
      MaterialApp(
        theme: softTheme(Brightness.light),
        home: Scaffold(
          body: NotesBox(
            value: 'go https://example.com/a',
            onSave: (v) async => saves.add(v),
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const Key('notes-read')));
    await t.pump();
    await t.tap(find.byKey(const Key('notes-done')));
    await t.pump();
    await t.pump();
    expect(fetched, ['https://example.com/a']);
    expect(saves.last, 'go [Example](https://example.com/a)');
    expect(find.text('go '), findsNothing);
  });
}
