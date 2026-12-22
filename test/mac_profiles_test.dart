import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ssh_client/data/host_repository.dart';
import 'package:ssh_client/data/mac_profiles.dart';
import 'package:ssh_client/models/host.dart';

const profiles =
    '{"version":1,"profiles":['
    '{"label":"Work Mac","hostname":"100.64.0.1"},'
    '{"label":"Studio Mac","hostname":"100.64.0.2"}]}';

void main() {
  test('private import supports arbitrary labels and rejects invalid inputs', () {
    final parsed = parseMacProfiles(
      '{"version":1,"profiles":[{"label":"Build Box","hostname":"100.64.10.20"}]}',
    );
    expect(parsed.single.label, 'Build Box');
    expect(parsed.single.hostname, '100.64.10.20');

    for (final bad in [
      '{"version":1,"profiles":[]}',
      profiles.replaceFirst('"label"', '"password":"x","label"'),
      profiles.replaceFirst('100.64.', '192.168.'),
      profiles.replaceFirst('0.2', '0.1'),
      profiles.replaceFirst('Work Mac', 'studio mac'),
    ]) {
      expect(() => parseMacProfiles(bad), throwsFormatException);
    }
  });

  test('isPrivateOrTailnetHost distinguishes private/tailnet from public', () {
    for (final ok in [
      '100.64.0.1',
      '100.127.255.254',
      '192.168.1.10',
      '10.0.0.1',
      '172.16.0.1',
      '127.0.0.1',
      'localhost',
      'mac.local',
      'mac.tail1234.ts.net',
      'fd7a:115c:a1e0::1',
      'fe80::1',
      '::1',
    ]) {
      expect(isPrivateOrTailnetHost(ok), isTrue, reason: ok);
    }

    for (final pub in [
      '',
      '8.8.8.8',
      '100.63.0.1',
      '100.128.0.1',
      '172.32.0.1',
      'example.com',
    ]) {
      expect(isPrivateOrTailnetHost(pub), isFalse, reason: pub);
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
