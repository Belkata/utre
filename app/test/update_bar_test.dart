import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:utre/desk/theme.dart';
import 'package:utre/desk/update_bar.dart';

class _Probe implements UpdateProbe {
  _Probe({this.daemon, this.replaced = false});
  String? daemon;
  bool replaced;
  int restarts = 0;
  final ticks = StreamController<int>.broadcast();

  @override
  String get appBuild => '0.8.15+32';
  @override
  String? daemonBuild() => daemon;
  @override
  bool exeReplaced() => replaced;
  @override
  Future<void> restart() async => restarts++;
  @override
  bool get canRestart => true;
  @override
  Stream<int> get changes => ticks.stream;
}

Widget _host(_Probe p) => MaterialApp(
  theme: softTheme(Brightness.light),
  home: UpdateBarHost(
    probe: p,
    settle: const Duration(milliseconds: 10),
    child: const Scaffold(body: Text('shell')),
  ),
);

void main() {
  test('daemonNewer compares builds', () {
    expect(daemonNewer(app: '0.8.15+32', daemon: '0.8.15+32'), isFalse);
    expect(daemonNewer(app: '0.8.15+32', daemon: '0.8.16+33'), isTrue);
    expect(daemonNewer(app: '0.8.15+32', daemon: '0.9.0+1'), isTrue);
    expect(daemonNewer(app: '0.8.15+32', daemon: '0.8.15+33'), isTrue);
    // Older or unknown daemons do not nag.
    expect(daemonNewer(app: '0.8.15+32', daemon: '0.8.14+31'), isFalse);
    expect(daemonNewer(app: '0.8.15+32', daemon: null), isFalse);
    expect(daemonNewer(app: '0.8.15+32', daemon: 'unknown'), isFalse);
    expect(daemonNewer(app: 'unknown', daemon: '0.9.0+1'), isFalse);
    // Odd shapes that differ count as newer.
    expect(daemonNewer(app: '0.8.15+32', daemon: 'dev'), isTrue);
  });

  testWidgets('no bar when builds match', (t) async {
    await t.pumpWidget(_host(_Probe(daemon: '0.8.15+32')));
    expect(find.byKey(const Key('update-bar')), findsNothing);
    expect(find.text('shell'), findsOneWidget);
  });

  testWidgets('bar appears after a daemon upgrade, restarts and dismisses', (
    t,
  ) async {
    final p = _Probe(daemon: '0.8.15+32');
    await t.pumpWidget(_host(p));
    p.daemon = '0.9.0+40';
    p.ticks.add(1);
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('update-bar')), findsOneWidget);
    expect(find.text('shell'), findsOneWidget);

    await t.tap(find.byKey(const Key('update-restart')));
    expect(p.restarts, 1);

    await t.tap(find.byKey(const Key('update-dismiss')));
    await t.pump();
    expect(find.byKey(const Key('update-bar')), findsNothing);

    // Same build again: stays dismissed. A different one brings it back.
    p.ticks.add(2);
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('update-bar')), findsNothing);
    p.daemon = '0.9.1+41';
    p.ticks.add(3);
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('update-bar')), findsOneWidget);
  });

  testWidgets('bar appears when the executable was replaced', (t) async {
    await t.pumpWidget(_host(_Probe(replaced: true)));
    expect(find.byKey(const Key('update-bar')), findsOneWidget);
  });
}
