import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/host.dart';

typedef ScreenLogin = ({String username, String password});

class ScreenStore {
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accountName: 'ssh_client.screen',
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );

  static String _key(String id) => 'screen.v1.$id';

  static Future<ScreenLogin?> read(Host host) async {
    final raw = await _storage.read(key: _key(host.id));
    if (raw == null) return null;
    final value = jsonDecode(raw);
    if (value['hostname'] != host.hostname) return null;
    return (
      username: value['username'] as String,
      password: value['password'] as String,
    );
  }

  static Future<void> save(Host host, ScreenLogin login) => _storage.write(
    key: _key(host.id),
    value: jsonEncode({
      'hostname': host.hostname,
      'username': login.username,
      'password': login.password,
    }),
  );

  static Future<void> forget(String id) => _storage.delete(key: _key(id));
}
