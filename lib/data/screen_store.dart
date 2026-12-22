import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/host.dart';
import '../screen/screen_warmup.dart';

typedef ScreenLogin = ({String username, String password});

class ScreenStore {
  static const _defaultStorage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accountName: 'ssh_client.screen',
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );

  final FlutterSecureStorage _storage;

  const ScreenStore({FlutterSecureStorage? storage})
      : _storage = storage ?? _defaultStorage;

  static String _key(String id) => 'screen.v1.$id';

  Future<ScreenLogin?> read(Host host) async {
    final raw = await _storage.read(key: _key(host.id));
    if (raw == null) return null;
    final value = jsonDecode(raw);
    if (value['hostname'] != host.hostname) return null;
    return (
      username: value['username'] as String,
      password: value['password'] as String,
    );
  }

  Future<void> save(Host host, ScreenLogin login) => _storage.write(
        key: _key(host.id),
        value: jsonEncode({
          'hostname': host.hostname,
          'username': login.username,
          'password': login.password,
        }),
      );

  Future<void> forget(String id) async {
    await ScreenWarmup.forget(id);
    await _storage.delete(key: _key(id));
  }
}
