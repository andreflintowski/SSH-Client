import 'dart:async';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/host.dart';

/// Give an on-demand tunnel a head start while the host list is visible.
/// Never read credentials, negotiate RFB or keep a connection alive here.
class ScreenWarmup {
  static const _key = 'screen.lastSavedTarget.v1';
  final Future<ConnectionTask<Socket>> Function(InternetAddress, int) _dial;
  final Stopwatch _sinceStart = Stopwatch();
  int _generation = 0;
  ConnectionTask<Socket>? _task;

  ScreenWarmup({
    Future<ConnectionTask<Socket>> Function(InternetAddress, int)? dial,
  }) : _dial = dial ?? Socket.startConnect;

  static InternetAddress? _address(String hostname) {
    final ip = InternetAddress.tryParse(hostname);
    if (ip == null ||
        ip.type != InternetAddressType.IPv4 ||
        ip.address != hostname) {
      return null;
    }
    final bytes = ip.rawAddress;
    return bytes[0] == 100 && bytes[1] >= 64 && bytes[1] <= 127 ? ip : null;
  }

  // Bind to the exact saved endpoint. An edited or deleted host must never
  // cause a speculative connection to its new address.
  static Future<void> remember(Host host) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_address(host.hostname) == null) {
        await prefs.remove(_key);
      } else {
        await prefs.setStringList(_key, [host.id, host.hostname]);
      }
    } catch (_) {
      // Optional hint only. A successful session must not depend on it.
    }
  }

  static Future<void> forget(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getStringList(_key)?.firstOrNull == id) {
        await prefs.remove(_key);
      }
    } catch (_) {
      // Never block removing the Keychain entry.
    }
  }

  void cancel() {
    _generation++;
    _task?.cancel();
    _task = null;
  }

  Future<void> start(List<Host> hosts) async {
    if (_sinceStart.isRunning &&
        _sinceStart.elapsed < const Duration(minutes: 5)) {
      return;
    }
    final generation = ++_generation;
    Timer? timer;
    try {
      final prefs = await SharedPreferences.getInstance();
      final target = prefs.getStringList(_key);
      if (generation != _generation ||
          target == null ||
          target.length != 2 ||
          !hosts.any(
            (h) => h.id == target.first && h.hostname == target.last,
          )) {
        return;
      }
      final ip = _address(target.last);
      if (ip == null) return;
      _sinceStart
        ..reset()
        ..start();
      final task = await _dial(ip, 5900);
      if (generation != _generation) {
        task.cancel();
      } else {
        _task = task;
        timer = Timer(const Duration(seconds: 2), task.cancel);
      }
      (await task.socket).destroy();
    } catch (_) {
      // A cold or unavailable tunnel must not delay the real connection.
    } finally {
      timer?.cancel();
      if (generation == _generation) _task = null;
    }
  }
}
