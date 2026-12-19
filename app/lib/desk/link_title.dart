// Page titles for pasted links: a bare URL in the notes is fetched once and
// rewritten as `[Title](url)`. Also the short form shown for a bare URL.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'markdown.dart';

/// Replaceable in tests.
class LinkTitles {
  static Future<String?> Function(String url) fetch = fetchTitle;
}

/// A bare URL in [source]: `[start, end)` and the text.
class BareUrl {
  const BareUrl(this.start, this.end, this.url);
  final int start, end;
  final String url;
}

/// Bare URLs only: not inside `[..](..)`, inline code or fenced code.
List<BareUrl> bareUrls(String source) {
  final out = <BareUrl>[];
  var offset = 0;
  var fenced = false;
  for (final line in source.split('\n')) {
    if (line.trimLeft().startsWith('```')) {
      fenced = !fenced;
    } else if (!fenced) {
      for (final m in inlineRegex.allMatches(line)) {
        final u = m[9];
        if (u != null) out.add(BareUrl(offset + m.start, offset + m.end, u));
      }
    }
    offset += line.length + 1;
  }
  return out;
}

/// [source] with the first bare [url] turned into a link titled [title], or null if [url]
/// is no longer bare in it.
String? linkify(String source, String url, String title) {
  for (final b in bareUrls(source)) {
    if (b.url != url) continue;
    final t = title.replaceAll('[', '(').replaceAll(']', ')');
    return '${source.substring(0, b.start)}[$t]($url)${source.substring(b.end)}';
  }
  return null;
}

/// `github.com › Belkata/utre…`
String shortUrl(String url) {
  final uri = Uri.tryParse(url.startsWith('www.') ? 'https://$url' : url);
  if (uri == null || uri.host.isEmpty) return url;
  final host = uri.host.startsWith('www.') ? uri.host.substring(4) : uri.host;
  final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  final shown = segs.take(2).join('/');
  final cut = segs.length > 2 || uri.hasQuery || uri.hasFragment;
  var path = shown;
  var ell = cut;
  if (path.length > 32) {
    path = path.substring(0, 32);
    ell = true;
  }
  if (path.isEmpty) return ell ? '$host › …' : host;
  return '$host › $path${ell ? '…' : ''}';
}

String _decodeEntities(String s) {
  const named = {
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'quot': '"',
    'apos': "'",
    'nbsp': ' ',
    'ndash': '–',
    'mdash': '—',
    'hellip': '…',
    'rsquo': '’',
    'lsquo': '‘',
    'rdquo': '”',
    'ldquo': '“',
  };
  return s.replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);'), (m) {
    final e = m[1]!;
    if (e.startsWith('#')) {
      final n = e[1].toLowerCase() == 'x'
          ? int.tryParse(e.substring(2), radix: 16)
          : int.tryParse(e.substring(1));
      return n == null || n <= 0 || n > 0x10FFFF
          ? m[0]!
          : String.fromCharCode(n);
    }
    return named[e] ?? m[0]!;
  });
}

/// The page title in [bytes] (og:title first, else `<title>`), or null.
/// [charset] comes from the Content-Type header; a `<meta charset>` is the fallback.
String? parseTitle(List<int> bytes, {String? charset}) {
  final head = latin1.decode(bytes, allowInvalid: true);
  var cs = charset?.toLowerCase();
  cs ??= RegExp(
    r'''<meta[^>]+charset\s*=\s*["']?([\w-]+)''',
    caseSensitive: false,
  ).firstMatch(head)?[1]?.toLowerCase();
  final String html;
  if (cs == null || cs == 'utf-8' || cs == 'utf8') {
    html = utf8.decode(bytes, allowMalformed: true);
  } else if (cs.contains('8859') ||
      cs.contains('latin') ||
      cs.contains('1252')) {
    html = head;
  } else {
    html = utf8.decode(bytes, allowMalformed: true);
  }
  String? raw;
  for (final m in RegExp(
    r'<meta\s[^>]*>',
    caseSensitive: false,
  ).allMatches(html)) {
    final tag = m[0]!;
    if (!RegExp(
      r'''property\s*=\s*["']og:title["']''',
      caseSensitive: false,
    ).hasMatch(tag)) {
      continue;
    }
    raw = RegExp(
      r'''content\s*=\s*(?:"([^"]*)"|'([^']*)')''',
      caseSensitive: false,
    ).firstMatch(tag)?.let((c) => c[1] ?? c[2]);
    if (raw != null) break;
  }
  raw ??= RegExp(
    r'<title[^>]*>(.*?)</title>',
    caseSensitive: false,
    dotAll: true,
  ).firstMatch(html)?[1];
  if (raw == null) return null;
  var t = _decodeEntities(raw).replaceAll(RegExp(r'\s+'), ' ').trim();
  if (t.isEmpty) return null;
  if (t.length > 80) t = '${t.substring(0, 79).trimRight()}…';
  return t;
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}

/// GETs [url] once (5 s, redirects followed, first 256 KB) and returns its title.
Future<String?> fetchTitle(String url) async {
  final uri = linkUri(url);
  if (uri == null) return null;
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 5)
    ..userAgent = 'Mozilla/5.0 (compatible; Utre)';
  try {
    return await () async {
      final req = await client.getUrl(uri);
      req.followRedirects = true;
      req.maxRedirects = 5;
      req.headers.set(HttpHeaders.acceptHeader, 'text/html');
      final res = await req.close();
      if (res.statusCode != 200) return null;
      final type = res.headers.contentType;
      if (type != null && !type.mimeType.contains('html')) return null;
      final bytes = <int>[];
      await for (final chunk in res) {
        bytes.addAll(chunk);
        if (bytes.length >= 256 * 1024) break;
      }
      return parseTitle(bytes, charset: type?.charset);
    }().timeout(const Duration(seconds: 5));
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}
