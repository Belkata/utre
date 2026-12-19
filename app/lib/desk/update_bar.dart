// "Utre was updated. Restart": shown on desktop when the open app no longer matches the
// build it talks to (plan/15). Two signs: the daemon reports a newer build than this app
// was compiled with (the package was upgraded and the daemon restarted), or, on Linux, this
// process's executable was replaced on disk.

import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitType;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../src/rust/api/tasks.dart' as rust;
import 'theme.dart';

/// Parses `0.8.15+32` into comparable numbers; null if it isn't that shape.
List<int>? _parse(String v) {
  final m = RegExp(r'^(\d+)\.(\d+)\.(\d+)(?:\+(\d+))?$').firstMatch(v.trim());
  if (m == null) return null;
  return [for (var i = 1; i <= 4; i++) int.parse(m.group(i) ?? '0')];
}

/// Whether the daemon runs a build that differs from the app's in a way worth a bar.
///
/// Unknown on either side: no bar. A daemon OLDER than the app: no bar either, because
/// restarting the app would not help (the daemon is what needs restarting, and the
/// package's pacman hook does that). Anything else that differs counts as newer.
bool daemonNewer({required String app, required String? daemon}) {
  if (daemon == null || daemon == 'unknown' || app == 'unknown') return false;
  if (daemon == app) return false;
  final a = _parse(app), d = _parse(daemon);
  if (a == null || d == null) return true;
  for (var i = 0; i < 4; i++) {
    if (d[i] != a[i]) return d[i] > a[i];
  }
  return false;
}

/// What the bar needs from the outside world, so tests can stand in for it.
abstract class UpdateProbe {
  String get appBuild;

  /// The connected daemon's build, or null (not connected, or an old daemon).
  String? daemonBuild();

  /// This process's executable was replaced on disk (Linux).
  bool exeReplaced();

  /// Relaunch the app and quit this process.
  Future<void> restart();

  /// Whether [restart] can relaunch by itself (else the bar tells the user to reopen).
  bool get canRestart;

  /// Changes (and daemon restarts) tick here: a cue to look again.
  Stream<int> get changes;
}

/// The app's executable path as it was at startup. After an upgrade /proc/self/exe points
/// at a deleted file, so remember the real path now.
String? _startExe;

String _resolveExe() {
  try {
    final t = Link('/proc/self/exe').targetSync();
    return t.endsWith(' (deleted)')
        ? t.substring(0, t.length - ' (deleted)'.length)
        : t;
  } catch (_) {
    return Platform.resolvedExecutable;
  }
}

/// Call once at startup so the executable path is captured before any upgrade.
void rememberExecutable() => _startExe ??= _resolveExe();

class DesktopUpdateProbe implements UpdateProbe {
  DesktopUpdateProbe(this.db);
  final rust.TaskDb db;

  @override
  String get appBuild => rust.appBuild();

  @override
  String? daemonBuild() => db.isRemote() ? db.daemonBuild() : null;

  @override
  bool exeReplaced() {
    if (!Platform.isLinux) return false;
    try {
      return Link('/proc/self/exe').targetSync().endsWith(' (deleted)');
    } catch (_) {
      return false;
    }
  }

  @override
  Stream<int> get changes => db.changes();

  @override
  bool get canRestart => Platform.isLinux || Platform.isMacOS;

  /// A detached shell waits for this process to exit, then starts the app again
  /// (Linux: the executable's original path; macOS, best effort: `open` on the bundle).
  @override
  Future<void> restart() async {
    final String launch;
    if (Platform.isMacOS) {
      final exe = Platform.resolvedExecutable;
      final i = exe.indexOf('.app/');
      launch = i < 0 ? exe : exe.substring(0, i + 4);
    } else {
      launch = _startExe ?? _resolveExe();
    }
    final open = Platform.isMacOS ? 'exec open "\$2"' : 'exec "\$2"';
    await Process.start('/bin/sh', [
      '-c',
      'while kill -0 "\$1" 2>/dev/null; do sleep 0.2; done; $open',
      'sh',
      '$pid',
      launch,
    ], mode: ProcessStartMode.detached);
    await ServicesBinding.instance.exitApplication(AppExitType.required);
    // exitApplication only returns when the engine declined; make sure we do go.
    exit(0);
  }
}

/// Puts the bar above [child] while [probe] says the app is out of date.
class UpdateBarHost extends StatefulWidget {
  const UpdateBarHost({
    super.key,
    required this.probe,
    required this.child,
    this.recheck = const Duration(minutes: 3),
    this.settle = const Duration(seconds: 2),
  });

  final UpdateProbe probe;
  final Widget child;

  /// How often to look again with no other cue.
  final Duration recheck;

  /// After a change tick (a restarted daemon ticks when it drops), wait this long for
  /// the next call to reconnect before looking.
  final Duration settle;

  @override
  State<UpdateBarHost> createState() => _UpdateBarHostState();
}

class _UpdateBarHostState extends State<UpdateBarHost>
    with WidgetsBindingObserver {
  StreamSubscription<int>? _sub;
  Timer? _timer, _settle;
  String? _reason; // what the bar is about, e.g. "daemon:0.9.0+1" or "exe"
  String? _dismissed;

  UpdateProbe get p => widget.probe;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sub = p.changes.listen((_) {
      _settle?.cancel();
      _settle = Timer(widget.settle, _check);
    });
    _timer = Timer.periodic(widget.recheck, (_) => _check());
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _timer?.cancel();
    _settle?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  void _check() {
    final d = p.daemonBuild();
    final reason = p.exeReplaced()
        ? 'exe'
        : daemonNewer(app: p.appBuild, daemon: d)
        ? 'daemon:$d'
        : null;
    if (mounted && reason != _reason) setState(() => _reason = reason);
  }

  @override
  Widget build(BuildContext context) {
    if (_reason == null || _reason == _dismissed) return widget.child;
    final s = context.soft;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: s.panel,
          child: Container(
            key: const Key('update-bar'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: s.line)),
            ),
            child: Row(
              children: [
                Icon(Icons.system_update_alt, size: 18, color: s.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    p.canRestart
                        ? 'Utre was updated. Restart to use the new version.'
                        : 'Utre was updated. Quit and reopen it to use the new version.',
                    style: TextStyle(color: s.fg, fontSize: 13),
                  ),
                ),
                if (p.canRestart)
                  TextButton(
                    key: const Key('update-restart'),
                    onPressed: () => p.restart(),
                    child: const Text('Restart'),
                  ),
                IconButton(
                  key: const Key('update-dismiss'),
                  tooltip: 'Dismiss',
                  iconSize: 18,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.close, color: s.mute),
                  onPressed: () => setState(() => _dismissed = _reason),
                ),
              ],
            ),
          ),
        ),
        Expanded(child: widget.child),
      ],
    );
  }
}
