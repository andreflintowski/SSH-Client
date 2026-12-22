import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ssh_client/data/host_repository.dart';
import 'package:ssh_client/data/mac_profiles.dart';
import 'package:ssh_client/models/host.dart';

const profiles =
    '{"version":1,"profiles":['
    '{"label":"Mac mini","hostname":"100.64.0.1"},'
    '{"label":"MacBook Air","hostname":"100.64.0.2"}]}';

void main() {
  test('private import rejects extra fields and non-tailnet hosts', () {
    for (final bad in [
      profiles.replaceFirst('"label"', '"password":"x","label"'),
      profiles.replaceFirst('100.64.', '192.168.'),
      profiles.replaceFirst('0.2', '0.1'),
      profiles.replaceFirst('Mac mini', 'MacBook Air'),
    ]) {
      expect(() => parseMacProfiles(bad), throwsFormatException);
    }
  });

  test('reimport preserves pinned SSH settings and identifiers', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = HostRepository();
    await repo.load();
    final existing = parseMacProfiles(profiles).first
        .copyWith(port: 2222, username: 'test', knownFingerprint: 'pinned');
    await repo.save(existing);
    await repo.importMacs(profiles);
    final saved = Host.encodeList(repo.hosts);
    await repo.importMacs(profiles);
    await repo.load();
    expect(repo.hosts.length, 2);
    expect(repo.hosts.first.toJson(), existing.toJson());
    expect(Host.encodeList(repo.hosts), saved);
  });
}
