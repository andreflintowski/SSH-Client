import 'package:flutter/services.dart';

import '../models/host.dart';

/// Explicit credentials for Screen Sharing only. Never read SSH secrets here.
class MacScreen {
  static const _channel = MethodChannel('ssh_client/mac_screen');

  static Future<String> probe(
    Host host, {
    required String username,
    required String password,
  }) async {
    return await _channel.invokeMethod<String>('probe', {
          'hostname': host.hostname,
          'username': username,
          'password': password,
        }) ??
        'sessionClosed';
  }
}
